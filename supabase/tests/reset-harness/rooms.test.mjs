import {PGlite} from '@electric-sql/pglite';
import {test} from 'node:test';
import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';

test('Moderated rooms enforce privacy and two-way blocks even through direct SQL',async()=>{
 const db=new PGlite();
 const [a,b,c,mod]=Array.from({length:4},()=>crypto.randomUUID());
 const room='10000000-0000-0000-0000-000000000001';
 try{
  await db.exec(`
   create role anon;create role authenticated;create schema auth;
   create function auth.uid() returns uuid language sql as $$select current_setting('fixture.uid')::uuid$$;
   create table auth.users(id uuid,is_anonymous boolean,deleted_at timestamptz,banned_until timestamptz,confirmed_at timestamptz default now());
   create table public.users(id uuid,"accountState" text);
   create table user_blocks(blocker_id text,blocked_user_id text);
   create table grace_rooms(id uuid,is_platform_room boolean,status text);
   create table grace_room_messages(id uuid);create table grace_room_participants(id uuid);
   grant all on all tables in schema public to authenticated;
   grant all on grace_room_messages,grace_room_participants to anon;
   insert into auth.users(id,is_anonymous) values ('${a}',false),('${b}',false),('${c}',false),('${mod}',false);
   insert into users select id,'active' from auth.users;
   insert into grace_rooms values ('${room}',true,'open');
   ${['touch_grace_room_presence(uuid)','join_grace_room(uuid)','grace_room_anonymous_name(uuid,text)','leave_grace_room(uuid)','delete_expired_grace_room_messages()'].map(x=>'create function public.'+x+' returns integer language sql as $$select 0$$;').join('\n')}
  `);
  await db.exec(await readFile(new URL('../../staging/moderated_rooms.sql',import.meta.url),'utf8'));
  await db.exec(`insert into room_guard.moderators values ('${mod}');set role anon`);
  const as=id=>db.exec(`set role authenticated;set fixture.uid='${id}'`);
  const call=async(op,msg=null,content=null,r=room)=>(await db.query('select public.grace_participate($1,$2,$3,$4) as x',[op,r,msg,content])).rows[0].x;
  await assert.rejects(call('join'),/permission/);
  await as(a);
  for(const query of ['select * from grace_room_messages','insert into grace_room_messages default values','select * from grace_room_participants','select * from room_guard.posts','select public.join_grace_room(null)']) await assert.rejects(db.exec(query),/permission/);
  await assert.rejects(call('join',null,null,crypto.randomUUID()));
  await assert.rejects(call('feed'));
  const alias=await call('join');
  await call('leave');assert.equal(await call('join'),alias);
  await assert.rejects(call('send',null,'call me 123.456.7890'));
  await assert.rejects(call('send',null,'k i l l yourself'));
  await call('send',null,'Please pray for me.');
  await assert.rejects(call('send',null,'flood'));
  const post=(await call('feed'))[0];assert.ok(post.mine && post.pending);
  await as(b);await call('join');assert.deepEqual(await call('feed'),[]);
  await assert.rejects(call('approve',post.id));await assert.rejects(call('queue'));
  await as(mod);assert.equal((await call('queue')).length,1);await call('approve',post.id);
  await as(b);
  const publicFeed=await call('feed');
  assert.equal(publicFeed[0].alias,alias);assert.ok(!JSON.stringify(publicFeed).includes(a));
  await call('report',post.id,'Spam');await call('block',post.id);
  assert.deepEqual(await call('feed'),[]);await assert.rejects(call('locate',post.id));
  await call('send',null,'Praying.');
  await as(mod);const queue=await call('queue');assert.deepEqual(queue[0].reasons,['Spam']);
  await call('approve',queue[1].id);
  await as(a);assert.equal((await call('feed')).length,1);
  await as(c);await call('join');assert.equal((await call('feed')).length,2);
  await as(mod);await call('suspend',post.id);await as(a);await assert.rejects(call('join'));
  await as(c);assert.equal((await call('feed')).length,1);
 }finally{await db.close()}
});
