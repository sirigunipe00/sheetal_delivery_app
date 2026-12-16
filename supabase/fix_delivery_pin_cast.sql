-- Fix: orders.user_id is text, profiles.id is uuid → cast before compare.
-- Run in Supabase SQL Editor, then retry delivery PIN in the partner app.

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

  -- driver_id may be uuid; compare via text to avoid type errors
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
