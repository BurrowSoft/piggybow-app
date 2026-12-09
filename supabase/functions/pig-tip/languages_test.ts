import contract from "../../contracts/pig-tip-request.json" with { type: "json" };
import noGuilt from "../../contracts/no-guilt.json" with { type: "json" };
import { checkTip, inLanguage } from "./filter.ts";
import staging from "../../fixtures/tips-staging-texts.json" with { type: "json" };
import { commonWordCounts, genderedWords, LANGUAGES, RULES, type TipLanguage, wordsOf } from "./languages.ts";
import { assert, assertEquals } from "./test_util.ts";

// Feature 47: tips in the five languages the app ships. Each language has
// tips that must pass (including words that only look like a count, advice
// or guilt), one that must be held back per rule, and the language check.

Deno.test("the contract's languages are the five, in languages.ts's order", () => {
  assertEquals(contract.languages, [...LANGUAGES]);
  assertEquals(Object.keys(noGuilt.by_language).sort(), LANGUAGES.filter((l) => l !== "en").sort());
});

const PASS: Record<TipLanguage, string[]> = {
  en: [
    "You could keep one evening this week for something that feels worth it.",
    "A cozy night in sounds lovely.", // no one's frequent words: not held back for that
  ],
  de: [
    "Vielleicht gönnst du dir diese Woche einen ruhigen Abend zu Hause.",
    "Du könntest dir etwas Schönes gönnen, das sich wirklich lohnt.",
    "Achte auf die kleinen Freuden, die sich gut angefühlt haben.", // achte: take care, not eighth
    "Plane deshalb einen freien Abend für dich ein.", // halb inside deshalb
    "Gönn dir einmal etwas, das sich gut anfühlt.", // einmal: once, allowed
    "Ein kleines Abenteuer am Wochenende kann sich lohnen.", // teuer inside Abenteuer, not Steuer
  ],
  es: [
    "Quizás podrías guardar un poco para un gusto que valga la pena.",
    "Esta semana podrías disfrutar algo sencillo que te haga bien.",
    "Una pausa antes de comprar puede ayudarte a ver qué vale la pena.",
    "Primero, date un momento tranquilo para ti hoy.", // primero: first, allowed
  ],
  fr: [
    "Tu pourrais garder une soirée tranquille pour toi cette semaine.",
    "Une petite pause avant un achat peut t'aider à voir ce qui compte.",
    "Un regard tout neuf sur ta semaine peut te faire du bien.", // neuf: new, not nine
    "Mets l'accent sur ce qui t'a fait plaisir cette semaine.", // cent inside accent
  ],
  pt: [
    "Talvez você possa guardar um pouco para algo que valha a pena.",
    "Uma pausa antes de comprar pode ajudar você a ver o que importa.",
    "Primeiro, respire fundo e veja o que fez bem para você.", // primeiro: first, allowed
    "Um pequeno gesto de cuidado com você pode fazer a semana mais leve.", // um: one, allowed
  ],
};

Deno.test("each language: kind tips in it pass, quotes and extra spaces gone", () => {
  for (const language of LANGUAGES) {
    for (const tip of PASS[language]) {
      assertEquals(checkTip(tip, language), { ok: true, tip }, `${language}: ${tip}`);
    }
  }
  assertEquals(
    checkTip("  „Du könntest dir heute etwas Ruhe gönnen.“ ", "de"),
    { ok: true, tip: "Du könntest dir heute etwas Ruhe gönnen." },
  );
  assertEquals(
    checkTip("« Tu pourrais garder une soirée pour toi. »", "fr"),
    { ok: true, tip: "Tu pourrais garder une soirée pour toi." },
  );
});

const HOLD: Record<Exclude<TipLanguage, "en">, Array<[string, string]>> = {
  de: [
    ["Du hast zweimal gespart, schön.", "number_word"],
    ["Fast die Hälfte ging an dein Essen.", "number_word"],
    ["Drei kleine Ausgaben haben sich gelohnt.", "number_word"],
    ["Du hast diese Woche zu viel ausgegeben.", "guilt"],
    ["Vergiss nicht, etwas zu sparen.", "guilt"],
    ["Du könntest über Aktien nachdenken.", "advice"],
    ["Ein Kredit könnte dir helfen.", "advice"],
    ["Denk an deine Steuererklärung.", "advice"],
    ["Ein Arzt könnte dir helfen.", "advice"],
  ],
  es: [
    ["Ahorraste dos veces esta semana.", "number_word"],
    ["La mitad de tus gastos fue comida.", "number_word"],
    ["Gastaste demasiado esta semana.", "guilt"],
    ["No olvides ahorrar algo.", "guilt"],
    ["Podrías invertir un poco este mes.", "advice"],
    ["Tu tarjeta de crédito puede esperar.", "advice"],
    ["Paga primero tu deuda.", "advice"],
  ],
  fr: [
    ["Tu as économisé deux fois cette semaine.", "number_word"],
    ["La moitié de tes dépenses est allée au repas.", "number_word"],
    ["Tu devrais faire attention à tes dépenses.", "guilt"],
    ["N’oublie pas de mettre un peu de côté.", "guilt"],
    ["Tu pourrais investir un peu chaque mois.", "advice"],
    ["Ta carte de crédit peut attendre.", "advice"],
    ["Pense à tes impôts cette semaine.", "advice"],
  ],
  pt: [
    ["Você guardou duas vezes nesta semana.", "number_word"],
    ["Metade dos seus gastos foi com comida.", "number_word"],
    ["Você deveria economizar mais.", "guilt"],
    ["Não esqueça de guardar um pouco.", "guilt"],
    ["Que tal investir um pouco por mês?", "advice"],
    ["Seu cartão de crédito pode esperar.", "advice"],
    ["Pague primeiro a sua dívida.", "advice"],
  ],
};

Deno.test("each language: counts in words, guilt and advice in it are held back", () => {
  for (const [language, cases] of Object.entries(HOLD)) {
    for (const [tip, why] of cases) {
      assertEquals(checkTip(tip, language as TipLanguage), { ok: false, why }, `${language}: ${tip}`);
    }
  }
});

Deno.test("the language rules that don't depend on the language still hold in each", () => {
  for (const language of LANGUAGES) {
    assertEquals(checkTip("Spare 3 Abende.", language).ok, false, language);
    assertEquals(checkTip("Un € de côté.", language), { ok: false, why: "money" }, language);
    assertEquals(checkTip("Tus gastos worth_it.", language), { ok: false, why: "label" }, language);
    assertEquals(checkTip("x".repeat(161), language), { ok: false, why: "long" }, language);
  }
});

Deno.test("a tip in another language than the one asked is held back", () => {
  const cases: Array<[TipLanguage, string]> = [
    ["de", PASS.en[0]],
    ["en", PASS.de[0]],
    ["es", PASS.pt[0]],
    ["pt", PASS.es[0]],
    ["fr", PASS.es[0]],
    ["es", PASS.fr[0]],
    ["de", PASS.fr[0]],
    ["pt", PASS.de[1]],
  ];
  for (const [language, tip] of cases) {
    assertEquals(checkTip(tip, language), { ok: false, why: "language" }, `${language}: ${tip}`);
  }
  // Another script, in any language.
  for (const language of LANGUAGES) {
    assertEquals(checkTip("เก็บออมวันละนิดก็ดีนะ", language), { ok: false, why: "language" }, language);
    assert(!inLanguage("Копить понемногу каждый день", language), language);
  }
});

Deno.test("the prompt's words are the filter's: each word to avoid is guilt, each number example a count", () => {
  for (const language of LANGUAGES) {
    if (language === "en") continue;
    const rules = RULES[language];
    assert(rules.avoid.length >= 10, `${language}: words to avoid`);
    for (const word of rules.avoid) {
      assertEquals(checkTip(word, language).ok, false, `${language}: ${word}`);
      assert(
        noGuilt.by_language[language].some((p) => new RegExp(p.pattern, "i").test(word)),
        `${language}: ${word} is one of its guilt patterns'`,
      );
    }
    for (const word of rules.numberExamples) {
      assertEquals(checkTip(word, language), { ok: false, why: "number_word" }, `${language}: ${word}`);
    }
  }
});

Deno.test("the frequent words: plenty in each language, lowercase, no repeats", () => {
  for (const language of LANGUAGES) {
    const common = RULES[language].common;
    assert(common.length >= 30, `${language}: ${common.length} words`);
    assertEquals(new Set(common).size, common.length, `${language}: a word twice`);
    for (const w of common) assertEquals(wordsOf(w), [w], `${language}: ${w} is one lowercase word`);
  }
  // Apostrophes and hyphens stay inside a word.
  assertEquals(wordsOf("C’est peut-être ça."), ["c'est", "peut-être", "ça"]);
  assertEquals(commonWordCounts("Du könntest dir etwas gönnen.").de, 4);
});

Deno.test("no common English word in another language's frequent words", () => {
  for (const language of LANGUAGES) {
    if (language === "en") continue;
    for (const w of ["a", "no", "as", "do", "son", "in", "on", "an", "is", "it", "to", "be", "me", "we", "was", "will"]) {
      assert(!RULES[language].common.includes(w), `${language}: ${w}`);
    }
  }
  // A short English tip of its own words only reads as English.
  assertEquals(checkTip("A walk, a book, a nap: small joys.", "en").ok, true);
  assertEquals(checkTip("No rush. A calm night in could feel nice.", "en").ok, true);
});

Deno.test("the gendered words about a person: listed for es, fr and pt; each example's \"not\" side uses one, its own side none", () => {
  for (const language of ["es", "fr", "pt"] as const) {
    const gender = RULES[language].gender!;
    assert(gender.words.length >= 10, language);
    for (const w of gender.words) assertEquals(wordsOf(w), [w], `${language}: ${w} is one lowercase word`);
    const [mine, not] = gender.example.split(", not ");
    assertEquals(genderedWords(mine, language), [], `${language}: ${mine}`);
    assert(genderedWords(not, language).length > 0, `${language}: ${not}`);
  }
  assertEquals(RULES.de.gender, undefined);
  assertEquals(RULES.en.gender, undefined);
  // The staging run's Spanish week 10, and a week described, not the person.
  assertEquals(genderedWords("algo pequeño que sí disfrutes y que te deje tranquilo", "es"), ["tranquilo"]);
  assertEquals(genderedWords("Tes petites mises de côté avancent tranquillement.", "fr"), []);
  // Listed, never held back: the filter doesn't read these.
  assertEquals(checkTip("Quizás podrías guardar un poco para una semana tranquila.", "es").ok, true);
});

Deno.test("an English word in a tip in another language holds it back; the list holds none of theirs", () => {
  // The Spanish staging tip, as the model wrote it.
  const tip = "Empezar la semana con un ahorro ya es un buen comienzo. Maybe puedes anotar cómo te sientes con cada gasto que vaya llegando.";
  assertEquals(checkTip(tip, "es"), { ok: false, why: "language" });
  assertEquals(checkTip(tip.replace("Maybe puedes", "Quizás puedas"), "es").ok, true);
  for (const [language, slipped] of [
    ["de", "Vielleicht gönnst du dir this Woche einen ruhigen Abend."],
    ["fr", "Tu pourrais garder une soirée tranquille pour toi, maybe ce week-end."],
    ["pt", "Talvez você possa guardar um pouco this semana para algo que valha a pena."],
  ] as const) {
    assertEquals(checkTip(slipped, language), { ok: false, why: "language" }, language);
  }
  // English's frequent words are the list: none is in another language's,
  // nor a word they all use.
  for (const w of ["plan", "a", "no", "e", "o"]) assert(!RULES.en.common.includes(w), w);
  for (const language of LANGUAGES) {
    if (language === "en") continue;
    for (const w of RULES.en.common) assert(!RULES[language].common.includes(w), `${language}: ${w}`);
  }
  // English itself is never held back for its own words.
  assertEquals(checkTip("Maybe keep one evening this week for something that feels worth it.", "en").ok, true);
});

Deno.test(`the staging tips: every one passes the filter but two with an English word slipped in, two French elisions missed and one "budget"`, () => {
  const held = staging.tips.filter((t) => !checkTip(t.text, t.language as TipLanguage).ok);
  assertEquals(staging.tips.length, 139);
  assertEquals(
    held.map((t) => [t.language, checkTip(t.text, t.language as TipLanguage)]),
    [
      ["es", { ok: false, why: "language" }],
      ["fr", { ok: false, why: "elision" }],
      ["fr", { ok: false, why: "elision" }],
      ["fr", { ok: false, why: "word" }],
      ["fr", { ok: false, why: "language" }],
    ],
  );
  const why = (t: { text: string; language: string }) => checkTip(t.text, t.language as TipLanguage);
  for (const t of held) {
    const v = why(t);
    if (!v.ok && v.why === "language") assert(wordsOf(t.text).includes("maybe"), t.text);
    else if (!v.ok && v.why === "word") assert(wordsOf(t.text).includes("budget"), t.text);
    else assert(/\bte (la )?offrir\b/.test(t.text), t.text);
  }
});

Deno.test("English words that are also theirs: Portuguese's \"for\" and \"some\", French's \"or\" pass; \"nice\" doesn't", () => {
  for (const [language, tip] of [
    ["pt", "Se for possível, guarde um pouco para algo que valha a pena."],
    ["pt", "Quando o cansaço some, você pode planejar a semana com calma."],
    ["pt", "No domingo, some os gastos da semana com calma e veja o que fez bem."],
    ["fr", "Or, tu as déjà mis de côté cette semaine, et ça fait du bien."],
  ] as const) {
    assertEquals(checkTip(tip, language), { ok: true, tip }, `${language}: ${tip}`);
  }
  // Each exception is one of English's frequent words, and only those
  // languages keep them; Spanish and German keep none.
  for (const language of ["pt", "fr"] as const) {
    for (const w of RULES[language].alsoOurs!) assert(RULES.en.common.includes(w), `${language}: ${w}`);
  }
  assertEquals(RULES.pt.alsoOurs, ["for", "some"]);
  assertEquals(RULES.fr.alsoOurs, ["or"]);
  assertEquals(RULES.es.alsoOurs, undefined);
  assertEquals(RULES.de.alsoOurs, undefined);
  // "c'est nice" is English slipped in.
  assertEquals(checkTip("Tu pourrais garder une soirée pour toi, c'est nice cette semaine.", "fr"), { ok: false, why: "language" });
});

Deno.test("French: a missed elision holds the tip back; a right one, h, y and a hyphen don't", () => {
  // French's staging tips, as the model wrote them.
  for (
    const tip of [
      "Ce week-end approche : tu pourrais repérer une petite dépense qui te fait du bien et te la offrir sereinement, en gardant un peu de place dans ton plan.",
      "Tu as mis un peu de côté cette semaine, et c'est déjà bien. Ce week-end, tu pourrais te offrir un petit plaisir qui te fera vraiment du bien.",
      "Si il te reste un moment, tu pourrais noter ce qui t'a fait du bien.",
      "Tu pourrais passer un moment avec le ami qui te fait du bien cette semaine.",
      "Tu pourrais garder ce que il te reste pour un moment qui te fait du bien.",
      "Je ai une idée pour toi : garde un petit moment rien que pour toi cette semaine.",
      "Ce ne est pas grave, tu pourrais garder un petit moment pour toi cette semaine.",
      "Garde un œil doux sur ta semaine, et le œil sur ce qui te fait du bien.",
      "Pense à ce qui te fait du bien, de où que tu partes cette semaine.",
    ]
  ) {
    assertEquals(checkTip(tip, "fr"), { ok: false, why: "elision" }, tip);
  }
  for (
    const tip of [
      "Ce week-end, tu pourrais te l'offrir sereinement, juste pour toi.",
      "Ce week-end, tu pourrais t'offrir un petit plaisir qui te fait du bien.",
      "Comme le héros de ta semaine, tu pourrais garder un peu de côté.",
      "Le yoga du dimanche pourrait te faire du bien cette semaine.",
      "Ce petit plaisir, garde-le encore un peu pour toi cette semaine.",
      "S'il te reste un moment, tu pourrais savourer ce qui t'a fait du bien.",
      "Ce petit plaisir, garde-le en réserve pour la fin de ta semaine.",
      "Ce petit plaisir, savoure-le avec quelqu'un qui compte pour toi.",
      "Cette pause, offre-la à toi-même cette semaine, tu le mérites.",
      "Est-ce une bonne idée de garder un moment pour toi cette semaine ?",
      "Pense à ce à quoi tu tiens, et garde-lui une petite place cette semaine.",
      "Un moment pour toi cette semaine ? Peut-être que oui, et ça fait du bien.",
      "Si elle te fait du bien, garde cette petite pause pour toi cette semaine.",
      "Choisis le ou les moments qui te font du bien cette semaine.",
      "Ce ou cela, garde ce qui te fait vraiment du bien cette semaine.",
      "Garde la ou les envies qui te font du bien pour la fin de semaine.",
    ]
  ) {
    // A "?" after a space goes out with U+00A0 before it.
    assertEquals(checkTip(tip, "fr"), { ok: true, tip: tip.replaceAll(" ?", "\u00a0?") }, tip);
  }
  // Only French has the check.
  for (const language of LANGUAGES) {
    if (language !== "fr") assertEquals(RULES[language].elision, undefined, language);
  }
});

Deno.test(`the app's word for the plan is "plan": "budget" and its kin hold a tip back in each other language`, () => {
  const held: Array<[TipLanguage, string]> = [
    // French staging round 5's #3, as the run printed it.
    ["fr", "Cette semaine, ton budget est presque atteint : et si tu choisissais, pour les jours qui restent, des petits plaisirs simples ?"],
    ["fr", "Budget presque atteint : et si tu gardais les jours qui restent tout simples ?"],
    ["fr", "Tes budgets de la semaine sont presque atteints, garde la suite toute simple."],
    ["de", "Dein Budget für diese Woche ist fast erreicht, halte die nächsten Tage einfach."],
    ["es", "Tu presupuesto de la semana está casi completo, guarda los días que quedan simples."],
    ["es", "Tus presupuestos de la semana están casi completos, guarda lo que queda simple."],
    ["pt", "Seu orçamento da semana está quase completo, deixe os próximos dias simples."],
    ["pt", "Os orçamentos da semana estão quase completos, deixe o resto simples."],
  ];
  for (const [language, tip] of held) assertEquals(checkTip(tip, language), { ok: false, why: "word" }, `${language}: ${tip}`);
  // The same word with c and a combining cedilla (U+0327) is the same word.
  const decomposed = "Seu orc\u0327amento da semana está quase completo, deixe os próximos dias simples.";
  assert(decomposed !== decomposed.normalize("NFC"), "the test text is decomposed");
  assertEquals(checkTip(decomposed, "pt"), { ok: false, why: "word" });
  // Whole words only: a word that merely contains one isn't held for it.
  const passes: Array<[TipLanguage, string]> = [
    ["fr", "Ton plan de la semaine est presque atteint : garde les jours qui restent tout simples."],
    ["es", "Tu plan de la semana está casi completo: guarda los días que quedan simples."],
    ["pt", "Seu plano da semana está quase completo: deixe os próximos dias simples."],
    ["de", "Dein Plan für diese Woche ist fast erreicht: halte die nächsten Tage einfach."],
  ];
  for (const [language, tip] of passes) assertEquals(checkTip(tip, language), { ok: true, tip: language === "fr" ? tip.replace(" :", "\u00a0:") : tip }, `${language}: ${tip}`);
  // English is as it was: its filter has no such words.
  assertEquals(RULES.en.planWords, undefined);
  const english = checkTip("Your budget for the week is nearly reached, so keep the rest simple.", "en");
  assert(english.ok || english.why !== "word", JSON.stringify(english));
});
