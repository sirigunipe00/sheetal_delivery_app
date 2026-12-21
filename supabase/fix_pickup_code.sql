-- Fix pickup handoff: random 4-digit code (0000–9999 unique among active trips).
-- No SMS / no pgcrypto digest required. Run in Supabase SQL Editor.
--
-- Partner app shows orders.pickup_otp.
-- Store enters that code → store_verify_pickup_otp → out_for_delivery.

alter table public.orders
  add column if not exists pickup_otp text,
  add column if not exists pickup_otp_hash text,
  add column if not exists pickup_otp_sent_at timestamptz,
  add column if not exists pickup_otp_verified_at timestamptz;

-------------------------------------------------------------------------------
-- Ensure assigned partner has a pickup code (create or return existing)
-------------------------------------------------------------------------------

create or replace function public.ensure_partner_pickup_code(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_driver uuid := auth.uid();
  v_order public.orders%rowtype;
  v_code text;
  v_try int := 0;
begin
  if v_driver is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found';
  end if;

  if v_order.driver_id is distinct from v_driver
     and not coalesce(public.is_sheetal_admin(), false) then
    raise exception 'Only the assigned partner can get this pickup code';
  end if;

  if lower(coalesce(v_order.status, '')) = 'out_for_delivery' then
    return jsonb_build_object(
      'ok', true,
      'already_picked_up', true,
      'pickup_otp', null
    );
  end if;

  if lower(coalesce(v_order.status, '')) not in ('preparing', 'placed') then
    raise exception 'Pickup code is only available before pickup';
  end if;

  -- Reuse existing unused code.
  if v_order.pickup_otp is not null
     and length(trim(v_order.pickup_otp)) = 4
     and v_order.pickup_otp_verified_at is null then
    return jsonb_build_object(
      'ok', true,
      'pickup_otp', trim(v_order.pickup_otp),
      'order_id', v_order.id
    );
  end if;

  -- Random 4-digit code, unique among active (not-yet-picked) orders.
  loop
    v_try := v_try + 1;
    v_code := lpad((floor(random() * 10000)::int)::text, 4, '0');
    exit when not exists (
      select 1
      from public.orders o
      where o.id <> p_order_id
        and o.pickup_otp = v_code
        and o.pickup_otp_verified_at is null
        and lower(coalesce(o.status, '')) in ('preparing', 'placed')
    );
    if v_try >= 80 then
      raise exception 'Could not allocate a unique pickup code. Try again.';
    end if;
  end loop;

  update public.orders
  set pickup_otp = v_code,
      pickup_otp_hash = v_code, -- plain compare (legacy hash column kept)
      pickup_otp_sent_at = now(),
      pickup_otp_verified_at = null,
      updated_at = now()
  where id = p_order_id
  returning * into v_order;

  return jsonb_build_object(
    'ok', true,
    'pickup_otp', v_code,
    'order_id', v_order.id
  );
end;
$$;

revoke all on function public.ensure_partner_pickup_code(uuid) from public;
grant execute on function public.ensure_partner_pickup_code(uuid) to authenticated;

-------------------------------------------------------------------------------
-- Store verifies 4-digit partner code → mark picked up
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
    raise exception 'Only this store or an admin can verify pickup code.'
      using errcode = '42501';
  end if;

  if lower(coalesce(v_order.store_status, '')) <> 'accepted' then
    raise exception 'Accept the order before pickup verification.' using errcode = 'P0001';
  end if;

  if v_order.store_packed_at is null then
    raise exception 'Mark the order Ready before entering the partner code.'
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
    raise exception 'Enter the 4-digit code from the delivery partner.' using errcode = 'P0001';
  end if;

  if v_order.pickup_otp is null or length(trim(v_order.pickup_otp)) <> 4 then
    raise exception 'Partner has no pickup code yet. Ask them to open the delivery app so the code can appear.';
  end if;

  if trim(v_order.pickup_otp) <> v_otp then
    raise exception 'Incorrect pickup code. Ask the partner again.';
  end if;

  update public.orders
  set status = 'out_for_delivery',
      picked_up_at = coalesce(picked_up_at, now()),
      pickup_otp_verified_at = now(),
      pickup_otp = null,
      pickup_otp_hash = null,
      updated_at = now()
  where id = v_order.id
  returning * into v_order;

  return jsonb_build_object('ok', true, 'order', to_jsonb(v_order));
end;
$$;

revoke all on function public.store_verify_pickup_otp(uuid, text) from public;
grant execute on function public.store_verify_pickup_otp(uuid, text) to authenticated;
