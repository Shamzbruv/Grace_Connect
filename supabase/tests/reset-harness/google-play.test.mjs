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
    for(const file of ['20261213230840_isolate_google_play_test_checkouts','20261227125116_google_play_production_plans']){
      await db.exec(await readFile(new URL('../../migrations/'+file+'.sql',import.meta.url),'utf8'));
    }
    await db.exec('set role authenticated');
    await assert.rejects(db.exec("select public.begin_play_plan(null,null,null,null,null,null)"), /permission denied/);
    await db.exec('reset role');
    await db.exec('begin');
    const begin = () => value("select public.begin_play_plan($1,'church-a','tier_0_50',$2,'quarterly','one-month-free') as result",[leader,account]);
    await db.exec("insert into church_subscriptions(church_id,status,current_period_end) values ('church-a','trialing',now()+interval '30 days')");
    await assert.rejects(begin(),/active subscription/);
    await db.exec('rollback; begin');
    const selected=await begin();
    const settle=(plan,offer,isTest)=>value(`
      select public.settle_play_plan($1,$2,$3,$4,null,'grace_connect_tier_0_50','SUBSCRIPTION_STATE_ACTIVE','active',true,
      now(),now()+interval '3 months','order',now(),$5,$6,$7) as result`,
      [selected.sessionId,account,leader,token,plan,offer,isTest]);
    await assert.rejects(settle('quarterly','one-month-free',true),/Invalid production/);
    await db.exec('rollback; begin');
    const live = await begin();
    selected.sessionId=live.sessionId;
    assert.equal((await settle('monthly','one-month-free',false)).accepted,false);
    assert.equal((await settle('quarterly',null,false)).accepted,false);
    assert.equal((await settle('quarterly','one-month-free',false)).state,'active');
    assert.equal(await value('select count(*)::int as result from public.church_subscriptions'),1);
    await db.exec('rollback');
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

test('license tests bind the approved church, leader, plan and offer and preserve live entitlements', async () => {
  const db = new PGlite();
  const church = 'church_ebe10d6cacb74f7e8ca7f378f4b3b319';
  const migration = await readFile(new URL('../../migrations/20261213230840_isolate_google_play_test_checkouts.sql',import.meta.url),'utf8');
  try {
    await db.exec(`
      create role anon; create role authenticated; create role service_role;
      create schema private; create schema auth;
      create function auth.role() returns text language sql as $$select 'service_role'::text$$;
      create table public.churches(id text primary key, "placeId" text, church_status text);
      insert into public.churches values ('${church}',null,'approved');
      create table public.church_subscriptions(church_id text,status text,provider text,auto_renews boolean,current_period_end timestamptz, free_until timestamptz,grace_until timestamptz);
      insert into public.church_subscriptions values ('${church}','trialing',null,false,now()+interval '30 days',null,null);
      create function public.get_web_subscription_portal_context_internal(uuid)
      returns jsonb language sql as $$select case when $1='${leader}' then
        '{"churchId":"${church}","calculatedTier":{"tierCode":"tier_0_50"},"subscription":{"status":"trialing","autoRenews":false}}'::jsonb end$$;
    `);
    await db.exec(migration);
    const rows = async (query,args=[]) => (await db.query(query,args)).rows;
    const snapshot = () => rows('select * from public.church_subscriptions');
    const before = await snapshot();
    const start = async (c=church,user=leader,plan='quarterly',offer='one-month-free',tier='tier_0_50') =>
      (await rows('select public.start_google_play_test_internal($1,$2,$3,$4,$5,$6) as x',[user,c,tier,account,plan,offer]))[0].x.sessionId;
    await assert.rejects(start('other'));
    await assert.rejects(start(church,otherLeader));
    await assert.rejects(start(church,leader,'weekly'));
    await assert.rejects(start(church,leader,'annual','other'));
    await assert.rejects(start(church,leader,'quarterly',null,'tier_301_400'));
    await db.exec(`
      create table auth.users(id uuid,email text,email_confirmed_at timestamptz,deleted_at timestamptz,is_anonymous boolean,banned_until timestamptz);
      insert into auth.users values ('${leader}','operator@example.invalid',now(),null,false,null);
      create table public.users(id uuid,"accountState" text);
      insert into public.users values ('${leader}','active');
      create table public.developer_accounts(id uuid,user_id uuid,developer_role text,status text,email text);
      insert into developer_accounts values(gen_random_uuid(),'${leader}','super_developer','active','operator@example.invalid');
    `);
    await db.exec(await readFile(new URL('../../migrations/20261227200338_play_rehearsal_evidence.sql',import.meta.url),'utf8'));
    const lab=async (id=leader)=>(await rows('select public.play_lab_status($1) as x',[id]))[0].x;
    const open=async (user=leader,offer='one-month-free')=>(await rows("select public.begin_play_lab($1,$2,'tier_0_50',$3,'quarterly',$4) as x",[user,church,account,offer]))[0].x.sessionId;
    await db.exec('set role authenticated');
    await assert.rejects(lab(),/permission/);
    await assert.rejects(open(),/permission/);
    await db.exec('reset role');
    await assert.rejects(lab(otherLeader));
    await assert.rejects(open(otherLeader));
    await assert.rejects(open(leader,null));
    assert.equal((await lab()).canStart,true);
    const id=await open();
    await assert.rejects(open());
    assert.equal((await lab()).canStart,false);
    const record=async(trial,source)=>(await rows('select public.record_play_lab(token_hash,observed_at,true,$1,$2) as x from private.google_play_test_checkouts where id=$3',[trial,source,id]))[0].x;

    const apply = async ({actor=leader,test=true,plan='quarterly',offer='one-month-free',c=church,
      hash=token,acct=account,product='grace_connect_tier_0_50',state='active',delay=1,checkout=id}={}) =>
      (await rows(`select public.apply_google_play_test_internal($1,$2,$3,$4,$5,$6,$7,true,now()+interval '1 day',now()+make_interval(secs=>$8),$9,$10,$11,$12) as x`,
        [checkout,acct,actor,hash,product,'SUBSCRIPTION_STATE_'+state.toUpperCase(),state,delay,c,plan,offer,test]))[0].x;
    for(const invalid of [{actor:otherLeader},{test:false},{plan:'annual'},{offer:null},{c:'other'},{acct:null},{product:'grace_connect_tier_51_100'}]){
      assert.equal((await apply(invalid)).accepted,false);
    }
    assert.equal((await apply()).state,'active');
    assert.equal((await lab()).entitled,false);
    assert.equal(await record(true,'client'),true);
    assert.equal(await record(true,'client'),false);
    assert.equal((await lab()).entitled,true);
    assert.equal((await lab()).acknowledged,true);
    await assert.rejects(open());
    assert.equal((await apply({hash:'c'.repeat(64)})).accepted,false);
    assert.equal((await apply({actor:null,checkout:null,acct:null,delay:5})).state,'active');
    assert.equal(await record(false,'rtdn'),true);
    assert.equal((await lab()).entitled,true);
    assert.equal((await apply({actor:null,delay:2})).state,'unchanged');
    assert.equal((await apply({actor:null,state:'cancelled',delay:9})).state,'cancelled');
    assert.equal(await record(false,'rtdn'),true);
    assert.equal((await lab()).entitled,false);
    await db.exec("update developer_accounts set status='disabled'");
    await assert.rejects(lab());
    assert.deepEqual(await snapshot(),before);
    assert.equal((await rows("select count(*)::int as n from private.google_play_test_checkouts"))[0].n,1);
    await db.exec("update public.church_subscriptions set status='active'");
    await assert.rejects(start(),/already has/);
    await db.exec('set role authenticated');
    await assert.rejects(start(),/permission denied/);
    await assert.rejects(apply(),/permission denied/);
  } finally {
    await db.close();
  }
});
