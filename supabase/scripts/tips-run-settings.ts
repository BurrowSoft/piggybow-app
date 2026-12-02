// What the staging run changes in tip_settings for its own run, and how it
// puts it back: its pure parts, apart from tips-run.ts, so they're tested.

/** tip_settings.daily_cap's own limit (the column's check). */
export const MAX_DAILY_CAP = 100_000;

/** The daily cap to run with: the one read, raised by the run's own size
 * (each week asked counts one tip). Null when what was read isn't a whole
 * number the column allows, or the raise would pass its limit: then the run
 * changes nothing. */
export function liftedCap(was: unknown, runSize: number): { was: number; during: number } | null {
  if (typeof was !== "number" || !Number.isInteger(was) || was < 0 || was > MAX_DAILY_CAP) return null;
  if (!Number.isInteger(runSize) || runSize < 1 || was + runSize > MAX_DAILY_CAP) return null;
  return { was, during: was + runSize };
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
