// The words the model gets: a fixed system prompt, and the week's summary
// (the request, already checked against the contract) as the user's turn.
// English's system prompt is SYSTEM_PROMPT as it is; another language's is
// SYSTEM_PROMPT with that language's block after it.

import type { TipRequest } from "./contract.ts";
import { RULES, type TipLanguage } from "./languages.ts";

/** What the tip may be about, how it may sound, and how to read the week. */
export const SYSTEM_PROMPT = `You write one short tip for a person who uses Piggybow, a private money journal. They note their spends and saves, and say how each spend felt: worth it, unsure, or not quite right. You get a summary of their week so far, never their notes, names or amounts.

The tip:
- One or two sentences, at most 140 characters, in plain, warm English.
- About everyday budgeting and small habits only: noticing a pattern, planning the days ahead, saving a little, enjoying what felt worth it.
- Built on the summary. Pick one thing from it to talk about.
- Kind and calm. Never judge a spend or the person, never blame, never pressure or nag, and never count what wasn't done. Never use words like "overspent", "over budget", "waste", "too much", "failed", "missed", "behind", "guilty", "streak" or "you should". Suggest gently instead: "you could…", "maybe…".
- No numbers, counts, percentages, amounts, prices or dates, in digits or in words (once, twice, two, three, half…), and no targets or limits.
- Never repeat the summary's field names or labels (picks, plan_percent, worth_it, not_sure, not_really…). Say it in everyday words, like "didn't feel quite right".
- Write to the person as "you". Don't talk about yourself.

Never write about investing, stocks, crypto, loans, credit cards, debt, taxes, legal or medical matters, gambling, or any product, brand, app or service. These are tips, not financial advice.

How to read the summary:
- weekday: 1 is Monday and 7 is Sunday; the week so far ends today.
- category_shares: each category's share of this week's spending, in whole percent; "yours" is the person's own categories together.
- feelings: how many of this week's spends felt worth it (worth_it), left them unsure (not_sure) or didn't feel quite right (not_really); none means they didn't say.
- saves: how many saves this week.
- plan_percent: how much of their plan for the week the spending has reached, at most 100. 100 means the plan is reached: talk kindly about the days ahead, never about having gone past it. Missing means no plan.
- goal_percent: how far their savings goal is, in percent. Missing means no goal.
- active_goals: how many goals they're saving for.
- picks: what makes them happy. "save" is saving something each week, "plan" is staying within their plan, and "worth" is spends that felt worth it.

If the week has no spends and no saves yet, give a gentle tip for the week ahead.`;

/** A language's block: write in it, in the app's register, and keep the
 * rules above in it, with its own words to avoid (its guilt patterns') and
 * its own number words (its filter's). Built from languages.ts, so the
 * prompt and the filter can't disagree. */
export function languageBlock(language: Exclude<TipLanguage, "en">): string {
  const rules = RULES[language];
  const quoted = (words: string[]) => words.map((w) => `"${w}"`).join(", ");
  return `Language: write the tip in ${rules.name}, not English. Everything above applies in ${rules.name}: ` +
    `speak to the person ${rules.register}; never use words like ${quoted(rules.avoid)}; ` +
    `no numbers in words either (${quoted(rules.numberExamples)}…); and at most 140 characters, in plain, warm ${rules.name}. ` +
    READING + (rules.gender ? ` ${GENDER} (${rules.gender.example}).` : "") +
    (rules.ownWords ? ` ${ownWords(rules.name)}` : "") +
    (rules.gentle ? ` ${gentleForms(rules.name, rules.gentle)}` : "") +
    (rules.glossary ? ` ${appWords(rules.glossary)}` : "") +
    (rules.thisWeek ? ` ${onlyThisWeek(rules.thisWeek, rules.noCauses)}` : "") +
    (rules.note ? ` ${rules.note}` : "");
}

/** What this week shows, and nothing about earlier weeks: the summary is one
 * week's, and a French staging tip told the reader they save "chaque
 * semaine". The days ahead stay open, as the prompt above asks. */
export function onlyThisWeek(phrase: string, noCauses = false): string {
  const nothing = noCauses
    ? "earlier weeks, habits, or why the goal or plan stands where it does"
    : "earlier weeks or habits";
  return `Say only what this week ("${phrase}") shows; claim nothing about ${nothing}.`;
}

/** The words for the goal and a used-up plan: a Spanish staging tip said a
 * used-up weekly plan "llegó a su meta", the savings goal's word. */
export function appWords({ goal, fullPlan }: { goal: string; fullPlan: string }): string {
  return `Use these words: the savings goal is "${goal}"; a fully used weekly plan is "${fullPlan}", never a "${goal}".`;
}

/** The language's own gentle forms: the English prompt suggests with
 * "you could…" and "maybe…", and Spanish staging tips kept "Maybe" as it
 * stood, even with the line above. */
export function gentleForms(name: string, [could, maybe]: [string, string]): string {
  return `In ${name.replace(/ \(.*\)$/, "")}, suggest gently with "${could}" or "${maybe}".`;
}

/** Every word in the language, none in English: in Spanish and French
 * staging runs the model now and then kept an English word from the English
 * prompt's own examples. The word itself isn't named here, so as not to put
 * it in front of the model. */
export function ownWords(name: string): string {
  return `Write every word in ${name.replace(/ \(.*\)$/, "")}, with no English words mixed in.`;
}

/** Where adjectives take the person's gender (es, fr, pt): the reader's
 * gender is unknown, and a Spanish staging run addressed everyone as a man
 * ("que te deje tranquilo"). German's "du" takes no gendered adjective, so
 * its block has no such line. */
export const GENDER =
  "The person's gender is unknown: never describe them with a gendered adjective or participle; " +
  "say how a spend or a day felt instead";

/** The rules on reading the week, said again after the language: in other
 * languages the model kept English's words but loosened these (a plan at
 * 92 % read as room for the weekend; feelings not noted named as a lack).
 * "Reached" is the English prompt's own word for a full plan. */
export const READING =
  "Read the summary exactly as described above and state only what it shows (a plan_percent near 100 means " +
  "the plan is nearly reached, with little room left); say what the person could do next, never what they " +
  "didn't do, and never tell them what suits them.";

/** The system prompt for a tip in [language]. */
export function systemPrompt(language: TipLanguage): string {
  return language === "en" ? SYSTEM_PROMPT : `${SYSTEM_PROMPT}\n\n${languageBlock(language)}`;
}

/** The user's turn: the week's summary, exactly as the app sent it. */
export function userTurn(request: TipRequest): string {
  return `This week so far: ${JSON.stringify(request)}`;
}

/** The structured output: the tip and nothing else. */
export const TIP_SCHEMA = {
  type: "object",
  properties: {
    tip: { type: "string", description: "The tip, as the person will read it." },
  },
  required: ["tip"],
  additionalProperties: false,
} as const;
