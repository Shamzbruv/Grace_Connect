import {PGlite} from '@electric-sql/pglite';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

test('Apple sandbox binds restored orders, handles stale V2 notifications and never writes church entitlements', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create role anon; create role authenticated; create role service_role;
      create schema private; create schema auth;
      create function auth.role() returns text language sql as $$select current_setting('role')$$;
      create table public.churches(id text, "placeId" text, church_status text);
      insert into public.churches values('test','place','approved');
      create table public.church_subscriptions(church_id text,provider text,status text,auto_renews boolean);
      insert into public.church_subscriptions values('test','manual','trialing',false);
      create table public.fixture(tier text);
      insert into public.fixture values('tier_0_50');
      create function public.get_web_subscription_portal_context_internal(uuid) returns jsonb language sql as $$
        select jsonb_build_object('churchId','test','calculatedTier',jsonb_build_object('tierCode',tier)) from public.fixture $$;
    `);
    await db.exec(await readFile(new URL('../../staging/apple_sandbox.sql',import.meta.url),'utf8'));
    const one=async(sql,args=[])=>Object.values((await db.query(sql,args)).rows[0])[0];
    const actor=crypto.randomUUID(), other=crypto.randomUUID(), product='love.graceconnect.tier_0_50.monthly';
    const begin=(id=actor,p=product)=>one("select public.begin_apple_sandbox('test',$1,$2)",[id,p]);
    await db.exec('set role authenticated');
    await assert.rejects(begin(),/permission denied/);
    await db.exec('set role service_role');
    const token=await begin();
    assert.equal(await begin(),token);
    await assert.rejects(begin(other),/in progress/);
    const apply=(state,ms,user=null,order='100')=>one(
      "select public.apply_apple_sandbox('test',$1,$2,$3,$4,'101',$5,$6,now()+interval '1 day',false)",
      [user,token,product,order,ms,state]);
    assert.equal(await apply('active',1,other),null);
    assert.equal(await apply('active',1,actor),'active');
    assert.equal(await apply('active',1,actor),'active');
    assert.equal(await apply('expired',2,null,'999'),null);
    await assert.rejects(begin(),/in progress/);
    for (const [ms,state] of [[2,'grace_period'],[3,'billing_retry'],[4,'expired'],[5,'revoked']]){
      assert.equal(await apply(state,ms),state);
    }
    assert.equal(await apply('active',3),'revoked');
    assert.equal(await apply('active',6),'revoked');
    const event = crypto.randomUUID();
    const status=()=>one("select public.apple_sandbox_access('test',$1)",[actor]);
    assert.equal((await status()).sandboxActive,false);
    const reversal=(ms,kind,expiry)=>one(
      "select public.apply_apple_sandbox('test',null,$1,$2,'100','101',$3,'active',now()+make_interval(days=>$4),true,$5,$6)",
      [token,product,ms,expiry,event,kind]);
    assert.equal(await reversal(7,'REFUND_REVERSED',1),'active');
    const restored=await status();
    assert.equal(restored.sandboxActive,true);
    assert.equal(await reversal(8,'REFUND_REVERSED',90),'active');
    assert.deepEqual(await status(),restored);
    assert.equal(await reversal(9,'REVOKE',1),null);
    assert.equal(await apply('revoked',10),'revoked');
    assert.equal(await reversal(12,'REFUND_REVERSED',1),'revoked');
    assert.equal((await status()).sandboxActive,false);
    await db.exec('reset role');
    assert.equal(await one('select status from public.church_subscriptions'),'trialing');
    await db.exec("update public.church_subscriptions set status='active'; set role service_role");
    await assert.rejects(begin(),/Existing access/);
    await db.exec("reset role; update public.fixture set tier='tier_301_400'; set role service_role");
    await assert.rejects(begin(actor,'love.graceconnect.tier_301_400.annual'),/Invalid checkout/);
  } finally {await db.close();}
});
