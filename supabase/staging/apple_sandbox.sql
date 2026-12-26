-- Review and install only in a sandbox project with the existing portal context.
-- Outside migrations deliberately. No production entitlement writes.
begin;
create table private.apple_sandbox_orders (
 token uuid primary key default gen_random_uuid(),
 church_id text not null, actor uuid not null, product text not null,
 created_at timestamptz not null default now(), original_id text unique,
 transaction_id text unique, signed_ms bigint, expires_at timestamptz,
 auto_renews boolean not null default false,
 state text not null default 'reserved' check (state in
 ('reserved','active','expired','grace_period','billing_retry','revoked'))
);
alter table private.apple_sandbox_orders enable row level security;
revoke all on private.apple_sandbox_orders from public, anon, authenticated, service_role;

create function public.begin_apple_sandbox(p_church text,p_actor uuid,p_product text)
returns uuid language plpgsql security definer set search_path='' as $$
declare ctx jsonb; tier text; existing private.apple_sandbox_orders; result uuid;
begin
 if auth.role() is distinct from 'service_role' or p_actor is null or p_church is null then
   raise exception 'Forbidden';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('apple-sandbox:'||p_church,0));
 ctx:=public.get_web_subscription_portal_context_internal(p_actor);
 tier:=ctx#>>'{calculatedTier,tierCode}';
 if ctx->>'churchId' is distinct from p_church or tier is null or p_product is null
    or not exists(select 1 from public.churches where id=p_church and church_status='approved')
    or tier not in ('tier_0_50','tier_51_100','tier_101_150','tier_151_200','tier_201_300',
       'tier_301_400','tier_401_500','tier_501_700','tier_701_900','tier_901_1000')
    or p_product not in ('love.graceconnect.'||tier||'.monthly','love.graceconnect.'||tier||'.quarterly','love.graceconnect.'||tier||'.annual')
    or (p_product like '%.annual' and tier not in ('tier_0_50','tier_51_100','tier_101_150','tier_151_200','tier_201_300')) then
   raise exception 'Invalid checkout';
 end if;
 if exists(select from public.church_subscriptions s join public.churches c on
    s.church_id=c.id or s.church_id=c."placeId" where c.id=p_church and
    (s.auto_renews or s.provider in ('google_play','apple') or s.status in ('active','grace_period','past_due'))) then
   raise exception 'Existing access';
 end if;
 select * into existing from private.apple_sandbox_orders where church_id=p_church
    and (state in ('active','grace_period','billing_retry') or
      (state='reserved' and created_at>now()-interval '15 minutes'))
    order by created_at desc limit 1;
 if found then
   if existing.state='reserved' and existing.actor=p_actor and existing.product=p_product then return existing.token; end if;
   raise exception 'Checkout in progress';
 end if;
 insert into private.apple_sandbox_orders(church_id,actor,product) values(p_church,p_actor,p_product) returning token into result;
 return result;
end $$;
create function public.apply_apple_sandbox(p_church text,p_actor uuid,p_token uuid,p_product text,
 p_original text,p_transaction text,p_signed bigint,p_state text,p_end timestamptz,p_renews boolean)
returns text language plpgsql security definer set search_path='' as $$
declare r private.apple_sandbox_orders;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Forbidden'; end if;
 if p_signed is null or p_signed<=0 or p_end is null or p_original is null or p_original!~'^[0-9]+$'
   or p_transaction is null or p_transaction!~'^[0-9]+$' or p_state is null or p_state='reserved' then return null; end if;
 perform pg_advisory_xact_lock(hashtextextended('apple-sandbox:'||p_church,0));
 select * into r from private.apple_sandbox_orders where token=p_token and product=p_product
   and church_id=p_church and (p_actor is null or p_actor=actor) for update;
 if not found or (r.original_id is not null and r.original_id<>p_original) then return null; end if;
 if r.signed_ms>p_signed or (r.signed_ms=p_signed and r.state='revoked') then return r.state; end if;
 if r.state='revoked' and r.transaction_id=p_transaction and p_state<>'revoked' then return r.state; end if;
 update private.apple_sandbox_orders set original_id=p_original,transaction_id=p_transaction,signed_ms=p_signed,
    expires_at=p_end,auto_renews=p_renews,state=p_state where token=r.token;
 return p_state;
end $$;
revoke all on function public.begin_apple_sandbox(text,uuid,text),
 public.apply_apple_sandbox(text,uuid,uuid,text,text,text,bigint,text,timestamptz,boolean)
 from public, anon, authenticated;
grant execute on function public.begin_apple_sandbox(text,uuid,text),
 public.apply_apple_sandbox(text,uuid,uuid,text,text,text,bigint,text,timestamptz,boolean)
 to service_role;
commit;
