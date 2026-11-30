// Processes official Razorpay webhooks for COD Dynamic QR payments.
// Verifies X-Razorpay-Signature HMAC-SHA256 against RAZORPAY_WEBHOOK_SECRET
// over the exact raw request body, deduplicates x-razorpay-event-id, verifies
// amount/currency/QR/order, and commits atomically via complete_cod_qr_payment.
//
// Deploy (NO JWT verification — called directly by Razorpay servers):
//   supabase functions deploy razorpay-webhook --no-verify-jwt
//
// Secrets required:
//   RAZORPAY_WEBHOOK_SECRET
// Optional (for fallback capture verification if authorized event arrives):
//   RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "content-type, x-razorpay-signature, x-razorpay-event-id",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const webhookSecret = Deno.env.get("RAZORPAY_WEBHOOK_SECRET") ?? "";
  if (!webhookSecret) {
    console.error("RAZORPAY_WEBHOOK_SECRET is not configured");
    return json({ error: "Webhook secret missing" }, 500);
  }

  const rawBody = await req.text();
  const signature = req.headers.get("x-razorpay-signature") ?? "";
  const eventIdHeader = req.headers.get("x-razorpay-event-id")?.trim() || null;

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(supabaseUrl, serviceKey);

  let payload: Record<string, unknown> = {};
  try {
    payload = JSON.parse(rawBody) as Record<string, unknown>;
  } catch {
    return json({ error: "Invalid JSON payload" }, 400);
  }

  const eventType = String(payload.event ?? "unknown");
  const qrEntity = extractEntity(payload, "qr_code");
  const paymentEntity = extractEntity(payload, "payment");

  const razorpayQrId = qrEntity?.id
    ? String(qrEntity.id)
    : paymentEntity?.qr_code_id
    ? String(paymentEntity.qr_code_id)
    : null;
  const razorpayPaymentId = paymentEntity?.id ? String(paymentEntity.id) : null;
  const paymentAmount = paymentEntity?.amount != null
    ? Number(paymentEntity.amount)
    : null;
  const paymentCurrency = paymentEntity?.currency
    ? String(paymentEntity.currency).toUpperCase()
    : null;

  // Verify signature strictly over rawBody before trusting any field
  const signatureValid = signature.length > 0 &&
    await verifyHmacSha256(rawBody, webhookSecret, signature);

  if (!signatureValid) {
    try {
      await admin.from("payment_webhook_events").insert({
        provider: "razorpay",
        event_id: eventIdHeader,
        event_type: eventType,
        razorpay_qr_id: razorpayQrId,
        razorpay_payment_id: razorpayPaymentId,
        amount_paise: paymentAmount,
        currency: paymentCurrency,
        signature_verified: false,
        processing_status: "rejected",
        error_message: "Invalid X-Razorpay-Signature",
        payload,
        processed_at: new Date().toISOString(),
      });
    } catch {
      // ignore duplicate log error on rejected retries
    }

    return json({ ok: false, error: "Invalid webhook signature" }, 401);
  }

  // Deduplicate exact webhook delivery by x-razorpay-event-id
  if (eventIdHeader) {
    const { data: existingEvent } = await admin
      .from("payment_webhook_events")
      .select("id, processing_status")
      .eq("event_id", eventIdHeader)
      .maybeSingle();

    if (existingEvent && existingEvent.processing_status === "processed") {
      return json({ ok: true, duplicate: true, event_id: eventIdHeader });
    }
  }

  // Record incoming verified webhook event
  const eventRecordPayload = {
    provider: "razorpay",
    event_id: eventIdHeader,
    event_type: eventType,
    razorpay_qr_id: razorpayQrId,
    razorpay_payment_id: razorpayPaymentId,
    amount_paise: paymentAmount,
    currency: paymentCurrency,
    signature_verified: true,
    processing_status: "received",
    payload,
  };
  const { data: logRow, error: logErr } = eventIdHeader
    ? await admin
        .from("payment_webhook_events")
        .upsert(eventRecordPayload, { onConflict: "event_id" })
        .select("id")
        .single()
    : await admin
        .from("payment_webhook_events")
        .insert(eventRecordPayload)
        .select("id")
        .single();

  if (logErr) {
    console.error("Failed logging webhook event", logErr);
    return json({ ok: false, error: logErr.message }, 500);
  }
  const webhookEventId = String(logRow.id);

  try {
    // Handle QR closed events (expired, on_demand, or out-of-order paid closure)
    if (eventType === "qr_code.closed" && razorpayQrId) {
      const closeReason = String(qrEntity?.close_reason ?? "closed");
      const nextStatus = closeReason === "expired" ? "expired" : "closed";

      const { data: qrRow } = await admin
        .from("cod_payment_qrs")
        .select("*")
        .eq("razorpay_qr_id", razorpayQrId)
        .maybeSingle();

      if (!qrRow) {
        await markEvent(admin, webhookEventId, "ignored", null, "QR record not found");
        return json({ ok: true, ignored: true });
      }

      if (qrRow.status === "active" && closeReason === "paid") {
        // Out-of-order qr_code.closed before qr_code.credited: reconcile from Razorpay API
        const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
        const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
        if (keyId && keySecret) {
          const paid = await findCapturedQrPayment(
            btoa(`${keyId}:${keySecret}`),
            razorpayQrId,
            Number(qrRow.amount_paise),
          );
          if (paid) {
            await admin.rpc("complete_cod_qr_payment", {
              p_order_id: qrRow.order_id,
              p_qr_record_id: qrRow.id,
              p_razorpay_qr_id: razorpayQrId,
              p_razorpay_payment_id: paid.id,
              p_amount_paise: paid.amount,
              p_verification_source: "razorpay_webhook",
              p_webhook_event_id: webhookEventId,
              p_notes: "Reconciled on qr_code.closed(paid)",
            });
          }
        }
      } else if (qrRow.status === "active" && closeReason !== "paid") {
        await admin
          .from("cod_payment_qrs")
          .update({
            status: nextStatus,
            close_reason: closeReason,
            closed_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          })
          .eq("id", qrRow.id)
          .eq("status", "active");
      }

      await markEvent(admin, webhookEventId, "processed", String(qrRow.order_id));
      return json({ ok: true, status: closeReason === "paid" ? "paid" : nextStatus });
    }

    if (eventType === "qr_code.created") {
      await markEvent(admin, webhookEventId, "ignored", null, "Lifecycle acknowledgment");
      return json({ ok: true, acknowledged: true });
    }

    // Handle payment failure on a COD QR payment
    if (eventType === "payment.failed") {
      if (!razorpayQrId) {
        await markEvent(admin, webhookEventId, "ignored", null, "Not a COD QR payment");
        return json({ ok: true, ignored: true });
      }
      const { data: qrRow } = await admin
        .from("cod_payment_qrs")
        .select("id, order_id, status")
        .eq("razorpay_qr_id", razorpayQrId)
        .maybeSingle();
      if (!qrRow) {
        await markEvent(admin, webhookEventId, "ignored", null, "QR record not found");
        return json({ ok: true, ignored: true });
      }

      const failDesc = String(
        paymentEntity?.error_description ??
          paymentEntity?.error_reason ??
          "UPI payment failed",
      ).slice(0, 200);

      if (qrRow.status === "active") {
        await admin
          .from("cod_payment_qrs")
          .update({
            failure_reason: failDesc,
            updated_at: new Date().toISOString(),
          })
          .eq("id", qrRow.id);
      }
      await markEvent(admin, webhookEventId, "processed", String(qrRow.order_id));
      return json({ ok: true, recorded_failure: true });
    }

    // Handle payment success events for COD QR: qr_code.credited (primary) or payment.captured
    if (eventType !== "qr_code.credited" && eventType !== "payment.captured") {
      await markEvent(admin, webhookEventId, "ignored", null, `Unhandled event ${eventType}`);
      return json({ ok: true, ignored: true });
    }

    // For payment.captured, ensure it belongs to our COD QR flow (ignore prepaid online checkout)
    const notesObj = (paymentEntity?.notes && typeof paymentEntity.notes === "object")
      ? paymentEntity.notes as Record<string, unknown>
      : (qrEntity?.notes && typeof qrEntity.notes === "object")
      ? qrEntity.notes as Record<string, unknown>
      : {};

    let qrQuery = admin.from("cod_payment_qrs").select("*");
    if (razorpayQrId) {
      qrQuery = qrQuery.eq("razorpay_qr_id", razorpayQrId);
    } else if (notesObj.sheetal_order_id && notesObj.flow === "cod_upi_qr") {
      qrQuery = qrQuery.eq("order_id", String(notesObj.sheetal_order_id)).order("created_at", { ascending: false }).limit(1);
    } else {
      await markEvent(admin, webhookEventId, "ignored", null, "Online checkout payment ignored");
      return json({ ok: true, ignored: true });
    }

    const { data: qrRecord } = await qrQuery.maybeSingle();
    if (!qrRecord) {
      await markEvent(admin, webhookEventId, "ignored", null, "No matching COD QR record");
      return json({ ok: true, ignored: true });
    }

    if (!razorpayPaymentId) {
      await markEvent(admin, webhookEventId, "error", String(qrRecord.order_id), "Missing payment id");
      return json({ ok: false, error: "Missing payment id" }, 400);
    }

    // Verify payment status is captured
    let payStatus = String(paymentEntity?.status ?? "").toLowerCase();
    let finalAmount = paymentAmount;
    let finalCurrency = paymentCurrency;

    if (payStatus !== "captured") {
      // Confirm with Razorpay API if keys exist (authorized -> captured check)
      const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
      const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
      if (keyId && keySecret) {
        const fetched = await fetchRazorpayPayment(btoa(`${keyId}:${keySecret}`), razorpayPaymentId);
        if (fetched) {
          payStatus = String(fetched.status ?? "").toLowerCase();
          finalAmount = Number(fetched.amount ?? finalAmount);
          finalCurrency = String(fetched.currency ?? finalCurrency ?? "").toUpperCase();
        }
      }
    }

    if (payStatus !== "captured") {
      await markEvent(
        admin,
        webhookEventId,
        "ignored",
        String(qrRecord.order_id),
        `Payment status ${payStatus} is not captured`,
      );
      return json({ ok: true, ignored: true, status: payStatus });
    }

    if (finalCurrency !== "INR") {
      await markEvent(
        admin,
        webhookEventId,
        "rejected",
        String(qrRecord.order_id),
        `Unexpected currency ${finalCurrency}`,
      );
      return json({ ok: false, error: "Invalid currency" }, 400);
    }

    // Also verify notes order_id if present matches qrRecord.order_id
    if (notesObj.sheetal_order_id && String(notesObj.sheetal_order_id) !== String(qrRecord.order_id)) {
      await markEvent(
        admin,
        webhookEventId,
        "rejected",
        String(qrRecord.order_id),
        "Order ID mismatch in Razorpay notes",
      );
      return json({ ok: false, error: "Order mismatch" }, 400);
    }

    const { data: rpcRes, error: rpcErr } = await admin.rpc("complete_cod_qr_payment", {
      p_order_id: qrRecord.order_id,
      p_qr_record_id: qrRecord.id,
      p_razorpay_qr_id: qrRecord.razorpay_qr_id,
      p_razorpay_payment_id: razorpayPaymentId,
      p_amount_paise: Number(finalAmount ?? 0),
      p_verification_source: "razorpay_webhook",
      p_webhook_event_id: webhookEventId,
      p_notes: `Webhook ${eventType}`,
    });

    if (rpcErr) {
      await markEvent(admin, webhookEventId, "error", String(qrRecord.order_id), rpcErr.message);
      return json({ ok: false, error: rpcErr.message }, 500);
    }

    if (rpcRes?.ok !== true) {
      const msg = String(rpcRes?.error ?? "Verification rejected");
      await markEvent(admin, webhookEventId, "rejected", String(qrRecord.order_id), msg);
      // Return 200 for terminal domain rejections (cancelled order / amount mismatch)
      // so Razorpay does not retry forever while preserving audit log.
      return json({ ok: false, error: msg, result: rpcRes }, 200);
    }

    const statusOut = rpcRes?.already_processed === true ? "duplicate" : "processed";
    await markEvent(admin, webhookEventId, statusOut, String(qrRecord.order_id));

    return json({ ok: true, result: rpcRes });
  } catch (e) {
    console.error("razorpay-webhook failure", e);
    await markEvent(admin, webhookEventId, "error", null, String(e));
    return json({ ok: false, error: String(e) }, 500);
  }
});

function extractEntity(
  payload: Record<string, unknown>,
  key: string,
): Record<string, unknown> | null {
  const pl = payload.payload;
  if (!pl || typeof pl !== "object") return null;
  const holder = (pl as Record<string, unknown>)[key];
  if (!holder || typeof holder !== "object") return null;
  const entity = (holder as Record<string, unknown>).entity;
  if (!entity || typeof entity !== "object") return null;
  return entity as Record<string, unknown>;
}

async function fetchRazorpayPayment(
  authBasic: string,
  paymentId: string,
): Promise<Record<string, unknown> | null> {
  try {
    const res = await fetch(
      `https://api.razorpay.com/v1/payments/${encodeURIComponent(paymentId)}`,
      { headers: { Authorization: `Basic ${authBasic}` } },
    );
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  }
}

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

async function markEvent(
  admin: ReturnType<typeof createClient>,
  id: string,
  status: string,
  orderId: string | null,
  errorMessage: string | null = null,
) {
  await admin
    .from("payment_webhook_events")
    .update({
      processing_status: status,
      order_id: orderId,
      error_message: errorMessage,
      processed_at: new Date().toISOString(),
    })
    .eq("id", id);
}

async function verifyHmacSha256(
  payload: string,
  secret: string,
  signatureHex: string,
): Promise<boolean> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(payload),
  );
  const expected = [...new Uint8Array(sig)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return timingSafeEqual(expected, signatureHex.trim().toLowerCase());
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let out = 0;
  for (let i = 0; i < a.length; i++) {
    out |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return out === 0;
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
