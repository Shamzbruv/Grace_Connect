// Invoke only on a local Supabase stack with synthetic users. No remote URL input.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import { eraseRequest } from "../functions/_shared/account_erasure.ts";
const api = createClient(
  "http://127.0.0.1:54321",
  Deno.env.get("LOCAL_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false, autoRefreshToken: false } },
);
const result = await eraseRequest(Deno.args[0], {
  async step(req, step) {
    const { data, error } = await api.rpc("erase_step", { req, step });
    if (error) throw Error("Database review required");
    return data;
  },
  async quarantine(uid) {
    const { error } = await api.auth.admin.updateUserById(uid, {
      ban_duration: "876000h",
    });
    if (error) throw Error("Could not quarantine");
  },
  async remove(bucket, path) {
    const { error } = await api.storage.from(bucket).remove([path]);
    if (error) throw Error("Storage review required");
  },
  async deleteAuth(uid) {
    const { error } = await api.auth.admin.deleteUser(uid);
    if (error && error.status !== 404) throw Error("Auth removal failed");
  },
});
console.log(result);
