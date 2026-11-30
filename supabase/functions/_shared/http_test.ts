import { bodyOf, chars, isUtcMicros, utcMicros } from "./http.ts";
import { assert, assertEquals } from "./test_util.ts";

Deno.test("utcMicros: 6 fractional digits in UTC, the stored ones kept", () => {
  assertEquals(utcMicros("2026-11-27T10:30:00+00:00"), "2026-11-27T10:30:00.000000Z");
  assertEquals(utcMicros("2026-11-29T09:12:00.481207+00:00"), "2026-11-29T09:12:00.481207Z");
  assertEquals(utcMicros("2026-11-26T22:14:00.0053+00:00"), "2026-11-26T22:14:00.005300Z");
  assertEquals(utcMicros("2026-11-25T12:00:00.000001Z"), "2026-11-25T12:00:00.000001Z");
  // Another zone: the same instant in UTC, across a day.
  assertEquals(utcMicros("2026-11-30T05:00:00.5+07:00"), "2026-11-29T22:00:00.500000Z");
  assertEquals(utcMicros("2026-11-29 22:00:00.1-03"), "2026-11-30T01:00:00.100000Z");
  for (const bad of ["", "2026-11-27", "2026-11-27T10:30:00", "x", 5, null]) {
    let threw = false;
    try {
      utcMicros(bad);
    } catch {
      threw = true;
    }
    assert(threw, `not a time: ${bad}`);
  }
});

Deno.test("isUtcMicros: only the contract's form, and a real time", () => {
  assert(isUtcMicros("2026-11-28T18:40:00.093514Z"));
  assert(!isUtcMicros("2026-11-28T18:40:00Z"), "no fraction");
  assert(!isUtcMicros("2026-11-28T18:40:00.09351Z"), "5 digits");
  assert(!isUtcMicros("2026-11-28T18:40:00.093514+00:00"), "an offset");
  assert(!isUtcMicros("2026-02-31T00:00:00.000000Z"), "31 February");
  assert(!isUtcMicros("2026-11-28T24:00:00.000000Z"), "hour 24");
});

Deno.test("chars counts code points, as Postgres does", () => {
  assertEquals(chars("abc"), 3);
  assertEquals(chars("🐷"), 1);
  assertEquals(chars("อยาก"), 4);
});

Deno.test("bodyOf: JSON within the cap, else undefined", async () => {
  const post = (body: BodyInit) => new Request("http://x/", { method: "POST", body });
  assertEquals(await bodyOf(post('{"a":1}'), 100), { a: 1 });
  assertEquals(await bodyOf(post("not json"), 100), undefined);
  assertEquals(await bodyOf(post(`"${"x".repeat(200)}"`), 100), undefined);
  assertEquals(await bodyOf(post(new Uint8Array([0x22, 0xff, 0x22])), 100), undefined, "not UTF-8");
});
