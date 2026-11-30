// After a deploy: each function answers, and refuses a call that has no
// user or no key.
//   pig-tip            no user: 401
//   suggestions        no user: 401
//   admin-suggestions  no key: 401 unauthorized, or 503 not_configured while
//                      the project's admin secrets aren't set (never open)
// With the deploy token (SUPABASE_DEPLOY_TOKEN), it also reads the bad-key
// count around that keyless call, counts only: a 401 must add exactly 1
// entry, a 503 none. No token or key is sent to the functions.
//
//   PROJECT_REF=… [SUPABASE_DEPLOY_TOKEN=…] deno run \
//     --allow-net --allow-env=PROJECT_REF,SUPABASE_DEPLOY_TOKEN supabase/scripts/smoke.ts

import { runSql } from "./sql.ts";

const ref = Deno.env.get("PROJECT_REF");
const token = Deno.env.get("SUPABASE_DEPLOY_TOKEN") ?? "";
if (!ref) {
  console.error("PROJECT_REF is needed");
  Deno.exit(2);
}

async function call(path: string): Promise<{ status: number; error: string }> {
  const res = await fetch(`https://${ref}.supabase.co/functions/v1/${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: "{}",
  });
  const text = await res.text();
  let error = "";
  try {
    const body = JSON.parse(text);
    if (typeof body?.error === "string" && /^[a-z_]{1,32}$/.test(body.error)) error = body.error;
  } catch {
    // Not JSON: no code to show.
  }
  return { status: res.status, error };
}

/** The bad-key entries made since [since] (the database's own time). */
async function badKeysSince(since: string): Promise<number> {
  const [r] = (await runSql(
    ref!,
    token,
    `select count(*)::integer as entries from public.admin_key_failures where at >= '${since}'::timestamptz`,
  )) as Array<Record<string, unknown>>;
  return Number(r?.entries);
}

let failed = false;
for (const path of ["pig-tip", "suggestions/list"]) {
  const r = await call(path);
  console.log(`${path} with no user: ${r.status}`);
  if (r.status !== 401) failed = true;
}

let since = "";
if (token) {
  const [r] = (await runSql(ref, token, "select now()::text as now")) as Array<{ now: string }>;
  since = /^[0-9 :.+-]{10,40}$/.test(r?.now ?? "") ? r.now : "";
  if (!since) failed = true;
}
const admin = await call("admin-suggestions");
console.log(`admin-suggestions with no key: ${admin.status} ${admin.error}`);
const refused = admin.status === 401 && admin.error === "unauthorized";
const unconfigured = admin.status === 503 && admin.error === "not_configured";
if (!refused && !unconfigured) failed = true;
if (since) {
  const added = await badKeysSince(since);
  const expected = refused ? 1 : 0;
  console.log(`bad-key entries added by that call: ${added} (${expected} expected)`);
  if (added !== expected) failed = true;
}
if (failed) Deno.exit(1);
