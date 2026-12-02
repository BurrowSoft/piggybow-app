import { assert, assertEquals } from "../functions/pig-tip/test_util.ts";
import { liftedCap, MAX_DAILY_CAP, once, restoreHeld, type Settings, thenPutBack } from "./tips-run-settings.ts";

Deno.test("the daily cap: the one read, raised by the run's size; anything else changes nothing", () => {
  assertEquals(liftedCap(300, 25), { was: 300, during: 325 });
  assertEquals(liftedCap(0, 25), { was: 0, during: 25 });
  assertEquals(liftedCap(MAX_DAILY_CAP - 25, 25), { was: MAX_DAILY_CAP - 25, during: MAX_DAILY_CAP });
  for (const bad of ["300", 300.5, -1, MAX_DAILY_CAP + 1, null, undefined, Number.NaN]) {
    assertEquals(liftedCap(bad, 25), null, String(bad));
  }
  assertEquals(liftedCap(MAX_DAILY_CAP - 24, 25), null, "past the column's limit");
  assertEquals(liftedCap(300, 0), null);
  assertEquals(liftedCap(300, 2.5), null);
});

Deno.test("the settings go back once, whoever asks first; a failed put-back says why, never throws", async () => {
  let calls = 0;
  const put = once(async () => {
    calls++;
  });
  assertEquals(await Promise.all([put(), put()]), [null, null]);
  assertEquals(await put(), null);
  assertEquals(calls, 1);

  let tries = 0;
  const failing = once(async () => {
    tries++;
    throw new Error("HTTP 500");
  });
  assertEquals(await failing(), "HTTP 500");
  assertEquals(await failing(), "HTTP 500");
  assertEquals(tries, 1);
});

Deno.test("a run that throws still puts the settings back, then its throw is handed on", async () => {
  const order: string[] = [];
  const put = once(async () => {
    order.push("put");
  });
  const thrown = new Error("anonymous sign-in: HTTP 429");
  const after = await thenPutBack(async () => {
    order.push("body");
    throw thrown;
  }, put);
  assertEquals(order, ["body", "put"]);
  assert(after.thrown === thrown);
  assertEquals(after.putBack, null);

  // A run that ends well: put back after it, nothing thrown.
  const quiet = await thenPutBack(async () => {}, once(async () => {}));
  assertEquals(quiet, { thrown: undefined, putBack: null });

  // A failed put-back after a throw: both are there to report.
  const both = await thenPutBack(async () => {
    throw new Error("the weeks");
  }, once(async () => {
    throw new Error("HTTP 503");
  }));
  assertEquals((both.thrown as Error).message, "the weeks");
  assertEquals(both.putBack, "HTTP 503");
});

Deno.test("the settings read back: held, or what was left, with its value", () => {
  const was: Settings = { model: "claude-sonnet-5-5", enabled: false, perPerson: 1, region: null, dailyCap: 300 };
  const row = { model: "claude-sonnet-5-5", enabled: false, per_person_daily: 1, region: null, daily_cap: 300 };
  assertEquals(restoreHeld(was, row), null);
  assertEquals(restoreHeld(was, { ...row, daily_cap: 325 }), "daily cap left 325 (was 300)");
  assertEquals(
    restoreHeld(was, { ...row, enabled: true, per_person_daily: 25 }),
    "enabled left true (was false); per person left 25 (was 1)",
  );
  assertEquals(restoreHeld({ ...was, region: "us-east-1" }, { ...row, region: null }), "region left null (was us-east-1)");
  assertEquals(restoreHeld(was, undefined), "the settings couldn't be read back");
});
