// The live check of what Auth keeps, on a deployed project: one anonymous
// sign-up (the publishable key) and, around it, counts only, never a value:
// Auth's sessions, those that keep an IP address (what the idle users'
// deletion takes away), and Auth's audit log rows in the database, which a
// sign-up must not add to ("Write audit logs to the database" off). Only
// what the sign-up changed is printed, never the project's totals: the
// job's log is public.
//
// 1. pig-tip must be there to forget the user: a call with no user must get
//    401 first, or no user is made.
// 2. The counts, the anonymous sign-up, the counts again.
// 3. Whatever happened after the sign-up: the user forgotten as the app does
//    it, with its own token (pig-tip's /forget, 204).
// 4. The daily jobs' runs so far, by status (counts only).
// 5. Prints what changed, the forget's status and the runs for the job's
//    log; then fails when the audit log grew or couldn't be counted, the
//    forget wasn't a 204, or a daily job's run failed.
//
//   SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… ANON_KEY=… deno run \
//     --allow-net --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF,ANON_KEY \
//     supabase/scripts/auth-check.ts

import { runSql } from "./sql.ts";

const token = Deno.env.get("SUPABASE_DEPLOY_TOKEN") ?? "";
const ref = Deno.env.get("PROJECT_REF") ?? "";
const anon = Deno.env.get("ANON_KEY") ?? "";
if (!token || !ref || !anon) {
  console.error("SUPABASE_DEPLOY_TOKEN, PROJECT_REF and ANON_KEY are needed");
  Deno.exit(2);
}
const base = `https://${ref}.supabase.co`;

/** Counts only, never a value: Auth's sessions, those that keep an IP
 * address, and Auth's audit log rows in the database. */
const authCounts = async () => {
  const [c] = (await runSql(
    ref,
    token,
    "select (select count(*) from auth.sessions) as sessions, " +
      "(select count(ip) from auth.sessions) as with_ip, " +
      "(select count(*) from auth.audit_log_entries) as audit",
  )) as Array<Record<string, unknown>>;
  return { sessions: Number(c?.sessions), withIp: Number(c?.with_ip), audit: Number(c?.audit) };
};
/** What changed between two counts, signed ("+1"), never the counts. */
const change = (from: number, to: number) =>
  Number.isNaN(from) || Number.isNaN(to) ? "uncounted" : `${to - from >= 0 ? "+" : ""}${to - from}`;
const messageOf = (error: unknown) => (error instanceof Error ? error.message : String(error));

// 1. Without pig-tip the user couldn't be forgotten, so none is made.
const probe = await fetch(`${base}/functions/v1/pig-tip`, {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: "{}",
});
await probe.body?.cancel();
if (probe.status !== 401) {
  console.error(`pig-tip with no user: ${probe.status}, not 401. Deploy it first; no user was made.`);
  Deno.exit(1);
}

const counts: string[] = [];
const failures: string[] = [];
/** The sign-up and Auth's audit log: "kept" (nothing added) once both
 * counts are read, else "grew" or "uncounted". Only "kept" passes. */
let audit: "kept" | "grew" | "uncounted" = "uncounted";
let access = "";
/** pig-tip/forget's status, or why there's none. */
let forgot = "not reached";
try {
  const auth0 = await authCounts();
  const signup = await fetch(`${base}/auth/v1/signup`, {
    method: "POST",
    headers: { apikey: anon, "Content-Type": "application/json" },
    body: "{}",
  });
  if (!signup.ok) {
    await signup.body?.cancel();
    throw new Error(`anonymous sign-in: HTTP ${signup.status}`);
  }
  access = String((await signup.json()).access_token ?? "");
  if (!access) throw new Error("anonymous sign-in: no access token");
  const auth1 = await authCounts();
  // Unreadable counts fail too: never "none added" unless counted.
  audit = Number.isNaN(auth0.audit) || Number.isNaN(auth1.audit)
    ? "uncounted"
    : auth1.audit > auth0.audit
    ? "grew"
    : "kept";
  const auditSaid = audit === "kept"
    ? "none added, as it should be"
    : audit === "grew"
    ? 'grew: "Write audit logs to the database" is on'
    : "couldn't be counted";
  counts.push(
    `- Auth sessions: ${change(auth0.sessions, auth1.sessions)}; keeping an IP address: ` +
      `${change(auth0.withIp, auth1.withIp)} (what the idle users' deletion takes away; ` +
      "anyone else's sign-in at the same moment counts too).",
    `- Auth audit log rows in the database: ${change(auth0.audit, auth1.audit)} (${auditSaid}).`,
  );
} catch (error) {
  failures.push(`The check stopped: ${messageOf(error)}.`);
} finally {
  // Whatever happened above, once there's a user.
  if (access) {
    try {
      const forget = await fetch(`${base}/functions/v1/pig-tip/forget`, {
        method: "POST",
        headers: { apikey: anon, Authorization: `Bearer ${access}` },
      });
      await forget.body?.cancel();
      forgot = String(forget.status);
    } catch (error) {
      forgot = `no answer (${messageOf(error)})`;
    }
  }
}

// 4. The daily jobs' runs so far, by status: counts only. None yet is fine
// right after a deploy; a failed one isn't.
let jobs = "not read";
try {
  const runs = (await runSql(
    ref,
    token,
    "select j.jobname, d.status, count(*) as runs from cron.job_run_details d " +
      "join cron.job j using (jobid) where j.jobname in ('pig-tips-clean-up', 'pig-tips-forget-idle', 'admin-key-failures-sweep') " +
      "group by j.jobname, d.status order by 1, 2",
  )) as Array<Record<string, unknown>>;
  jobs = runs.map((r) => `${r.jobname} ${r.status} ${Number(r.runs)}`).join("; ") || "none yet";
  const failed = runs.filter((r) => r.status === "failed").reduce((n, r) => n + Number(r.runs), 0);
  if (failed > 0) {
    failures.push(`${failed} of the daily jobs' runs failed: their details are in cron.job_run_details.`);
  }
} catch (error) {
  failures.push(`The daily jobs' runs couldn't be read: ${messageOf(error)}.`);
}

if (audit === "grew") {
  failures.push(
    "Auth's audit log in the database grew with the anonymous sign-up. Turn off " +
      '"Write audit logs to the database" in the project\'s Auth settings.',
  );
}
if (audit === "uncounted") {
  failures.push("Auth's audit log couldn't be counted around the sign-up, so the check proves nothing.");
}
if (access && forgot !== "204") {
  failures.push(
    `pig-tip's forget answered ${forgot}, not 204: the check's anonymous user stays ` +
      "until the idle users' deletion (30 days without tips).",
  );
}

console.log("# Prod check (what changed, in counts only; never a value)\n");
console.log(counts.join("\n") || "- The counts weren't reached.");
console.log(`- The check's user forgotten (pig-tip/forget): ${forgot} (204 expected).`);
console.log(`- The daily jobs' runs: ${jobs}.`);
if (failures.length > 0) {
  console.log(`\nSTOP:\n${failures.map((f) => `- ${f}`).join("\n")}`);
  Deno.exit(1);
}
console.log("\nAll held.");
