// The admin-suggestions Edge Function: handler.ts with the real things it
// talks to. Supabase sets SUPABASE_URL and the project's keys for every
// function. The project's own secrets, each 32+ bytes and different per
// project:
//   ADMIN_SUGGESTIONS_KEY        the admin site's key (x-admin-key)
//   ADMIN_SUGGESTIONS_KEY_NEXT   a second accepted value, during a rotation
//   USER_SHORT_KEY               the server secret behind user_short and the
//                                bad-key addresses' hashes
// None of them is ever logged. This function never calls the tips function or a model
// (never_ai_test.ts).

import { createClient } from "@supabase/supabase-js";
import { adminKeyFrom } from "../_shared/admin_key.ts";
import { hex } from "../_shared/http.ts";
import { type AdminRow, handle } from "./handler.ts";

const adminKey = adminKeyFrom(
  Deno.env.get("SUPABASE_SECRET_KEYS"),
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
);
const admin = adminKey === null ? null : createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  adminKey.key,
  { auth: { persistSession: false, autoRefreshToken: false } },
);

const encoder = new TextEncoder();
const bytes = (s: string) => encoder.encode(s).byteLength;

const main = Deno.env.get("ADMIN_SUGGESTIONS_KEY") ?? "";
const next = Deno.env.get("ADMIN_SUGGESTIONS_KEY_NEXT") ?? "";
const tagSecret = Deno.env.get("USER_SHORT_KEY") ?? "";
const keys = [main, ...(next !== "" ? [next] : [])];
const configured = admin !== null && bytes(main) >= 32 && (next === "" || bytes(next) >= 32) &&
  bytes(tagSecret) >= 32;

const sha256 = async (s: string) => new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(s)));
const keyDigests = await Promise.all(keys.map(sha256));
const tagKey = configured
  ? await crypto.subtle.importKey("raw", encoder.encode(tagSecret), { name: "HMAC", hash: "SHA-256" }, false, [
    "sign",
  ])
  : null;
const hmac = async (s: string) => hex(await crypto.subtle.sign("HMAC", tagKey!, encoder.encode(s)));

/** Equal digests, every byte compared, whatever differs first. */
function same(a: Uint8Array, b: Uint8Array): boolean {
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.min(a.length, b.length); i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

// At start, names only: which of the variables this function expects are
// set, which admin key it uses, and whether it's configured. Never a value.
console.log(JSON.stringify({
  start: "admin-suggestions",
  set: Object.fromEntries(
    [
      "SUPABASE_URL",
      "SUPABASE_SECRET_KEYS",
      "SUPABASE_SERVICE_ROLE_KEY",
      "ADMIN_SUGGESTIONS_KEY",
      "ADMIN_SUGGESTIONS_KEY_NEXT",
      "USER_SHORT_KEY",
    ].map((name) => [name, (Deno.env.get(name) ?? "") !== ""]),
  ),
  adminKey: adminKey?.from ?? "none",
  configured,
}));

Deno.serve((req) =>
  handle(req, {
    configured,
    async keyMatches(given) {
      const d = await sha256(given);
      // Every configured value, always: no early exit.
      let ok = false;
      for (const k of keyDigests) ok = same(d, k) || ok;
      return ok;
    },
    async badKey(h) {
      const { data, error } = await admin!.rpc("admin_bad_key", { h });
      if (error) throw error;
      if (data !== "limited" && data !== "counted") throw new Error("admin_bad_key: an unexpected answer");
      return data;
    },
    // The same secret as user_short, kept apart by a prefix no user id has.
    addressHash: (address) => hmac(`address:${address}`),
    userShort: async (userId) => (await hmac(userId)).slice(0, 8),
    async list(want, beforeAt, beforeId, lim) {
      const { data, error } = await admin!.rpc("admin_suggestions_list", {
        want,
        before_at: beforeAt,
        before_id: beforeId,
        lim,
      });
      if (error) throw error;
      return (data ?? []) as AdminRow[];
    },
    async markRead(sid) {
      const { data, error } = await admin!.rpc("admin_mark_read", { sid });
      if (error) throw error;
      return data === true;
    },
    async reply(sid, body) {
      const { data, error } = await admin!.rpc("admin_reply", { sid, reply: body });
      if (error) throw error;
      return typeof data === "string" ? data : null;
    },
    log: (line) => console.log(JSON.stringify(line)),
  })
);
