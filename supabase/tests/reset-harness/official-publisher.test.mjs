import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const migration = await readFile(new URL(
  '../../migrations/20261220183615_official_grace_connect_publisher.sql', import.meta.url
), 'utf8');

// Exercise the migration itself in memory. The complete feed RPCs, storage
// and profile triggers are integration checks in official_publisher_rollback.sql.
test('Publishing Studio restricts writes and archives every chosen destination atomically', async () => {
  const db = new PGlite();
  const editor = '00000000-0000-4000-8000-000000000001';
  const publish = `select gc_publish_official($1,gen_random_uuid(),$2,$3,'Test','other',
    5100,10500,0.5625,true) as id`;
  const first = async (sql, args = []) => (await db.query(sql, args)).rows[0];
  try {
    await db.exec(`
      create role anon; create role authenticated; create role service_role;
      create schema private; create schema auth;
      create table auth.users(id uuid primary key, instance_id uuid, aud text, role text,
        email text, banned_until timestamptz, created_at timestamptz, updated_at timestamptz,
        raw_app_meta_data jsonb, raw_user_meta_data jsonb);
      create table users(id uuid, "displayName" text, "allowMessages" boolean,
        "allowFamilyLinkRequests" boolean, "showContactInfo" boolean, "isProfilePrivate" boolean);
      create table social_profiles(user_id uuid, accepts_messages boolean, searchable boolean, metadata jsonb);
      create table developer_accounts(user_id uuid, developer_role text, status text);
      insert into developer_accounts values ('${editor}', 'super_developer', 'active');
      create function auth.uid() returns uuid language sql as $$select '${editor}'::uuid$$;
      create function require_developer(text[]) returns developer_accounts language sql as $$
        select * from public.developer_accounts where user_id=auth.uid() and developer_role=any($1)
          and status='active' $$;
      create table reels(id uuid primary key, author_id text, caption text, category text, visibility text,
        status text, moderation_status text, video_object_key text, poster_object_key text, mime_type text,
        duration_ms int, file_size_bytes bigint, aspect_ratio numeric, comments_enabled boolean,
        published_at timestamptz, updated_at timestamptz);
      create table community_posts(id uuid primary key, author_id uuid, author_name text, author_photo text,
        content text, media_type text, media_path text, media_url text, media_thumbnail_path text,
        media_thumbnail_url text, media_aspect_ratio numeric, media_fit text, scope text, post_type text,
        visible_to_all_churches boolean, metadata jsonb, expires_at timestamptz);
      ${migration}
    `);
    const request = () => crypto.randomUUID();
    await db.exec('set role authenticated');
    await assert.rejects(first(publish, [editor, request(), 'both']), /permission denied/);
    await db.exec('set role service_role');
    await assert.rejects(first(publish, [request(), request(), 'both']), /Not permitted/);
    for (const target of ['feed', 'reels', 'both']) {
      const args = [editor, request(), target];
      const { id } = await first(publish, args);
      await assert.rejects(first(publish, args), /duplicate key/);
      await db.exec('reset role');
      const visible = () => first(`select
        exists(select from community_posts where id=$1 and expires_at is null) as feed,
        exists(select from reels where id=$1 and status='ready') as reels`, [id]);
      assert.deepEqual(await visible(), { feed: target !== 'reels', reels: target !== 'feed' });
      await db.exec('set role authenticated');
      const { gc_studio } = await first('select gc_studio($1)', [id]);
      assert.ok(gc_studio.items.find(item => item.id === id).archived_at);
      await db.exec('reset role');
      assert.deepEqual(await visible(), { feed: false, reels: false });
      await db.exec('set role service_role');
    }
    await db.exec(`reset role; alter table community_posts add constraint reject_insert
      check (false) not valid; set role service_role`);
    await assert.rejects(first(publish, [editor, request(), 'both']), /reject_insert/);
    await db.exec('reset role');
    assert.deepEqual(await first(`select (select count(*) from private.gc_publications)::int as entries,
      (select count(*) from reels)::int as reels`), { entries: 3, reels: 2 });
  } finally {
    await db.close();
  }
});
