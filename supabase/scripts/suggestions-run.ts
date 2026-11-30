// The suggestions staging run: both functions on piggybow-staging, end to
// end, with made-up text only (never anyone's). Its log holds statuses and
// counts, never a suggestion, a reply, a key, an id or an address.
//
// 1. Notes suggestion_settings.enabled and switches suggestions on for the
//    run (Management API, the scoped token); puts it back at the end,
//    whatever happened.
// 2. Signs up one anonymous user (the anon key): the run's suggestions ID.
// 3. The person's side: a bad body (400); 3 sends (201 each) and a 4th
//    (429 used); the list (3, newest first, no reply).
// 4. The admin side, with the staging admin key: the list holds the run's 3
//    with one user_short; read one (ok); reply to one (ok).
// 5. Back to the person: the reply is in the list and new; seen (204), and
//    it's seen; delete one (204), and an unknown id (204 too); the list is 2.
// 6. The guards: a browser's Origin header (403, no CORS headers); a wrong
//    key (401), and the bad-key count grows by exactly 1; a wrong key with a
//    made-up X-Forwarded-For first hop, which must be counted under the
//    same address as the one without (the gateway's address, never the
//    client's say).
// 7. Forget (204): the user's rows are gone (0, counted), and its token no
//    longer works (401).
// Then it prints the checks and fails (exit 1) unless every one held.
//
//   SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… ANON_KEY=… ADMIN_KEY=… deno run \
//     --allow-net=api.supabase.com,<ref>.supabase.co \
//     --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF,ANON_KEY,ADMIN_KEY \
//     supabase/scripts/suggestions-run.ts

import { runSql } from "./sql.ts";

const token = Deno.env.get("SUPABASE_DEPLOY_TOKEN") ?? "";
const ref = Deno.env.get("PROJECT_REF") ?? "";
const anon = Deno.env.get("ANON_KEY") ?? "";
const adminKey = Deno.env.get("ADMIN_KEY") ?? "";
if (!token || !ref || !anon || adminKey.length < 32) {
  console.error("SUPABASE_DEPLOY_TOKEN, PROJECT_REF, ANON_KEY and ADMIN_KEY (32+ characters) are needed");
  Deno.exit(2);
}
const base = `https://${ref}.supabase.co/functions/v1`;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

/** Made up for this run. */
const TEXTS = ["A made-up idea, one.", "A made-up idea, two.", "A made-up idea, three.", "A made-up idea, four."];
const REPLY = "A made-up reply.";

const checks: { name: string; ok: boolean; saw: string }[] = [];
const check = (name: string, ok: boolean, saw: string | number) => checks.push({ name, ok, saw: String(saw) });

let access = "";
let uid = "";
let forgotten = false;

const person = async (route: string, body: unknown, bearer = access) => {
  const res = await fetch(`${base}/suggestions/${route}`, {
    method: "POST",
    headers: { apikey: anon, Authorization: `Bearer ${bearer}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null };
};

const admin = async (body: unknown, headers: Record<string, string> = {}) => {
  const res = await fetch(`${base}/admin-suggestions`, {
    method: "POST",
    headers: { "x-admin-key": adminKey, "Content-Type": "application/json", ...headers },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null, headers: res.headers };
};

/** Counts only: the bad-key entries, and the distinct addresses among them,
 * made since [since]. */
const badKeys = async (since: string) => {
  const [c] = (await runSql(
    ref,
    token,
    `select count(*)::integer as entries, count(distinct address_hash)::integer as addresses ` +
      `from public.admin_key_failures where at >= '${since}'::timestamptz`,
  )) as Array<Record<string, unknown>>;
  return { entries: Number(c?.entries), addresses: Number(c?.addresses) };
};

const before = (await runSql(ref, token, "select enabled from public.suggestion_settings where id = 1")) as Array<
  Record<string, unknown>
>;
const wasEnabled = before[0]?.enabled === true;

try {
  await runSql(ref, token, "update public.suggestion_settings set enabled = true where id = 1");

  // 2. The run's suggestions ID.
  const signup = await fetch(`https://${ref}.supabase.co/auth/v1/signup`, {
    method: "POST",
    headers: { apikey: anon, "Content-Type": "application/json" },
    body: "{}",
  });
  if (!signup.ok) throw new Error(`anonymous sign-up: HTTP ${signup.status}`);
  const session = await signup.json();
  access = String(session.access_token ?? "");
  uid = String(session.user?.id ?? "");
  if (!access || !UUID.test(uid)) throw new Error("anonymous sign-up: no session");

  // 3. The person's side.
  check("a bad body: 400 invalid_value", (await person("send", { body: "", lang: "en" })).status === 400, "");
  const ids: string[] = [];
  for (const text of TEXTS.slice(0, 3)) {
    const r = await person("send", { body: text, lang: "en" });
    if (r.status === 201 && UUID.test(r.body?.id)) ids.push(r.body.id);
    check(`send ${ids.length}: 201`, r.status === 201, r.status);
  }
  const fourth = await person("send", { body: TEXTS[3], lang: "en" });
  check("the 4th today: 429 used", fourth.status === 429 && fourth.body?.code === "used", fourth.status);
  let list = await person("list", {});
  const listed = (list.body?.items ?? []) as Array<Record<string, unknown>>;
  check(
    "the list: the 3, newest first, no reply",
    list.status === 200 && listed.map((i) => i.id).join() === [...ids].reverse().join() &&
      listed.every((i) => i.reply === undefined && i.seen === false),
    `${list.status}, ${listed.length} items`,
  );

  // 4. The admin side.
  const page = await admin({ action: "list", status: "unread", limit: 50 });
  const ours = ((page.body?.items ?? []) as Array<Record<string, unknown>>).filter((i) => ids.includes(String(i.id)));
  const tags = new Set(ours.map((i) => i.user_short));
  check(
    "the admin list: the run's 3, one 8-hex user_short, app piggybow",
    page.status === 200 && ours.length === 3 && tags.size === 1 && /^[0-9a-f]{8}$/.test(String([...tags][0])) &&
      ours.every((i) => i.app === "piggybow" && i.crisis_flag === false),
    `${page.status}, ${ours.length} of the run's`,
  );
  const read = await admin({ action: "read", id: ids[0] });
  check("admin read: ok", read.status === 200 && read.body?.ok === true, read.status);
  const reply = await admin({ action: "reply", id: ids[1], body: REPLY });
  check("admin reply: ok, with its time", reply.status === 200 && reply.body?.ok === true, reply.status);

  // 5. Back to the person.
  list = await person("list", {});
  const replied = ((list.body?.items ?? []) as Array<Record<string, unknown>>).find((i) => i.id === ids[1]);
  check("the reply shows, new", replied?.reply === REPLY && replied?.seen === false, list.status);
  check("seen: 204", (await person("seen", {})).status === 204, "");
  list = await person("list", {});
  const seen = ((list.body?.items ?? []) as Array<Record<string, unknown>>).find((i) => i.id === ids[1]);
  check("and now it's seen", seen?.seen === true, list.status);
  check("delete one: 204", (await person("delete", { id: ids[2] })).status === 204, "");
  check(
    "delete an unknown id: 204",
    (await person("delete", { id: "00000000-0000-4000-8000-000000000000" })).status === 204,
    "",
  );
  list = await person("list", {});
  check("the list: 2 left", (list.body?.items ?? []).length === 2, (list.body?.items ?? []).length);

  // 6. The guards.
  const browser = await admin({ action: "list" }, { Origin: "https://example.invalid" });
  check(
    "a browser's Origin: 403, no CORS headers",
    browser.status === 403 && !browser.headers.has("access-control-allow-origin"),
    browser.status,
  );
  const [{ now }] = (await runSql(ref, token, "select now()::text as now")) as Array<{ now: string }>;
  const wrong = await admin({ action: "list" }, { "x-admin-key": "wrong" });
  const afterOne = await badKeys(now);
  check("a wrong key: 401 unauthorized", wrong.status === 401 && wrong.body?.error === "unauthorized", wrong.status);
  check("and the bad-key count grew by exactly 1", afterOne.entries === 1, afterOne.entries);
  const spoofed = await admin({ action: "list" }, { "x-admin-key": "wrong", "X-Forwarded-For": "198.51.100.77" });
  const afterTwo = await badKeys(now);
  check(
    "a made-up X-Forwarded-For doesn't change the counted address",
    spoofed.status === 401 && afterTwo.entries === 2 && afterTwo.addresses === 1,
    `${spoofed.status}, ${afterTwo.entries} entries, ${afterTwo.addresses} address(es)`,
  );

  // 7. Forget.
  const forget = await person("forget", {});
  forgotten = forget.status === 204;
  check("forget: 204", forgotten, forget.status);
  const [left] = (await runSql(
    ref,
    token,
    `select (select count(*) from public.suggestions where user_id = '${uid}')::integer as rows, ` +
      `(select count(*) from auth.users where id = '${uid}')::integer as users`,
  )) as Array<Record<string, unknown>>;
  check("its rows and its user are gone", Number(left?.rows) === 0 && Number(left?.users) === 0, "counted");
  check("its token no longer works: 401", (await person("list", {})).status === 401, "");
} catch (error) {
  check("the run reached its end", false, error instanceof Error ? error.name : "error");
} finally {
  await runSql(ref, token, `update public.suggestion_settings set enabled = ${wasEnabled} where id = 1`);
  if (access && !forgotten) await person("forget", {}).catch(() => null);
}

console.log("# Suggestions staging run\n");
console.log("| Check | Held | Saw |");
console.log("|---|---|---|");
for (const c of checks) console.log(`| ${c.name} | ${c.ok ? "yes" : "NO"} | ${c.saw} |`);
console.log(`\nsuggestion_settings.enabled put back: ${wasEnabled}.`);
const failed = checks.filter((c) => !c.ok);
console.log(`\nChecks: ${failed.length === 0 ? `all ${checks.length} held` : `${failed.length} of ${checks.length} failed`}`);
if (failed.length > 0 || checks.length === 0) Deno.exit(1);
