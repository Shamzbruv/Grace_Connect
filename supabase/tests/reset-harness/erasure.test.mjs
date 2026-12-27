import {PGlite} from '@electric-sql/pglite';
import {test} from 'node:test';
import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';
import {eraseRequest} from '../../functions/_shared/account_erasure.ts';

test('Synthetic account erasure handles failure, replay, JWT quarantine, authorship and other members',async()=>{
 const db=new PGlite();
 const [owner,other,request]=Array.from({length:3},()=>crypto.randomUUID());
 const path=owner+'/profile/profile.jpg';
 try{
 await db.exec(`
 create role anon;create role authenticated;create role service_role;
 create schema auth;create schema private;create schema room_guard;create schema storage;
 create function auth.role() returns text language sql as $$select 'service_role'::text$$;
 create table auth.users(id uuid primary key);
 create table auth.sessions(user_id uuid references auth.users on delete cascade);
 create table storage.objects(bucket_id text,name text,owner_id text);
 create table users(id uuid references auth.users on delete cascade,uid text,"accountState" text,"fcmToken" text);
 create table account_deletion_requests(id uuid,user_id uuid references auth.users on delete cascade,uid text,status text);
 create table announcements(author_id uuid not null references auth.users on delete cascade,author_name text,body text);
 create table community_posts(id int primary key,author_id uuid not null references auth.users on delete cascade,author_name text,author_photo text,content text,media_path text,media_url text,media_thumbnail_path text,media_thumbnail_url text,metadata jsonb,origin_church_id text,is_persistent boolean);
 create table community_comments(post int references community_posts on delete cascade,author_id uuid not null references auth.users on delete cascade,author_name text,author_photo text,content text);
 create table monthly_quiz_winners(member_id uuid not null references auth.users on delete cascade);
 create table notifications(actor_id uuid,actor_name text);
 create table direct_messages(sender_id text,text text,media_url text,media_path text,reply_context jsonb,shared_content jsonb);
 create table direct_conversations(last_sender_id text,last_message text);
 create table churches(owner_user_id uuid,"ownerUserId" text);
 create table church_registration_requests(requested_by_user_id uuid);
 create table reels(author_id text);
 create table prayer_requests("userId" text);
 create table push_device_registrations(user_id uuid);
 create table grace_room_messages(author_id text);
 create table grace_room_participants(user_id text);
 create table room_guard.posts(actor uuid);create table room_guard.aliases(actor uuid);
 create table room_guard.blocks(actor uuid,subject uuid);create table room_guard.moderators(actor uuid);
 insert into auth.users values('${owner}'),('${other}');
 insert into auth.sessions select id from auth.users;
 insert into users select id,id::text,'active','device' from auth.users;
 update users set "accountState"='deletion_requested' where id='${owner}';
 insert into account_deletion_requests values('${request}','${owner}','${owner}','pending');
 insert into churches values('${owner}',null);
 insert into push_device_registrations select id from auth.users;
 insert into announcements values('${owner}','Name','Church minutes');
 insert into community_posts(id,author_id,content) values(1,'${owner}','Personal');
 insert into community_comments(post,author_id,content) values(1,'${other}','Another reply');
 insert into storage.objects values('avatars','${path}','${owner}'),('avatars','${other}/cover/pic.jpg','${other}');
 `);
 await db.exec(await readFile(new URL('../../staging/account_erasure.sql',import.meta.url),'utf8'));
 const scalar=async(s,params=[])=>Object.values((await db.query(s,params)).rows[0])[0];
 let failed=false;
 const port={
  step:async(id,op)=>scalar('select public.erase_step($1,$2)',[id,op]),
  quarantine:async uid=>{assert.equal(uid,owner);await db.query('delete from auth.sessions where user_id=$1',[uid]);},
  remove:async (bucket,name)=>{assert.equal(name,path);assert.equal(bucket,'avatars');
   if(!failed){failed=true;throw Error('Storage offline')}
   await db.query('delete from storage.objects where name=$1 and owner_id=$2',[name,owner]);},
  deleteAuth:async uid=>{assert.equal(uid,owner);await db.query('delete from auth.users where id=$1',[uid]);}
 };
 await db.exec('set role authenticated');
 await assert.rejects(eraseRequest(request,port),/permission/);
 await db.exec('reset role');
 await assert.rejects(eraseRequest(other,port));
 await assert.rejects(eraseRequest(request,port),/Ownership/);
 await db.exec(`update churches set owner_user_id='${other}'`);
 await assert.rejects(eraseRequest(request,{...port,step:async()=>({actor:owner,phase:'waiting',ready:true,media:[{bucket:'avatars',path:other+'/cover/pic.jpg'}]})}),/ownership/);
 assert.equal(await eraseRequest(request,port),'waiting');
 assert.equal(await scalar('select user_id from push_device_registrations'),other);
 assert.equal(await scalar('select user_id from auth.sessions'),other);
 assert.equal(await eraseRequest(request,port),'waiting');
 await db.exec("update private.erasure_jobs set after_at=now()-interval '1 second'");
 await assert.rejects(eraseRequest(request,port),/Storage offline/);
 assert.equal(await scalar('select count(*)::int from auth.users'),2);
 assert.equal(await eraseRequest(request,port),'complete');
 assert.equal(await eraseRequest(request,port),'complete');
 for(const sql of ['select id from auth.users','select id from users','select owner_id from storage.objects','select owner_user_id from churches'])assert.equal(await scalar(sql),other);
 assert.equal(await scalar('select body from announcements'),'Church minutes');
 assert.equal(await scalar('select author_id from announcements'),null);
 assert.equal(await scalar('select content from community_posts'),'[deleted]');
 assert.equal(await scalar('select content from community_comments'),'Another reply');
 assert.equal(await scalar('select actor from private.erasure_jobs'),null);
 }finally{await db.close()}
});
