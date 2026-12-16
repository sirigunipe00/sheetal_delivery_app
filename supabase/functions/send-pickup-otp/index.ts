// After a partner accepts an order: generate 4-digit pickup OTP, save on order,
// SMS to partner phone. Partner tells this OTP to store manager at pickup.
//
// Body: { order_id: uuid }
// Auth: partner JWT (assigned driver) or service role.
//
// Deploy:
//   supabase functions deploy send-pickup-otp --project-ref kmiuxdaaznmzdbhmrmmh

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function randomOtp4(): string {
  const n = crypto.getRandomValues(new Uint32Array(1))[0] % 10000;
  return n.toString().padStart(4, "0");
}

function buildMessage(otp: string, orderNumber: string): string {
  const template =
    Deno.env.get("SMS_PICKUP_MESSAGE_TEMPLATE")?.trim() ||
    Deno.env.get("SMS_MESSAGE_TEMPLATE")?.trim() ||
    "Your OTP is {otp}. Please do not share it with anyone. Thank you, Easycloud Software Solutions.";
  return template
    .replace(/\{#num#\}/gi, otp)
    .replace(/\{#var#\}/gi, otp)
    .replace(/\{otp\}/gi, otp)
    .replace(/\{order\}/gi, orderNumber);
}

async function sendSms(phone10: string, message: string) {
  const apiUrlRaw = Deno.env.get("SMS_API_URL")?.trim();
  const apiKey = Deno.env.get("SMS_API_KEY")?.trim() ?? "";
  const sender = Deno.env.get("SMS_SENDER_ID")?.trim() || "ESYCSS";
  const type = Deno.env.get("SMS_TYPE")?.trim() || "TRANSACTIONAL";
  const to = `91${phone10}`;
  if (!apiUrlRaw) throw new Error("SMS_API_URL secret is missing.");

  const parsed = new URL(apiUrlRaw);
  const looksLikeGetTemplate =
    parsed.searchParams.has("to") ||
    parsed.searchParams.has("text") ||
    parsed.searchParams.has("destination") ||
    parsed.searchParams.has("message");

  if (looksLikeGetTemplate) {
    if (parsed.searchParams.has("to")) parsed.searchParams.set("to", to);
    if (parsed.searchParams.has("destination")) {
      parsed.searchParams.set("destination", phone10);
    }
    if (parsed.searchParams.has("text")) parsed.searchParams.set("text", message);
    if (parsed.searchParams.has("message")) {
      parsed.searchParams.set("message", message);
    }
    if (parsed.searchParams.has("sender")) {
      parsed.searchParams.set("sender", sender);
    }
    const res = await fetch(parsed.toString(), { method: "GET" });
    const body = (await res.text()).trim();
    if (!res.ok) {
      throw new Error(`SMS send failed (${res.status}): ${body.slice(0, 200)}`);
    }
    return;
  }

  const endpoint = `${parsed.origin}${parsed.pathname}`.replace(/\/$/, "");
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  const key = apiKey || parsed.searchParams.get("apikey") || "";
  if (key) headers.apikey = key;

  const res = await fetch(endpoint, {
    method: "POST",
    headers,
    body: JSON.stringify({ sender, to, text: message, type }),
  });
  const bodyText = (await res.text()).trim();
  if (!res.ok) {
    throw new Error(`SMS send failed (${res.status}): ${bodyText.slice(0, 200)}`);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const admin = createClient(supabaseUrl, serviceKey);

    const authHeader = req.headers.get("Authorization") ?? "";
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: userData } = await userClient.auth.getUser();
    const callerId = userData.user?.id;

    const body = await req.json().catch(() => ({}));
    const orderId = String(body.order_id ?? "").trim();
    if (!orderId) return json({ error: "order_id required" }, 400);

    const { data: target, error: targetErr } = await admin.rpc(
      "get_order_pickup_sms_target",
      { p_order_id: orderId },
    );
    if (targetErr) return json({ error: targetErr.message }, 500);
    if (!target?.ok) {
      return json({ error: target?.error ?? "Cannot send pickup OTP" }, 400);
    }

    if (callerId && target.driver_id && callerId !== target.driver_id) {
      return json({ error: "Only the assigned partner can request this OTP." }, 403);
    }

    const otp = randomOtp4();
    const { data: setRes, error: setErr } = await admin.rpc("set_order_pickup_otp", {
      p_order_id: orderId,
      p_otp: otp,
    });
    if (setErr) return json({ error: setErr.message }, 500);

    const orderNumber = String(target.order_number ?? "").trim() || "order";
    await sendSms(
      String(target.phone),
      buildMessage(otp, orderNumber),
    );

    return json({
      ok: true,
      order_id: orderId,
      // Return OTP to the assigned partner app so they can show/tell store.
      pickup_otp: otp,
      phone: target.phone,
      saved: setRes,
    });
  } catch (err) {
    return json({ error: String((err as Error)?.message ?? err) }, 500);
  }
});
