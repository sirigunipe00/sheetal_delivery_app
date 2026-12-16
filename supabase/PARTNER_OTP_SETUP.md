# Partner OTP + pickup / delivery codes

## What this enables

1. **Partner login** — mobile number → SMS OTP (no password).
2. **Partner registration** — verify mobile with SMS OTP; rest of the form unchanged.
3. **Pickup code** — random 4-digit code (unique among active trips) generated in DB and shown in the partner app. After the store marks **Ready**, the manager enters that code → order auto **picked up** (`out_for_delivery`). Run `fix_pickup_code.sql` for this.
4. **Delivery PIN** — customer’s existing 4-digit `profiles.delivery_pin`. At the drop, partner enters it → order auto **delivered**.

Login/register SMS still uses the same secrets as the customer app (`SMS_API_URL`, `SMS_API_KEY`, `SMS_SENDER_ID`, …). Pickup code does **not** require SMS.

---

## 1. Run SQL

Supabase → SQL Editor → paste and run:

`supabase/partner_otp_and_handoff.sql`

---

## 2. Deploy edge functions

```bash
cd sheetal_driver_app

supabase functions deploy request-partner-otp --project-ref kmiuxdaaznmzdbhmrmmh
supabase functions deploy verify-partner-otp  --project-ref kmiuxdaaznmzdbhmrmmh
supabase functions deploy send-pickup-otp     --project-ref kmiuxdaaznmzdbhmrmmh
```

Confirm secrets already set (from customer OTP):

| Secret | Example |
| --- | --- |
| `SMS_API_URL` | Your provider working API URL |
| `SMS_API_KEY` | Provider API key |
| `SMS_SENDER_ID` | Your sender id |
| `SMS_TYPE` | `TRANSACTIONAL` |
| `SMS_MESSAGE_TEMPLATE` | Approved text with `{otp}` or `{#num#}` |

Optional: `SMS_PICKUP_MESSAGE_TEMPLATE` for a different pickup SMS text.

---

## 3. App behaviour checklist

| App | Flow |
| --- | --- |
| Partner | Login with phone + OTP |
| Partner | Register → Send OTP on mobile → Verify → continue Details/Documents |
| Partner | After accept → see / receive pickup OTP |
| Store | Mark Ready → Enter partner OTP → Verify → auto picked up |
| Partner | At customer → enter customer 4-digit PIN → delivered |

---

## 4. Test

1. Register/login partner with a real Indian mobile.
2. Accept a store-accepted order → OTP SMS + in-app code.
3. Store marks Ready → enters partner OTP → status becomes Out for delivery.
4. Partner near drop → enters customer delivery PIN from customer app → Delivered.
