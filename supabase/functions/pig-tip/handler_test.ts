import fixtures from "../../fixtures/tips-run.json" with { type: "json" };
import staging from "../../fixtures/tips-staging-texts.json" with { type: "json" };
import { checkTip } from "./filter.ts";
import { type Deps, type Filed, handle, type Report, type Take, type TipSettings } from "./handler.ts";
import type { TipLanguage } from "./languages.ts";
import type { ModelAnswer } from "./model.ts";
import { MIN_KEY_LENGTH, signerFor } from "./sign.ts";
import { assert, assertEquals } from "./test_util.ts";

const week = fixtures.weeks[1].request;
const UID = "anon-user-1";
const TIP = "Food led your week so far. A home-cooked dinner could be a nice change.";
const SIGNER = (await signerFor("k".repeat(MIN_KEY_LENGTH)))!;
const SIG = await SIGNER.sign("claude-haiku-5-5", TIP);

/** Fake deps that record their calls and the log lines. */
function fake(over: Partial<Deps> = {}) {
  const calls: string[] = [];
  const logs: Array<Record<string, unknown>> = [];
  const reports: Report[] = [];
  const deps: Deps = {
    userId: async (auth) => (auth === "Bearer good" ? UID : null),
    settings: async (): Promise<TipSettings | null> => ({ model: "claude-haiku-5-5", effort: "low", region: null }),
    admin: true,
    region: "us-east-1",
    signer: SIGNER,
    takeTip: async (uid, today): Promise<Take> => {
      calls.push(`take ${uid} ${today}`);
      return "ok";
    },
    ask: async (): Promise<ModelAnswer> => {
      calls.push("ask");
      return { ok: true, text: TIP, model: "claude-haiku-5-5", inputTokens: 612, outputTokens: 88 };
    },
    fileReport: async (uid, today, r): Promise<Filed> => {
      calls.push(`file ${uid} ${today}`);
      reports.push(r);
      return "ok";
    },
    forget: async (uid) => {
      calls.push(`forget ${uid}`);
    },
    today: () => "2026-12-02",
    log: (line) => logs.push(line),
    ...over,
  };
  return { deps, calls, logs, reports };
}

function post(path: string, body?: unknown, auth = "Bearer good"): Request {
  return new Request(`http://localhost${path}`, {
    method: "POST",
    headers: { Authorization: auth, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

/** Nothing the person sent, nor the tip, its signature or their id, ever
 * reaches a log. */
function assertQuietLogs(logs: Array<Record<string, unknown>>) {
  const text = JSON.stringify(logs);
  for (const secret of [UID, TIP, SIG, "category_shares", "feelings", "picks"]) {
    assert(!text.includes(secret), `the logs hold ${secret}`);
  }
}

Deno.test("a tip: 200 with the tip, its signature, its model and its tokens", async () => {
  const { deps, calls, logs } = fake();
  const res = await handle(post("/pig-tip", week), deps);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(Object.keys(body).sort(), ["sig", "tip"]);
  assertEquals(body.tip, TIP);
  assertEquals(body.sig, SIG);
  assert(await SIGNER.verify("claude-haiku-5-5", body.tip, body.sig));
  assertEquals(res.headers.get("x-tip-model"), "claude-haiku-5-5");
  assertEquals(res.headers.get("x-tip-usage"), "in=612;out=88");
  assertEquals(calls, [`take ${UID} 2026-12-02`, "ask"]);
  assertEquals(logs, [{ route: "tip", lang: "en", status: 200, model: "claude-haiku-5-5", in: 612, out: 88 }]);
  assertQuietLogs(logs);
});

Deno.test("401 without a signed-in anonymous user; 405 for anything but POST", async () => {
  const { deps, calls } = fake();
  assertEquals((await handle(post("/pig-tip", week, "Bearer bad"), deps)).status, 401);
  assertEquals((await handle(post("/pig-tip", week, ""), deps)).status, 401);
  assertEquals((await handle(new Request("http://localhost/pig-tip"), deps)).status, 405);
  assertEquals(calls, []);
});

Deno.test("400 for a body the contract refuses, before anything is counted", async () => {
  const { deps, calls, logs } = fake();
  for (const body of [{ ...week, note: "Lunch at the market" }, "not json", undefined]) {
    const res = await handle(post("/pig-tip", body), deps);
    assertEquals(res.status, 400);
    assertEquals(await res.json(), { code: "invalid_value" });
  }
  assertEquals(calls, []);
  assertQuietLogs(logs);
  assert(!JSON.stringify(logs).includes("market"));
});

Deno.test("204 when tips are off: nothing counted, no model asked", async () => {
  const { deps, calls, logs } = fake({ settings: async () => null });
  assertEquals((await handle(post("/pig-tip", week), deps)).status, 204);
  assertEquals(calls, []);
  assertEquals(logs, [{ route: "tip", lang: "en", status: 204, why: "off" }]);
});

Deno.test("204 outside the settings' region, or where the runtime says none", async () => {
  const inUS = { model: "claude-sonnet-5-5", effort: "low", region: "us-east-1" } as const;
  for (const where of ["ap-southeast-1", null]) {
    const { deps, calls, logs } = fake({ settings: async () => inUS, region: where });
    const res = await handle(post("/pig-tip", week), deps);
    assertEquals(res.status, 204, String(where));
    assertEquals(res.headers.get("x-tip-why"), "region");
    assertEquals(res.headers.get("x-tip-region"), where ?? "unknown");
    assertEquals(res.headers.get("x-tip-model"), null);
    assertEquals(calls, [], `nothing counted, no model asked: ${where}`);
    assertEquals(logs, [{ route: "tip", lang: "en", status: 204, why: "region", region: where ?? "unknown" }]);
    assertQuietLogs(logs);
  }
  // In its own region, or with no region named, the tip goes on as usual.
  for (const [named, where] of [["us-east-1", "us-east-1"], [null, "ap-southeast-1"]] as const) {
    const { deps } = fake({ settings: async () => ({ ...inUS, region: named }), region: where });
    assertEquals((await handle(post("/pig-tip", week), deps)).status, 200, `${named} ${where}`);
  }
});

Deno.test("503 without an admin key, on every route: no user looked up, nothing counted or deleted", async () => {
  const looked: Array<string | null> = [];
  const { deps, calls, logs, reports } = fake({
    admin: false,
    userId: async (auth) => {
      looked.push(auth);
      return UID;
    },
  });
  const good = { tip: TIP, reason: "other", model: "claude-haiku-5-5", sig: SIG };
  assertEquals((await handle(post("/pig-tip", week), deps)).status, 503);
  assertEquals((await handle(post("/pig-tip/report", good), deps)).status, 503);
  assertEquals((await handle(post("/pig-tip/forget"), deps)).status, 503);
  assertEquals(looked, []);
  assertEquals(calls, []);
  assertEquals(reports, []);
  assertEquals(logs, [
    { route: "tip", status: 503, why: "no_admin_key" },
    { route: "report", status: 503, why: "no_admin_key" },
    { route: "forget", status: 503, why: "no_admin_key" },
  ]);
});

Deno.test("503 without a signing key: no tip, nothing counted, no model asked, no report kept", async () => {
  const { deps, calls, logs, reports } = fake({ signer: null });
  assertEquals((await handle(post("/pig-tip", week), deps)).status, 503);
  assertEquals(calls, []);
  assertEquals(logs, [{ route: "tip", lang: "en", status: 503, why: "no_signing_key" }]);
  const good = { tip: TIP, reason: "other", model: "claude-haiku-5-5", sig: SIG };
  assertEquals((await handle(post("/pig-tip/report", good), deps)).status, 503);
  assertEquals(reports, []);
  assertEquals(calls, []);
});

Deno.test("204 at the daily cap, or with today's tip used: no model asked", async () => {
  for (const take of ["cap", "used", "off"] as const) {
    const { deps, calls, logs } = fake({ takeTip: async () => take });
    assertEquals((await handle(post("/pig-tip", week), deps)).status, 204, take);
    assert(!calls.includes("ask"), take);
    assertEquals(logs, [{ route: "tip", lang: "en", status: 204, why: take }]);
  }
});

Deno.test("204 when the model gives no tip, or the filter holds it back", async () => {
  const noTip = fake({
    ask: async () => ({ ok: false, why: "stop_refusal", model: "claude-haiku-5-5", inputTokens: 600, outputTokens: 3 }),
  });
  assertEquals((await handle(post("/pig-tip", week), noTip.deps)).status, 204);
  assertEquals(noTip.logs, [{ route: "tip", lang: "en", status: 204, why: "stop_refusal", model: "claude-haiku-5-5", in: 600, out: 3 }]);

  const guilty = "You overspent on fun this week.";
  const held = fake({
    ask: async () => ({ ok: true, text: guilty, model: "claude-sonnet-5-5", inputTokens: 610, outputTokens: 40 }),
  });
  const res = await handle(post("/pig-tip", week), held.deps);
  assertEquals(res.status, 204);
  assertEquals(held.logs, [{ route: "tip", lang: "en", status: 204, why: "filter_guilt", model: "claude-sonnet-5-5", in: 610, out: 40 }]);
  assert(!JSON.stringify(held.logs).includes(guilty));
  // Why, as a code, for the staging run; never the text.
  assertEquals(res.headers.get("x-tip-why"), "filter_guilt");
  assertEquals(res.headers.get("x-tip-model"), "claude-sonnet-5-5");
  assertEquals(res.headers.get("x-tip-usage"), "in=610;out=40");
  assertEquals(await res.text(), "");
});

Deno.test("no model headers on a 204 that never asked the model", async () => {
  const { deps } = fake({ takeTip: async () => "cap" });
  const res = await handle(post("/pig-tip", week), deps);
  assertEquals(res.status, 204);
  assertEquals(res.headers.get("x-tip-model"), null);
});

Deno.test("503 when the database fails, and the error's text isn't logged", async () => {
  const { deps, logs } = fake({
    takeTip: async () => {
      throw new Error(`connection to ${UID} failed`);
    },
  });
  assertEquals((await handle(post("/pig-tip", week), deps)).status, 503);
  assertEquals(logs, [{ route: "tip", status: 503, why: "Error" }]);
});

Deno.test("503 when the database refuses: the error's name and code are logged, never its text", async () => {
  class PostgrestError extends Error {
    code: string;
    constructor(message: string, code: string) {
      super(message);
      this.name = "PostgrestError";
      this.code = code;
    }
  }
  for (
    const [code, why] of [
      ["42501", "PostgrestError:42501"],
      ["PGRST301", "PostgrestError:PGRST301"],
      // Not a short code: the name alone.
      ["no such table: " + UID, "PostgrestError"],
    ]
  ) {
    const { deps, logs } = fake({
      settings: async () => {
        throw new PostgrestError(`permission denied for table tip_settings, user ${UID}`, code);
      },
    });
    assertEquals((await handle(post("/pig-tip", week), deps)).status, 503, code);
    assertEquals(logs, [{ route: "tip", status: 503, why }], code);
    assertQuietLogs(logs);
  }
});

Deno.test("report: a tip this server gave, a reason and its model are kept; any other body is refused", async () => {
  const { deps, reports, calls, logs } = fake();
  const good = { tip: TIP, reason: "unhelpful", model: "claude-haiku-5-5", sig: SIG };
  assertEquals((await handle(post("/pig-tip/report", good), deps)).status, 204);
  assertEquals(reports, [{ tip: TIP, reason: "unhelpful", model: "claude-haiku-5-5" }]);
  assertEquals(calls, [`file ${UID} 2026-12-02`]);
  for (
    const bad of [
      { ...good, reason: "boring" },
      { ...good, model: "claude-opus-5-5" },
      { ...good, tip: "" },
      { ...good, tip: "a".repeat(161) },
      { ...good, week },
      { tip: TIP, reason: "wrong", model: "claude-haiku-5-5" },
      { ...good, sig: 42 },
    ]
  ) {
    const res = await handle(post("/pig-tip/report", bad), deps);
    assertEquals(res.status, 400, JSON.stringify(bad).slice(0, 60));
    assertEquals(await res.json(), { code: "invalid_value" });
  }
  assertEquals(reports.length, 1);
  assertEquals(logs[0], { route: "report", status: 204, reason: "unhelpful", model: "claude-haiku-5-5" });
  assertQuietLogs(logs);
});

Deno.test("report: a tip changed by one character, another model's, or a forged signature: refused, nothing kept", async () => {
  const { deps, reports, calls, logs } = fake();
  const good = { tip: TIP, reason: "wrong", model: "claude-haiku-5-5", sig: SIG };
  for (
    const bad of [
      { ...good, tip: TIP.replace("Food", "Fool") },
      { ...good, model: "claude-sonnet-5-5" },
      { ...good, sig: (SIG[0] === "A" ? "B" : "A") + SIG.slice(1) },
      { ...good, sig: "not-a-signature" },
    ]
  ) {
    const res = await handle(post("/pig-tip/report", bad), deps);
    assertEquals(res.status, 400);
    assertEquals(await res.json(), { code: "invalid_value" });
  }
  assertEquals(reports, []);
  assertEquals(calls, [], "never counted");
  assertEquals(logs.map((l) => l.why), ["bad_signature", "bad_signature", "bad_signature", "bad_signature"]);
  assertQuietLogs(logs);
});

Deno.test("report: over the day's caps, for everyone or for this person: 429, not kept", async () => {
  for (const filed of ["cap", "used"] as const) {
    const { deps, logs } = fake({ fileReport: async () => filed });
    const good = { tip: TIP, reason: "advice", model: "claude-haiku-5-5", sig: SIG };
    const res = await handle(post("/pig-tip/report", good), deps);
    assertEquals(res.status, 429, filed);
    assertEquals(await res.json(), { code: "rate_limited" });
    assertEquals(logs, [{ route: "report", status: 429, why: filed }]);
  }
});

Deno.test("forget: the caller's anonymous user is deleted", async () => {
  const { deps, calls, logs } = fake();
  assertEquals((await handle(post("/pig-tip/forget"), deps)).status, 204);
  assertEquals(calls, [`forget ${UID}`]);
  assertQuietLogs(logs);
  const stranger = fake();
  assertEquals((await handle(post("/pig-tip/forget", undefined, "Bearer bad"), stranger.deps)).status, 401);
  assertEquals(stranger.calls, []);
});

// Feature 47: a tip in the week's language. The fake model answers as the
// real one would, in the language asked for; the filter checks the tip in
// that language, and the log line names it (a code, never the tip).
const IN_LANGUAGE = {
  en: "You could keep one evening this week for something that feels worth it.",
  de: "Vielleicht gönnst du dir diese Woche einen ruhigen Abend zu Hause.",
  es: "Quizás podrías guardar un poco para un gusto que valga la pena.",
  fr: "Tu pourrais garder une soirée tranquille pour toi cette semaine.",
  pt: "Talvez você possa guardar um pouco para algo que valha a pena.",
} as const;

/** The fake model: [text] for every week, recording the language asked. */
function answering(text: string, asked: string[]) {
  return async (request: { language: string }): Promise<ModelAnswer> => {
    asked.push(request.language);
    return { ok: true, text, model: "claude-sonnet-5-5", inputTokens: 700, outputTokens: 60 };
  };
}

Deno.test("each language: its tip, signed, and the log line names the language", async () => {
  for (const [language, text] of Object.entries(IN_LANGUAGE)) {
    const asked: string[] = [];
    const { deps, logs } = fake({ ask: answering(text, asked) });
    const res = await handle(post("/pig-tip", { ...week, language }), deps);
    assertEquals(res.status, 200, language);
    const body = await res.json();
    assertEquals(body.tip, text, language);
    assert(await SIGNER.verify("claude-sonnet-5-5", body.tip, body.sig), `${language}: the signature checks`);
    assertEquals(asked, [language]);
    assertEquals(logs, [{ route: "tip", lang: language, status: 200, model: "claude-sonnet-5-5", in: 700, out: 60 }]);
    assert(!JSON.stringify(logs).includes(text), `${language}: the tip isn't logged`);
  }
});

Deno.test("a tip in another language than the week's is held back: 204 filter_language", async () => {
  const cases: Array<[string, string]> = [
    ["de", IN_LANGUAGE.en],
    ["es", IN_LANGUAGE.pt],
    ["pt", IN_LANGUAGE.es],
    ["fr", IN_LANGUAGE.es],
    ["en", IN_LANGUAGE.de],
  ];
  for (const [language, text] of cases) {
    const { deps, logs } = fake({ ask: answering(text, []) });
    const res = await handle(post("/pig-tip", { ...week, language }), deps);
    assertEquals(res.status, 204, language);
    assertEquals(res.headers.get("x-tip-why"), "filter_language", language);
    assertEquals(logs, [{ route: "tip", lang: language, status: 204, why: "filter_language", model: "claude-sonnet-5-5", in: 700, out: 60 }]);
  }
});

Deno.test("guilt in the week's language is held back: 204 filter_guilt", async () => {
  const guilty = {
    de: "Du hast diese Woche zu viel ausgegeben.",
    es: "Gastaste demasiado esta semana.",
    fr: "Tu as trop dépensé cette semaine.",
    pt: "Você gastou demais nesta semana.",
  };
  for (const [language, text] of Object.entries(guilty)) {
    const { deps } = fake({ ask: answering(text, []) });
    const res = await handle(post("/pig-tip", { ...week, language }), deps);
    assertEquals(res.status, 204, language);
    assertEquals(res.headers.get("x-tip-why"), "filter_guilt", language);
  }
});

Deno.test("a language the contract doesn't list: 400, nothing counted, no model asked", async () => {
  for (const language of ["it", "th", "EN", "pt-BR", ""]) {
    const { deps, calls } = fake();
    assertEquals((await handle(post("/pig-tip", { ...week, language }), deps)).status, 400, language);
    assertEquals(calls, [], language);
  }
});

/** Held for its language or an elision: the regression set's four such
 * holds (as their staging runs printed them), and a count, a "si il" and a
 * "le œil". With
 * what tripped each, and the longest piece of the tip that detail may hold:
 * the English word, else three letters (que, and a count's digits). */
const STAGING_DETAILS = ["english:maybe", "elision:la+o", "elision:te+o", "english:maybe"];
const HELD: Array<[string, string, string, number]> = [
  ...staging.tips
    .filter((t) => {
      const verdict = checkTip(t.text, t.language as TipLanguage);
      return !verdict.ok && (verdict.why === "language" || verdict.why === "elision");
    })
    .map((t, i): [string, string, string, number] => {
      const detail = STAGING_DETAILS[i];
      return [t.language, t.text, detail, detail.startsWith("english:") ? "maybe".length : 3];
    }),
  ["es", "Você pode guardar um pouco para a próxima semana, sem pressa.", "counts:en=0,de=0,es=2,fr=0,pt=6", 3],
  ["fr", "Si il te reste un peu de temps, garde-le pour toi.", "elision:si+il", 3],
  ["fr", "Garde un œil doux sur ta semaine, et le œil sur ce qui te fait du bien.", "elision:le+oe", 3],
];

Deno.test("held for its language or an elision: 204 with what tripped it; the log line as before", async () => {
  for (const [language, text, detail] of HELD) {
    const { deps, logs } = fake({ ask: answering(text, []) });
    const res = await handle(post("/pig-tip", { ...week, language }), deps);
    assertEquals(res.status, 204, text);
    assertEquals(res.headers.get("x-tip-why-detail"), detail, text);
    const why = detail.startsWith("elision:") ? "filter_elision" : "filter_language";
    assertEquals(res.headers.get("x-tip-why"), why, text);
    assertEquals(await res.text(), "");
    assertEquals(logs, [{ route: "tip", lang: language, status: 204, why, model: "claude-sonnet-5-5", in: 700, out: 60 }]);
  }
});

Deno.test("held for its language or an elision: no piece of the tip longer than its listed word reaches a header, the body or the log", async () => {
  for (const [language, text, detail, longest] of HELD) {
    const { deps, logs } = fake({ ask: answering(text, []) });
    const res = await handle(post("/pig-tip", { ...week, language }), deps);
    const out = [...res.headers].map(([k, v]) => `${k}: ${v}`).join("\n") + "\n" + (await res.text()) + "\n" +
      JSON.stringify(logs);
    assert(out.includes(detail), text);
    const tip = text.toLowerCase(), said = out.toLowerCase();
    // Every piece one letter longer: any longer piece holds one of them.
    for (let i = 0; i + longest + 1 <= tip.length; i++) {
      const piece = tip.slice(i, i + longest + 1);
      assert(!said.includes(piece), `${text}: "${piece}" reached the response or the log`);
    }
  }
});

Deno.test("no detail on a tip that goes out, or one held for anything else", async () => {
  const cases: Array<[string, string]> = [
    ["es", IN_LANGUAGE.es],
    ["es", "Gastaste demasiado esta semana."],
    ["en", "You overspent on fun this week."],
  ];
  for (const [language, text] of cases) {
    const { deps } = fake({ ask: answering(text, []) });
    const res = await handle(post("/pig-tip", { ...week, language }), deps);
    assertEquals(res.headers.get("x-tip-why-detail"), null, text);
  }
});

Deno.test("a line names the tip's language only once its request was read, and only on its way to a tip", async () => {
  const de = { ...week, language: "de" };
  // None: turned away before the request was read, a failure, a report, a forget.
  const none: Array<[string, () => Request, Partial<Deps>]> = [
    ["405", () => new Request("http://localhost/pig-tip", { method: "GET" }), {}],
    ["503 no admin key", () => post("/pig-tip", de), { admin: false }],
    ["401", () => post("/pig-tip", de, "Bearer bad"), {}],
    ["400", () => post("/pig-tip", { ...week, language: "it" }), {}],
    ["503 failure", () => post("/pig-tip", de), {
      takeTip: async () => {
        throw new Error("connection failed");
      },
    }],
    ["report", () => post("/pig-tip/report", { tip: TIP, reason: "other", model: "claude-haiku-5-5", sig: SIG }), {}],
    ["forget", () => post("/pig-tip/forget"), {}],
  ];
  for (const [what, req, over] of none) {
    const { deps, logs } = fake(over);
    await handle(req(), deps);
    assertEquals(logs.length, 1, what);
    assert(!("lang" in logs[0]), `${what}: ${JSON.stringify(logs[0])}`);
  }
  // Read: the line names it, whatever happens next.
  const named: Array<[string, Partial<Deps>]> = [
    ["off", { settings: async () => null }],
    ["503 no signing key", { signer: null }],
    ["cap", { takeTip: async () => "cap" }],
    ["the filter", {}],
    ["a tip", { ask: answering(IN_LANGUAGE.de, []) }],
  ];
  for (const [what, over] of named) {
    const { deps, logs } = fake(over);
    await handle(post("/pig-tip", de), deps);
    assertEquals(logs.map((l) => l.lang), ["de"], `${what}: ${JSON.stringify(logs)}`);
  }
});
