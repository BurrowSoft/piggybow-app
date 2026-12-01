import { assert, assertEquals } from "../functions/_shared/test_util.ts";
import {
  countsSql,
  countsTable,
  newestUnrepliedSql,
  parseInputs,
  settingsLine,
  SWITCHES,
  userSql,
} from "./suggestions-tester.ts";

const ID = "0f8fad5b-d9cb-469f-a165-70867728950e";

Deno.test("the inputs: each tool, and an ID only where it's used, a lowercase UUID", () => {
  assertEquals(parseInputs("counts", ID), { what: "counts", anonId: ID });
  assertEquals(parseInputs("reply", ID), { what: "reply", anonId: ID });
  for (const w of ["on", "off", "cap"]) assertEquals(parseInputs(w, ""), { what: w, anonId: null });
  for (const [what, id] of [
    ["", ""],
    ["drop", ID],
    ["counts", ""],
    ["reply", ID.toUpperCase()],
    ["counts", `${ID}'; delete from public.suggestions; --`],
    ["counts", ` ${ID}`],
    ["on", ID],
  ]) {
    assert("error" in parseInputs(what, id), `${what} ${id}`);
  }
});

Deno.test("the SQL holds the ID only where it was checked, and the switches change one row", () => {
  for (const q of [userSql(ID), countsSql(ID), newestUnrepliedSql(ID)]) {
    assert(q.includes(`'${ID}'`));
    assert(!/\b(update|delete|insert)\b/i.test(q), q);
  }
  for (const [name, q] of Object.entries(SWITCHES)) {
    assert(q.startsWith("update public.suggestion_settings set "), name);
    assert(q.endsWith(" where id = 1"), name);
  }
  assert(SWITCHES.on.includes("per_person_daily = 3") && SWITCHES.on.includes("daily_cap = 500"));
  assert(SWITCHES.cap.includes("daily_cap = 0"));
});

const COUNTS = {
  id_exists: 1,
  suggestions: 2,
  unread: 1,
  read: 0,
  replied: 1,
  reply_not_seen: 1,
  sent_today: 3,
  sent_30_days: 3,
};

Deno.test("the counts table: whole numbers only, the deleted worked out", () => {
  const t = countsTable(COUNTS)!;
  assert(t.includes("| the ID exists | yes |"));
  assert(t.includes("| deleted (sent in 30 days, minus those still there) | 1 |"));
  assert(countsTable({ ...COUNTS, id_exists: 0, suggestions: 0 })!.includes("| the ID exists | no |"));
  // Anything else, even one more field, prints nothing.
  assertEquals(countsTable({ ...COUNTS, body: "text" }), null);
  assertEquals(countsTable({ ...COUNTS, unread: "1" }), null);
  assertEquals(countsTable({ ...COUNTS, read: -1 }), null);
  assertEquals(countsTable(null), null);
});

Deno.test("the switches line: exactly the three, or nothing", () => {
  assertEquals(
    settingsLine({ enabled: true, per_person_daily: 3, daily_cap: 500 }),
    "Suggestions on, 3 a person a day, 500 a day in all.",
  );
  assertEquals(settingsLine({ enabled: false, per_person_daily: 3, daily_cap: 0, extra: 1 }), null);
  assertEquals(settingsLine({ enabled: "true", per_person_daily: 3, daily_cap: 0 }), null);
});
