// Server-side only. Stop on ambiguous ownership, missing confirmations or API failures.
type Job = {
  phase: string;
  actor?: string;
  ready?: boolean;
  media?: { bucket: string; path: string }[];
};
type Backend = {
  step: (id: string, step: string) => Promise<Job>;
  quarantine: (uid: string) => Promise<void>;
  remove: (bucket: string, path: string) => Promise<void>;
  deleteAuth: (uid: string) => Promise<void>;
};
export async function eraseRequest(id: string, port: Backend) {
  const job = await port.step(id, "inspect");
  if (job.phase === "complete") return "complete";
  const uid = job.actor;
  if (!uid || !/^[0-9a-f-]{36}$/.test(uid) || !Array.isArray(job.media)) {
    throw Error("Invalid job");
  }
  for (const item of job.media) {
    if (
      item.bucket !== "avatars" || !item.path.startsWith(uid + "/") ||
      !/^(profile|cover)\/[a-zA-Z0-9_-]+\.(png|jpg|jpeg|webp)$/i.test(
        item.path.slice(uid.length + 1),
      )
    ) {
      throw Error("Media ownership review required");
    }
  }
  if (job.phase === "quarantine") {
    await port.quarantine(uid);
    await port.step(id, "quarantined");
    return "waiting";
  }
  if (job.phase === "waiting") {
    if (!job.ready) return "waiting";
    for (const item of job.media) await port.remove(item.bucket, item.path);
    const next = await port.step(id, "scrub");
    if (next.phase !== "auth" || next.actor !== uid) {
      throw Error("Unconfirmed scrub");
    }
  } else if (job.phase !== "auth" || job.media.length) {
    throw Error("Unsafe phase");
  }
  await port.deleteAuth(uid);
  if ((await port.step(id, "finish")).phase !== "complete") {
    throw Error("Unconfirmed erasure");
  }
  return "complete";
}
