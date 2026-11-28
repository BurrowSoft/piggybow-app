// The region guard, live, on a project where tips have just been switched
// on: what enable ends with. The handler checks the region only once the
// settings say on, so nothing before enable can test it.
//
// 1. pig-tip must answer 401 to a call with no user, or no user is made.
// 2. One anonymous sign-up (the publishable key).
// 3. A tip asked for one made-up week (supabase/fixtures/tips-run.json),
//    pinned with x-region to the settings' region: it must get past the
//    guard (a tip, or a 204 for any reason but the region).
// 4. The same, pinned to another region: it must get a 204 "region".
// 5. Whatever happened: that user forgotten (pig-tip's /forget, 204).
//
// It returns the lines for the job's log, and whether every answer held.

import fixtures from "../fixtures/tips-run.json" with { type: "json" };

/** Another region the function runs in, never [home]. us-west-2 is where
 * staging's run reached the function, pinned and not. */
export function elsewhere(home: string): string {
  return home === "us-west-2" ? "us-east-1" : "us-west-2";
}

export type GuardCheck = { held: boolean; lines: string[] };

export async function liveGuard(ref: string, anon: string, region: string): Promise<GuardCheck> {
  const base = `https://${ref}.supabase.co`;
  const probe = await fetch(`${base}/functions/v1/pig-tip`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: "{}",
  });
  await probe.body?.cancel();
  if (probe.status !== 401) {
    return { held: false, lines: [`- pig-tip with no user: ${probe.status}, not 401; no user was made.`] };
  }

  const lines: string[] = [];
  const failures: string[] = [];
  let access = "";
  let forgot = "not reached";
  try {
    const signup = await fetch(`${base}/auth/v1/signup`, {
      method: "POST",
      headers: { apikey: anon, "Content-Type": "application/json" },
      body: "{}",
    });
    if (!signup.ok) {
      await signup.body?.cancel();
      throw new Error(`anonymous sign-in: HTTP ${signup.status}`);
    }
    access = String((await signup.json()).access_token ?? "");
    if (!access) throw new Error("anonymous sign-in: no access token");

    /** One tip asked for, pinned to [pin]; the answer's status and headers. */
    const ask = async (pin: string) => {
      const res = await fetch(`${base}/functions/v1/pig-tip`, {
        method: "POST",
        headers: {
          apikey: anon,
          Authorization: `Bearer ${access}`,
          "Content-Type": "application/json",
          "x-region": pin,
        },
        body: JSON.stringify(fixtures.weeks[0].request),
      });
      await res.body?.cancel();
      return {
        status: res.status,
        why: res.headers.get("x-tip-why") ?? "none",
        guardSays: res.headers.get("x-tip-region") ?? "",
        ranIn: res.headers.get("x-sb-edge-region") ?? "?",
      };
    };

    const home = await ask(region);
    lines.push(`- Pinned to ${region}: ${home.status}, why ${home.why} (ran in ${home.ranIn}).`);
    if (home.status !== 200 && !(home.status === 204 && home.why !== "region")) {
      failures.push(`pinned to ${region}: ${home.status} why ${home.why}, not a tip or a 204 past the guard`);
    }
    const away = elsewhere(region);
    const other = await ask(away);
    lines.push(
      `- Pinned to ${away}: ${other.status}, why ${other.why}` +
        `${other.guardSays ? `, the guard saw ${other.guardSays}` : ""} (ran in ${other.ranIn}).`,
    );
    if (other.status !== 204 || other.why !== "region") {
      failures.push(`pinned to ${away}: ${other.status} why ${other.why}, not 204 region`);
    }
  } catch (error) {
    failures.push(`the check stopped: ${error instanceof Error ? error.message : String(error)}`);
  } finally {
    // Whatever happened above, once there's a user.
    if (access) {
      try {
        const forget = await fetch(`${base}/functions/v1/pig-tip/forget`, {
          method: "POST",
          headers: { apikey: anon, Authorization: `Bearer ${access}` },
        });
        await forget.body?.cancel();
        forgot = String(forget.status);
      } catch (error) {
        forgot = `no answer (${error instanceof Error ? error.message : String(error)})`;
      }
    }
  }
  lines.push(`- The check's user forgotten (pig-tip/forget): ${forgot} (204 expected).`);
  if (access && forgot !== "204") failures.push(`forget answered ${forgot}, not 204`);
  for (const f of failures) lines.push(`- Failed: ${f}.`);
  return { held: failures.length === 0, lines };
}
