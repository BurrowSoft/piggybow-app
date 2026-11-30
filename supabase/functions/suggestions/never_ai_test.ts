// Never to the AI: no suggestion reaches the tips function or a model. The
// tips function's sources never name a suggestion, and the suggestions
// functions' sources (theirs and what they share) never name the tips
// function, its database calls, a model or another function's address.

import { assert } from "../_shared/test_util.ts";

const here = new URL("../", import.meta.url);

async function sources(dir: string): Promise<{ name: string; text: string }[]> {
  const out: { name: string; text: string }[] = [];
  for await (const e of Deno.readDir(new URL(`${dir}/`, here))) {
    if (e.isFile && e.name.endsWith(".ts") && !e.name.endsWith("_test.ts") && e.name !== "test_util.ts") {
      out.push({ name: `${dir}/${e.name}`, text: await Deno.readTextFile(new URL(`${dir}/${e.name}`, here)) });
    }
  }
  return out;
}

Deno.test("the tips function never names a suggestion", async () => {
  const files = await sources("pig-tip");
  assert(files.some((f) => f.name === "pig-tip/handler.ts"), "pig-tip's sources were read");
  for (const f of files) assert(!/suggestion/i.test(f.text), `${f.name} names a suggestion`);
});

Deno.test("the suggestions functions never call the tips function or a model", async () => {
  const files = [
    ...(await sources("suggestions")),
    ...(await sources("admin-suggestions")),
    ...(await sources("_shared")),
  ];
  assert(files.length >= 6, "the suggestions sources were read");
  for (const f of files) {
    for (const banned of [/pig-tip/i, /anthropic/i, /take_tip/, /file_report/, /\/functions\/v1\//, /\bmodel\b.*\bcreate\b/]) {
      assert(!banned.test(f.text), `${f.name} matches ${banned}`);
    }
  }
});
