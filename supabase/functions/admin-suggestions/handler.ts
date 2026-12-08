// The admin-suggestions function: the shared admin contract
// (supabase/contracts/admin-suggestions.json, v2.3), with everything it
// talks to passed in, so the tests need no network, no database and no key.
//
// One POST with an action (list, read, reply), from the admin site's server
// only. The checks, in the contract's order (transport.check_order):
//   403 forbidden        an Origin or a Sec-Fetch-Site header (browsers set
//                        them), whatever the method or key
//   503 not_configured   no key configured, or one shorter than 32 bytes
//   the key, first:      a correct one (either configured value, both always
//                        compared) is never counted or limited; a missing,
//                        empty or wrong one is 429 rate_limited when its
//                        address has 10 in 10 minutes, else 401 unauthorized,
//                        and counted
//   405, 400, 404        then the request itself
// No CORS headers, ever. Logs: the action, the status and a count or a
// code. Never a suggestion, a reply, a key or an address.

import { bodyOf, chars, json, objectWith, utcMicros, isUtcMicros, UUID, whyOf } from "../_shared/http.ts";

export const MAX_REQUEST_BYTES = 16 * 1024;
export const MAX_REPLY_CHARS = 2000;
export const STATUSES = ["unread", "read", "replied"] as const;

/** A row as admin_suggestions_list gives it. */
export type AdminRow = {
  suggestion_id: string;
  user_id: string;
  sent_at: string;
  lang: string;
  body: string;
  status: string;
  crisis_flag: boolean;
  reply: string | null;
  replied_at: string | null;
};

export type Deps = {
  /** The function's keys are usable: set, each configured value 32+ bytes
   * (and the server secret for tags and addresses too). */
  configured: boolean;
  /** True when [given] equals a configured key, in constant time, every
   * configured value compared. */
  keyMatches(given: string): Promise<boolean>;
  /** A bad key from the address hashed as [h] (addressHash): 'limited'
   * when it has 10 in 10 minutes, else 'counted'. */
  badKey(h: string): Promise<"limited" | "counted">;
  /** The keyed hash of a client address, 64 hex. */
  addressHash(address: string): Promise<string>;
  /** The person's short tag: the first 8 hex of HMAC-SHA256(USER_SHORT_KEY,
   * the user id). */
  userShort(userId: string): Promise<string>;
  list(want: string | null, beforeAt: string | null, beforeId: string | null, lim: number): Promise<AdminRow[]>;
  /** False when there's no such suggestion. */
  markRead(id: string): Promise<boolean>;
  /** The reply's time, or null when there's no such suggestion. */
  reply(id: string, body: string): Promise<string | null>;
  log(line: Record<string, unknown>): void;
};

type Log = (line: Record<string, unknown>) => void;

const error = (status: number, code: string) => json(status, { error: code });

/** The client's address as the Supabase Edge gateway sets it: the first hop
 * of X-Forwarded-For. */
export function clientAddress(req: Request): string {
  const first = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim();
  return first === "" ? "unknown" : first;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  let action = "none";
  const log: Log = (line) => deps.log({ action, ...line });
  try {
    if (req.headers.has("origin") || req.headers.has("sec-fetch-site")) {
      log({ status: 403 });
      return error(403, "forbidden");
    }
    if (!deps.configured) {
      log({ status: 503, why: "not_configured" });
      return error(503, "not_configured");
    }
    const given = req.headers.get("x-admin-key") ?? "";
    if (given === "" || !(await deps.keyMatches(given))) {
      const counted = await deps.badKey(await deps.addressHash(clientAddress(req)));
      if (counted === "limited") {
        log({ status: 429 });
        return error(429, "rate_limited");
      }
      log({ status: 401 });
      return error(401, "unauthorized");
    }
    if (req.method !== "POST") {
      log({ status: 405 });
      return error(405, "method_not_allowed");
    }
    const body = await bodyOf(req, MAX_REQUEST_BYTES);
    const asked = typeof body === "object" && body !== null && !Array.isArray(body)
      ? (body as Record<string, unknown>).action
      : undefined;
    if (asked === "list") {
      action = "list";
      return await list(body, deps, log);
    }
    if (asked === "read") {
      action = "read";
      return await read(body, deps, log);
    }
    if (asked === "reply") {
      action = "reply";
      return await reply(body, deps, log);
    }
    return invalid(log);
  } catch (e) {
    log({ status: 500, why: whyOf(e) });
    return error(500, "failed");
  }
}

function invalid(log: Log): Response {
  log({ status: 400, why: "invalid_value" });
  return error(400, "invalid_value");
}

async function list(body: unknown, deps: Deps, log: Log): Promise<Response> {
  const req = objectWith(body, ["action", "status", "before", "before_id", "limit"]);
  if (!req) return invalid(log);
  const { status, before, before_id: beforeId, limit } = req;
  if (status !== undefined && !(STATUSES as readonly unknown[]).includes(status)) return invalid(log);
  if (before !== undefined && !isUtcMicros(before)) return invalid(log);
  if (beforeId !== undefined && (typeof beforeId !== "string" || !UUID.test(beforeId))) return invalid(log);
  if (beforeId !== undefined && before === undefined) return invalid(log);
  if (limit !== undefined && !(Number.isInteger(limit) && (limit as number) >= 1 && (limit as number) <= 50)) {
    return invalid(log);
  }
  const lim = (limit as number | undefined) ?? 20;
  const want = (status as string | undefined) ?? null;
  // `before` alone: strictly before that time. The database's cursor is
  // (created_at, id) < (before, before_id); with the nil uuid as the id,
  // every item at exactly that time is left out (no gen_random_uuid() id
  // equals it or sorts under it).
  const rows = await deps.list(want, (before as string | undefined) ?? null,
    (beforeId as string | undefined) ?? (before !== undefined ? NIL_UUID : null), lim);
  const items = await Promise.all(rows.slice(0, lim).map((r) => item(r, deps)));
  let more = false;
  if (items.length === lim) {
    const last = items[items.length - 1];
    more = (await deps.list(want, last.created_at, last.id, 1)).length > 0;
  }
  log({ status: 200, count: items.length });
  if (!more) return json(200, { items });
  const last = items[items.length - 1];
  return json(200, { items, next: last.created_at, next_id: last.id });
}

/** The smallest uuid: with `before` alone, every item at exactly that time
 * has a larger id, so (created_at, id) < (before, nil) leaves them all out. */
export const NIL_UUID = "00000000-0000-0000-0000-000000000000";

async function item(r: AdminRow, deps: Deps) {
  const replied = r.status === "replied";
  if (replied && (r.reply === null || r.replied_at === null)) throw new Error("a replied row without its reply");
  return {
    id: r.suggestion_id,
    app: "piggybow",
    created_at: utcMicros(r.sent_at),
    user_short: await deps.userShort(r.user_id),
    lang: r.lang,
    body: r.body,
    status: r.status,
    crisis_flag: r.crisis_flag === true,
    ...(replied ? { reply_body: r.reply as string, replied_at: utcMicros(r.replied_at) } : {}),
  };
}

async function read(body: unknown, deps: Deps, log: Log): Promise<Response> {
  const req = objectWith(body, ["action", "id"]);
  if (!req || typeof req.id !== "string" || !UUID.test(req.id)) return invalid(log);
  if (!(await deps.markRead(req.id))) {
    log({ status: 404 });
    return error(404, "not_found");
  }
  log({ status: 200 });
  return json(200, { ok: true });
}

async function reply(body: unknown, deps: Deps, log: Log): Promise<Response> {
  const req = objectWith(body, ["action", "id", "body"]);
  if (!req || typeof req.id !== "string" || !UUID.test(req.id)) return invalid(log);
  const text = req.body;
  if (typeof text !== "string" || chars(text) < 1 || chars(text) > MAX_REPLY_CHARS || !/\S/.test(text)) {
    return invalid(log);
  }
  const at = await deps.reply(req.id, text);
  if (at === null) {
    log({ status: 404 });
    return error(404, "not_found");
  }
  log({ status: 200 });
  return json(200, { ok: true, replied_at: utcMicros(at) });
}
