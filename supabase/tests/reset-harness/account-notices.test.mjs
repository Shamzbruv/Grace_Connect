import { PGlite } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import assert from "node:assert/strict";

const migration = await readFile(
  new URL(
    "../../migrations/20261219150748_fix_push_registration_and_add_versioned_notices.sql",
    import.meta.url,
  ),
  "utf8",
);

test("isolated registration, Play targeting, policy delivery and account receipts", async (t) => {
  const db = new PGlite();
  t.after(() => db.close());
  const a = "00000000-0000-4000-8000-000000000001";
  const b = "00000000-0000-4000-8000-000000000002";
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema auth;
    create function auth.uid() returns uuid language sql as $$select current_setting('test.uid')::uuid$$;
    set test.uid='${a}';
    create function public.require_developer(text[]) returns void language plpgsql as $$
      begin if auth.uid() <> '${a}' then raise exception 'developer required'; end if; end $$;
    create function public.can_manage_church_members(text) returns boolean language sql as $$select false$$;
    create table users(id uuid primary key);
    insert into users values ('${a}'),('${b}');
    create table churches(id text, "placeId" text);
    create table church_memberships(user_id uuid, church_id text, membership_status text);
    insert into church_memberships values ('${a}','sample','active');
    create table push_device_registrations(id uuid primary key default gen_random_uuid(), user_id uuid,
      installation_id uuid unique, token text unique, unregister_secret_hash text, platform text, app_version text,
      topics text[], enabled boolean, last_seen_at timestamptz, updated_at timestamptz);
    create table policy_documents(document_key text, document_version text, title text, content_url text, is_active boolean);
    insert into policy_documents values ('privacy','v1','Privacy','privacy.html',true);
    create table notifications(user_id uuid, actor_name text,type text,title text,body text,
      entity_table text,entity_id text,route text,is_read boolean default false);
  `);
  await db.exec(migration);
  const first = async (sql, params = []) =>
    (await db.query(sql, params)).rows[0];
  const register = (id, version, platform = "android", device = id) =>
    first(
      `select register_push_device($1,$2,$3,
      array['church_sample','church_sample_leaders','church_other','graceconnect_all','bad!'],
      $4,repeat('s',32)) as id`,
      [
        "synthetic-token-for-test-" + id,
        platform,
        version,
        "11111111-1111-4111-8111-" + String(device).padStart(12, "0"),
      ],
    );
  const original = await register(1, "2.0.1+43");
  assert.deepEqual(await register(1, "2.0.2+44"), original);
  assert.deepEqual(
    (await first("select topics from push_device_registrations")).topics,
    ["church_sample", "graceconnect_all"],
  );
  const old = await register(1, "2.0.2+44", "android", 6);
  assert.notEqual(old.id, original.id);
  await register(2, "2.0.3+45");
  await register(3, "unknown");
  await register(4, "2.0.1+43", "ios");
  await register(5, "2.0.1+43");
  assert.equal(
    (await first("select gc_notice_console() as result")).result.devices,
    5,
  );
  const update = await first(
    "select gc_publish_notice('android','2.0.3','Sample update',45) as id",
  );
  await register(5, "2.0.3+45");
  const claim = (id) =>
    db.query("select device,android from gc_claim_push($1)", [id]);
  assert.deepEqual((await claim(update.id)).rows, [{
    device: old.id,
    android: true,
  }]);
  assert.deepEqual((await claim(update.id)).rows, []);
  assert.equal(
    (await first("select count(*)::int as n from notifications")).n,
    0,
  );
  const publish = () =>
    first("select gc_publish_notice('privacy','v1','Sample policy') as id");
  const policy = await publish();
  await assert.rejects(publish(), /duplicate key/);
  assert.equal(
    (await first(
      "select count(*)::int n from notifications where route='/policy-updates' and type='policy_update'",
    )).n,
    2,
  );
  await db.exec(`set test.uid='${b}'`);
  await assert.rejects(publish(), /developer required/);
  await register(2, "2.0.3+45");
  const claimed = (await claim(policy.id)).rows;
  assert.equal(claimed.length, 4);
  assert.ok(claimed.every((x) => !x.android));
  const read = (ack) => first("select gc_read_policy($1,$2)", [policy.id, ack]);
  const mine = async () =>
    (await first("select gc_my_policies() as docs")).docs[0];
  await assert.rejects(read(true), /Open the current document/);
  await read(false);
  assert.equal((await mine()).ack, null);
  await read(true);
  const stamp = (await mine()).ack;
  assert.ok(stamp);
  await read(true);
  assert.equal((await mine()).ack, stamp);
  assert.equal(
    (await first("select is_read from notifications where user_id=auth.uid()"))
      .is_read,
    true,
  );
  await db.exec(`set test.uid='${a}'`);
  assert.equal((await mine()).ack, null);
  await read(false);
  await db.exec("update policy_documents set document_version='v2'");
  assert.equal((await mine()).current, false);
  await assert.rejects(read(true), /Open the current document/);
  assert.equal(
    (await first(
      "select has_function_privilege('authenticated','gc_claim_push(uuid)','execute') as can_claim",
    )).can_claim,
    false,
  );
});
