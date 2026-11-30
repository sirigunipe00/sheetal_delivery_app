// Creates or returns an active Razorpay Dynamic UPI QR Code for an assigned COD order.
// Never exposes RAZORPAY_KEY_SECRET to clients; always uses DB order total.
//
// Deploy:
//   supabase functions deploy create-cod-qr
// Secrets required:
//   RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const QR_TTL_SECONDS = 15 * 60;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, error: "POST only" }, 405);

  try {
    const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    if (!keyId || !keySecret) {
      return json({
        ok: false,
        code: "missing_secrets",
        error: "RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET secrets are missing.",
      }, 500);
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
    if (authErr || !user) {
      return json({ ok: false, error: "Unauthorized" }, 401);
    }

    const body = await req.json().catch(() => ({}));
    const orderId = String(body.order_id ?? "").trim();
    const forceRegenerate = body.force_regenerate === true;
    if (!orderId) {
      return json({ ok: false, error: "order_id is required" }, 400);
    }

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: order, error: orderErr } = await admin
      .from("orders")
      .select(
        "id, order_number, driver_id, status, payment_method, payment_status, cod_payment_method, total, customer_name",
      )
      .eq("id", orderId)
      .maybeSingle();

    if (orderErr) return json({ ok: false, error: orderErr.message }, 500);
    if (!order) return json({ ok: false, error: "Order not found" }, 404);

    if (String(order.driver_id ?? "") !== user.id) {
      return json({ ok: false, error: "Order is not assigned to you" }, 403);
    }
    if (String(order.payment_method ?? "").toLowerCase() !== "cod") {
      return json({ ok: false, error: "Order is not Cash on Delivery" }, 400);
    }
    const orderStatus = String(order.status ?? "").toLowerCase();
    if (orderStatus === "cancelled") {
      return json({ ok: false, error: "Order is cancelled" }, 400);
    }
    if (orderStatus === "delivered" || String(order.payment_status ?? "").toLowerCase() === "paid") {
      return json({ ok: true, already_paid: true, order_id: order.id });
    }
    if (orderStatus !== "out_for_delivery") {
      return json({
        ok: false,
        error: "Pick up the order from store before collecting payment.",
      }, 400);
    }

    const { data: existingCollection } = await admin
      .from("cod_collections")
      .select("id, collection_method, razorpay_payment_id")
      .eq("order_id", orderId)
      .maybeSingle();

    if (existingCollection) {
      return json({
        ok: true,
        already_paid: true,
        collection_method: existingCollection.collection_method,
        order_id: orderId,
      });
    }

    const amountPaise = Math.round(Number(order.total) * 100);
    if (!Number.isFinite(amountPaise) || amountPaise < 100) {
      return json({ ok: false, error: "Invalid payable order amount (min ₹1)" }, 400);
    }

    const authBasic = btoa(`${keyId}:${keySecret}`);

    // Check for an existing active QR on this order (prevents duplicate QR generation)
    const { data: activeQr } = await admin
      .from("cod_payment_qrs")
      .select("*")
      .eq("order_id", orderId)
      .eq("status", "active")
      .maybeSingle();

    if (activeQr) {
      // First check Razorpay in case payment already succeeded before closing/reusing
      const paidPayment = await findCapturedQrPayment(
        authBasic,
        String(activeQr.razorpay_qr_id),
        amountPaise,
      );
      if (paidPayment) {
        const { data: completeRes, error: completeErr } = await admin.rpc(
          "complete_cod_qr_payment",
          {
            p_order_id: orderId,
            p_qr_record_id: activeQr.id,
            p_razorpay_qr_id: activeQr.razorpay_qr_id,
            p_razorpay_payment_id: paidPayment.id,
            p_amount_paise: paidPayment.amount,
            p_verification_source: "razorpay_api_reconcile",
            p_notes: "Reconciled during QR check",
          },
        );
        if (completeErr) {
          return json({ ok: false, error: completeErr.message }, 500);
        }
        return json({
          ok: true,
          already_paid: true,
          reconciled: true,
          result: completeRes,
        });
      }

      const expiresMs = Date.parse(String(activeQr.expires_at ?? ""));
      const notExpired = Number.isFinite(expiresMs) && expiresMs > Date.now() + 20_000;

      if (notExpired && !forceRegenerate) {
        return json({
          ok: true,
          reused: true,
          qr: activeQr,
        });
      }

      // Close expired or explicitly replaced active QR on Razorpay and DB
      await closeRazorpayQr(authBasic, String(activeQr.razorpay_qr_id));
      await admin
        .from("cod_payment_qrs")
        .update({
          status: notExpired ? "closed" : "expired",
          close_reason: notExpired ? "regenerated" : "expired",
          closed_at: new Date().toISOString(),
          updated_at: new Date().toISOString(),
        })
        .eq("id", activeQr.id)
        .eq("status", "active");
    }

    const closeByUnix = Math.floor(Date.now() / 1000) + QR_TTL_SECONDS;
    const orderNumber = String(order.order_number ?? order.id.slice(0, 8));

    const rpRes = await fetch("https://api.razorpay.com/v1/payments/qr_codes", {
      method: "POST",
      headers: {
        Authorization: `Basic ${authBasic}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        type: "upi_qr",
        name: `Sheetal #${orderNumber}`.slice(0, 80),
        usage: "single_use",
        fixed_amount: true,
        payment_amount: amountPaise,
        description: `COD Order #${orderNumber}`.slice(0, 255),
        close_by: closeByUnix,
        notes: {
          sheetal_order_id: String(order.id),
          order_number: orderNumber,
          driver_id: user.id,
          flow: "cod_upi_qr",
        },
      }),
    });

    const rpBody = await rpRes.json().catch(() => ({}));
    if (!rpRes.ok) {
      const rpErrorDesc = String(rpBody?.error?.description ?? "");
      const rpErrorCode = String(rpBody?.error?.code ?? "");
      const featureUnavailable =
        rpRes.status === 404 ||
        rpErrorDesc.toLowerCase().includes("not found") ||
        rpErrorDesc.toLowerCase().includes("not enabled") ||
        rpErrorDesc.toLowerCase().includes("feature");

      console.error("Razorpay QR create failed", rpRes.status, rpBody);
      return json({
        ok: false,
        code: featureUnavailable ? "qr_feature_unavailable" : "razorpay_qr_failed",
        error: featureUnavailable
          ? "Razorpay Dynamic UPI QR is not enabled on this merchant account yet. Ask admin to activate UPI QR Codes in Razorpay Dashboard, or collect physical Cash instead."
          : (rpErrorDesc || `Razorpay QR error (${rpErrorCode || rpRes.status})`),
        details: rpBody,
      }, featureUnavailable ? 422 : 502);
    }

    const razorpayQrId = String(rpBody.id ?? "").trim();
    const imageUrl = String(rpBody.image_url ?? "").trim();
    if (!razorpayQrId || !imageUrl) {
      return json({
        ok: false,
        error: "Invalid QR response from Razorpay",
        details: rpBody,
      }, 502);
    }

    const expiresAtIso = new Date((Number(rpBody.close_by ?? closeByUnix)) * 1000).toISOString();

    const { data: insertedQr, error: insertErr } = await admin
      .from("cod_payment_qrs")
      .insert({
        order_id: order.id,
        driver_id: user.id,
        razorpay_qr_id: razorpayQrId,
        image_url: imageUrl,
        amount_paise: amountPaise,
        currency: "INR",
        status: "active",
        expires_at: expiresAtIso,
        raw_response: rpBody,
      })
      .select()
      .single();

    if (insertErr) {
      // Handle rare concurrent double-tap race via partial unique index
      if (insertErr.code === "23505") {
        await closeRazorpayQr(authBasic, razorpayQrId);
        const { data: winner } = await admin
          .from("cod_payment_qrs")
          .select("*")
          .eq("order_id", order.id)
          .eq("status", "active")
          .maybeSingle();
        if (winner) {
          return json({ ok: true, reused: true, qr: winner });
        }
      }
      return json({ ok: false, error: insertErr.message }, 500);
    }

    return json({
      ok: true,
      reused: false,
      qr: insertedQr,
    });
  } catch (e) {
    console.error("create-cod-qr exception", e);
    return json({ ok: false, error: String(e) }, 500);
  }
});

async function findCapturedQrPayment(
  authBasic: string,
  qrId: string,
  expectedPaise: number,
): Promise<{ id: string; amount: number; status: string } | null> {
  try {
    const res = await fetch(
      `https://api.razorpay.com/v1/payments/qr_codes/${encodeURIComponent(qrId)}/payments`,
      { headers: { Authorization: `Basic ${authBasic}` } },
    );
    const body = await res.json().catch(() => ({}));
    if (!res.ok) return null;
    const items = Array.isArray(body.items) ? body.items : [];
    for (const item of items) {
      const status = String(item?.status ?? "").toLowerCase();
      const currency = String(item?.currency ?? "").toUpperCase();
      const amount = Number(item?.amount ?? 0);
      if (status === "captured" && currency === "INR" && amount === expectedPaise) {
        return { id: String(item.id), amount, status };
      }
    }
  } catch (e) {
    console.error("findCapturedQrPayment failed", e);
  }
  return null;
}

async function closeRazorpayQr(authBasic: string, qrId: string) {
  try {
    await fetch(
      `https://api.razorpay.com/v1/payments/qr_codes/${encodeURIComponent(qrId)}/close`,
      {
        method: "POST",
        headers: { Authorization: `Basic ${authBasic}` },
      },
    );
  } catch (e) {
    console.error("closeRazorpayQr error", e);
  }
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
