import noGuilt from "../../contracts/no-guilt.json" with { type: "json" };
import staging from "../../fixtures/tips-staging-texts.json" with { type: "json" };
import { checkTip, frenchSpacing, MAX_TIP_CHARS, validWhyDetail, whyDetail } from "./filter.ts";
import { RULES, type TipLanguage } from "./languages.ts";
import { assert, assertEquals } from "./test_util.ts";

Deno.test("a kind, short tip passes, without its quotes and extra spaces", () => {
  assertEquals(
    checkTip('  "Food led your week so far.   A home-cooked dinner could be a nice change."  '),
    { ok: true, tip: "Food led your week so far. A home-cooked dinner could be a nice change." },
  );
  assertEquals(checkTip("You could keep one evening this week for something that feels worth it.").ok, true);
});

Deno.test("held back: empty, long, numbers, money, advice, another language", () => {
  const cases: Array<[string, string]> = [
    ["   ", "empty"],
    ["a".repeat(MAX_TIP_CHARS + 1), "long"],
    ["Try to keep 3 evenings free.", "number"],
    ["A $ saved is a $ earned.", "money"],
    ["Keep it under half of your spending, around fifty %.", "money"],
    ["Maybe put a little into stocks.", "advice"],
    ["Paying off a credit card first could help.", "advice"],
    ["You could look at your loans.", "advice"],
    ["A doctor could help with that.", "advice"],
    ["เก็บออมวันละนิดก็ดีนะ", "language"],
  ];
  for (const [tip, why] of cases) assertEquals(checkTip(tip), { ok: false, why }, tip);
});

Deno.test("held back: counts in words, and the summary's own labels", () => {
  const cases: Array<[string, string]> = [
    ["You saved twice this week, and that's lovely.", "number_word"],
    ["Two saves this week is a lovely start.", "number_word"],
    ["You saved three times, nice.", "number_word"],
    ["About half of your spending went to food.", "number_word"],
    ["You're more than halfway to your goal.", "number_word"],
    ["Twenty-something small treats add up to a lot of joy.", "number_word"],
    ["Since your picks lean toward saving, you could keep it gentle.", "label"],
    ["A few spends felt not really, so you could pause before buying.", "label"],
    ["Some spends felt worth_it this week.", "label"],
    ["Your plan_percent is close.", "label"],
  ];
  for (const [tip, why] of cases) assertEquals(checkTip(tip), { ok: false, why }, tip);
});

Deno.test("each no-guilt pattern holds a tip back", () => {
  // One sentence per pattern, in the contract's order.
  const samples = [
    "You went over budget.",
    "Running behind is fine.",
    "You missed a day.",
    "That failed.",
    "You should try it.",
    "You overspent.",
    "You're over your plan.",
    "You shouldn't have.",
    "Keep your streak going!",
    "Such a waste.",
    "No guilt here.",
    "No shame in that.",
    "That was too much.",
    "A bad habit.",
    "So careless.",
    "Don’t forget it!",
    "You only saved once.",
  ];
  assertEquals(samples.length, noGuilt.patterns.length, "a sample for each pattern");
  noGuilt.patterns.forEach((p, i) => {
    assert(new RegExp(p.pattern, "i").test(samples[i]), `sample ${i} fits ${p.pattern}`);
    assertEquals(checkTip(samples[i]), { ok: false, why: "guilt" }, samples[i]);
  });
});

Deno.test("words that only look like advice, guilt, counts or labels are fine", () => {
  for (
    const tip of [
      "Give yourself credit for the saves this week.", // credit, not a credit card
      "A taxi home now and then is fine.", // taxi, not tax
      "Sharing a meal with friends could feel worth it.",
      "You could keep one evening for something that feels worth it.", // one: not a count here
      "Once the weekend comes, a cozy night in could feel good.", // once: not a count here
      "You could take a second look before buying.", // second: not a count here
      "Listen to what felt worth it; you often know.", // ten inside listen and often
      "Someone else's treat can feel worth it too.", // one inside someone
      "Pick a small treat that feels worth it.", // pick, not picks
      "If you're not sure about a spend, you could note how it felt.", // everyday words
    ]
  ) {
    assertEquals(checkTip(tip).ok, true, tip);
  }
});

Deno.test("a tip held for its language or an elision: what tripped it, from the lists, never the tip's words", () => {
  const cases: Array<[TipLanguage, string, string]> = [
    ["es", "Maybe puedes anotar lo que gastas en comida esta semana.", "english:maybe"],
    // The list's own entry, whatever the tip's case.
    ["es", "MAYBE puedes anotar lo que gastas en comida esta semana.", "english:maybe"],
    ["pt", "Você pode guardar um pouco, é nice para a semana.", "english:nice"],
    ["es", "Você pode guardar um pouco para a próxima semana, sem pressa.", "counts:en=0,de=0,es=2,fr=0,pt=6"],
    ["en", "Du könntest diese Woche einen ruhigen Abend für dich planen.", "counts:en=0,de=8,es=0,fr=1,pt=0"],
    ["fr", "Tu peux te offrir un petit plaisir cette semaine.", "elision:te+o"],
    ["fr", "Garde le été dans ton cœur, une pause douce cette semaine.", "elision:le+e"],
    ["fr", "Si il te reste un peu de temps, garde-le pour toi.", "elision:si+il"],
    ["fr", "si ils te font du bien, garde ces moments cette semaine.", "elision:si+il"],
    ["fr", "Garde un œil doux sur ta semaine, et le œil sur ce qui te fait du bien.", "elision:le+oe"],
    ["fr", "Garde ce qui te plaît, QUE IL fasse beau ou non cette semaine.", "elision:que+i"],
  ];
  for (const [language, tip, detail] of cases) {
    assertEquals(whyDetail(tip, language), detail, tip);
    assert(validWhyDetail(detail), detail);
  }
  // Letters that aren't Latin, any other hold, and a tip that goes out: none.
  assertEquals(whyDetail("เก็บออมวันละนิดก็ดีนะ", "es"), undefined);
  assertEquals(whyDetail("Gastaste demasiado esta semana.", "es"), undefined);
  assertEquals(whyDetail("You overspent on fun this week."), undefined);
  assertEquals(whyDetail("Puedes guardar un ratito para ti esta semana.", "es"), undefined);
});

Deno.test("the regression set's five held tips: what tripped each (none said for the plan's word)", () => {
  const details = staging.tips
    .filter((t) => !checkTip(t.text, t.language as TipLanguage).ok)
    .map((t) => whyDetail(t.text, t.language as TipLanguage));
  assertEquals(details, ["english:maybe", "elision:la+o", "elision:te+o", undefined, "english:maybe"]);
});

Deno.test("every elision French's pattern holds: its word and the letter after it, in ASCII", () => {
  const vowels = [..."aeiouàâäéèêëîïôöùûüœæ"];
  for (const v of [...vowels, ...vowels.map((c) => c.toUpperCase())]) {
    for (const word of ["je", "me", "te", "se", "le", "la", "de", "ne", "que", "ce"]) {
      const tip = `Pense à ce qui te fait du bien, ${word} ${v}rrive cette semaine.`;
      assertEquals(checkTip(tip, "fr"), { ok: false, why: "elision" }, tip);
      const detail = whyDetail(tip, "fr") ?? "";
      assert(validWhyDetail(detail) && /^[\x21-\x7e]+$/.test(detail), `${tip}: ${detail}`);
      assert(detail.startsWith(`elision:${word}+`), `${tip}: ${detail}`);
    }
  }
});

Deno.test("a detail has one of three shapes, each part from a fixed list; anything else fails", () => {
  for (const word of RULES.en.common) assert(validWhyDetail(`english:${word}`), word);
  for (const word of ["je", "me", "te", "se", "le", "la", "de", "ne", "que", "ce"]) {
    for (const next of ["a", "e", "i", "o", "u", "oe", "ae"]) assert(validWhyDetail(`elision:${word}+${next}`), word + next);
  }
  for (
    const ok of ["elision:si+il", "counts:en=0,de=0,es=2,fr=0,pt=6", "counts:en=12,de=0,es=0,fr=0,pt=0", "counts:en=0,de=0,es=0,fr=0,pt=0"]
  ) assert(validWhyDetail(ok), ok);
  const refused = [
    "",
    "english:",
    "english:Maybe",
    "english:MAYBE",
    "english:maybee",
    "english:puedes",
    "english:maybe ",
    " english:maybe",
    "english:maybe,nice",
    "english:maybe:nice",
    "English:maybe",
    "language:maybe",
    "maybe",
    "counts:en=0,de=0,es=2,fr=0",
    "counts:en=0,de=0,es=2,fr=0,pt=6,it=0",
    "counts:de=0,en=0,es=2,fr=0,pt=6",
    "counts:en=01,de=0,es=2,fr=0,pt=6",
    "counts:en=1000,de=0,es=2,fr=0,pt=6",
    "counts:en=x,de=0,es=2,fr=0,pt=6",
    "counts:en=-1,de=0,es=2,fr=0,pt=6",
    "counts:en=0;de=0;es=2;fr=0;pt=6",
    "counts:",
    "elision:te+é",
    "elision:te+œ",
    "elision:te+il",
    "elision:si+o",
    "elision:si+ils",
    "elision:tu+a",
    "elision:Te+o",
    "elision:te+o+x",
    "elision:te o",
    "elision:te+offrir",
    "elision:te+",
    "elision:+o",
    "elision:te+o ",
  ];
  for (const detail of refused) assert(!validWhyDetail(detail), JSON.stringify(detail));
});

Deno.test("French: a non-breaking space before ? ! : and ;, so a line never starts with the mark", () => {
  // The four marks, each after a plain space.
  assertEquals(frenchSpacing("Une pause ?"), "Une pause\u00a0?");
  assertEquals(frenchSpacing("Une pause !"), "Une pause\u00a0!");
  assertEquals(frenchSpacing("Une pause : un plaisir"), "Une pause\u00a0: un plaisir");
  assertEquals(frenchSpacing("Une pause ; un plaisir"), "Une pause\u00a0; un plaisir");
  assertEquals(frenchSpacing("Vraiment ?!"), "Vraiment\u00a0?!");
  // Already non-breaking: unchanged.
  assertEquals(frenchSpacing("Une pause\u00a0?"), "Une pause\u00a0?");
  // No space before the mark: nothing added.
  assertEquals(frenchSpacing("Une pause?"), "Une pause?");
  // A time and a link have no space before their marks: untouched.
  for (const s of ["à 12:30", "12:30:45", "https://example.com/a?b=c;d", "mailto:a@example.com", "https://example.com/?q=a!b"]) {
    assertEquals(frenchSpacing(s), s, s);
  }
  assertEquals(frenchSpacing("à 12:30, https://example.com/a?b=c;d"), "à 12:30, https://example.com/a?b=c;d");
  // Through the filter: a French tip goes out with it, whatever space the
  // model wrote (plain, several, or U+00A0 itself).
  for (const raw of [
    "Et si tu prenais une pause douce cette semaine ?",
    "Et si tu prenais une pause douce cette semaine   ?",
    "Et si tu prenais une pause douce cette semaine\u00a0?",
  ]) {
    assertEquals(
      checkTip(raw, "fr"),
      { ok: true, tip: "Et si tu prenais une pause douce cette semaine\u00a0?" },
      raw,
    );
  }
  // The other languages keep a plain space.
  assertEquals(
    checkTip("Talvez uma pausa tranquila te faça bem nesta semana ?", "pt"),
    { ok: true, tip: "Talvez uma pausa tranquila te faça bem nesta semana ?" },
  );
  assertEquals(
    checkTip("Quizás esta semana te venga bien una pausa tranquila ?", "es"),
    { ok: true, tip: "Quizás esta semana te venga bien una pausa tranquila ?" },
  );
  // The checks read the tip with plain spaces: the length is the same.
  assertEquals(frenchSpacing("a ?").length, "a ?".length);
});
