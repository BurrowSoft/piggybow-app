// The tester's suggestions tools on piggybow-staging: what a device check
// needs from the server, without the tester ever holding a key or reading a
// row. Test data only, on staging only. Its log holds counts, statuses and
// the switches, never a suggestion, a reply, a key or an id.
//
//   counts  the test ID's suggestions now (all, unread, read, replied, a
//           reply not yet seen), its sends today and in 30 days, those
//           deleted (sent minus still there: deleting never frees a slot),
//           and whether the ID still exists. Then the switches.
//   reply   a made-up reply to the test ID's newest suggestion without one,
//           through admin-suggestions with staging's admin key.
//   on      suggestions on, with the default limits (3 a person, 500 a day).
//   off     suggestions off: every send is refused with 'off'.
//   cap     the day's cap at 0: every send is refused with 'cap'.
//
// counts and reply need ANON_ID: an anonymous user's id (the app's
// suggestions ID), lowercase. Any other user is refused, before anything
// else is read.
//
//   WHAT=… [ANON_ID=…] SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… [ADMIN_KEY=…] \
//   deno run --allow-net=api.supabase.com,<ref>.supabase.co \
//     --allow-env=WHAT,ANON_ID,SUPABASE_DEPLOY_TOKEN,PROJECT_REF,ADMIN_KEY \
//     supabase/scripts/suggestions-tester.ts

import { runSql } from "./sql.ts";

export const WHATS = ["counts", "reply", "on", "off", "cap"] as const;
export type What = (typeof WHATS)[number];

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

/** Made up, for a test. */
export const REPLY = "A made-up reply, for a test.";

/** [what] and [anonId] checked: the tool and its ID, or why not. The ID is
 * put in SQL, so only a lowercase UUID ever passes. */
export function parseInputs(
  what: string,
  anonId: string,
): { what: What; anonId: string | null } | { error: string } {
  if (!(WHATS as readonly string[]).includes(what)) return { error: `WHAT is one of ${WHATS.join(", ")}` };
  const needsId = what === "counts" || what === "reply";
  if (!needsId) return anonId === "" ? { what: what as What, anonId: null } : { error: `${what} takes no ANON_ID` };
  if (!UUID.test(anonId)) return { error: `${what} needs ANON_ID, a lowercase UUID` };
  return { what: what as What, anonId };
}

/** The one update each switch makes. */
export const SWITCHES: Record<"on" | "off" | "cap", string> = {
  on: "update public.suggestion_settings set enabled = true, per_person_daily = 3, daily_cap = 500, " +
    "updated_at = now() where id = 1",
  off: "update public.suggestion_settings set enabled = false, updated_at = now() where id = 1",
  cap: "update public.suggestion_settings set daily_cap = 0, updated_at = now() where id = 1",
};

export const SETTINGS_SQL =
  "select enabled, per_person_daily, daily_cap from public.suggestion_settings where id = 1";

/** The ID: 0 rows when it's gone, else whether it's anonymous. */
export const userSql = (uid: string) => `select is_anonymous from auth.users where id = '${uid}'`;

/** Counts only, for [uid]. Days are UTC days. */
export const countsSql = (uid: string) =>
  `select ` +
  `(select count(*) from auth.users where id = '${uid}')::integer as id_exists, ` +
  `(select count(*) from public.suggestions where user_id = '${uid}')::integer as suggestions, ` +
  `(select count(*) from public.suggestions where user_id = '${uid}' and status = 'unread')::integer as unread, ` +
  `(select count(*) from public.suggestions where user_id = '${uid}' and status = 'read')::integer as read, ` +
  `(select count(*) from public.suggestions where user_id = '${uid}' and status = 'replied')::integer as replied, ` +
  `(select count(*) from public.suggestions where user_id = '${uid}' and reply is not null ` +
  `and reply_seen_at is null)::integer as reply_not_seen, ` +
  `(select coalesce(sum(count), 0) from public.suggestion_usage where user_id = '${uid}' ` +
  `and day = (now() at time zone 'utc')::date)::integer as sent_today, ` +
  `(select coalesce(sum(count), 0) from public.suggestion_usage where user_id = '${uid}')::integer as sent_30_days`;

/** The newest suggestion of [uid] without a reply: its id is used, never
 * printed. */
export const newestUnrepliedSql = (uid: string) =>
  `select id from public.suggestions where user_id = '${uid}' and reply is null ` +
  `order by created_at desc, id desc limit 1`;

const COUNT_NAMES = [
  "id_exists",
  "suggestions",
  "unread",
  "read",
  "replied",
  "reply_not_seen",
  "sent_today",
  "sent_30_days",
] as const;

/** The counts as a table, with the deleted ones worked out; null unless
 * [row] holds exactly the counts, each a whole number. */
export function countsTable(row: unknown): string | null {
  if (typeof row !== "object" || row === null) return null;
  const r = row as Record<string, unknown>;
  if (Object.keys(r).sort().join() !== [...COUNT_NAMES].sort().join()) return null;
  if (!COUNT_NAMES.every((k) => Number.isInteger(r[k]) && (r[k] as number) >= 0)) return null;
  const n = r as Record<(typeof COUNT_NAMES)[number], number>;
  const lines = [
    "| Count | Now |",
    "|---|---|",
    `| the ID exists | ${n.id_exists === 1 ? "yes" : "no"} |`,
    `| suggestions | ${n.suggestions} |`,
    `| unread | ${n.unread} |`,
    `| read | ${n.read} |`,
    `| replied | ${n.replied} |`,
    `| a reply not yet seen | ${n.reply_not_seen} |`,
    `| sent today (UTC) | ${n.sent_today} |`,
    `| sent in 30 days | ${n.sent_30_days} |`,
    `| deleted (sent in 30 days, minus those still there) | ${Math.max(0, n.sent_30_days - n.suggestions)} |`,
  ];
  return lines.join("\n");
}

/** The switches as one line; null unless [row] is exactly them. */
export function settingsLine(row: unknown): string | null {
  if (typeof row !== "object" || row === null) return null;
  const r = row as Record<string, unknown>;
  if (Object.keys(r).sort().join() !== "daily_cap,enabled,per_person_daily") return null;
  if (typeof r.enabled !== "boolean" || !Number.isInteger(r.per_person_daily) || !Number.isInteger(r.daily_cap)) {
    return null;
  }
  return `Suggestions ${r.enabled ? "on" : "off"}, ${r.per_person_daily} a person a day, ${r.daily_cap} a day in all.`;
}

if (import.meta.main) {
  const env = (k: string) => Deno.env.get(k) ?? "";
  const token = env("SUPABASE_DEPLOY_TOKEN");
  const ref = env("PROJECT_REF");
  const adminKey = env("ADMIN_KEY");
  const parsed = parseInputs(env("WHAT"), env("ANON_ID"));
  if ("error" in parsed) {
    console.error(parsed.error);
    Deno.exit(2);
  }
  if (!token || !ref || (parsed.what === "reply" && adminKey.length < 32)) {
    console.error("SUPABASE_DEPLOY_TOKEN, PROJECT_REF and, for reply, ADMIN_KEY (32+ characters) are needed");
    Deno.exit(2);
  }
  const sql = async (q: string) => (await runSql(ref, token, q)) as Array<Record<string, unknown>>;
  const uid = parsed.anonId;
  try {
    if (uid !== null) {
      const user = await sql(userSql(uid));
      if (user.length === 1 && user[0].is_anonymous !== true) {
        console.error("That ID isn't an anonymous user's: nothing was read or changed.");
        Deno.exit(3);
      }
    }
    switch (parsed.what) {
      case "counts": {
        const table = countsTable((await sql(countsSql(uid!)))[0]);
        if (table === null) throw new Error("the counts came back in another shape");
        console.log(`# The test ID's suggestions\n\n${table}\n`);
        break;
      }
      case "reply": {
        const [row] = await sql(newestUnrepliedSql(uid!));
        const id = String(row?.id ?? "");
        if (!UUID.test(id)) {
          console.error("The test ID has no suggestion without a reply: nothing was sent.");
          Deno.exit(4);
        }
        const res = await fetch(`https://${ref}.supabase.co/functions/v1/admin-suggestions`, {
          method: "POST",
          headers: { "x-admin-key": adminKey, "Content-Type": "application/json" },
          body: JSON.stringify({ action: "reply", id, body: REPLY }),
        });
        const body = await res.json().catch(() => null);
        const ok = res.status === 200 && body?.ok === true;
        console.log(`The reply to the newest suggestion without one: HTTP ${res.status}, ${ok ? "ok" : "NOT ok"}.\n`);
        if (!ok) Deno.exit(1);
        break;
      }
      default:
        await sql(SWITCHES[parsed.what]);
        console.log(`Switched: ${parsed.what}.\n`);
    }
    const line = settingsLine((await sql(SETTINGS_SQL))[0]);
    console.log(line ?? "The switches came back in another shape.");
  } catch (error) {
    console.error(`Stopped: ${error instanceof Error ? error.name : "error"}`);
    Deno.exit(1);
  }
}
