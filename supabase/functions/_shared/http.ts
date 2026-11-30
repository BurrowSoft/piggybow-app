// What the suggestions and admin-suggestions functions share: JSON answers,
// a body read with a size cap, a log-safe reason for an error, UTC times
// with 6 fractional digits, and lengths in characters as Postgres counts
// them. No package, no network: the tests run it as is.

export function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

export function empty(status: number): Response {
  return new Response(null, { status });
}

/** The request's JSON body, or undefined when it isn't JSON or is longer
 * than [maxBytes]. */
export async function bodyOf(req: Request, maxBytes: number): Promise<unknown> {
  const said = Number(req.headers.get("Content-Length") ?? "0");
  if (Number.isFinite(said) && said > maxBytes) return undefined;
  let bytes: Uint8Array;
  try {
    bytes = new Uint8Array(await req.arrayBuffer());
  } catch {
    return undefined;
  }
  if (bytes.byteLength > maxBytes) return undefined;
  try {
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch {
    return undefined;
  }
}

/** A plain object whose keys are all in [allowed], else null. */
export function objectWith(body: unknown, allowed: readonly string[]): Record<string, unknown> | null {
  if (typeof body !== "object" || body === null || Array.isArray(body)) return null;
  return Object.keys(body).every((k) => allowed.includes(k)) ? body as Record<string, unknown> : null;
}

/** Why something failed, for the log: the error's name and, when it has a
 * short code (Postgres' 42501, PostgREST's PGRST301…), that code. Never its
 * message, which can quote data. */
export function whyOf(error: unknown): string {
  const name = error instanceof Error ? error.name : "error";
  const code = typeof error === "object" && error !== null ? (error as { code?: unknown }).code : undefined;
  return typeof code === "string" && /^[A-Za-z0-9_]{1,16}$/.test(code) ? `${name}:${code}` : name;
}

/** Characters as Postgres' char_length and JSON Schema's maxLength count
 * them (code points), not UTF-16 units. */
export function chars(s: string): number {
  let n = 0;
  for (const _ of s) n++;
  return n;
}

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

/** A time as the contract writes it: UTC, exactly 6 fractional digits. */
export const UTC_MICROS = /^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})\.([0-9]{6})Z$/;

/** True for a UTC_MICROS string that is a real time (no 31 February). */
export function isUtcMicros(s: unknown): s is string {
  if (typeof s !== "string") return false;
  const m = UTC_MICROS.exec(s);
  if (!m) return false;
  const [y, mo, d, h, mi, se] = m.slice(1, 7).map(Number);
  const t = new Date(Date.UTC(y, mo - 1, d, h, mi, se));
  return t.getUTCFullYear() === y && t.getUTCMonth() === mo - 1 && t.getUTCDate() === d &&
    t.getUTCHours() === h && t.getUTCMinutes() === mi && t.getUTCSeconds() === se;
}

/** A timestamptz as the database's API gives it ("2026-11-27T10:30:00+00:00",
 * "…10:30:00.5+07:00", "…Z"), as the contract writes it: UTC, 6 fractional
 * digits, the stored microseconds kept as they are. Throws on anything else. */
export function utcMicros(s: unknown): string {
  const m = typeof s === "string"
    ? /^([0-9]{4})-([0-9]{2})-([0-9]{2})[T ]([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,6}))?(Z|[+-][0-9]{2}(?::?[0-9]{2})?)$/
      .exec(s)
    : null;
  if (!m) throw new TypeError("not a time");
  const [y, mo, d, h, mi, se] = m.slice(1, 7).map(Number);
  const fraction = (m[7] ?? "").padEnd(6, "0");
  const zone = m[8];
  let offsetMinutes = 0;
  if (zone !== "Z") {
    const sign = zone[0] === "-" ? -1 : 1;
    const digits = zone.slice(1).replace(":", "");
    offsetMinutes = sign * (Number(digits.slice(0, 2)) * 60 + Number(digits.slice(2, 4) || "0"));
  }
  const utc = new Date(Date.UTC(y, mo - 1, d, h, mi, se) - offsetMinutes * 60_000);
  if (Number.isNaN(utc.getTime())) throw new TypeError("not a time");
  return `${utc.toISOString().slice(0, 19)}.${fraction}Z`;
}

/** Lowercase hex of [bytes]. */
export function hex(bytes: ArrayBuffer): string {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
