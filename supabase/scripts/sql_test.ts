import { countsOnly } from "./sql.ts";
import { assertEquals } from "../functions/_shared/test_util.ts";

Deno.test("countsOnly prints numbers only, never anything that could be data", () => {
  assertEquals(countsOnly([{ forgotten: 3 }]), "forgotten=3");
  assertEquals(countsOnly([{ a: 1, b_c: 0 }, { a: 2 }]), "a=1 b_c=0 a=2");
  for (
    const rows of [
      null,
      [],
      [{}],
      [{ forgotten: "3" }],
      [{ body: "an idea" }],
      [{ forgotten: 3, id: "5a000000-0000-4000-8000-000000000001" }],
      [{ "Bad Name": 1 }],
      [3],
      { forgotten: 3 },
    ]
  ) {
    assertEquals(countsOnly(rows), null, JSON.stringify(rows));
  }
});
