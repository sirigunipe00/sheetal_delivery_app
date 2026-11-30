// Reconciles & verifies a COD QR payment directly with Razorpay APIs.
// Handles delayed webhooks safely by checking /qr_codes/:id and /qr_codes/:id/payments
// and committing via the exact same atomic complete_cod_qr_payment RPC.
//
// Deploy:
//   supabase functions deploy verify-cod-qr-payment

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, error: "POST only" }, 405);

  try {
    const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    if (!keyId || !keySecret) {
      return json({ ok: false, error: "Razorpay secrets missing" }, 500);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

    const authHeader = req.headers.get("Authorization") ?? "";
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: authErr,
    } = await userClient.auth.getUser();
    if (authErr || !user) return json({ ok: false, error: "Unauthorized" }, 401);

    const body = await req.json().catch(() => ({}));
    const orderId = String(body.order_id ?? "").trim();
    const razorpayQrIdInput = String(body.razorpay_qr_id ?? "").trim();
    if (!orderId) return json({ ok: false, error: "order_id is required" }, 400);

    const admin = createClient(supabaseUrl, serviceKey);

    const { data: order, error: orderErr } = await admin
      .from("orders")
      .select("id, driver_id, status, payment_method, payment_status, cod_payment_method, total")
      .eq("id", orderId)
      .maybeSingle();

    if (orderErr) return json({ ok: false, error: orderErr.message }, 500);
    if (!order) return json({ ok: false, error: "Order not found" }, 404);

    // Caller must be the assigned driver or an admin
    const isAssignedDriver = String(order.driver_id ?? "") === user.id;
    let isAdmin = false;
    if (!isAssignedDriver) {
      const { data: profile } = await admin
        .from("profiles")
        .select("role")
        .eq("id", user.id)
        .maybeSingle();
      isAdmin = profile?.role === "admin";
    }
    if (!isAssignedDriver && !isAdmin) {
      return json({ ok: false, error: "Not authorized for this order" }, 403);
    }

    if (String(order.payment_status ?? "").toLowerCase() === "paid") {
      const { data: collection } = await admin
        .from("cod_collections")
        .select("*")
        .eq("order_id", orderId)
        .maybeSingle();
      return json({
        ok: true,
        payment_status: "paid",
        qr_status: "paid",
        collection,
      });
    }

    let qrQuery = admin
      .from("cod_payment_qrs")
      .select("*")
      .eq("order_id", orderId)
      .order("created_at", { ascending: false })
      .limit(1);

    if (razorpayQrIdInput) {
      qrQuery = admin
        .from("cod_payment_qrs")
        .select("*")
        .eq("order_id", orderId)
        .eq("razorpay_qr_id", razorpayQrIdInput)
        .limit(1);
    }

    const { data: qrRow } = await qrQuery.maybeSingle();
    if (!qrRow) {
      return json({
        ok: true,
        payment_status: "pending",
        qr_status: "none",
      });
    }

    const expectedPaise = Math.round(Number(order.total) * 100);
    const authBasic = btoa(`${keyId}:${keySecret}`);

    // 1. Fetch QR payments from Razorpay
    const paymentsRes = await fetch(
      `https://api.razorpay.com/v1/payments/qr_codes/${encodeURIComponent(String(qrRow.razorpay_qr_id))}/payments`,
      { headers: { Authorization: `Basic ${authBasic}` } },
    );
    const paymentsBody = await paymentsRes.json().catch(() => ({}));

    if (paymentsRes.ok && Array.isArray(paymentsBody.items)) {
      let failedDesc: string | null = null;
      for (const item of paymentsBody.items) {
        const pStatus = String(item?.status ?? "").toLowerCase();
        const pCurr = String(item?.currency ?? "").toUpperCase();
        const pAmount = Number(item?.amount ?? 0);

        if (pStatus === "captured" && pCurr === "INR" && pAmount === expectedPaise) {
          const { data: completeRes, error: completeErr } = await admin.rpc(
            "complete_cod_qr_payment",
            {
              p_order_id: orderId,
              p_qr_record_id: qrRow.id,
              p_razorpay_qr_id: qrRow.razorpay_qr_id,
              p_razorpay_payment_id: String(item.id),
              p_amount_paise: pAmount,
              p_verification_source: "razorpay_api_reconcile",
              p_notes: "Verified via Razorpay QR payments API",
            },
          );
          if (completeErr) {
            return json({ ok: false, error: completeErr.message }, 500);
          }
          if (completeRes?.ok !== true) {
            return json({
              ok: false,
              payment_status: "failed",
              error: String(completeRes?.error ?? "Verification mismatch"),
            }, 409);
          }

          const { data: collection } = await admin
            .from("cod_collections")
            .select("*")
            .eq("order_id", orderId)
            .maybeSingle();

          return json({
            ok: true,
            payment_status: "paid",
            qr_status: "paid",
            reconciled: true,
            collection,
            result: completeRes,
          });
        }

        if (pStatus === "failed") {
          failedDesc = String(item?.error_description ?? item?.error_reason ?? "UPI payment failed");
        }
      }

      if (failedDesc && qrRow.status === "active") {
        await admin
          .from("cod_payment_qrs")
          .update({
            failure_reason: failedDesc.slice(0, 200),
            updated_at: new Date().toISOString(),
          })
          .eq("id", qrRow.id);
      }
    }

    // 2. Fetch QR entity status (handles expiry / closure on Razorpay)
    const qrRes = await fetch(
      `https://api.razorpay.com/v1/payments/qr_codes/${encodeURIComponent(String(qrRow.razorpay_qr_id))}`,
      { headers: { Authorization: `Basic ${authBasic}` } },
    );
    const rpQr = await qrRes.json().catch(() => ({}));

    let nextQrStatus = String(qrRow.status);
    if (qrRes.ok) {
      const rpStatus = String(rpQr?.status ?? "").toLowerCase();
      const closeReason = String(rpQr?.close_reason ?? "");
      if (rpStatus === "closed" && qrRow.status === "active") {
        nextQrStatus = closeReason === "expired" ? "expired" : "closed";
        await admin
          .from("cod_payment_qrs")
          .update({
            status: nextQrStatus,
            close_reason: closeReason || "closed",
            closed_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          })
          .eq("id", qrRow.id)
          .eq("status", "active");
      }
    } else if (Date.parse(String(qrRow.expires_at ?? "")) <= Date.now() && qrRow.status === "active") {
      nextQrStatus = "expired";
      await admin
        .from("cod_payment_qrs")
        .update({
          status: "expired",
          close_reason: "expired",
          closed_at: new Date().toISOString(),
          updated_at: new Date().toISOString(),
        })
        .eq("id", qrRow.id)
        .eq("status", "active");
    }

    const { data: latestQr } = await admin
      .from("cod_payment_qrs")
      .select("*")
      .eq("id", qrRow.id)
      .maybeSingle();

    return json({
      ok: true,
      payment_status: "pending",
      qr_status: nextQrStatus,
      qr: latestQr ?? qrRow,
    });
  } catch (e) {
    console.error("verify-cod-qr-payment error", e);
    return json({ ok: false, error: String(e) }, 500);
  }
});

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
