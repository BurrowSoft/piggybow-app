// The pig tips server's switches in public.tip_settings, each set on a run
// of its own and read back, through the Management API with the project's
// scoped token. The token is never printed.
//
// - region: names the one region tips are made in: REGION, as the
//   function's runtime reports it (SB_REGION). It's checked first, against
//   the rule tip_settings itself has (validRegion), and goes into the SQL
//   only if it passes and isn't "unknown" (the function's word for no
//   region).
// - enable: switches tips on. Refused while no region (or "unknown") is
//   named, so tips are never on before the region guard is set. It ends
//   with the guard checked live (live-guard.ts, with ANON_KEY): unless every
//   answer holds, tips go off again in the same run, and it fails.
// - disable: switches tips off, whatever else the settings say. The kill
//   switch in one run.
//
// Each prints tip_settings before and after (the server's own settings,
// never anyone's data), and fails when what it reads back isn't what it
// set.
//
//   SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… REGION=… deno run \
//     --allow-net=api.supabase.com \
//     --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF,REGION \
//     supabase/scripts/settings.ts region
//   SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… ANON_KEY=… deno run \
//     --allow-net=api.supabase.com,<ref>.supabase.co \
//     --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF,ANON_KEY \
//     supabase/scripts/settings.ts enable
//   SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… deno run \
//     --allow-net=api.supabase.com \
//     --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF \
//     supabase/scripts/settings.ts disable

import { liveGuard } from "./live-guard.ts";
import { runSql } from "./sql.ts";

/** A region name as tip_settings' own check allows it. */
const REGION = /^[a-z0-9-]{1,40}$/;

/** [value] when it's a region name tip_settings allows (1 to 40 of a-z, 0-9
 * and -), else null. Only a value this returns is ever put in SQL. */
export function validRegion(value: unknown): string | null {
  return typeof value === "string" && REGION.test(value) ? value : null;
}

type Settings = { enabled?: unknown; region?: unknown; model?: unknown };

/** The settings row, or undefined when there's none. */
async function settingsOf(ref: string, token: string): Promise<Settings | undefined> {
  const rows = await runSql(
    ref,
    token,
    "select enabled, region, model from public.tip_settings where id = 1",
  );
  return Array.isArray(rows) ? (rows[0] as Settings | undefined) : undefined;
}

/** The settings as a line for the job's log. */
function shown(s: Settings | undefined): string {
  return s ? `enabled ${s.enabled}, region ${s.region ?? "none"}, model ${s.model}` : "no settings row";
}

/** Prints why, and fails. */
function no(why: string): false {
  console.error(why);
  return false;
}

/** Names [value] as the one region tips are made in, if validRegion allows
 * it, then reads it back. Nothing is sent for a value it refuses. (A region
 * isn't secret: the settings lines print it.) */
async function setRegion(ref: string, token: string, value: string | undefined): Promise<boolean> {
  const region = validRegion(value);
  if (region === null) {
    return no("REGION must be 1 to 40 characters, each a-z, 0-9 or -, as tip_settings allows.");
  }
  // The function's word for a runtime that names no region: as the
  // settings' region it would turn every tip away.
  if (region === "unknown") return no("REGION can't be unknown: name the region itself.");
  const was = await settingsOf(ref, token);
  console.log(`tip_settings before: ${shown(was)}`);
  if (!was) return no("No settings row: deploy first.");
  await runSql(
    ref,
    token,
    `update public.tip_settings set region = '${region}', updated_at = now() where id = 1`,
  );
  const now = await settingsOf(ref, token);
  console.log(`tip_settings after: ${shown(now)}`);
  return now?.region === region || no(`The region read back isn't ${region}.`);
}

/** Switches tips off, then reads it back. No precondition: the kill switch. */
async function disable(ref: string, token: string): Promise<boolean> {
  const was = await settingsOf(ref, token);
  console.log(`tip_settings before: ${shown(was)}`);
  await runSql(ref, token, "update public.tip_settings set enabled = false, updated_at = now() where id = 1");
  const now = await settingsOf(ref, token);
  console.log(`tip_settings after: ${shown(now)}`);
  if (!now) return no("No settings row: nothing to switch off (the function gives no tip without one).");
  return now.enabled === false || no("Tips aren't off in the settings read back.");
}

/** Switches tips on, unless no region is named, and reads it back. Then it
 * checks the guard live, and switches tips off again unless every answer
 * held. */
async function enable(ref: string, token: string, anon: string): Promise<boolean> {
  const was = await settingsOf(ref, token);
  console.log(`tip_settings before: ${shown(was)}`);
  if (!was) return no("No settings row: deploy first.");
  if (validRegion(was.region) === null || was.region === "unknown") {
    return no(
      "Refused: tip_settings names no region yet. Name it first (region), " +
        "so tips are only ever made in that one region.",
    );
  }
  // The region is required again in the update itself, in case it was
  // cleared since the read.
  await runSql(
    ref,
    token,
    "update public.tip_settings set enabled = true, updated_at = now() where id = 1 and region is not null",
  );
  const now = await settingsOf(ref, token);
  console.log(`tip_settings after: ${shown(now)}`);
  const region = validRegion(now?.region);
  if (now?.enabled !== true || region === null || region === "unknown") {
    await disable(ref, token);
    return no("Tips weren't on with a region in the settings read back, so they're off again.");
  }
  let guard: { held: boolean; lines: string[] };
  try {
    guard = await liveGuard(ref, anon, region);
  } catch (error) {
    guard = {
      held: false,
      lines: [`- The live check stopped: ${error instanceof Error ? error.message : error}.`],
    };
  }
  console.log(`The region guard, live:\n${guard.lines.join("\n")}`);
  if (guard.held) return true;
  console.log("The guard didn't answer as it must: switching tips off again.");
  await disable(ref, token);
  return no("Refused: the region guard didn't hold, so tips are off.");
}

if (import.meta.main) {
  const token = Deno.env.get("SUPABASE_DEPLOY_TOKEN") ?? "";
  const ref = Deno.env.get("PROJECT_REF") ?? "";
  const what = Deno.args.length === 1 ? Deno.args[0] : "";
  if (!token || !ref || !["region", "enable", "disable"].includes(what)) {
    console.error(
      "SUPABASE_DEPLOY_TOKEN, PROJECT_REF and one argument, region, enable or disable, are needed",
    );
    Deno.exit(2);
  }
  // REGION is read for region only, and ANON_KEY for enable only: the other
  // runs aren't allowed to read them.
  const anon = what === "enable" ? Deno.env.get("ANON_KEY") ?? "" : "";
  if (what === "enable" && !anon) {
    console.error("enable needs ANON_KEY for its live check");
    Deno.exit(2);
  }
  try {
    const done = what === "region"
      ? await setRegion(ref, token, Deno.env.get("REGION"))
      : what === "enable"
      ? await enable(ref, token, anon)
      : await disable(ref, token);
    if (!done) Deno.exit(1);
  } catch (error) {
    console.error(`${what}: ${error instanceof Error ? error.message : error}`);
    Deno.exit(1);
  }
}
