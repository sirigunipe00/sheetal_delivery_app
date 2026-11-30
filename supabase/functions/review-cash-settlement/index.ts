// Admin approves or rejects a partner cash settlement request atomically.
// Verifies profiles.role = 'admin' before executing review_cash_settlement_request RPC.
//
// Deploy:
//   supabase functions deploy review-cash-settlement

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

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: profile } = await admin
      .from("profiles")
      .select("role")
      .eq("id", user.id)
      .maybeSingle();

    if (profile?.role !== "admin") {
      return json({ ok: false, error: "Admin access required" }, 403);
    }

    const body = await req.json().catch(() => ({}));
    const settlementId = String(body.settlement_id ?? "").trim();
    const decision = String(body.decision ?? "").trim().toLowerCase();
    const adminNote = body.admin_note != null ? String(body.admin_note) : null;
    const rejectionReason = body.rejection_reason != null ? String(body.rejection_reason) : null;

    if (!settlementId) return json({ ok: false, error: "settlement_id is required" }, 400);
    if (decision !== "approved" && decision !== "rejected") {
      return json({ ok: false, error: "decision must be approved or rejected" }, 400);
    }

    const { data: rpcRes, error: rpcErr } = await admin.rpc(
      "review_cash_settlement_request",
      {
        p_settlement_id: settlementId,
        p_admin_id: user.id,
        p_decision: decision,
        p_admin_note: adminNote,
        p_rejection_reason: rejectionReason,
      },
    );

    if (rpcErr) return json({ ok: false, error: rpcErr.message }, 500);
    if (rpcRes?.ok !== true) {
      return json({ ok: false, error: String(rpcRes?.error ?? "Review failed"), result: rpcRes }, 400);
    }

    return json({ ok: true, result: rpcRes });
  } catch (e) {
    console.error("review-cash-settlement error", e);
    return json({ ok: false, error: String(e) }, 500);
  }
});

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
