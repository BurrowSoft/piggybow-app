// Two of the pig tips server's switches in public.tip_settings, each set on
// a run of its own and read back, through the Management API with the
// project's scoped token. The token is never printed.
//
// - region: names the one region tips are made in: REGION, as the
//   function's runtime reports it (SB_REGION). It's checked first, against
//   the rule tip_settings itself has (validRegion), and goes into the SQL
//   only if it passes and isn't "unknown" (the function's word for no
//   region).
// - enable: switches tips on. Refused while no region (or "unknown") is
//   named, so tips are never on before the region guard is set.
//
// Each prints tip_settings before and after (the server's own settings,
// never anyone's data), and fails when what it reads back isn't what it
// set.
//
//   SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… REGION=… deno run \
//     --allow-net=api.supabase.com \
//     --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF,REGION \
//     supabase/scripts/settings.ts region
//   SUPABASE_DEPLOY_TOKEN=… PROJECT_REF=… deno run \
//     --allow-net=api.supabase.com \
//     --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF \
//     supabase/scripts/settings.ts enable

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
 * it, then reads it back. Nothing is sent for a value it refuses, and the
 * value itself is never printed. */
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

/** Switches tips on, unless no region is named; then reads it back. */
async function enable(ref: string, token: string): Promise<boolean> {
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
  return (now?.enabled === true && validRegion(now?.region) !== null) ||
    no("Tips aren't on in the settings read back.");
}

if (import.meta.main) {
  const token = Deno.env.get("SUPABASE_DEPLOY_TOKEN") ?? "";
  const ref = Deno.env.get("PROJECT_REF") ?? "";
  const what = Deno.args.length === 1 ? Deno.args[0] : "";
  if (!token || !ref || (what !== "region" && what !== "enable")) {
    console.error("SUPABASE_DEPLOY_TOKEN, PROJECT_REF and one argument, region or enable, are needed");
    Deno.exit(2);
  }
  try {
    // REGION is read for region only: enable's run isn't allowed to read it.
    const done = what === "region"
      ? await setRegion(ref, token, Deno.env.get("REGION"))
      : await enable(ref, token);
    if (!done) Deno.exit(1);
  } catch (error) {
    console.error(`${what}: ${error instanceof Error ? error.message : error}`);
    Deno.exit(1);
  }
}
