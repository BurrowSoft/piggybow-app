import { assert, assertEquals } from "../functions/pig-tip/test_util.ts";
import { EXIT, KNOWN_WHYS, languageOf, MAX_WINDOW, nameOf, pigTipId, queryFor, reportOf, windowOf } from "./logs-check.ts";

const ID = "0f8fad5b-d9cb-469f-a165-70867728950e";
const NOW = new Date("2026-12-01T03:30:00Z");

Deno.test("the window: an hour by default, ISO times with a zone, at most 24 hours, never ahead", () => {
  assertEquals(windowOf("", "", NOW), { start: "2026-12-01T02:30:00.000Z", end: "2026-12-01T03:30:00.000Z" });
  assertEquals(windowOf("2026-12-01T02:27:00Z", "2026-12-01T03:27:00Z", NOW), {
    start: "2026-12-01T02:27:00.000Z",
    end: "2026-12-01T03:27:00.000Z",
  });
  assertEquals(windowOf("2026-12-01T09:27:00+07:00", "", NOW), {
    start: "2026-12-01T02:27:00.000Z",
    end: "2026-12-01T03:30:00.000Z",
  });
  for (const [since, until] of [
    ["2026-12-01 02:27", ""],
    ["2026-12-01T02:27:00", ""],
    ["yesterday", ""],
    ["2026-12-01T03:30:00Z", "2026-12-01T02:30:00Z"],
    ["2026-11-30T03:29:00Z", "2026-12-01T03:30:00Z"],
    ["", "2026-12-01T04:00:00Z"],
    ["'; drop table x; --", ""],
  ]) {
    assert("error" in windowOf(since, until, NOW), `${since} / ${until}`);
  }
  assertEquals(MAX_WINDOW, 24 * 60 * 60 * 1000);
});

Deno.test("pig-tip's id: exactly one function with that slug, a UUID, or nothing", () => {
  assertEquals(pigTipId([{ slug: "pig-tip", id: ID }, { slug: "other", id: "x" }]), ID);
  assertEquals(pigTipId([]), null);
  assertEquals(pigTipId([{ slug: "pig-tip", id: ID }, { slug: "pig-tip", id: ID }]), null);
  assertEquals(pigTipId([{ slug: "pig-tip", id: "not-a-uuid" }]), null);
  assertEquals(pigTipId([{ name: "pig-tip", id: ID }]), null);
  assertEquals(pigTipId({ slug: "pig-tip", id: ID }), null);
});

Deno.test("the query is fixed: pig-tip's console lines only, counted on the server", () => {
  assertEquals(
    queryFor(ID),
    "select JSONExtractInt(event_message, 'status') as status, " +
      "JSONExtractString(event_message, 'why') as why, " +
      "count() as calls from logs " +
      "where source = 'function_logs' " +
      `and log_attributes['function_id'] = '${ID}' ` +
      "and JSONHas(event_message, 'status') " +
      "group by status, why",
  );
  let refused = false;
  try {
    queryFor(`${ID}' or '1'='1`);
  } catch {
    refused = true;
  }
  assert(refused);
  assert(!queryFor(ID).includes("edge_logs"));
});

Deno.test("the report: problems as 0 or 1+, names only, never a volume", () => {
  const ok = reportOf([
    { status: "200", why: "", calls: "41" },
    { status: 204, why: "used", calls: 3 },
    { status: "204", why: "filter_long", calls: "2" },
    { status: "204", why: "made_up_why", calls: "1" },
    { status: "429", why: "cap", calls: "1" },
  ])!;
  assertEquals(ok.outcome, "held");
  assertEquals(ok.lines, ["- 5xx: 0", "- 204 region: 0", "- other whys seen: cap, filter_long, other, used"]);
  // No number from the rows is ever printed.
  for (const line of ok.lines) assert(!/41|\b3\b|\b2\b/.test(line), line);

  const bad = reportOf([
    { status: "503", why: "TypeError", calls: "7" },
    { status: "204", why: "region", calls: "2" },
  ])!;
  assertEquals(bad.outcome, "not_held");
  assertEquals(bad.lines, ["- 5xx: 1+", "- 204 region: 1+", "- other whys seen: other"]);

});

Deno.test("no lines in the window is never held: a filter that matches nothing looks the same", () => {
  assertEquals(reportOf([]), {
    outcome: "inconclusive",
    lines: ["- no pig-tip lines in the window: inconclusive (a quiet window, or the filter matches nothing)"],
  });
  assertEquals(EXIT, { held: 0, notHeld: 1, inconclusive: 3 });
});

Deno.test("anything but exactly the counted groups prints nothing", () => {
  for (const rows of [
    null,
    {},
    [{ status: "200", why: "", calls: "1", event_message: "x" }],
    [{ status: "200", why: "" }],
    [{ status: "two hundred", why: "", calls: "1" }],
    [{ status: "200", why: "", calls: "0" }],
    [{ status: "200", why: "", calls: "" }],
    [{ status: "200", why: 3, calls: "1" }],
    ["row"],
  ]) {
    assertEquals(reportOf(rows), null, JSON.stringify(rows));
  }
});

Deno.test("api_<status> is known; anything outside the list is other", () => {
  assertEquals(nameOf("api_529"), "api_529");
  assertEquals(nameOf("api_error"), "api_error");
  assertEquals(nameOf("api_5291"), "other");
  assertEquals(nameOf("TypeError:42501"), "other");
});

Deno.test("every why pig-tip's code writes is on the list", () => {
  const read = (f: string) => Deno.readTextFileSync(new URL(`../functions/pig-tip/${f}`, import.meta.url));
  const found = new Set<string>();
  for (const f of ["handler.ts", "model.ts"]) {
    for (const m of read(f).matchAll(/why: "([a-z_]+)"/g)) found.add(m[1]);
  }
  for (const m of read("filter.ts").matchAll(/why: "([a-z_]+)"/g)) found.add(`filter_${m[1]}`);
  const handler = read("handler.ts");
  for (const type of ["Take", "Filed"]) {
    const union = handler.match(new RegExp(`export type ${type} = ([^;]+);`))![1];
    for (const m of union.matchAll(/"([a-z_]+)"/g)) if (m[1] !== "ok") found.add(m[1]);
  }
  assert(found.size >= 20, `found ${found.size}`);
  for (const why of found) assert(KNOWN_WHYS.has(why), why);
});

Deno.test("one language's lines: its code alone goes in the query, and only a tip language", () => {
  const id = "0b7c3f9e-1d2a-4c5b-8e6f-7a8b9c0d1e2f";
  assertEquals(queryFor(id, ""), queryFor(id));
  assert(!queryFor(id).includes("'lang'"));
  for (const language of ["en", "de", "es", "fr", "pt"]) {
    const sql = queryFor(id, language);
    assertEquals(sql, queryFor(id).replace(" group by", ` and JSONExtractString(event_message, 'lang') = '${language}' group by`));
  }
  for (const bad of ["it", "EN", "pt-BR", "en'", "en' or 1=1 --", " en", "de\n"]) {
    let threw = false;
    try {
      queryFor(id, bad);
    } catch {
      threw = true;
    }
    assert(threw, JSON.stringify(bad));
  }
});

Deno.test("TIP_LANG: empty or all for every line, a tip language for its lines, nothing else", () => {
  assertEquals(languageOf(""), "");
  assertEquals(languageOf("all"), "");
  for (const language of ["en", "de", "es", "fr", "pt"]) assertEquals(languageOf(language), language);
  for (const bad of ["ALL", "All", "it", "EN", "pt-BR", " en", "en ", "none", "en,de"]) {
    assertEquals(languageOf(bad), null, JSON.stringify(bad));
  }
});
