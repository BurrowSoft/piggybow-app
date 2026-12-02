import { LANGUAGES, RULES } from "./languages.ts";
import { GENDER, languageBlock, ownWords, READING, SYSTEM_PROMPT, systemPrompt } from "./prompt.ts";
import { assert, assertEquals } from "./test_util.ts";

/** SYSTEM_PROMPT's sha256 before the other languages came: English's tips
 * are asked for with the very same words. */
const ENGLISH_PROMPT_SHA256 = "38327a2ffbbbc33eb29caf1e73db581e0e79efbc27893af20308c6ff3787a6c3";

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.test("English: the system prompt as it was, byte for byte", async () => {
  assertEquals(systemPrompt("en"), SYSTEM_PROMPT);
  assertEquals(await sha256(SYSTEM_PROMPT), ENGLISH_PROMPT_SHA256);
});

Deno.test("another language: English's prompt, then its block, and nothing else", () => {
  for (const language of LANGUAGES) {
    if (language === "en") continue;
    assertEquals(systemPrompt(language), `${SYSTEM_PROMPT}\n\n${languageBlock(language)}`, language);
  }
});

Deno.test("each block: write in it, in the app's register, with its words to avoid and its number words", () => {
  const registers = { de: '"du"', es: '"tú"', fr: '"tu"', pt: '"você"' };
  for (const [language, register] of Object.entries(registers)) {
    const l = language as keyof typeof registers;
    const block = languageBlock(l);
    const rules = RULES[l];
    assert(block.startsWith(`Language: write the tip in ${rules.name}, not English.`), language);
    assert(block.includes(register), `${language}: ${register}`);
    for (const word of [...rules.avoid, ...rules.numberExamples]) {
      assert(block.includes(`"${word}"`), `${language}: ${word}`);
    }
    assert(block.includes("at most 140 characters"), language);
  }
  assertEquals(RULES.pt.name, "Brazilian Portuguese");
});

Deno.test("each block ends with the reading rules: only what the summary shows, a full plan as full, next steps not lacks", () => {
  assert(languageBlock("de").endsWith(` ${READING}`), "de");
  for (const language of ["es", "fr", "pt"] as const) {
    assert(languageBlock(language).includes(` ${READING} `), language);
  }
  assert(READING.includes("plan_percent near 100 means the plan is nearly reached"));
  assert(READING.includes("never what they didn't do"));
  assert(READING.includes("never tell them what suits them"));
  // English's prompt stays as it was: the rules are already in it.
  assert(!SYSTEM_PROMPT.includes(READING));
});

/** German's block before the gender note: it passed its staging run, and
 * stays byte for byte as it was. */
const GERMAN_BLOCK_SHA256 = "07283c00f815fb1791b46856e9a53378e4a48f3ad58dc6c132cd79e1eeee6243";

Deno.test("the gender note: Spanish, French and Portuguese have it with their own example; German's block is as it was", async () => {
  for (const language of ["es", "fr", "pt"] as const) {
    const example = RULES[language].gender!.example;
    assert(languageBlock(language).includes(` ${GENDER} (${example}).`), language);
  }
  assert(languageBlock("es").includes(`(${RULES.es.gender!.example}).`));
  assert(languageBlock("pt").includes(`(${RULES.pt.gender!.example}).`));
  assert(!languageBlock("de").includes(GENDER));
  assertEquals(RULES.de.gender, undefined);
  assertEquals(await sha256(languageBlock("de")), GERMAN_BLOCK_SHA256);
  assert(!SYSTEM_PROMPT.includes(GENDER));
});

Deno.test("French's block ends with its elision line; no other block has a note", () => {
  assertEquals(RULES.fr.note, 'Use French elision: "t\'offrir", "l\'idée", "s\'il".');
  assert(languageBlock("fr").endsWith(` ${RULES.fr.note}`));
  for (const language of ["de", "es", "pt"] as const) assertEquals(RULES[language].note, undefined, language);
});

Deno.test("Spanish, French and Portuguese ask for every word in their language; German's block is as it was", async () => {
  assertEquals(ownWords(RULES.es.name), "Write every word in Spanish, with no English words mixed in.");
  assertEquals(ownWords(RULES.pt.name), "Write every word in Brazilian Portuguese, with no English words mixed in.");
  for (const language of ["es", "fr", "pt"] as const) {
    const line = ownWords(RULES[language].name);
    assert(languageBlock(language).includes(` ${line}`), language);
    assert(!/maybe/i.test(line), `${language}: the leaked word isn't named`);
  }
  assert(languageBlock("es").endsWith(ownWords(RULES.es.name)));
  assert(languageBlock("fr").endsWith(`${ownWords(RULES.fr.name)} ${RULES.fr.note}`));
  assertEquals(RULES.de.ownWords, undefined);
  assertEquals(await sha256(languageBlock("de")), GERMAN_BLOCK_SHA256);
});
