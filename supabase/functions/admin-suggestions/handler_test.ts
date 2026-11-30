// The admin function against the shared contract: every exchange in its
// fixtures, through the handler with a database that holds its items, and
// each answer checked against the contract's schemas. Then the edges the
// fixtures don't spell out.

import { type AdminRow, type Deps, handle, NIL_UUID } from "./handler.ts";
import { problems } from "../_shared/json_schema.ts";
import { hex } from "../_shared/http.ts";
import { assert, assertEquals } from "../_shared/test_util.ts";

const CONTRACT = new URL("../../contracts/admin-suggestions.json", import.meta.url);
// The copy we keep is the one agreed, byte for byte (the Dart test pins it too).
const CONTRACT_SHA256 = "4859859005a94ff03b287238c0a706b681e999f5d9725409dcbc1d5cf1fe1506";
const CONTRACT_BYTES = 18866;

const bytes = await Deno.readFile(CONTRACT);
const contract = JSON.parse(new TextDecoder().decode(bytes));
const schemas = contract.schemas as Record<string, unknown>;
const defs = schemas.$defs as Record<string, Record<string, unknown>>;
const fixtureItems = contract.fixtures.items as Record<string, unknown>[];

const KEY = "k".repeat(48);

type Db = {
  rows: AdminRow[];
  bad: Map<string, number>;
  calls: string[];
};

/** A database holding the contract's items, in the form the database's API
 * gives them back: offsets, trailing zeros trimmed. */
function db(): Db {
  const trimmed = (t: string) => t.replace(/\.?0+Z$/, "Z").replace(/Z$/, "+00:00");
  return {
    rows: fixtureItems.map((i) => ({
      suggestion_id: i.id as string,
      user_id: `user-${i.user_short}`,
      sent_at: trimmed(i.created_at as string),
      lang: i.lang as string,
      body: i.body as string,
      status: i.status as string,
      crisis_flag: i.crisis_flag as boolean,
      reply: (i.reply_body as string | undefined) ?? null,
      replied_at: i.replied_at ? trimmed(i.replied_at as string) : null,
    })),
    bad: new Map(),
    calls: [],
  };
}

/** The contract's 6-digit UTC form of a time the fake holds. */
const micros = (t: string) => {
  const m = /^(.{19})(?:\.(\d+))?\+00:00$/.exec(t)!;
  return `${m[1]}.${(m[2] ?? "").padEnd(6, "0")}Z`;
};

function deps(state: Db, over: Partial<Deps> = {}): { deps: Deps; logs: Record<string, unknown>[] } {
  const logs: Record<string, unknown>[] = [];
  const d: Deps = {
    configured: true,
    keyMatches: (given) => Promise.resolve(given === KEY),
    badKey(h) {
      state.calls.push("badKey");
      const n = state.bad.get(h) ?? 0;
      if (n >= 10) return Promise.resolve<"limited" | "counted">("limited");
      state.bad.set(h, n + 1);
      return Promise.resolve<"limited" | "counted">("counted");
    },
    addressHash: async (a) =>
      hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`address:${a}`))),
    userShort: (u) => Promise.resolve(u.replace(/^user-/, "")),
    list(want, beforeAt, beforeId, lim) {
      state.calls.push("list");
      const key = (r: AdminRow) => [micros(r.sent_at), r.suggestion_id] as const;
      const rows = state.rows
        .filter((r) => want === null || r.status === want)
        .filter((r) => {
          if (beforeAt === null) return true;
          const [t, id] = key(r);
          return t < beforeAt || (t === beforeAt && id < (beforeId as string));
        })
        .sort((a, b) => {
          const [ta, ia] = key(a);
          const [tb, ib] = key(b);
          return ta === tb ? (ia < ib ? 1 : -1) : ta < tb ? 1 : -1;
        });
      return Promise.resolve(rows.slice(0, Math.min(Math.max(lim, 1), 50)));
    },
    markRead(id) {
      const r = state.rows.find((r) => r.suggestion_id === id);
      if (r && r.status === "unread") r.status = "read";
      return Promise.resolve(r !== undefined);
    },
    reply(id, body) {
      const r = state.rows.find((r) => r.suggestion_id === id);
      if (!r) return Promise.resolve(null);
      Object.assign(r, { reply: body, replied_at: "2026-11-29T12:00:00.318442+00:00", status: "replied" });
      return Promise.resolve(r.replied_at);
    },
    log: (line) => logs.push(line),
    ...over,
  };
  return { deps: d, logs };
}

const placeholder = (v: unknown): unknown =>
  v === "<the key>"
    ? KEY
    : v === "<31 bytes>"
    ? "k".repeat(31)
    : v === "<2,001 characters>"
    ? "x".repeat(2001)
    : v;

function request(r: { headers: Record<string, string>; body: Record<string, unknown> }): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  for (const [k, v] of Object.entries(r.headers)) headers.set(k, placeholder(v) as string);
  const body = Object.fromEntries(Object.entries(r.body).map(([k, v]) => [k, placeholder(v)]));
  return new Request("http://localhost/functions/v1/admin-suggestions", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

/** An expected body with "#items/n" as the item itself (app: ours). */
function expected(body: Record<string, unknown>): Record<string, unknown> {
  if (!Array.isArray(body.items)) return body;
  return {
    ...body,
    items: body.items.map((ref: string) => ({
      ...fixtureItems[Number(/^#items\/(\d+)$/.exec(ref)![1])],
      app: "piggybow",
    })),
  };
}

function schemaFor(status: number, action: string): Record<string, unknown> {
  if (status !== 200) return defs.error;
  return action === "list" ? defs.listResponse : action === "read" ? defs.readResponse : defs.replyResponse;
}

const CORS = ["Access-Control-Allow-Origin", "Access-Control-Allow-Headers", "Access-Control-Allow-Methods"];

Deno.test("the contract file is the agreed one, byte for byte", async () => {
  assertEquals(bytes.byteLength, CONTRACT_BYTES);
  assertEquals(hex(await crypto.subtle.digest("SHA-256", bytes)), CONTRACT_SHA256);
  assertEquals(contract.version, 2.3);
});

for (const ex of contract.fixtures.exchanges as Record<string, any>[]) {
  Deno.test(`contract: ${ex.name}`, async () => {
    for (const req of [ex.request, ...(ex.also ? [ex.also] : [])]) {
      const state = db();
      const given = ex.given ?? {};
      const { deps: d } = deps(state, {
        configured: given.configured_key === undefined,
      });
      if (given.bad_keys_from_this_address) {
        state.bad.set(await d.addressHash("unknown"), given.bad_keys_from_this_address);
      }
      const res = await handle(request(req), d);
      const body = await res.json();
      assertEquals(res.status, ex.response.status, `${ex.name}: the status`);
      assertEquals(body, expected(ex.response.body), `${ex.name}: the body`);
      const wrong = problems(body, schemaFor(res.status, req.body.action), schemas);
      assertEquals(wrong, [], `${ex.name}: against the schema`);
      for (const h of CORS) assert(!res.headers.has(h), `${ex.name}: ${h}`);
    }
  });
}

Deno.test("the fixtures' items and requests are valid against the schemas", () => {
  for (const i of fixtureItems) assertEquals(problems(i, defs.item, schemas), [], String(i.id));
  for (const ex of contract.fixtures.exchanges as Record<string, any>[]) {
    const body = Object.fromEntries(Object.entries(ex.request.body).map(([k, v]) => [k, placeholder(v)]));
    const requests: Record<string, Record<string, unknown>> = {
      list: defs.listRequest,
      read: defs.readRequest,
      reply: defs.replyRequest,
    };
    const s = requests[body.action as string];
    if (ex.response.status === 400 || !s) continue;
    assertEquals(problems(body, s, schemas), [], ex.name);
  }
});

async function call(
  body: unknown,
  opts: { key?: string | null; method?: string; headers?: Record<string, string>; raw?: string } = {},
  state = db(),
  over: Partial<Deps> = {},
) {
  const { deps: d, logs } = deps(state, over);
  const headers = new Headers(opts.headers ?? {});
  if (opts.key !== null) headers.set("x-admin-key", opts.key ?? KEY);
  const method = opts.method ?? "POST";
  const res = await handle(
    new Request("http://localhost/functions/v1/admin-suggestions", {
      method,
      headers,
      body: method === "GET" || method === "OPTIONS" ? undefined : opts.raw ?? JSON.stringify(body),
    }),
    d,
  );
  const text = await res.text();
  return { status: res.status, body: text === "" ? null : JSON.parse(text), headers: res.headers, logs, state };
}

Deno.test("403 before anything else: a preflight, a GET, a bad key, unconfigured", async () => {
  for (const method of ["OPTIONS", "GET", "POST"]) {
    const browsers: Record<string, string>[] = [
      { Origin: "https://example.invalid" },
      { "Sec-Fetch-Site": "same-origin" },
    ];
    for (const headers of browsers) {
      const r = await call({ action: "list" }, { method, headers, key: "wrong" }, db(), { configured: false });
      assertEquals([r.status, r.body], [403, { error: "forbidden" }], `${method} ${JSON.stringify(headers)}`);
      assertEquals(r.state.calls, [], "nothing counted");
      for (const h of CORS) assert(!r.headers.has(h));
    }
  }
});

Deno.test("the key comes before the method and the body; a good key is never counted", async () => {
  const bad = await call(null, { method: "GET", key: "wrong" });
  assertEquals([bad.status, bad.body], [401, { error: "unauthorized" }]);
  assertEquals(bad.state.calls, ["badKey"]);
  const missing = await call({ action: "list" }, { key: null });
  assertEquals(missing.body, bad.body, "missing and wrong: the same body");
  const get = await call(null, { method: "GET" });
  assertEquals([get.status, get.body], [405, { error: "method_not_allowed" }]);
  assertEquals(get.state.calls, [], "a good key: not counted");
  const empty = await call({ action: "list" }, { key: "" });
  assertEquals(empty.status, 401);
});

Deno.test("bad keys are counted per address, the first hop of X-Forwarded-For", async () => {
  const state = db();
  const from = (xff: string) =>
    call({ action: "list" }, { key: "wrong", headers: { "X-Forwarded-For": xff } }, state);
  for (let i = 0; i < 10; i++) assertEquals((await from("203.0.113.7, 10.0.0.1")).status, 401, `bad key ${i + 1}`);
  assertEquals((await from("203.0.113.7")).status, 429, "the 11th from that address");
  assertEquals((await from("203.0.113.7, 10.9.9.9")).status, 429, "whatever the later hops");
  assertEquals((await from("198.51.100.2, 203.0.113.7")).status, 401, "another first hop: its own count");
  // The good key from the limited address: never limited, never counted.
  const good = await call({ action: "list", limit: 1 }, { headers: { "X-Forwarded-For": "203.0.113.7" } }, state);
  assertEquals(good.status, 200);
  assertEquals(state.calls.filter((c) => c === "badKey").length, 13);
});

Deno.test("400 invalid_value for every bad body", async () => {
  const id = "5a000000-0000-4000-8000-000000000001";
  for (
    const body of [
      null,
      [],
      "list",
      {},
      { action: "delete", id },
      { action: "list", extra: true },
      { action: "list", status: "spam" },
      { action: "list", limit: 0 },
      { action: "list", limit: 51 },
      { action: "list", limit: 2.5 },
      { action: "list", limit: "2" },
      { action: "list", before: "2026-11-28T18:40:00.093514+00:00" },
      { action: "list", before: "2026-02-30T18:40:00.093514Z" },
      { action: "list", before: "2026-11-28T18:40:00.093514Z", before_id: "nope" },
      { action: "read" },
      { action: "read", id: id.toUpperCase() },
      { action: "read", id, extra: 1 },
      { action: "reply", id },
      { action: "reply", id, body: "" },
      { action: "reply", id, body: " \n\t " },
      { action: "reply", id, body: 5 },
    ]
  ) {
    const r = await call(body);
    assertEquals([r.status, r.body], [400, { error: "invalid_value" }], JSON.stringify(body));
  }
  assertEquals((await call(null, { raw: "{not json" })).status, 400);
  assertEquals((await call(null, { raw: JSON.stringify({ action: "list", pad: "x".repeat(17000) }) })).status, 400);
});

Deno.test("a reply of 2,000 characters is fine, emoji counted as one each", async () => {
  const id = "5a000000-0000-4000-8000-000000000001";
  assertEquals((await call({ action: "reply", id, body: "🐷".repeat(2000) })).status, 200);
  assertEquals((await call({ action: "reply", id, body: "🐷".repeat(2001) })).status, 400);
});

Deno.test("before alone: strictly before that time, the items at it left out", async () => {
  const r = await call({ action: "list", before: "2026-11-28T18:40:00.093514Z" });
  assertEquals(r.status, 200);
  assertEquals(r.body.items.map((i: { id: string }) => i.id.slice(-1)), ["3", "4", "5"]);
  assert(NIL_UUID < "00000000-0000-4000-8000-000000000000");
});

Deno.test("read on a replied one changes nothing; reply twice replaces the first", async () => {
  const state = db();
  const replied = "5a000000-0000-4000-8000-000000000003";
  assertEquals((await call({ action: "read", id: replied }, {}, state)).body, { ok: true });
  assertEquals(state.rows.find((r) => r.suggestion_id === replied)!.status, "replied");
  await call({ action: "reply", id: replied, body: "First." }, {}, state);
  await call({ action: "reply", id: replied, body: "Second." }, {}, state);
  assertEquals(state.rows.find((r) => r.suggestion_id === replied)!.reply, "Second.");
  assertEquals((await call({ action: "reply", id: "5a000000-0000-4000-8000-0000000000ff", body: "Hi" })).body, {
    error: "not_found",
  });
});

Deno.test("anything else is 500 failed, logged as a code only", async () => {
  const r = await call({ action: "list" }, {}, db(), {
    list: () => Promise.reject(Object.assign(new Error("a body: SECRET"), { code: "PGRST301" })),
  });
  assertEquals([r.status, r.body], [500, { error: "failed" }]);
  assertEquals(r.logs, [{ action: "list", status: 500, why: "Error:PGRST301" }]);
});

Deno.test("the logs never hold a suggestion, a reply, a key or an address", async () => {
  const state = db();
  const logs: Record<string, unknown>[] = [];
  const keep = (r: { logs: Record<string, unknown>[] }) => logs.push(...r.logs);
  keep(await call({ action: "list" }, {}, state));
  keep(await call({ action: "reply", id: "5a000000-0000-4000-8000-000000000001", body: "SECRET-REPLY" }, {}, state));
  keep(await call({ action: "list" }, { key: "SECRET-KEY", headers: { "X-Forwarded-For": "203.0.113.99" } }, state));
  const all = JSON.stringify(logs);
  for (const secret of ["SECRET-REPLY", "SECRET-KEY", KEY, "203.0.113.99", "Could the calendar"]) {
    assert(!all.includes(secret), `the log holds ${secret}`);
  }
  assertEquals(logs, [
    { action: "list", status: 200, count: 6 },
    { action: "reply", status: 200 },
    { action: "none", status: 401 },
  ]);
});
