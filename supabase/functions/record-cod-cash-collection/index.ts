// Records physical COD cash collection for an assigned order.
// Checks Razorpay first if an active QR existed (prevents double collection),
// closes any unpaid active QR, and uses DB order total inside record_cod_cash_collection RPC.
//
// Deploy:
//   supabase functions deploy record-cod-cash-collection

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
    const idempotencyKey = String(body.idempotency_key ?? `cash:${orderId}`).trim();
    const notes = body.notes != null ? String(body.notes) : null;

    if (!orderId) return json({ ok: false, error: "order_id is required" }, 400);

    const admin = createClient(supabaseUrl, serviceKey);

    const { data: order } = await admin
      .from("orders")
      .select("id, driver_id, total, payment_method, payment_status, status")
      .eq("id", orderId)
      .maybeSingle();

    if (!order) return json({ ok: false, error: "Order not found" }, 404);
    if (String(order.driver_id ?? "") !== user.id) {
      return json({ ok: false, error: "Order is not assigned to you" }, 403);
    }

    // If an active QR exists, verify with Razorpay first so customer is never double-charged
    const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    const { data: activeQr } = await admin
      .from("cod_payment_qrs")
      .select("id, razorpay_qr_id")
      .eq("order_id", orderId)
      .eq("status", "active")
      .maybeSingle();

    if (activeQr && keyId && keySecret) {
      const authBasic = btoa(`${keyId}:${keySecret}`);
      const expectedPaise = Math.round(Number(order.total) * 100);
      const paid = await findCapturedQrPayment(
        authBasic,
        String(activeQr.razorpay_qr_id),
        expectedPaise,
      );
      if (paid) {
        const { data: qrComplete } = await admin.rpc("complete_cod_qr_payment", {
          p_order_id: orderId,
          p_qr_record_id: activeQr.id,
          p_razorpay_qr_id: activeQr.razorpay_qr_id,
          p_razorpay_payment_id: paid.id,
          p_amount_paise: paid.amount,
          p_verification_source: "razorpay_api_reconcile",
          p_notes: "QR payment found before cash confirmation",
        });
        return json({
          ok: false,
          already_paid_via_qr: true,
          error: "Customer has already paid this order via UPI QR! Do not collect cash.",
          result: qrComplete,
        }, 409);
      }

      // Close unpaid QR on Razorpay so it cannot be scanned after cash handover
      try {
        await fetch(
          `https://api.razorpay.com/v1/payments/qr_codes/${encodeURIComponent(String(activeQr.razorpay_qr_id))}/close`,
          {
            method: "POST",
            headers: { Authorization: `Basic ${authBasic}` },
          },
        );
      } catch (e) {
        console.error("Failed closing active QR before cash collection", e);
      }
    }

    const { data: rpcRes, error: rpcErr } = await admin.rpc(
      "record_cod_cash_collection",
      {
        p_order_id: orderId,
        p_driver_id: user.id,
        p_idempotency_key: idempotencyKey,
        p_notes: notes,
      },
    );

    if (rpcErr) return json({ ok: false, error: rpcErr.message }, 500);
    if (rpcRes?.ok !== true) {
      return json(
        { ok: false, error: String(rpcRes?.error ?? "Cash collection failed"), result: rpcRes },
        rpcRes?.conflict === true ? 409 : 400,
      );
    }

    return json({ ok: true, result: rpcRes });
  } catch (e) {
    console.error("record-cod-cash-collection error", e);
    return json({ ok: false, error: String(e) }, 500);
  }
});

async function findCapturedQrPayment(
  authBasic: string,
  qrId: string,
  expectedPaise: number,
): Promise<{ id: string; amount: number } | null> {
  try {
    const res = await fetch(
      `https://api.razorpay.com/v1/payments/qr_codes/${encodeURIComponent(qrId)}/payments`,
      { headers: { Authorization: `Basic ${authBasic}` } },
    );
    const body = await res.json().catch(() => ({}));
    if (!res.ok || !Array.isArray(body.items)) return null;
    for (const item of body.items) {
      if (
        String(item?.status ?? "").toLowerCase() === "captured" &&
        String(item?.currency ?? "").toUpperCase() === "INR" &&
        Number(item?.amount ?? 0) === expectedPaise
      ) {
        return { id: String(item.id), amount: expectedPaise };
      }
    }
  } catch {
    return null;
  }
  return null;
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
