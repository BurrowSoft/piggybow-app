import { type Deps, handle, type Row, type Sent } from "./handler.ts";
import { assert, assertEquals } from "../_shared/test_util.ts";

const ME = "11111111-1111-4111-8111-111111111111";
const S1 = "5a000000-0000-4000-8000-000000000001";

type Calls = { name: string; args: unknown[] }[];

function deps(over: Partial<Deps> = {}): { deps: Deps; calls: Calls; logs: Record<string, unknown>[] } {
  const calls: Calls = [];
  const logs: Record<string, unknown>[] = [];
  const call = (name: string, ...args: unknown[]) => calls.push({ name, args });
  const d: Deps = {
    admin: true,
    userId: (auth) => Promise.resolve(auth === "Bearer good" ? ME : null),
    send(uid, today, body, lang) {
      call("send", uid, today, body, lang);
      return Promise.resolve<Sent>({ outcome: "ok", id: S1, createdAt: "2026-11-30T05:00:00.12+00:00" });
    },
    list(uid) {
      call("list", uid);
      return Promise.resolve<Row[]>([]);
    },
    seen(uid) {
      call("seen", uid);
      return Promise.resolve();
    },
    remove(uid, id) {
      call("remove", uid, id);
      return Promise.resolve();
    },
    forget(uid) {
      call("forget", uid);
      return Promise.resolve();
    },
    emailSlot(today) {
      call("emailSlot", today);
      return Promise.resolve(true);
    },
    email: (id) => {
      call("email", id);
      return Promise.resolve();
    },
    today: () => "2026-11-30",
    log: (line) => logs.push(line),
    ...over,
  };
  return { deps: d, calls, logs };
}

function post(route: string, body: unknown, auth = "Bearer good", method = "POST"): Request {
  return new Request(`http://localhost/suggestions/${route}`, {
    method,
    headers: { Authorization: auth, "Content-Type": "application/json" },
    body: method === "GET" ? undefined : typeof body === "string" ? body : JSON.stringify(body),
  });
}

async function answer(res: Response) {
  const text = await res.text();
  return { status: res.status, body: text === "" ? null : JSON.parse(text) };
}

Deno.test("send: 201 with the id and the time in UTC with 6 digits, then the email", async () => {
  const { deps: d, calls, logs } = deps();
  const res = await answer(await handle(post("send", { body: "  More colours, please.  ", lang: "de" }), d));
  assertEquals(res, { status: 201, body: { id: S1, created_at: "2026-11-30T05:00:00.120000Z" } });
  assertEquals(calls, [
    { name: "send", args: [ME, "2026-11-30", "More colours, please.", "de"] },
    { name: "emailSlot", args: ["2026-11-30"] },
    { name: "email", args: [S1] },
  ]);
  assertEquals(logs, [{ route: "send", status: 201, email: "sent" }]);
});

Deno.test("send: the text is NFC and trimmed before it's measured", async () => {
  const { deps: d, calls } = deps();
  // "é" as e + a combining accent: one character once composed.
  const decomposed = "Café " + "x".repeat(994);
  const res = await handle(post("send", { body: decomposed, lang: "fr" }), d);
  assertEquals(res.status, 201);
  assertEquals((calls[0].args[2] as string).startsWith("Café "), true);
  // 1,000 characters is the most; emoji count as one each.
  assertEquals((await handle(post("send", { body: "🐷".repeat(1000), lang: "en" }), deps().deps)).status, 201);
  assertEquals((await handle(post("send", { body: "🐷".repeat(1001), lang: "en" }), deps().deps)).status, 400);
});

Deno.test("send: a bad body is 400 invalid_value, and nothing is kept", async () => {
  for (
    const body of [
      { body: "", lang: "en" },
      { body: "   \n ", lang: "en" },
      { body: "x".repeat(1001), lang: "en" },
      { body: "Hi", lang: "it" },
      { body: "Hi" },
      { lang: "en" },
      { body: "Hi", lang: "en", extra: 1 },
      { body: 5, lang: "en" },
      ["Hi", "en"],
      "not json",
    ]
  ) {
    const { deps: d, calls } = deps();
    const res = await answer(await handle(post("send", body), d));
    assertEquals(res, { status: 400, body: { code: "invalid_value" } }, JSON.stringify(body));
    assertEquals(calls, [], JSON.stringify(body));
  }
});

Deno.test("send: used, cap and off, with no email", async () => {
  for (const outcome of ["used", "cap"] as const) {
    const { deps: d, calls } = deps({ send: () => Promise.resolve<Sent>({ outcome }) });
    assertEquals(await answer(await handle(post("send", { body: "Hi", lang: "en" }), d)), {
      status: 429,
      body: { code: outcome },
    });
    assertEquals(calls, []);
  }
  const { deps: d, calls } = deps({ send: () => Promise.resolve<Sent>({ outcome: "off" }) });
  assertEquals(await answer(await handle(post("send", { body: "Hi", lang: "en" }), d)), {
    status: 503,
    body: { code: "off" },
  });
  assertEquals(calls, []);
});

Deno.test("send: the email never fails the send; no key or no slot sends none", async () => {
  const failing = deps({ email: () => Promise.reject(Object.assign(new Error("x"), { code: "http_500" })) });
  assertEquals((await handle(post("send", { body: "Hi", lang: "en" }), failing.deps)).status, 201);
  assertEquals(failing.logs, [{ route: "send", status: 201, email: "failed:Error:http_500" }]);

  const noKey = deps({ email: null });
  assertEquals((await handle(post("send", { body: "Hi", lang: "en" }), noKey.deps)).status, 201);
  assertEquals(noKey.calls.map((c) => c.name), ["send"], "no slot taken without a key");
  assertEquals(noKey.logs, [{ route: "send", status: 201, email: "no_email_key" }]);

  const capped = deps({ emailSlot: () => Promise.resolve(false) });
  assertEquals((await handle(post("send", { body: "Hi", lang: "en" }), capped.deps)).status, 201);
  assertEquals(capped.calls.map((c) => c.name), ["send"]);
  assertEquals(capped.logs, [{ route: "send", status: 201, email: "email_cap" }]);
});

Deno.test("list: own rows, a reply only when there is one, times in UTC", async () => {
  const rows: Row[] = [
    {
      suggestion_id: S1,
      body: "Two.",
      sent_at: "2026-11-30T05:00:00.5+00:00",
      reply: "Thanks!",
      replied_at: "2026-11-30T06:00:00+00:00",
      seen: false,
    },
    {
      suggestion_id: "5a000000-0000-4000-8000-000000000002",
      body: "One.",
      sent_at: "2026-11-29T05:00:00.000001+00:00",
      reply: null,
      replied_at: null,
      seen: false,
    },
  ];
  const { deps: d, calls, logs } = deps({ list: () => Promise.resolve(rows) });
  assertEquals(await answer(await handle(post("list", {}), d)), {
    status: 200,
    body: {
      items: [
        {
          id: S1,
          body: "Two.",
          created_at: "2026-11-30T05:00:00.500000Z",
          reply: "Thanks!",
          replied_at: "2026-11-30T06:00:00.000000Z",
          seen: false,
        },
        {
          id: "5a000000-0000-4000-8000-000000000002",
          body: "One.",
          created_at: "2026-11-29T05:00:00.000001Z",
          seen: false,
        },
      ],
    },
  });
  assertEquals(calls, []);
  assertEquals(logs, [{ route: "list", status: 200, count: 2 }], "a count, never a body");
});

Deno.test("seen, delete and forget: 204, for the caller only", async () => {
  const { deps: d, calls } = deps();
  assertEquals((await handle(post("seen", {}), d)).status, 204);
  assertEquals((await handle(post("delete", { id: S1 }), d)).status, 204);
  assertEquals((await handle(post("forget", {}), d)).status, 204);
  assertEquals(calls, [
    { name: "seen", args: [ME] },
    { name: "remove", args: [ME, S1] },
    { name: "forget", args: [ME] },
  ]);
  // A bad id, or extra fields: 400, nothing done.
  for (const [route, body] of [["delete", { id: "nope" }], ["delete", {}], ["seen", { x: 1 }], ["forget", { x: 1 }]]) {
    const { deps: d2, calls: c2 } = deps();
    assertEquals((await handle(post(route as string, body), d2)).status, 400, `${route} ${JSON.stringify(body)}`);
    assertEquals(c2, []);
  }
});

Deno.test("401 without an anonymous user's token; nothing is called", async () => {
  for (const route of ["send", "list", "seen", "delete", "forget"]) {
    const { deps: d, calls } = deps();
    assertEquals((await handle(post(route, { body: "Hi", lang: "en", id: S1 }, "Bearer someone-else"), d)).status, 401);
    assertEquals(calls, [], route);
  }
});

Deno.test("405 for anything but POST, 404 for an unknown route, 503 without an admin key", async () => {
  assertEquals((await handle(post("list", null, "Bearer good", "GET"), deps().deps)).status, 405);
  assertEquals((await handle(post("tip", {}), deps().deps)).status, 404);
  assertEquals((await handle(post("list", {}), deps({ admin: false }).deps)).status, 503);
});

Deno.test("a database error is 503, logged as a code only", async () => {
  const { deps: d, logs } = deps({
    list: () => Promise.reject(Object.assign(new Error("relation secret text"), { code: "42501" })),
  });
  assertEquals((await handle(post("list", {}), d)).status, 503);
  assertEquals(logs, [{ route: "list", status: 503, why: "Error:42501" }]);
});

Deno.test("the logs never hold a suggestion, a reply or the user's id", async () => {
  const { deps: d, logs } = deps({
    list: () =>
      Promise.resolve([{
        suggestion_id: S1,
        body: "SECRET-BODY",
        sent_at: "2026-11-30T05:00:00+00:00",
        reply: "SECRET-REPLY",
        replied_at: "2026-11-30T05:00:00+00:00",
        seen: true,
      }]),
  });
  await handle(post("send", { body: "SECRET-BODY", lang: "en" }), d);
  await handle(post("list", {}), d);
  await handle(post("delete", { id: S1 }), d);
  const all = JSON.stringify(logs);
  for (const secret of ["SECRET-BODY", "SECRET-REPLY", ME, S1]) {
    assert(!all.includes(secret), `the log holds ${secret}`);
  }
});
