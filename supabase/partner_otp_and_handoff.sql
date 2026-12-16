-- Partner mobile OTP login + pickup OTP + delivery PIN confirmation.
-- Run once in Supabase → SQL Editor (same project as customer/store apps).
--
-- Requires: public.drivers, public.orders, public.profiles.delivery_pin
-- SMS: deploy edge functions request-partner-otp, verify-partner-otp, send-pickup-otp
--      (reuse SMS_API_* secrets already used by customer request-otp).

create extension if not exists pgcrypto;

-------------------------------------------------------------------------------
-- Partner login OTPs (service_role / edge only)
-------------------------------------------------------------------------------

create table if not exists public.partner_login_otps (
  id uuid primary key default gen_random_uuid(),
  phone text not null,
  otp_hash text not null,
  purpose text not null default 'login', -- login | register
  attempts int not null default 0,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists partner_login_otps_phone_created_idx
  on public.partner_login_otps (phone, created_at desc);

alter table public.partner_login_otps enable row level security;
revoke all on table public.partner_login_otps from anon, authenticated;
grant all on table public.partner_login_otps to service_role;

-------------------------------------------------------------------------------
-- Order pickup OTP (assigned driver can read plaintext; store verifies via RPC)
-------------------------------------------------------------------------------

alter table public.orders
  add column if not exists pickup_otp text,
  add column if not exists pickup_otp_hash text,
  add column if not exists pickup_otp_sent_at timestamptz,
  add column if not exists pickup_otp_verified_at timestamptz;

comment on column public.orders.pickup_otp is
  '4-digit code SMS’d to partner on accept; partner tells store manager at pickup.';

-- Assigned driver may read pickup_otp for the active trip (to tell the store).
drop policy if exists "Assigned driver reads pickup otp" on public.orders;
-- Note: orders already has broader select policies; keep column readable to
-- authenticated users who can already select the order row.

-------------------------------------------------------------------------------
-- Generate / rotate pickup OTP for an order (called by edge function)
-------------------------------------------------------------------------------

create or replace function public.set_order_pickup_otp(
  p_order_id uuid,
  p_otp text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_otp text := regexp_replace(coalesce(p_otp, ''), '[^0-9]', '', 'g');
begin
  if length(v_otp) <> 4 then
    raise exception 'OTP must be 4 digits';
  end if;

  update public.orders
  set pickup_otp = v_otp,
      pickup_otp_hash = encode(digest(v_otp, 'sha256'), 'hex'),
      pickup_otp_sent_at = now(),
      pickup_otp_verified_at = null,
      updated_at = now()
  where id = p_order_id
  returning * into v_order;

  if v_order.id is null then
    raise exception 'Order not found';
  end if;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_order.id,
    'driver_id', v_order.driver_id,
    'pickup_otp', v_otp
  );
end;
$$;

revoke all on function public.set_order_pickup_otp(uuid, text) from public;
grant execute on function public.set_order_pickup_otp(uuid, text) to service_role;

-------------------------------------------------------------------------------
-- Store verifies partner pickup OTP → mark out_for_delivery (picked up)
-------------------------------------------------------------------------------

create or replace function public.store_verify_pickup_otp(
  p_order_id uuid,
  p_otp text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_otp text := regexp_replace(coalesce(p_otp, ''), '[^0-9]', '', 'g');
  v_hash text;
begin
  if auth.uid() is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  if not (
    public.is_sheetal_admin()
    or public.is_store_for_warehouse(v_order.warehouse_id)
  ) then
    raise exception 'Only this store or an admin can verify pickup OTP.'
      using errcode = '42501';
  end if;

  if lower(coalesce(v_order.store_status, '')) <> 'accepted' then
    raise exception 'Accept the order before pickup verification.' using errcode = 'P0001';
  end if;

  if v_order.store_packed_at is null then
    raise exception 'Mark the order Ready before entering the partner OTP.'
      using errcode = 'P0001';
  end if;

  if v_order.driver_id is null then
    raise exception 'No delivery partner assigned yet.' using errcode = 'P0001';
  end if;

  if lower(coalesce(v_order.status, '')) = 'out_for_delivery' then
    return jsonb_build_object('ok', true, 'already', true, 'order', to_jsonb(v_order));
  end if;

  if lower(coalesce(v_order.status, '')) not in ('preparing', 'placed') then
    raise exception 'Order cannot be picked up from status %', v_order.status
      using errcode = 'P0001';
  end if;

  if length(v_otp) <> 4 then
    raise exception 'Enter the 4-digit OTP from the delivery partner.' using errcode = 'P0001';
  end if;

  v_hash := encode(digest(v_otp, 'sha256'), 'hex');
  if v_order.pickup_otp_hash is null
     or v_order.pickup_otp_hash <> v_hash then
    raise exception 'Incorrect pickup OTP. Ask the partner for the code from SMS.'
      using errcode = 'P0001';
  end if;

  update public.orders
  set status = 'out_for_delivery',
      picked_up_at = coalesce(picked_up_at, now()),
      pickup_otp_verified_at = now(),
      pickup_otp = null, -- clear after use
      updated_at = now()
  where id = v_order.id
  returning * into v_order;

  return jsonb_build_object('ok', true, 'order', to_jsonb(v_order));
end;
$$;

revoke all on function public.store_verify_pickup_otp(uuid, text) from public;
grant execute on function public.store_verify_pickup_otp(uuid, text) to authenticated;

-------------------------------------------------------------------------------
-- Driver confirms customer delivery PIN → mark delivered
-------------------------------------------------------------------------------

create or replace function public.driver_confirm_delivery_pin(
  p_order_id uuid,
  p_pin text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_driver uuid := auth.uid();
  v_order public.orders%rowtype;
  v_pin text := regexp_replace(coalesce(p_pin, ''), '[^0-9]', '', 'g');
  v_expected text;
  v_user_key text;
begin
  if v_driver is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found';
  end if;

  if v_order.driver_id is null
     or v_order.driver_id::text is distinct from v_driver::text then
    raise exception 'This order is not assigned to you';
  end if;

  if lower(coalesce(v_order.status, '')) <> 'out_for_delivery' then
    raise exception 'Order is not out for delivery';
  end if;

  if length(v_pin) <> 4 then
    raise exception 'Enter the 4-digit code from the customer';
  end if;

  v_user_key := nullif(trim(coalesce(v_order.user_id::text, '')), '');
  if v_user_key is null then
    raise exception 'Customer account is missing on this order.';
  end if;

  -- profiles.id is uuid; orders.user_id is text in this project
  select p.delivery_pin into v_expected
  from public.profiles p
  where p.id::text = v_user_key
  limit 1;

  if v_expected is null or length(trim(v_expected)) <> 4 then
    raise exception 'Customer delivery code is not set. Ask customer to open the Sheetal app.';
  end if;

  if trim(v_expected) <> v_pin then
    raise exception 'Incorrect delivery code. Ask the customer again.';
  end if;

  update public.orders
  set status = 'delivered',
      delivered_at = coalesce(delivered_at, now()),
      updated_at = now()
  where id = v_order.id
  returning * into v_order;

  return jsonb_build_object('ok', true, 'order', to_jsonb(v_order));
end;
$$;

revoke all on function public.driver_confirm_delivery_pin(uuid, text) from public;
grant execute on function public.driver_confirm_delivery_pin(uuid, text) to authenticated;

-------------------------------------------------------------------------------
-- Helper: lookup partner phone for an order (edge send-pickup-otp)
-------------------------------------------------------------------------------

create or replace function public.get_order_pickup_sms_target(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_phone text;
begin
  select * into v_order from public.orders where id = p_order_id;
  if v_order.id is null then
    return jsonb_build_object('ok', false, 'error', 'Order not found');
  end if;
  if v_order.driver_id is null then
    return jsonb_build_object('ok', false, 'error', 'No partner assigned');
  end if;

  select regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g')
    into v_phone
  from public.drivers
  where id = v_order.driver_id;

  if v_phone is null or length(v_phone) < 10 then
    return jsonb_build_object('ok', false, 'error', 'Partner phone missing');
  end if;

  -- normalize to last 10 digits
  if length(v_phone) > 10 then
    v_phone := right(v_phone, 10);
  end if;

  return jsonb_build_object(
    'ok', true,
    'order_id', v_order.id,
    'driver_id', v_order.driver_id,
    'phone', v_phone,
    'order_number', v_order.order_number
  );
end;
$$;

revoke all on function public.get_order_pickup_sms_target(uuid) from public;
grant execute on function public.get_order_pickup_sms_target(uuid) to service_role;
