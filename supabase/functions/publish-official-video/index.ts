import {createClient} from "https://esm.sh/@supabase/supabase-js@2.45.4";
import {presignR2Url,r2ConfigFromEnv,reelObjectKeys} from "./r2.ts";
import {movieDuration} from "./movie.ts";

const author="a5d72a94-8123-45fd-a13d-162052ae16ba";
const headers={"Access-Control-Allow-Origin":"*",
  "Access-Control-Allow-Headers":"authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods":"POST, OPTIONS"};
const reply=(data:unknown,status=200)=>Response.json(data,{headers,status});
Deno.serve(async req=>{
  if(req.method==="OPTIONS") return new Response("ok",{headers});
  if(req.method!=="POST") return reply({error:"POST required"},405);
  const bearer=req.headers.get("authorization");
  if(!bearer) return reply({error:"Sign in again."},401);
  const url=Deno.env.get("SUPABASE_URL")!;
  const caller=createClient(url,Deno.env.get("SUPABASE_ANON_KEY")!,{global:{headers:{Authorization:bearer}}});
  const {data:studio,error}=await caller.rpc("gc_studio");
  if(error || !studio?.editor) return reply({error:"Super developer access required."},403);
  if(Number(req.headers.get("content-length"))>27*1024*1024) return reply({error:"Upload too large."},413);
  const form=await req.formData().catch(()=>null);
  if(!form) return reply({error:"Choose a video."},400);
  const target=String(form.get("target")), caption=String(form.get("caption")??"").trim();
  const category=String(form.get("category")), requestId=String(form.get("request"));
  const ratio=Number(form.get("ratio"));
  const video=form.get("video"), cover=form.get("poster");
  if(!["reels","feed","both"].includes(target) || !caption || caption.length>2200 ||
     !/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(requestId) ||
     !["testimony","worship","word","encouragement","bible_study","youth","church_moment","ministry","relationships","motivation","other"].includes(category) ||
     !Number.isFinite(ratio) || ratio<0.1 || ratio>10 ||
     !(video instanceof File) || video.type!=="video/mp4" || video.size>26214400 ||
     !(cover instanceof File) || cover.type!=="image/webp" || cover.size>512000 ||
     await cover.slice(8,12).text()!=="WEBP") return reply({error:"Check video, cover, destination and caption."},400);
  const previous=studio.items.find((i:{request_id:string})=>i.request_id===requestId);
  if(previous) return reply({id:previous.id});
  let duration;
  try { duration=movieDuration(await video.arrayBuffer()); }
  catch {return reply({error:"Choose a playable MP4 between 0.5 and 60 seconds."},400);}
  const service=createClient(url,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const id=crypto.randomUUID(), keys=reelObjectKeys(author,id);
  const bucket=service.storage.from("community_media");
  const paths:string[]=[], objects:string[]=[];
  let uncertain=false;
  try {
    for(const [key,file,name] of [[keys.poster,cover,"poster.webp"],[keys.video,video,"video.mp4"]] as const) {
      if(target!=="feed"){
        const put=await presignR2Url({config:r2ConfigFromEnv(),key,method:"PUT",expiresInSeconds:120,contentType:file.type});
        const res=await fetch(put,{method:"PUT",body:file,headers:{"Content-Type":file.type}});
        if(!res.ok) throw Error("R2");
        objects.push(key);
      }
      if(target!=="reels"){
        const path=author+"/official/"+id+"/"+name;
        const {error}=await bucket.upload(path,file,{contentType:file.type,upsert:false});
        if(error) throw Error("Storage");
        paths.push(path);
      }
    }
    uncertain=true;
    const result=await service.rpc("gc_publish_official",{p_editor:studio.editor,p_id:id,p_request:requestId,
      p_target:target,p_caption:caption,p_category:category,p_duration:duration,p_size:video.size,
      p_ratio:ratio,p_comments:form.get("comments")==="true"});
    if(!result.error && result.data===id) return reply({id});
    if(result.error?.code && /^[A-Z0-9]{5}$/.test(result.error.code)) uncertain=false;
    throw Error(result.error?.message==="Daily reel limit reached"?"limit":"publish");
  } catch(e) {
    if(!uncertain) await Promise.allSettled([
      ...(paths.length?[bucket.remove(paths)]:[]),
      ...objects.map(async key=>fetch(await presignR2Url({config:r2ConfigFromEnv(),method:"DELETE",key,expiresInSeconds:60}),{method:"DELETE"}))
    ]);
    return reply({error:e instanceof Error && e.message==="limit"?"Daily reel limit reached.":"Could not confirm publication. Refresh history before retrying."},503);
  }
});