import { checkTip } from "./filter.ts";
import { LANGUAGES, RULES, wordsOf } from "./languages.ts";
import {
  appWords,
  GENDER,
  gentleForms,
  languageBlock,
  onlyThisWeek,
  ownWords,
  READING,
  SYSTEM_PROMPT,
  systemPrompt,
} from "./prompt.ts";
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
  assertEquals(RULES.fr.note, 'Use French elision: "t\'offrir", "l\'idée", "s\'il", and end a question with "\u00a0?".');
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
  assert(languageBlock("es").includes(`${ownWords(RULES.es.name)} `));
  assert(languageBlock("fr").endsWith(`${RULES.fr.note}`));
  assertEquals(RULES.de.ownWords, undefined);
  assertEquals(await sha256(languageBlock("de")), GERMAN_BLOCK_SHA256);
});

Deno.test("Spanish, French and Portuguese suggest gently in their own words, right after the own-words line", async () => {
  const lines = {
    es: 'In Spanish, suggest gently with "podrías…" or "quizás…".',
    fr: 'In French, suggest gently with "tu pourrais…" or "et si tu…".',
    pt: 'In Brazilian Portuguese, suggest gently with "você poderia…" or "talvez…".',
  };
  const english = new Set(RULES.en.common);
  for (const [language, line] of Object.entries(lines) as Array<["es" | "fr" | "pt", string]>) {
    const rules = RULES[language];
    assertEquals(gentleForms(rules.name, rules.gentle!), line);
    assert(languageBlock(language).includes(`${ownWords(rules.name)} ${line}`), language);
    // Neither form is English, word by word.
    for (const form of rules.gentle!) {
      assert(wordsOf(form).every((w) => !english.has(w)), `${language}: ${form}`);
    }
  }
  assert(languageBlock("es").includes(`${lines.es} `));
  assert(languageBlock("pt").endsWith(lines.pt));
  assert(languageBlock("fr").includes(`${lines.fr} `));
  assert(languageBlock("fr").endsWith(` ${RULES.fr.note}`));
  assertEquals(RULES.de.gentle, undefined);
  assertEquals(await sha256(languageBlock("de")), GERMAN_BLOCK_SHA256);
  assertEquals(await sha256(systemPrompt("en")), ENGLISH_PROMPT_SHA256);
});

Deno.test("tips that use the gentle forms pass their language's filter", () => {
  const tips = {
    es: ["Podrías guardar un ratito para ti esta semana.", "Quizás esta semana te venga bien una pausa tranquila."],
    fr: ["Tu pourrais garder un petit moment pour toi cette semaine.", "Et si tu prenais une pause douce cette semaine\u00a0?"],
    pt: ["Você poderia guardar um tempinho para você nesta semana.", "Talvez uma pausa tranquila te faça bem nesta semana."],
  };
  for (const [language, both] of Object.entries(tips) as Array<["es" | "fr" | "pt", string[]]>) {
    // The filter shows any whitespace as one plain space; French then puts
    // U+00A0 back before its "?", so these come out as written.
    for (const tip of both) {
      assertEquals(checkTip(tip, language), { ok: true, tip }, `${language}: ${tip}`);
    }
  }
});

/** Portuguese's block as its staging round 1 ran it. */
const PORTUGUESE_BLOCK_SHA256 = "033824ff44c8365edbfccf051eb9326d67e906ac78583ffc83eacca67f0ae37b";

Deno.test("Spanish says the word for the goal, and a used-up plan is complete, never a goal; the other blocks are as they ran", async () => {
  const line = 'Use these words: the savings goal is "meta"; a fully used weekly plan is "completo", never a "meta".';
  assertEquals(appWords(RULES.es.glossary!), line);
  assert(languageBlock("es").includes(`${gentleForms(RULES.es.name, RULES.es.gentle!)} ${line} `));
  for (const language of ["de", "fr", "pt"] as const) {
    assertEquals(RULES[language].glossary, undefined, language);
    assert(!languageBlock(language).includes("Use these words"), language);
  }
  assertEquals(await sha256(languageBlock("pt")), PORTUGUESE_BLOCK_SHA256);
  assertEquals(await sha256(languageBlock("de")), GERMAN_BLOCK_SHA256);
  assertEquals(await sha256(systemPrompt("en")), ENGLISH_PROMPT_SHA256);
});

Deno.test("Spanish and French say only what this week shows; Portuguese, German and English are as they ran", async () => {
  const lines = {
    es: 'Say only what this week ("esta semana") shows; claim nothing about earlier weeks or habits.',
    fr: 'Say only what this week ("cette semaine") shows; claim nothing about earlier weeks, habits, or why the goal or plan stands where it does.',
  };
  assertEquals(onlyThisWeek(RULES.es.thisWeek!), lines.es);
  assertEquals(onlyThisWeek(RULES.fr.thisWeek!, RULES.fr.noCauses), lines.fr);
  // Spanish's line is the one its round 7 passed with: no causes clause.
  assertEquals(RULES.es.noCauses, undefined);
  assert(languageBlock("es").endsWith(` ${appWords(RULES.es.glossary!)} ${lines.es}`));
  assert(languageBlock("fr").endsWith(` ${gentleForms(RULES.fr.name, RULES.fr.gentle!)} ${lines.fr} ${RULES.fr.note}`));
  for (const language of ["de", "pt"] as const) {
    assertEquals(RULES[language].thisWeek, undefined, language);
    assert(!languageBlock(language).includes("Say only what this week"), language);
  }
  assertEquals(await sha256(languageBlock("pt")), PORTUGUESE_BLOCK_SHA256);
  assertEquals(await sha256(languageBlock("de")), GERMAN_BLOCK_SHA256);
  assertEquals(await sha256(systemPrompt("en")), ENGLISH_PROMPT_SHA256);
});

/** Spanish's block as its staging round 7 ran it (it passed all three). */
const SPANISH_BLOCK_SHA256 = "8d7a091590b6945277c3dc1f4e5bc7c1e08fd6ebc0f4d4a2fc58928a9ba3388a";

Deno.test(`French suggests with "tu pourrais…" or "et si tu…" and ends a question with " ?"; Spanish, Portuguese, German and English are as they ran`, async () => {
  assert(languageBlock("fr").includes('In French, suggest gently with "tu pourrais…" or "et si tu…".'));
  assert(languageBlock("fr").endsWith('and end a question with "\u00a0?".'));
  assert(!languageBlock("fr").includes("peut-être"), "the old form is gone");
  assertEquals(await sha256(languageBlock("es")), SPANISH_BLOCK_SHA256);
  assertEquals(await sha256(languageBlock("pt")), PORTUGUESE_BLOCK_SHA256);
  assertEquals(await sha256(languageBlock("de")), GERMAN_BLOCK_SHA256);
  assertEquals(await sha256(systemPrompt("en")), ENGLISH_PROMPT_SHA256);
});
