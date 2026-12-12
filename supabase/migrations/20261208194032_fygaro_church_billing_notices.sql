-- One reminder per paid period and one confirmation per verified payment.
create table public.church_billing_notice_deliveries (
  notice_key text primary key,
  first_attempt_at timestamptz not null default now(),
  last_attempt_at timestamptz not null default now(),
  sent_at timestamptz
);

alter table public.church_billing_notice_deliveries enable row level security;
revoke all on public.church_billing_notice_deliveries from public, anon, authenticated;
grant select, insert, update on public.church_billing_notice_deliveries to service_role;

create function public.church_billing_notice_candidates()
returns table (
  notice_key text, kind text, church_id text, church_alias text,
  church_name text, payer_id uuid, owner_id uuid, paid_through timestamptz
)
language sql stable security invoker set search_path = ''
as $$
  with notices as (
    select 'onboarding:' || c.id as key, 'onboarding' as kind, c.id,
      c."placeId" as alias, c.name, c.owner_user_id as payer, c.owner_user_id as owner_id,
      null::timestamptz as paid_through, c.approved_at as occurred_at
    from public.churches c
    where c.church_status = 'approved' and c.public_visibility is true
      and c.owner_user_id is not null
      and c.approved_at >= now() - interval '2 days'
      and not exists (
        select 1 from public.church_subscriptions sub
        where sub.church_id in (c.id, c."placeId")
          and sub.status in ('active', 'trialing', 'grace_period')
          and sub.current_period_end > now()
      )

    union all

    select 'payment:' || e.id, 'payment', c.id, c."placeId", c.name,
      checkout.requested_by, c.owner_user_id, sub.current_period_end, e.processed_at
    from public.church_billing_events e
    join public.church_checkout_sessions checkout
      on checkout.provider = 'fygaro' and checkout.status = 'completed'
      and checkout.provider_session_id = e.payload->>'customReference'
      and checkout.church_id = e.church_id
    join public.churches c on e.church_id in (c.id, c."placeId")
    join public.church_subscriptions sub on sub.church_id in (c.id, c."placeId")
    where e.provider = 'fygaro' and e.event_type = 'payment_succeeded'
      and e.process_error is null and e.processed_at >= now() - interval '2 days'
      and c.church_status = 'approved' and c.public_visibility is true

    union all

    select 'renewal:' || sub.id || ':' || extract(epoch from sub.current_period_end),
      'renewal', c.id, c."placeId", c.name, payer.requested_by,
      c.owner_user_id, sub.current_period_end, sub.current_period_end
    from public.church_subscriptions sub
    join public.churches c on sub.church_id in (c.id, c."placeId")
    left join lateral (
      select checkout.requested_by
      from public.church_checkout_sessions checkout
      where checkout.church_id in (c.id, c."placeId")
        and checkout.provider = 'fygaro' and checkout.status = 'completed'
      order by checkout.completed_at desc nulls last, checkout.id desc limit 1
    ) payer on true
    where sub.provider = 'fygaro' and sub.source = 'web_checkout'
      and sub.status = 'active' and sub.cancellation_effective_at is null
      and sub.current_period_end > now() and sub.current_period_end <= now() + interval '5 days'
      and c.church_status = 'approved' and c.public_visibility is true
  ), keyed as (
    select encode(sha256(convert_to(n.key, 'UTF8')), 'hex') as delivery_key, n.*
    from notices n
  )
  select k.delivery_key, k.kind, k.id, k.alias, k.name, k.payer, k.owner_id, k.paid_through
  from keyed k
  left join public.church_billing_notice_deliveries d on d.notice_key = k.delivery_key
  where d.notice_key is null or (
    d.sent_at is null and d.last_attempt_at < now() - interval '10 minutes'
    and d.first_attempt_at > now() - interval '23 hours'
  )
  order by k.occurred_at, k.delivery_key
  limit 100;
$$;

create function public.claim_church_billing_notice(p_notice_key text)
returns boolean language sql security invoker set search_path = '' as $$
  with claimed as (
    insert into public.church_billing_notice_deliveries (notice_key)
    values (p_notice_key)
    on conflict (notice_key) do update set last_attempt_at = now()
    where church_billing_notice_deliveries.sent_at is null
      and church_billing_notice_deliveries.last_attempt_at < now() - interval '10 minutes'
      and church_billing_notice_deliveries.first_attempt_at > now() - interval '23 hours'
    returning notice_key
  )
  select exists (select 1 from claimed);
$$;

revoke all on function public.church_billing_notice_candidates() from public, anon, authenticated;
revoke all on function public.claim_church_billing_notice(text) from public, anon, authenticated;
grant execute on function public.church_billing_notice_candidates() to service_role;
grant execute on function public.claim_church_billing_notice(text) to service_role;

-- Keep notices dormant until Grace Connect has an enabled checkout and has
-- recorded at least one verified live payment against a church checkout.
select cron.schedule('graceconnect-church-billing-notices', '*/15 * * * *', $job$
  select net.http_post(
    url := coalesce(
      (select decrypted_secret from vault.decrypted_secrets where name = 'grace_connect_project_url' limit 1),
      'https://nimgsgnkcvddomrgkawb.supabase.co'
    ) || '/functions/v1/send-church-billing-notices',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', credential.decrypted_secret),
    body := '{}'::jsonb
  )
  from vault.decrypted_secrets credential
  where credential.name = 'daily_quiz_cron_secret'
    and exists (select 1 from private.fygaro_configuration where enabled is true)
    and exists (
      select 1 from public.church_checkout_sessions
      where provider = 'fygaro' and status = 'completed'
    );
$job$);
