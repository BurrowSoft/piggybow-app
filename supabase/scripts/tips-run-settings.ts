// What the staging run changes in tip_settings for its own run, and how it
// puts it back: its pure parts, apart from tips-run.ts, so they're tested.

/** tip_settings.daily_cap's own limit (the column's check). */
export const MAX_DAILY_CAP = 100_000;

/** The daily cap to run with: room for the run's own size (each week asked
 * counts one tip) above whichever is higher, the cap read or today's count
 * (earlier runs today may have taken the count past the cap). No count yet
 * today is 0. Null when the cap or the count isn't a whole number the column
 * allows, or the raise would pass its limit: then the run changes nothing.
 * The cap read is what's put back. */
export function liftedCap(
  was: unknown,
  runSize: number,
  usedToday: unknown = 0,
): { was: number; usedToday: number; during: number } | null {
  if (typeof was !== "number" || !Number.isInteger(was) || was < 0 || was > MAX_DAILY_CAP) return null;
  const used = usedToday ?? 0;
  if (typeof used !== "number" || !Number.isInteger(used) || used < 0) return null;
  const during = Math.max(was, used) + runSize;
  if (!Number.isInteger(runSize) || runSize < 1 || during > MAX_DAILY_CAP) return null;
  return { was, usedToday: used, during };
}

/** The settings as read before the run, to be put back after it. */
export type Settings = {
  model: string;
  enabled: boolean;
  perPerson: number;
  /** Null: no region named. */
  region: string | null;
  dailyCap: number;
};

/** [put] once, whoever asks first (the run's end, or a signal when the run is
 * cancelled): every later call gets the same answer. The answer is null when
 * it held, or why it didn't (never thrown). */
export function once(put: () => Promise<void>): () => Promise<string | null> {
  let answer: Promise<string | null> | undefined;
  return () =>
    answer ??= put().then(
      () => null,
      (error: unknown) => (error instanceof Error ? error.message : String(error)),
    );
}

/** The run's writes to tip_settings, one at a time, so a cancel can wait for
 * the one in flight before putting them back: otherwise a write that lands
 * after the put-back (the raise, say) would be left. After [stop], no new
 * write starts. */
export function settingsWriter(run: (sql: string) => Promise<unknown>) {
  let inFlight: Promise<unknown> = Promise.resolve();
  let stopped = false;
  return {
    write(sql: string): Promise<unknown> {
      if (stopped) return Promise.reject(new Error("stopping: tip_settings are being put back"));
      const written = inFlight.then(() => run(sql));
      inFlight = written.catch(() => {});
      return written;
    },
    /** No new write; resolves once the one in flight has settled. */
    async stop(): Promise<void> {
      stopped = true;
      await inFlight;
    },
  };
}

/** A cancel's put-back: no new write, the one in flight lands, then [put],
 * then [readBack] when put held. Null when all held, or what didn't. */
export async function cancelPutBack(
  writer: { stop(): Promise<void> },
  put: () => Promise<string | null>,
  readBack: () => Promise<string | null>,
): Promise<string | null> {
  await writer.stop();
  return (await put()) ?? (await readBack());
}

/** Runs [body], then [put] whatever happened: put's answer, and what the
 * body threw (undefined when nothing), for the caller to report and rethrow
 * after. */
export async function thenPutBack(
  body: () => Promise<void>,
  put: () => Promise<string | null>,
): Promise<{ thrown: unknown; putBack: string | null }> {
  let thrown: unknown = undefined;
  try {
    await body();
  } catch (error) {
    thrown = error ?? new Error("the run stopped");
  }
  return { thrown, putBack: await put() };
}

/** Null when the settings read back after the run are [was], or what
 * differs, each with the value left. */
export function restoreHeld(was: Settings, now: Record<string, unknown> | undefined): string | null {
  if (now === undefined) return "the settings couldn't be read back";
  const left: string[] = [];
  if (now.model !== was.model) left.push(`model left ${String(now.model)} (was ${was.model})`);
  if (now.enabled !== was.enabled) left.push(`enabled left ${String(now.enabled)} (was ${was.enabled})`);
  if (Number(now.per_person_daily) !== was.perPerson) {
    left.push(`per person left ${String(now.per_person_daily)} (was ${was.perPerson})`);
  }
  if ((now.region ?? null) !== was.region) left.push(`region left ${String(now.region)} (was ${String(was.region)})`);
  if (Number(now.daily_cap) !== was.dailyCap) left.push(`daily cap left ${String(now.daily_cap)} (was ${was.dailyCap})`);
  return left.length === 0 ? null : left.join("; ");
}
