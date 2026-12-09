// The pig-tip function's own log lines on a project, checked for problems
// only: whether any call answered 5xx, whether any was refused for its
// region, and which other known whys appeared. Never a volume: the run log
// is public, so no count, no total and no 200 figure is ever printed, only
// "0" or "1+" and the names of whys from a closed list ("other" for any
// other). It fails when a 5xx or a region refusal appeared (exit 1), and
// a window with no lines at all is inconclusive (exit 3), never held: a
// filter that matched nothing would look the same.
//
// Read-only, with the project's token: one call lists the project's
// functions to find pig-tip's id (exactly one, or it stops), then one call
// to the logs endpoint runs the fixed query below, which counts on the
// server, over pig-tip's console lines only (function_logs, its id): never
// the request logs, which hold addresses and user agents. A refused call
// stops with its status and, from a refusal's body, only the names in its
// missing_permissions list that fit a strict shape (failureLine): no
// message text, nothing else from the body.
//
//   SUPABASE_LOGS_TOKEN=… PROJECT_REF=… [SINCE=<ISO time>] [UNTIL=<ISO time>] \
//   [TIP_LANG=de] deno run --allow-net=api.supabase.com \
//     --allow-env=SUPABASE_LOGS_TOKEN,PROJECT_REF,SINCE,UNTIL,TIP_LANG \
//     supabase/scripts/logs-check.ts
//
// SINCE defaults to an hour before UNTIL, UNTIL to now; the window is at
// most 24 hours (the endpoint's own limit). TIP_LANG (one of the tip
// languages; empty or "all" for every line) reads only the lines that
// name that language. Only a tip's own lines name it, from the moment its
// request was read; these name none: a call turned away before that (401,
// 400, 405, or 503 for a missing key), a 503 from a failure (a database
// error, say), a report and a forget. So a check for one language goes
// with a run without TIP_LANG over the same window.

import { isTipLanguage } from "../functions/pig-tip/languages.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const HOUR = 60 * 60 * 1000;
export const MAX_WINDOW = 24 * HOUR;

/** The window to read, or why not. Both times must be ISO times with a
 * zone; SINCE before UNTIL, at most 24 hours apart, UNTIL not ahead of
 * [now] by more than 5 minutes. */
export function windowOf(
  since: string,
  until: string,
  now: Date,
): { start: string; end: string } | { error: string } {
  const iso = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:\d{2})$/;
  for (const [name, v] of [["SINCE", since], ["UNTIL", until]]) {
    if (v !== "" && !iso.test(v)) return { error: `${name} is an ISO time with its zone, such as 2026-12-01T02:27:00Z` };
  }
  const end = until === "" ? now : new Date(until);
  const start = since === "" ? new Date(end.getTime() - HOUR) : new Date(since);
  if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) return { error: "not a time" };
  if (start >= end) return { error: "SINCE comes before UNTIL" };
  if (end.getTime() - start.getTime() > MAX_WINDOW) return { error: "the window is at most 24 hours" };
  if (end.getTime() > now.getTime() + 5 * 60 * 1000) return { error: "UNTIL is not in the future" };
  return { start: start.toISOString(), end: end.toISOString() };
}

/** pig-tip's id among the project's [functions] (the functions list):
 * exactly one with the slug pig-tip, and a UUID, or null. */
export function pigTipId(functions: unknown): string | null {
  if (!Array.isArray(functions)) return null;
  const found = functions.filter((f) => typeof f === "object" && f !== null && (f as { slug?: unknown }).slug === "pig-tip");
  if (found.length !== 1) return null;
  const id = (found[0] as { id?: unknown }).id;
  return typeof id === "string" && UUID.test(id) ? id : null;
}

/** TIP_LANG as the check reads it: "" for every line (empty or "all",
 * the workflow's default), a tip language for that language's lines, or
 * null for anything else. */
export function languageOf(value: string): string | null {
  if (value === "" || value === "all") return "";
  return isTipLanguage(value) ? value : null;
}

/** The query, fixed: the only things put in it are [functionId], a checked
 * UUID, and [language] when given, one of the tip languages. It counts on
 * the server by status and why, over pig-tip's console lines that carry a
 * status (one per call), and with [language] only those that name it; it
 * returns those groups only. */
export function queryFor(functionId: string, language = ""): string {
  if (!UUID.test(functionId)) throw new Error("not a function id");
  if (language !== "" && !isTipLanguage(language)) throw new Error("not a tip language");
  return [
    "select JSONExtractInt(event_message, 'status') as status,",
    "JSONExtractString(event_message, 'why') as why,",
    "count() as calls",
    "from logs",
    "where source = 'function_logs'",
    `and log_attributes['function_id'] = '${functionId}'`,
    "and JSONHas(event_message, 'status')",
    ...(language === "" ? [] : [`and JSONExtractString(event_message, 'lang') = '${language}'`]),
    "group by status, why",
  ].join(" ");
}

/** The whys pig-tip logs that this check names: every literal in its code
 * (a test reads the function's files to keep this list whole). Anything
 * else is "other". */
export const KNOWN_WHYS: ReadonlySet<string> = new Set([
  // handler.ts
  "invalid_value",
  "off",
  "region",
  "bad_signature",
  "no_admin_key",
  "no_signing_key",
  // Take and Filed (handler.ts)
  "cap",
  "used",
  // model.ts
  "rate_limited",
  "network",
  "error",
  "no_text",
  "not_json",
  "no_tip",
  "stop_end_turn",
  "stop_max_tokens",
  "stop_stop_sequence",
  "stop_refusal",
  "stop_pause_turn",
  "stop_tool_use",
  "stop_none",
  // filter.ts, as filter_<why>
  "filter_empty",
  "filter_long",
  "filter_number",
  "filter_money",
  "filter_number_word",
  "filter_label",
  "filter_guilt",
  "filter_advice",
  "filter_language",
  "filter_elision",
  "filter_word",
]);

/** model.ts's api_<status>: a known why when the status is three digits. */
const API_WHY = /^api_(\d{3}|error)$/;

export const nameOf = (why: string): string => (KNOWN_WHYS.has(why) || API_WHY.test(why) ? why : "other");

/** [v] as a whole number: a number, or digits as ClickHouse quotes its
 * 64-bit integers in JSON; else null. */
function wholeNumber(v: unknown): number | null {
  if (typeof v === "number") return Number.isInteger(v) && v >= 0 ? v : null;
  return typeof v === "string" && /^\d{1,15}$/.test(v) ? Number(v) : null;
}

/** How a run ends: held (no 5xx, no region refusal), not held, or
 * inconclusive (no lines at all, which a filter matching nothing would
 * also give).
 */
export type Outcome = "held" | "not_held" | "inconclusive";

/** The exit code for each outcome. */
export const EXIT = { held: 0, notHeld: 1, inconclusive: 3 } as const;

/** The report from the endpoint's [rows]: problems as 0 / 1+, the other
 * whys seen by name, and its outcome. No rows at all is inconclusive.
 * Null when the rows aren't exactly {status, why, calls} groups, each
 * status a whole number and each count a whole number above 0: then
 * nothing is printed. */
export function reportOf(rows: unknown): { lines: string[]; outcome: Outcome } | null {
  if (!Array.isArray(rows)) return null;
  if (rows.length === 0) {
    return {
      outcome: "inconclusive",
      lines: ["- no pig-tip lines in the window: inconclusive (a quiet window, or the filter matches nothing)"],
    };
  }
  let fiveXx = false;
  let region = false;
  const seen = new Set<string>();
  for (const row of rows) {
    if (typeof row !== "object" || row === null) return null;
    const r = row as Record<string, unknown>;
    if (Object.keys(r).sort().join() !== "calls,status,why") return null;
    const status = wholeNumber(r.status);
    const calls = wholeNumber(r.calls);
    if (status === null || calls === null || calls < 1 || typeof r.why !== "string") return null;
    if (status >= 500 && status <= 599) fiveXx = true;
    if (status === 204 && r.why === "region") region = true;
    else if (r.why !== "") seen.add(nameOf(r.why));
  }
  const names = [...seen].sort();
  return {
    outcome: !fiveXx && !region ? "held" : "not_held",
    lines: [
      `- 5xx: ${fiveXx ? "1+" : "0"}`,
      `- 204 region: ${region ? "1+" : "0"}`,
      `- other whys seen: ${names.length === 0 ? "none" : names.join(", ")}`,
    ],
  };
}

/** A permission name as Supabase writes them: short, lower case, no spaces. */
const PERMISSION = /^[a-z0-9_:.-]{1,64}$/;

/** The one line printed for a refused call: its status, and from the body
 * only the names in missing_permissions that fit [PERMISSION], at most 10.
 * The run log is public, so a message, an org or project name, or anything
 * else in the body is never printed. */
export function failureLine(what: string, status: number, body: string): string {
  let names: string[] = [];
  try {
    const list = (JSON.parse(body) as { missing_permissions?: unknown } | null)?.missing_permissions;
    if (Array.isArray(list)) {
      names = list.filter((n): n is string => typeof n === "string" && PERMISSION.test(n)).slice(0, 10);
    }
  } catch {
    // Not JSON: the status alone.
  }
  return names.length === 0
    ? `${what}: HTTP ${status}`
    : `${what}: HTTP ${status}; missing permissions: ${names.join(", ")}`;
}

/** One read-only GET with the token: the JSON on a 2xx (null if it isn't
 * JSON), or the line to print when refused. */
export async function getJson(
  what: string,
  url: string,
  token: string,
  fetcher: typeof fetch = fetch,
): Promise<{ json: unknown } | { failure: string }> {
  const res = await fetcher(url, { headers: { Authorization: `Bearer ${token}` } });
  if (!res.ok) {
    const body = await res.text().catch(() => "");
    return { failure: failureLine(what, res.status, body) };
  }
  return { json: await res.json().catch(() => null) };
}

/** The line to stop on before any call, or null when both are set. The
 * prod environment has no logs token, on purpose: a Supabase access token
 * can't be made read-only, so one would be another full-power secret. An
 * unset secret reaches the step as an empty string, so the run says that
 * plainly instead of failing at auth. It names the settings, never their
 * values. */
export function missingSetting(token: string, ref: string): string | null {
  if (token.trim() === "") return "SUPABASE_PROD_LOGS_TOKEN is not set (by design); no logs read.";
  if (ref.trim() === "") return "PROJECT_REF is not set; no logs read.";
  return null;
}

if (import.meta.main) {
  const env = (k: string) => Deno.env.get(k) ?? "";
  const token = env("SUPABASE_LOGS_TOKEN");
  const ref = env("PROJECT_REF");
  const missing = missingSetting(token, ref);
  if (missing !== null) {
    console.error(missing);
    Deno.exit(2);
  }
  const window = windowOf(env("SINCE"), env("UNTIL"), new Date());
  if ("error" in window) {
    console.error(window.error);
    Deno.exit(2);
  }
  const language = languageOf(env("TIP_LANG"));
  if (language === null) {
    console.error('TIP_LANG is one of the tip languages (en, de, es, fr, pt), or empty or "all" for every line');
    Deno.exit(2);
  }
  const api = `https://api.supabase.com/v1/projects/${ref}`;
  const get = async (what: string, url: string) => {
    const got = await getJson(what, url, token);
    if ("failure" in got) {
      console.error(got.failure);
      Deno.exit(1);
    }
    return got.json;
  };
  const id = pigTipId(await get("the functions list", `${api}/functions`));
  if (id === null) {
    console.error("pig-tip's id: not exactly one function named pig-tip; nothing was read.");
    Deno.exit(1);
  }
  const params = new URLSearchParams({ sql: queryFor(id, language), iso_timestamp_start: window.start, iso_timestamp_end: window.end });
  const body = await get("the logs query", `${api}/analytics/endpoints/logs?${params}`);
  const report = reportOf((body as { result?: unknown } | null)?.result);
  if (report === null || (body as { error?: unknown } | null)?.error) {
    console.error("the logs query: an answer in another shape; nothing printed.");
    Deno.exit(1);
  }
  const only = language === "" ? "" : ` naming the language ${language} (a call turned away before its request was read, a failure, a report and a forget name none: read a run without it too)`;
  console.log(`pig-tip's own log lines${only}, ${window.start} to ${window.end}:`);
  for (const line of report.lines) console.log(line);
  const said = {
    held: "Held: no 5xx, no region refusal.",
    not_held: "NOT held: a 5xx or a region refusal appeared.",
    inconclusive: "Inconclusive: nothing to judge.",
  } as const;
  console.log(said[report.outcome]);
  if (report.outcome === "not_held") Deno.exit(EXIT.notHeld);
  if (report.outcome === "inconclusive") Deno.exit(EXIT.inconclusive);
}
