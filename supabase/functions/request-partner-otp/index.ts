// Sends a 4-digit OTP SMS for delivery-partner login / registration.
// Reuses the same SMS_API_* secrets as customer request-otp.
//
// Deploy:
//   supabase functions deploy request-partner-otp --project-ref kmiuxdaaznmzdbhmrmmh

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const OTP_TTL_MS = 5 * 60 * 1000;
const RESEND_COOLDOWN_MS = 30 * 1000;
const MAX_PER_HOUR = 5;

// Play Store review login: this approved partner number skips SMS
// and always uses REVIEW_OTP. Registration still uses a real SMS OTP.
const REVIEW_PHONE = "7981959875";
const REVIEW_OTP = "1234";

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function normalizePhone(raw: string): string | null {
  const digits = raw.replace(/\D/g, "");
  let ten = digits;
  if (ten.length === 12 && ten.startsWith("91")) ten = ten.slice(2);
  if (ten.length === 11 && ten.startsWith("0")) ten = ten.slice(1);
  if (!/^[6-9]\d{9}$/.test(ten)) return null;
  return ten;
}

async function sha256Hex(value: string): Promise<string> {
  const data = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function randomOtp4(): string {
  const n = crypto.getRandomValues(new Uint32Array(1))[0] % 10000;
  return n.toString().padStart(4, "0");
}

function buildMessage(otp: string): string {
  const template =
    Deno.env.get("SMS_MESSAGE_TEMPLATE")?.trim() ||
    "Your OTP is {otp}. Please do not share it with anyone. Thank you, Easycloud Software Solutions.";
  return template
    .replace(/\{#num#\}/gi, otp)
    .replace(/\{#var#\}/gi, otp)
    .replace(/\{otp\}/gi, otp);
}

async function sendSms(phone10: string, otp: string) {
  const apiUrlRaw = Deno.env.get("SMS_API_URL")?.trim();
  const apiKey = Deno.env.get("SMS_API_KEY")?.trim() ?? "";
  const sender = Deno.env.get("SMS_SENDER_ID")?.trim() || "ESYCSS";
  const type = Deno.env.get("SMS_TYPE")?.trim() || "TRANSACTIONAL";
  const message = buildMessage(otp);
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
    if (parsed.searchParams.has("text")) {
      parsed.searchParams.set("text", message);
    }
    if (parsed.searchParams.has("message")) {
      parsed.searchParams.set("message", message);
    }
    if (parsed.searchParams.has("sender")) {
      parsed.searchParams.set("sender", sender);
    }
    if (parsed.searchParams.has("source")) {
      parsed.searchParams.set("source", sender);
    }
    const res = await fetch(parsed.toString(), { method: "GET" });
    const body = (await res.text()).trim();
    if (!res.ok) {
      throw new Error(`SMS send failed (${res.status}): ${body.slice(0, 200)}`);
    }
    return body;
  }

  const endpoint = `${parsed.origin}${parsed.pathname}`.replace(/\/$/, "");
  if (!apiKey && !parsed.searchParams.get("apikey")) {
    throw new Error("SMS_API_KEY secret is missing.");
  }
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
  return bodyText;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(supabaseUrl, serviceKey);

    const body = await req.json().catch(() => ({}));
    const phone10 = normalizePhone(String(body.phone ?? ""));
    const purpose = String(body.purpose ?? "login").toLowerCase() === "register"
      ? "register"
      : "login";

    if (!phone10) {
      return json({ error: "Enter a valid 10-digit mobile number." }, 400);
    }

    if (purpose === "login") {
      const { data: driver } = await admin
        .from("drivers")
        .select("id")
        .or(`phone.eq.${phone10},phone.eq.+91${phone10}`)
        .limit(1)
        .maybeSingle();
      if (!driver) {
        // Also match last-10 digits stored without formatting via filter in app later;
        // try ilike fallback:
        const { data: rows } = await admin
          .from("drivers")
          .select("id, phone")
          .limit(500);
        const found = (rows ?? []).some((r) => {
          const d = String(r.phone ?? "").replace(/\D/g, "");
          return d.slice(-10) === phone10;
        });
        if (!found) {
          return json(
            { error: "No partner account for this number. Please register first." },
            404,
          );
        }
      }
    }

    const isReviewLogin = purpose === "login" && phone10 === REVIEW_PHONE;

    if (!isReviewLogin) {
      const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
      const { count: hourCount, error: countErr } = await admin
        .from("partner_login_otps")
        .select("id", { count: "exact", head: true })
        .eq("phone", phone10)
        .gte("created_at", since);
      if (countErr) return json({ error: countErr.message }, 500);
      if ((hourCount ?? 0) >= MAX_PER_HOUR) {
        return json(
          { error: "Too many OTP requests. Please try again later." },
          429,
        );
      }

      const { data: latest } = await admin
        .from("partner_login_otps")
        .select("created_at")
        .eq("phone", phone10)
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (latest?.created_at) {
        const age = Date.now() - new Date(latest.created_at).getTime();
        if (age < RESEND_COOLDOWN_MS) {
          const waitSec = Math.ceil((RESEND_COOLDOWN_MS - age) / 1000);
          return json(
            { error: `Please wait ${waitSec}s before requesting another OTP.` },
            429,
          );
        }
      }
    }

    const otp = isReviewLogin ? REVIEW_OTP : randomOtp4();
    const otpHash = await sha256Hex(`${phone10}:${otp}`);
    const expiresAt = new Date(Date.now() + OTP_TTL_MS).toISOString();

    const { error: insertErr } = await admin.from("partner_login_otps").insert({
      phone: phone10,
      otp_hash: otpHash,
      purpose,
      expires_at: expiresAt,
    });
    if (insertErr) return json({ error: insertErr.message }, 500);

    if (!isReviewLogin) {
      await sendSms(phone10, otp);
    }

    return json({
      ok: true,
      phone: phone10,
      purpose,
      expires_in_seconds: Math.floor(OTP_TTL_MS / 1000),
      resend_after_seconds: Math.floor(RESEND_COOLDOWN_MS / 1000),
    });
  } catch (err) {
    return json({ error: String((err as Error)?.message ?? err) }, 500);
  }
});
