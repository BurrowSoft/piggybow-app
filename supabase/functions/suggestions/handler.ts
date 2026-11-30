// The suggestions function's routes, with everything it talks to passed in,
// so the tests need no network, no database and no key.
//
//   POST /suggestions/send    {body, lang}: 201 {id, created_at}; 400
//                             invalid_value; 429 used (3 today) or cap (the
//                             day's for everyone); 503 off
//   POST /suggestions/list    200 {items: [{id, body, created_at, reply?,
//                             replied_at?, seen}]}, newest first, own only
//   POST /suggestions/seen    204: the person's replies are now seen
//   POST /suggestions/delete  {id}: 204, also for one that isn't there
//   POST /suggestions/forget  204: the suggestions ID goes, and with it every
//                             suggestion, reply and counter
//
// Anonymous users only (401 otherwise): the app's suggestions ID, never the
// tips ID. Days are UTC days. After a send, one email says a suggestion is
// waiting (never its text), within the day's email cap; an email failure
// never fails the send. Each request logs one line: the route, the status
// and why. Never a suggestion, a reply or the user's id.

import { bodyOf, chars, empty, json, objectWith, utcMicros, UUID, whyOf } from "../_shared/http.ts";

export const LANGS = ["en", "de", "pt", "es", "fr"] as const;
export const MAX_BODY_CHARS = 1000;
/** A send's JSON is at most 1,000 characters plus its keys; 16 KB is ample
 * even with every character escaped. */
export const MAX_REQUEST_BYTES = 16 * 1024;

export type Sent =
  | { outcome: "ok"; id: string; createdAt: string }
  | { outcome: "off" | "cap" | "used" };

/** A row as my_suggestions gives it. */
export type Row = {
  suggestion_id: string;
  body: string;
  sent_at: string;
  reply: string | null;
  replied_at: string | null;
  seen: boolean;
};

export type Deps = {
  /** Whether the function holds an admin key: without one nothing can be
   * checked or kept, and every route answers 503. */
  admin: boolean;
  /** The caller's id when it's a signed-in anonymous user, else null. */
  userId(authorization: string | null): Promise<string | null>;
  send(uid: string, today: string, body: string, lang: string): Promise<Sent>;
  list(uid: string): Promise<Row[]>;
  seen(uid: string): Promise<void>;
  remove(uid: string, id: string): Promise<void>;
  /** Deletes the anonymous user; their rows and counters go with them. */
  forget(uid: string): Promise<void>;
  /** A slot in the day's email cap: true, and counted, while there is one. */
  emailSlot(today: string): Promise<boolean>;
  /** Sends the fixed "a suggestion is waiting" email, linking to suggestion
   * [id]; null when there's no email key (then nothing is counted or sent). */
  email: ((id: string) => Promise<void>) | null;
  /** Today in UTC, YYYY-MM-DD. */
  today(): string;
  log(line: Record<string, unknown>): void;
};

type Log = (line: Record<string, unknown>) => void;

const ROUTES = ["send", "list", "seen", "delete", "forget"] as const;
type Route = typeof ROUTES[number];

function routeOf(path: string): Route | null {
  const last = path.replace(/\/+$/, "").split("/").pop() ?? "";
  return (ROUTES as readonly string[]).includes(last) ? last as Route : null;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  const route = routeOf(new URL(req.url).pathname);
  const log: Log = (line) => deps.log({ route: route ?? "unknown", ...line });

  if (req.method !== "POST") {
    log({ status: 405 });
    return empty(405);
  }
  if (route === null) {
    log({ status: 404 });
    return empty(404);
  }
  if (!deps.admin) {
    log({ status: 503, why: "no_admin_key" });
    return empty(503);
  }
  try {
    const uid = await deps.userId(req.headers.get("Authorization"));
    if (uid === null) {
      log({ status: 401 });
      return empty(401);
    }
    const body = await bodyOf(req, MAX_REQUEST_BYTES);
    switch (route) {
      case "send":
        return await send(body, uid, deps, log);
      case "list":
        return await list(body, uid, deps, log);
      case "seen":
        if (!objectWith(body, [])) return invalid(log);
        await deps.seen(uid);
        log({ status: 204 });
        return empty(204);
      case "delete": {
        const asked = objectWith(body, ["id"]);
        if (!asked || typeof asked.id !== "string" || !UUID.test(asked.id)) return invalid(log);
        await deps.remove(uid, asked.id);
        log({ status: 204 });
        return empty(204);
      }
      case "forget":
        if (!objectWith(body, [])) return invalid(log);
        await deps.forget(uid);
        log({ status: 204 });
        return empty(204);
    }
  } catch (error) {
    log({ status: 503, why: whyOf(error) });
    return empty(503);
  }
}

function invalid(log: Log): Response {
  log({ status: 400, why: "invalid_value" });
  return json(400, { code: "invalid_value" });
}

/** The text as kept: NFC, without the spaces around it; null when it's then
 * empty or longer than 1,000 characters. */
export function cleanBody(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const text = raw.normalize("NFC").trim();
  const n = chars(text);
  return n >= 1 && n <= MAX_BODY_CHARS ? text : null;
}

async function send(body: unknown, uid: string, deps: Deps, log: Log): Promise<Response> {
  const req = objectWith(body, ["body", "lang"]);
  const text = req ? cleanBody(req.body) : null;
  const lang = req?.lang;
  if (text === null || typeof lang !== "string" || !(LANGS as readonly string[]).includes(lang)) {
    return invalid(log);
  }
  const today = deps.today();
  const sent = await deps.send(uid, today, text, lang);
  if (sent.outcome === "off") {
    log({ status: 503, why: "off" });
    return json(503, { code: "off" });
  }
  if (sent.outcome !== "ok") {
    log({ status: 429, why: sent.outcome });
    return json(429, { code: sent.outcome });
  }
  const answer = json(201, { id: sent.id, created_at: utcMicros(sent.createdAt) });
  log({ status: 201, email: await notify(today, sent.id, deps) });
  return answer;
}

/** The email, after a kept suggestion: what happened, as a code for the
 * log. Never fails the send. */
async function notify(today: string, id: string, deps: Deps): Promise<string> {
  if (deps.email === null) return "no_email_key";
  try {
    if (!(await deps.emailSlot(today))) return "email_cap";
    await deps.email(id);
    return "sent";
  } catch (error) {
    return `failed:${whyOf(error)}`;
  }
}

async function list(body: unknown, uid: string, deps: Deps, log: Log): Promise<Response> {
  if (!objectWith(body, [])) return invalid(log);
  const rows = await deps.list(uid);
  const items = rows.map((r) => ({
    id: r.suggestion_id,
    body: r.body,
    created_at: utcMicros(r.sent_at),
    ...(r.reply !== null && r.replied_at !== null
      ? { reply: r.reply, replied_at: utcMicros(r.replied_at) }
      : {}),
    seen: r.seen === true,
  }));
  log({ status: 200, count: items.length });
  return json(200, { items });
}
