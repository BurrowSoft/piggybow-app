// After a deploy: each function answers, and refuses a call that has no
// user or no key. No token or key is sent or needed.
//   pig-tip            no user: 401
//   suggestions        no user: 401
//   admin-suggestions  no key: 401 unauthorized, or 503 not_configured while
//                      the project's admin secrets aren't set (never open)
//
//   PROJECT_REF=… deno run --allow-net --allow-env=PROJECT_REF supabase/scripts/smoke.ts

const ref = Deno.env.get("PROJECT_REF");
if (!ref) {
  console.error("PROJECT_REF is needed");
  Deno.exit(2);
}

async function call(path: string): Promise<{ status: number; error: string }> {
  const res = await fetch(`https://${ref}.supabase.co/functions/v1/${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: "{}",
  });
  const text = await res.text();
  let error = "";
  try {
    const body = JSON.parse(text);
    if (typeof body?.error === "string" && /^[a-z_]{1,32}$/.test(body.error)) error = body.error;
  } catch {
    // Not JSON: no code to show.
  }
  return { status: res.status, error };
}

let failed = false;
for (const path of ["pig-tip", "suggestions/list"]) {
  const r = await call(path);
  console.log(`${path} with no user: ${r.status}`);
  if (r.status !== 401) failed = true;
}
const admin = await call("admin-suggestions");
console.log(`admin-suggestions with no key: ${admin.status} ${admin.error}`);
if (
  !(admin.status === 401 && admin.error === "unauthorized") &&
  !(admin.status === 503 && admin.error === "not_configured")
) {
  failed = true;
}
if (failed) Deno.exit(1);
