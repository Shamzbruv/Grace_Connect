import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const sql = await readFile(new URL('../../migrations/20261209205000_google_play_church_subscriptions.sql', import.meta.url), 'utf8');
const leader = 'ebc12ab4-706f-4b3f-a268-20c60f26a501';
const otherLeader = 'ebc12ab4-706f-4b3f-a268-20c60f26a502';
const account = 'a'.repeat(64);
const token = 'b'.repeat(64);

test('Play renews only the verified church, deduplicates orders, and prevents overlapping checkout', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create role anon; create role authenticated; create role service_role;
      create schema private; create schema auth;
      create function auth.role() returns text language sql as $$select 'service_role'::text$$;
      create table public.churches (id text primary key, "placeId" text, church_status text);
      insert into public.churches values ('church-a', 'place-a', 'approved');
      create table public.church_checkout_sessions (
        id uuid primary key default gen_random_uuid(), church_id text not null,
        requested_by uuid, provider text, provider_customer_id text,
        tier_code text, created_at timestamptz not null default now(),
        status text not null default 'created', completed_at timestamptz
      );
      create table public.church_subscriptions (
        id uuid primary key default gen_random_uuid(), church_id text unique,
        status text, plan_code text, source text, provider text,
        provider_subscription_id text, provider_price_id text, provider_status text,
        billing_state text, current_period_start timestamptz, current_period_end timestamptz,
        auto_renews boolean default false, next_charge_at timestamptz,
        cancellation_effective_at timestamptz, updated_at timestamptz,
        provider_customer_id text, billing_currency text, billing_portal_enabled boolean,
        monthly_usd integer, monthly_jmd integer, auto_converts boolean default false,
        free_until timestamptz, grace_until timestamptz,
        constraint church_subscriptions_no_automatic_billing_check check (not auto_renews)
      );
      create table public.church_billing_events (
        provider text, provider_event_id text, event_type text, church_id text,
        processed_at timestamptz, unique (provider, provider_event_id)
      );
      create table public.church_subscription_events (
        church_id text, subscription_id uuid, event_type text, status text,
        plan_code text, period_end timestamptz, notes text
      );
      create function public.get_web_subscription_portal_context_internal(uuid)
        returns jsonb language sql as $$select '{"churchId":"church-a","calculatedTier":{"tierCode":"tier_0_50"}}'::jsonb$$;
      create function public.start_web_checkout_session_internal(actor uuid, tier text, text, processor text, text)
        returns jsonb language sql as $$
        insert into public.church_checkout_sessions(church_id, requested_by, provider, tier_code)
        values ('church-a', actor, processor, tier) returning jsonb_build_object('sessionId', id)
        $$;
    `);
    await db.exec(sql);
    const value = async (statement, args = []) => (await db.query(statement, args)).rows[0]?.result;
    const start = (actor = leader, church = 'church-a') => value(
      "select public.start_google_play_checkout_internal($1,$2,'tier_0_50',$3) as result",
      [actor, church, account],
    );
    await assert.rejects(start(leader, 'different-church'), /church or monthly plan changed/);
    const checkout = await start();
    await assert.rejects(start(otherLeader), /Another church leader already started/);
    const fygaro = "insert into public.church_checkout_sessions(church_id, provider) values ('church-a', 'fygaro')";
    await assert.rejects(db.exec(fygaro), /already started checkout with another provider/);

    const apply = (actor, state, googleState, delay, options = {}) => value(`
      select public.apply_google_play_subscription_internal(
        $1,$2,$3,$4,null,$5,$6,$7,$8,now(),now()+interval '1 day',$9,
        now()+make_interval(secs => $10),$11
      ) as result`, [
        checkout.sessionId, options.account ?? account, actor, token,
        options.product ?? 'grace_connect_tier_0_50', 'SUBSCRIPTION_STATE_' + googleState,
        state, googleState === 'ACTIVE', options.order ?? 'order-1', delay, options.testChurch ?? null,
      ]);
    assert.equal((await apply(otherLeader, 'active', 'ACTIVE', 1)).accepted, false);
    assert.equal((await apply(leader, 'active', 'ACTIVE', 1, { account: 'c'.repeat(64) })).accepted, false);
    assert.equal((await apply(leader, 'active', 'ACTIVE', 1, { product: 'grace_connect_tier_51_100' })).accepted, false);
    assert.equal((await apply(leader, 'active', 'ACTIVE', 1, { testChurch: 'test-only' })).accepted, false);
    assert.equal((await apply(leader, 'pending', 'PENDING', 1)).state, 'pending');
    assert.equal(await value('select count(*)::int as result from public.church_subscriptions'), 0);

    assert.equal((await apply(leader, 'active', 'ACTIVE', 2)).state, 'active');
    await assert.rejects(db.exec(fygaro), /subscription managed by Google Play/);
    assert.equal((await apply(null, 'active', 'ACTIVE', 3)).state, 'active');
    assert.equal(await value('select count(*)::int as result from public.church_billing_events'), 1);
    assert.equal((await apply(null, 'active', 'ACTIVE', 4, { order: 'order-2' })).state, 'active');
    assert.equal(await value('select count(*)::int as result from public.church_billing_events'), 2);
    assert.equal((await apply(null, 'active', 'CANCELED', 5)).state, 'active');
    assert.equal(await value("select status||':'||auto_renews::text as result from public.church_subscriptions"), 'active:false');
    assert.equal((await apply(null, 'past_due', 'ON_HOLD', 1)).state, 'unchanged');
    assert.equal((await apply(null, 'cancelled', 'EXPIRED', 6)).state, 'cancelled');
    await db.exec(fygaro);
    assert.equal(await value('select count(*)::int as result from public.church_subscriptions'), 1);
  } finally {
    await db.close();
  }
});
