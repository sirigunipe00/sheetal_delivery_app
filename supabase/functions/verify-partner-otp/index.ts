// Verifies partner OTP.
// purpose=login  → opens session for existing drivers row
// purpose=register → marks phone verified (returns verified flag)
//
// Deploy:
//   supabase functions deploy verify-partner-otp --project-ref kmiuxdaaznmzdbhmrmmh

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const MAX_ATTEMPTS = 5;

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

function syntheticEmail(phone10: string): string {
  return `${phone10}@partners.sheetal.app`;
}

async function sha256Hex(value: string): Promise<string> {
  const data = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function phoneMatches(stored: string | null | undefined, phone10: string) {
  const d = String(stored ?? "").replace(/\D/g, "");
  return d.slice(-10) === phone10;
}

async function findDriverByPhone(
  admin: ReturnType<typeof createClient>,
  phone10: string,
): Promise<{ id: string; phone: string } | null> {
  const { data: exact } = await admin
    .from("drivers")
    .select("id, phone")
    .or(`phone.eq.${phone10},phone.eq.+91${phone10}`)
    .limit(1)
    .maybeSingle();
  if (exact?.id) {
    return { id: String(exact.id), phone: String(exact.phone ?? phone10) };
  }

  const { data: rows } = await admin.from("drivers").select("id, phone").limit(800);
  for (const r of rows ?? []) {
    if (phoneMatches(r.phone, phone10)) {
      return { id: String(r.id), phone: String(r.phone ?? phone10) };
    }
  }
  return null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(supabaseUrl, serviceKey);
    const anon = createClient(supabaseUrl, anonKey);

    const body = await req.json().catch(() => ({}));
    const phone10 = normalizePhone(String(body.phone ?? ""));
    const otp = String(body.otp ?? "").replace(/\D/g, "");
    const purpose =
      String(body.purpose ?? "login").toLowerCase() === "register"
        ? "register"
        : "login";

    if (!phone10) {
      return json({ error: "Enter a valid 10-digit mobile number." }, 400);
    }
    if (!/^\d{4}$/.test(otp)) {
      return json({ error: "Enter the 4-digit OTP from SMS." }, 400);
    }

    const { data: rows, error: otpErr } = await admin
      .from("partner_login_otps")
      .select("id, otp_hash, attempts, expires_at, consumed_at, purpose")
      .eq("phone", phone10)
      .is("consumed_at", null)
      .order("created_at", { ascending: false })
      .limit(1);
    if (otpErr) return json({ error: otpErr.message }, 500);
    const row = rows?.[0];
    if (!row) {
      return json({ error: "OTP expired. Please request a new one." }, 400);
    }
    if (new Date(row.expires_at).getTime() < Date.now()) {
      return json({ error: "OTP expired. Please request a new one." }, 400);
    }
    if ((row.attempts ?? 0) >= MAX_ATTEMPTS) {
      return json(
        { error: "Too many incorrect attempts. Request a new OTP." },
        400,
      );
    }

    const expected = await sha256Hex(`${phone10}:${otp}`);
    if (expected !== row.otp_hash) {
      await admin
        .from("partner_login_otps")
        .update({ attempts: (row.attempts ?? 0) + 1 })
        .eq("id", row.id);
      return json({ error: "Incorrect OTP. Please try again." }, 400);
    }

    await admin
      .from("partner_login_otps")
      .update({ consumed_at: new Date().toISOString() })
      .eq("id", row.id);

    if (purpose === "register") {
      return json({
        ok: true,
        purpose: "register",
        phone: phone10,
        phone_verified: true,
      });
    }

    const driver = await findDriverByPhone(admin, phone10);
    if (!driver) {
      return json(
        { error: "No partner account for this number. Please register first." },
        404,
      );
    }

    const email = syntheticEmail(phone10);
    const updated = await admin.auth.admin.updateUserById(driver.id, {
      email,
      email_confirm: true,
      user_metadata: {
        phone: phone10,
        phone_e164: `+91${phone10}`,
        role: "driver",
      },
    });
    if (updated.error) {
      return json(
        { error: updated.error.message ?? "Could not start session." },
        500,
      );
    }

    await admin
      .from("drivers")
      .update({
        phone: phone10,
        phone_verified: true,
        updated_at: new Date().toISOString(),
      })
      .eq("id", driver.id);

    const link = await admin.auth.admin.generateLink({
      type: "magiclink",
      email,
    });
    if (link.error || !link.data?.properties?.hashed_token) {
      return json(
        { error: link.error?.message ?? "Could not start session." },
        500,
      );
    }

    const verified = await anon.auth.verifyOtp({
      type: "email",
      token_hash: link.data.properties.hashed_token,
    });
    if (verified.error || !verified.data.session) {
      return json(
        { error: verified.error?.message ?? "Could not create session." },
        500,
      );
    }

    const session = verified.data.session;
    if (!session.user?.id || session.user.id !== driver.id) {
      return json({ error: "Could not start partner session." }, 500);
    }
    return json({
      ok: true,
      purpose: "login",
      phone: phone10,
      user_id: driver.id,
      access_token: session.access_token,
      refresh_token: session.refresh_token,
      expires_in: session.expires_in,
    });
  } catch (err) {
    return json({ error: String((err as Error)?.message ?? err) }, 500);
  }
});
