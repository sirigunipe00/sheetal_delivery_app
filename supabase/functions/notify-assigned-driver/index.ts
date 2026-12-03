// Supabase Edge Function: notify-assigned-driver
// Sends FCM to the specific rider when a store manually assigns them.
//
// Deploy:
//   supabase functions deploy notify-assigned-driver --no-verify-jwt
//
// Secrets (same as notify-nearby-drivers / notify-store-order):
//   FIREBASE_PROJECT_ID / FIREBASE_CLIENT_EMAIL / FIREBASE_PRIVATE_KEY
//
// Payload:
//   { "order_id": "<uuid>", "driver_id": "<uuid>" }

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

Deno.serve(async (req) => {
  try {
    if (req.method !== "POST") {
      return json({ error: "POST only" }, 405);
    }

    const body = await req.json().catch(() => ({}));
    const orderId = extractOrderId(body);
    const driverId = extractDriverId(body);
    if (!orderId) return json({ error: "order_id required" }, 400);
    if (!driverId) return json({ error: "driver_id required" }, 400);

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const projectId = Deno.env.get("FIREBASE_PROJECT_ID")!;
    const clientEmail = Deno.env.get("FIREBASE_CLIENT_EMAIL")!;
    const privateKey = (Deno.env.get("FIREBASE_PRIVATE_KEY") ?? "").replace(
      /\\n/g,
      "\n",
    );

    if (!projectId || !clientEmail || !privateKey) {
      return json(
        {
          error:
            "Missing FIREBASE_PROJECT_ID / FIREBASE_CLIENT_EMAIL / FIREBASE_PRIVATE_KEY secrets",
        },
        500,
      );
    }

    const admin = createClient(supabaseUrl, serviceKey);

    const { data: order, error: orderErr } = await admin
      .from("orders")
      .select(
        "id, order_number, status, store_status, driver_id, warehouse_id, warehouse_name, total, customer_name, customer_phone, delivery_address, delivery_lat, delivery_lng, payment_method",
      )
      .eq("id", orderId)
      .maybeSingle();

    if (orderErr) return json({ error: orderErr.message }, 500);
    if (!order) return json({ error: "order not found" }, 404);

    if (String(order.driver_id ?? "") !== driverId) {
      return json({ skipped: true, reason: "driver_id does not match order" });
    }
    if (String(order.store_status ?? "pending").toLowerCase() !== "accepted") {
      return json({ skipped: true, reason: "store has not accepted yet" });
    }
    const status = String(order.status ?? "").toLowerCase();
    if (status === "delivered" || status === "cancelled") {
      return json({ skipped: true, reason: `order is ${status}` });
    }

    const { data: driver, error: driverErr } = await admin
      .from("drivers")
      .select("id, full_name, fcm_token, is_online, latitude, longitude")
      .eq("id", driverId)
      .maybeSingle();

    if (driverErr) return json({ error: driverErr.message }, 500);
    if (!driver) return json({ error: "driver not found" }, 404);

    const token = String(driver.fcm_token ?? "").trim();
    if (!token) {
      return json({ sent: 0, reason: "assigned driver has no fcm_token" });
    }

    let storeName = String(order.warehouse_name ?? "").trim();
    let storePhone = "";
    let storeAddress = "";
    let storeLat = "";
    let storeLng = "";

    if (order.warehouse_id) {
      const { data: warehouse } = await admin
        .from("warehouses")
        .select("name, phone, address, latitude, longitude")
        .eq("id", order.warehouse_id)
        .maybeSingle();
      if (warehouse) {
        storeName = String(warehouse.name ?? storeName).trim() || storeName;
        storePhone = String(warehouse.phone ?? "");
        storeAddress = String(warehouse.address ?? "");
        storeLat = warehouse.latitude != null ? String(warehouse.latitude) : "";
        storeLng = warehouse.longitude != null
          ? String(warehouse.longitude)
          : "";
      }
    }

    if (!storeName) storeName = "Sheetal Ice Cream";

    const orderNumber = String(order.order_number ?? "").trim() ||
      String(order.id).slice(0, 8);
    const total = Math.round(Number(order.total ?? 0));
    const customer = String(order.customer_name ?? "Customer").trim() ||
      "Customer";
    const title = `Order #${orderNumber} assigned to you`;
    const bodyText = `${storeName} → ${customer} · ₹${total} · Go to store for pickup`;

    const accessToken = await getGoogleAccessToken({
      clientEmail,
      privateKey,
    });

    const message = {
      message: {
        token,
        data: {
          type: "delivery_assigned",
          title,
          body: bodyText,
          order_id: orderId,
          order_number: orderNumber,
          total: String(total),
          payment_method: String(order.payment_method ?? "cod"),
          customer_name: customer,
          customer_phone: String(order.customer_phone ?? ""),
          delivery_address: String(order.delivery_address ?? ""),
          delivery_lat: String(order.delivery_lat ?? ""),
          delivery_lng: String(order.delivery_lng ?? ""),
          store_name: storeName,
          store_phone: storePhone,
          store_address: storeAddress,
          store_lat: storeLat,
          store_lng: storeLng,
          assigned_by: "store",
        },
        android: {
          priority: "HIGH",
          collapseKey: `assigned_${orderId}`,
        },
        apns: {
          headers: {
            "apns-priority": "10",
            "apns-push-type": "alert",
            "apns-collapse-id": `assigned_${orderId}`,
          },
          payload: {
            aps: {
              alert: { title, body: bodyText },
              sound: "default",
              contentAvailable: true,
              interruptionLevel: "time-sensitive",
            },
          },
        },
      },
    };

    const res = await fetch(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(message),
      },
    );

    if (!res.ok) {
      const detail = await res.text();
      if (
        detail.includes("UNREGISTERED") ||
        detail.includes("INVALID_ARGUMENT")
      ) {
        await admin
          .from("drivers")
          .update({ fcm_token: null })
          .eq("id", driverId)
          .eq("fcm_token", token);
      }
      return json({ sent: 0, failed: 1, detail });
    }

    return json({ sent: 1, failed: 0, driver_id: driverId, order_id: orderId });
  } catch (error) {
    return json({ error: String(error) }, 500);
  }
});

function extractOrderId(body: Record<string, unknown>): string | null {
  if (typeof body.order_id === "string") return body.order_id;
  const record = body.record as Record<string, unknown> | undefined;
  if (record) {
    if (typeof record.order_id === "string") return record.order_id;
    if (typeof record.id === "string") return record.id;
  }
  return null;
}

function extractDriverId(body: Record<string, unknown>): string | null {
  if (typeof body.driver_id === "string") return body.driver_id;
  const record = body.record as Record<string, unknown> | undefined;
  if (record && typeof record.driver_id === "string") return record.driver_id;
  return null;
}

async function getGoogleAccessToken(opts: {
  clientEmail: string;
  privateKey: string;
}): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "RS256", typ: "JWT" };
  const claim = {
    iss: opts.clientEmail,
    scope: FCM_SCOPE,
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  };

  const encoded =
    `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(claim))}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(opts.privateKey),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(encoded),
  );
  const jwt = `${encoded}.${b64url(signature)}`;

  const tokenRes = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!tokenRes.ok) {
    throw new Error(`Google token error: ${await tokenRes.text()}`);
  }
  const jsonBody = await tokenRes.json();
  return jsonBody.access_token as string;
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

function b64url(input: string | ArrayBuffer): string {
  const bytes = typeof input === "string"
    ? new TextEncoder().encode(input)
    : new Uint8Array(input);
  let str = "";
  for (const b of bytes) str += String.fromCharCode(b);
  return btoa(str).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function json(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
