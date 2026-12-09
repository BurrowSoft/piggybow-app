// The post-filter: the model's tip goes out only if it's short, kind, has no
// numbers, counts or money in it, none of the summary's own labels, isn't
// advice, and is in the language asked for. Anything else and the person
// sees the app's own tip for the day, in the app's language. The no-guilt
// patterns are tool/no_guilt.dart's, shared through
// supabase/contracts/no-guilt.json; the other lists are languages.ts's.

import noGuilt from "../../contracts/no-guilt.json" with { type: "json" };
import { commonWordCounts, LANGUAGES, RULES, type TipLanguage, wholeWords, wordsOf } from "./languages.ts";

/** The prompt asks for 140 characters at most; 160 leaves a margin. */
export const MAX_TIP_CHARS = 160;

type Lists = { guilt: RegExp[]; numberWords: RegExp; advice: RegExp; elision?: RegExp; planWords?: RegExp };

/** English's lists, exactly as before the other languages came (ASCII \b). */
function englishLists(): Lists {
  const en = RULES.en;
  return {
    guilt: noGuilt.patterns.map((p) => new RegExp(p.pattern, "i")),
    numberWords: new RegExp("\\b(" + en.numberWords.join("|") + ")\\b", "i"),
    advice: new RegExp("\\b(" + en.advice.join("|") + ")\\b", "i"),
  };
}

/** Another language's: its guilt patterns as no_guilt.dart writes them (they
 * use \b only next to ASCII letters), its words whole, Unicode-aware. */
function otherLists(language: Exclude<TipLanguage, "en">): Lists {
  const rules = RULES[language];
  return {
    guilt: noGuilt.by_language[language].map((p) => new RegExp(p.pattern, "i")),
    numberWords: wholeWords(rules.numberWords),
    advice: wholeWords(rules.advice),
    elision: rules.elision === undefined ? undefined : new RegExp(rules.elision, "iu"),
    planWords: rules.planWords === undefined ? undefined : wholeWords(rules.planWords),
  };
}

const LISTS = Object.fromEntries(
  LANGUAGES.map((l) => [l, l === "en" ? englishLists() : otherLists(l)]),
) as Record<TipLanguage, Lists>;

/** Money signs, and % (no figures at all). */
const money = /[$€£¥฿₩₹₫₱%]/;

/** The summary's own field names and labels: the prompt asks for everyday
 * words instead. A tip never needs an underscore, so any is a field name. */
const label = /_|\bpicks\b|\bnot really\b/i;

export type Verdict = { ok: true; tip: string } | { ok: false; why: string };

/** Per language, English's frequent words that aren't also its own words
 * (LanguageRules.alsoOurs): one in a tip asked in that language is an
 * English word slipped in (a Spanish staging tip began "Maybe puedes…"). */
const englishOnly = Object.fromEntries(
  LANGUAGES.map((l) => [l, new Set(RULES.en.common.filter((w) => !(RULES[l].alsoOurs ?? []).includes(w)))]),
) as Record<TipLanguage, Set<string>>;

/** Whether [tip] reads as [language]: Latin letters (accents included), no
 * English word in a tip in another language, and no other language's
 * frequent words outnumbering its own. A tip with none of anyone's frequent
 * words isn't held back for that. */
export function inLanguage(tip: string, language: TipLanguage): boolean {
  return languageSlip(tip, language) === null;
}

/** Null when [tip] reads as [language]; otherwise what tripped it, from the
 * lists only: English's own entry (the list's first the tip has, never the
 * tip's spelling), or every language's count. Nothing to say for letters
 * that aren't Latin. */
function languageSlip(tip: string, language: TipLanguage): { detail?: string } | null {
  const letters = tip.match(/\p{L}/gu) ?? [];
  const latin = letters.filter((c) => /\p{Script=Latin}/u.test(c)).length;
  if (letters.length === 0 || latin / letters.length < 0.95) return {};
  if (language !== "en") {
    const words = new Set(wordsOf(tip));
    const slipped = RULES.en.common.find((w) => englishOnly[language].has(w) && words.has(w));
    if (slipped !== undefined) return { detail: `english:${slipped}` };
  }
  const counts = commonWordCounts(tip);
  if (LANGUAGES.every((other) => counts[other] <= counts[language])) return null;
  return { detail: `counts:${LANGUAGES.map((l) => `${l}=${counts[l]}`).join(",")}` };
}

/** French elision, as a held tip's detail names it: the word that should
 * have elided, and the letter after it without its accent (a header is
 * ASCII; œ and æ as oe and ae), or "il" after "si". */
const ELIDED = ["je", "me", "te", "se", "le", "la", "de", "ne", "que", "ce"];
const NEXT = ["a", "e", "i", "o", "u", "oe", "ae"];

function elisionSlip(tip: string, elision: RegExp): string | undefined {
  const said = elision.exec(tip)?.[0].toLowerCase().split(/\s+/);
  if (said === undefined) return undefined;
  if (said[0] === "si") return "elision:si+il";
  const word = ELIDED.find((w) => w === said[0]);
  const plain = (said[1] ?? "").normalize("NFD").replace(/\p{M}/gu, "").replace("œ", "oe").replace("æ", "ae");
  const next = NEXT.find((n) => n === plain);
  return word !== undefined && next !== undefined ? `elision:${word}+${next}` : undefined;
}

/** For a tip [checkTip] holds back for its language or a French elision,
 * what tripped it, in one of [validWhyDetail]'s shapes: never the tip's own
 * words. Undefined for a tip that goes out, or one held for anything else. */
export function whyDetail(raw: string, language: TipLanguage = "en"): string | undefined {
  const verdict = checkTip(raw, language);
  if (verdict.ok) return undefined;
  const tip = shown(raw);
  const elision = LISTS[language].elision;
  if (verdict.why === "language") return languageSlip(tip, language)?.detail;
  if (verdict.why === "elision" && elision !== undefined) return elisionSlip(tip, elision);
  return undefined;
}

const COUNTS = new RegExp(`^counts:${LANGUAGES.map((l) => `${l}=(?:0|[1-9]\\d{0,2})`).join(",")}$`);

/** Whether [detail] has one of a held tip's three detail shapes, each part
 * from a fixed list: English's entry, as the list writes it
 * ("english:maybe"); the five languages' counts, in order
 * ("counts:en=0,de=0,es=1,fr=0,pt=2"); or French elision's word and the
 * letter after it ("elision:te+o", "elision:si+il"). */
export function validWhyDetail(detail: string): boolean {
  if (detail.startsWith("english:")) return RULES.en.common.includes(detail.slice("english:".length));
  if (detail === "elision:si+il") return true;
  const elided = /^elision:([a-z]+)\+([a-z]+)$/.exec(detail);
  if (elided !== null) return ELIDED.includes(elided[1]) && NEXT.includes(elided[2]);
  return COUNTS.test(detail);
}

/** The tip as shown: quotes and extra spaces gone. */
function shown(raw: string): string {
  return raw
    .replace(/\s+/g, " ")
    .trim()
    .replace(/^["“”'«»„]+|["“”'«»„]+$/g, "")
    .trim();
}

/** French typography: the plain space before ? ! : and ; becomes U+00A0, so
 * a line never starts with the mark. Only a space already there changes: a
 * time ("12:30") or a link's "?" and ":" have none, and stay as they are. */
export function frenchSpacing(tip: string): string {
  return tip.replace(/ ([?!:;])/g, "\u00a0$1");
}

/** The tip as shown (quotes and extra spaces gone), or why it's held back.
 * The checks read it with plain spaces; a French tip then goes out with
 * [frenchSpacing]'s non-breaking ones (the same length). */
export function checkTip(raw: string, language: TipLanguage = "en"): Verdict {
  const lists = LISTS[language];
  const tip = shown(raw);
  if (tip.length === 0) return { ok: false, why: "empty" };
  if (tip.length > MAX_TIP_CHARS) return { ok: false, why: "long" };
  if (/\d/.test(tip)) return { ok: false, why: "number" };
  if (money.test(tip)) return { ok: false, why: "money" };
  if (lists.numberWords.test(tip)) return { ok: false, why: "number_word" };
  if (label.test(tip)) return { ok: false, why: "label" };
  // Composed first, so "orçamento" written with c and a combining cedilla is
  // the same word.
  if (lists.planWords?.test(tip.normalize("NFC"))) return { ok: false, why: "word" };
  if (lists.guilt.some((r) => r.test(tip))) return { ok: false, why: "guilt" };
  if (lists.advice.test(tip)) return { ok: false, why: "advice" };
  if (!inLanguage(tip, language)) return { ok: false, why: "language" };
  if (lists.elision?.test(tip)) return { ok: false, why: "elision" };
  return { ok: true, tip: language === "fr" ? frenchSpacing(tip) : tip };
}
