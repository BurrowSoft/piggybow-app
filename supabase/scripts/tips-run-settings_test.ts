import { assert, assertEquals } from "../functions/pig-tip/test_util.ts";
import {
  cancelPutBack,
  liftedCap,
  MAX_DAILY_CAP,
  once,
  restoreHeld,
  type Settings,
  settingsWriter,
  thenPutBack,
} from "./tips-run-settings.ts";

Deno.test("the daily cap: the one read, raised by the run's size; anything else changes nothing", () => {
  assertEquals(liftedCap(300, 25), { was: 300, usedToday: 0, during: 325 });
  assertEquals(liftedCap(0, 25), { was: 0, usedToday: 0, during: 25 });
  assertEquals(liftedCap(MAX_DAILY_CAP - 25, 25), { was: MAX_DAILY_CAP - 25, usedToday: 0, during: MAX_DAILY_CAP });
  for (const bad of ["300", 300.5, -1, MAX_DAILY_CAP + 1, null, undefined, Number.NaN]) {
    assertEquals(liftedCap(bad, 25), null, String(bad));
  }
  assertEquals(liftedCap(MAX_DAILY_CAP - 24, 25), null, "past the column's limit");
  assertEquals(liftedCap(300, 0), null);
  assertEquals(liftedCap(300, 2.5), null);
});

Deno.test("the daily cap with today's count: room for the run above the count when earlier runs passed the cap", () => {
  // Earlier runs today took the count past the cap: the run still gets its size.
  assertEquals(liftedCap(300, 25, 321), { was: 300, usedToday: 321, during: 346 });
  // A count under the cap: the cap is the floor, as before.
  assertEquals(liftedCap(300, 25, 120), { was: 300, usedToday: 120, during: 325 });
  assertEquals(liftedCap(300, 25, 300), { was: 300, usedToday: 300, during: 325 });
  // No row yet today: 0.
  assertEquals(liftedCap(300, 25, undefined), { was: 300, usedToday: 0, during: 325 });
  assertEquals(liftedCap(300, 25, null), { was: 300, usedToday: 0, during: 325 });
  // A count that isn't a whole number, or a raise past the limit: nothing changes.
  for (const bad of ["321", 321.5, -1, Number.NaN]) assertEquals(liftedCap(300, 25, bad), null, String(bad));
  assertEquals(liftedCap(300, 25, MAX_DAILY_CAP - 24), null, "past the column's limit");
  // What's put back is always the cap read, never the count.
  assertEquals(liftedCap(300, 25, 999)?.was, 300);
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

/** A promise and its resolve, for a write held in flight. */
function deferred() {
  let resolve!: () => void;
  const promise = new Promise<void>((r) => (resolve = r));
  return { promise, resolve };
}

Deno.test("the run's writes go one at a time; after stop, the one in flight lands and no new one starts", async () => {
  const order: string[] = [];
  const first = deferred();
  const writer = settingsWriter(async (sql) => {
    order.push(`start ${sql}`);
    if (sql === "raise") await first.promise;
    order.push(`end ${sql}`);
  });
  const raise = writer.write("raise");
  const region = writer.write("region");
  await Promise.resolve();
  assertEquals(order, ["start raise"], "the second waits for the first");
  let stopped = false;
  const stop = writer.stop().then(() => (stopped = true));
  await Promise.resolve();
  assertEquals(stopped, false, "stop waits for the writes in flight");
  first.resolve();
  await Promise.all([raise, region, stop]);
  assertEquals(order, ["start raise", "end raise", "start region", "end region"]);
  let refused = false;
  await writer.write("later").catch(() => (refused = true));
  assertEquals(refused, true);
  assertEquals(order.includes("start later"), false, "nothing new is written after stop");

  // A failed write doesn't hold the stop up.
  const failing = settingsWriter(async () => {
    throw new Error("HTTP 500");
  });
  await failing.write("raise").catch(() => {});
  await failing.stop();
});

Deno.test("a cancel while the raise is in flight: the raise lands first, then the put-back, then the read-back", async () => {
  const order: string[] = [];
  const raised = deferred();
  const writer = settingsWriter(async () => {
    await raised.promise;
    order.push("raised");
  });
  const raise = writer.write("raise").catch(() => {});
  const put = once(async () => {
    order.push("put back");
  });
  const cancelled = cancelPutBack(writer, put, async () => {
    order.push("read back");
    return null;
  });
  await Promise.resolve();
  assertEquals(order, [], "nothing is put back while the raise is in flight");
  raised.resolve();
  assertEquals(await cancelled, null);
  await raise;
  assertEquals(order, ["raised", "put back", "read back"]);

  // A failed put-back answers its reason, and nothing is read back.
  const reads: string[] = [];
  const failed = await cancelPutBack(settingsWriter(async () => {}), once(async () => {
    throw new Error("HTTP 503");
  }), async () => {
    reads.push("read back");
    return null;
  });
  assertEquals(failed, "HTTP 503");
  assertEquals(reads, []);
  // A read-back that finds a value left answers it.
  assertEquals(
    await cancelPutBack(settingsWriter(async () => {}), once(async () => {}), async () => "daily cap left 325 (was 300)"),
    "daily cap left 325 (was 300)",
  );
});
