// Submits a cash settlement handover request for the authenticated delivery partner.
// Uses DB transaction + idempotency_key to prevent duplicate or over-limit requests.
//
// Deploy:
//   supabase functions deploy submit-cash-settlement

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
    const amountPaise = Math.round(Number(body.amount_paise ?? 0));
    const handoverMode = String(body.handover_mode ?? "store_cash").trim();
    const referenceNote = body.reference_note != null ? String(body.reference_note) : null;
    const driverNote = body.driver_note != null ? String(body.driver_note) : null;
    const idempotencyKey = String(body.idempotency_key ?? "").trim();

    if (!Number.isFinite(amountPaise) || amountPaise <= 0) {
      return json({ ok: false, error: "Enter a valid positive settlement amount" }, 400);
    }
    if (!idempotencyKey) {
      return json({ ok: false, error: "idempotency_key is required" }, 400);
    }

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: driver } = await admin
      .from("drivers")
      .select("id")
      .eq("id", user.id)
      .maybeSingle();

    if (!driver) {
      return json({ ok: false, error: "Partner profile not found" }, 403);
    }

    const { data: rpcRes, error: rpcErr } = await admin.rpc(
      "submit_cash_settlement_request",
      {
        p_driver_id: user.id,
        p_amount_paise: amountPaise,
        p_handover_mode: handoverMode,
        p_reference_note: referenceNote,
        p_driver_note: driverNote,
        p_idempotency_key: idempotencyKey,
      },
    );

    if (rpcErr) return json({ ok: false, error: rpcErr.message }, 500);
    if (rpcRes?.ok !== true) {
      return json({ ok: false, error: String(rpcRes?.error ?? "Settlement submit failed"), result: rpcRes }, 400);
    }

    return json({ ok: true, result: rpcRes });
  } catch (e) {
    console.error("submit-cash-settlement error", e);
    return json({ ok: false, error: String(e) }, 500);
  }
});

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
