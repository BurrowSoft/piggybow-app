// The languages a tip is written in: the contract's list, and for each what
// the prompt adds and what the filter checks. English's prompt and filter
// lists are the ones the function had before the other four came; the
// others' guilt patterns are tool/no_guilt.dart's (no-guilt.json), the rest
// is here. A word in a list only ever holds a tip back: a false hit costs
// the person a built-in tip that day, never a wrong one.

export const LANGUAGES = ["en", "de", "es", "fr", "pt"] as const;
export type TipLanguage = (typeof LANGUAGES)[number];

export function isTipLanguage(value: unknown): value is TipLanguage {
  return LANGUAGES.includes(value as TipLanguage);
}

export type LanguageRules = {
  /** The language as the prompt names it. */
  name: string;
  /** How the tip speaks to the person: the app's own register. */
  register: string;
  /** Words the prompt says never to use: each is one this language's guilt
   * patterns hold back (a test checks). */
  avoid: string[];
  /** Number words the prompt gives as examples: each one the filter holds
   * back (a test checks). */
  numberExamples: string[];
  /** Counts and shares in words, as regex alternatives. Each language's
   * "one", "once", "first" and "second" stay allowed, as in English: in a
   * tip they're rarely a count. */
  numberWords: string[];
  /** Topics a tip never touches (tips, not advice), as regex alternatives. */
  advice: string[];
  /** Short, frequent words, for telling the five apart: a tip is held back
   * when another language's words outnumber its own. A word may be in two
   * lists (it counts for both), but never a common English one in another
   * language's ("a", "no", "as", "do", "son"): a short English tip would
   * read as that language. */
  common: string[];
  /** Where adjectives take the person's gender (es, fr, pt): the prompt's
   * example of saying it without one, and the gendered words about a person
   * that the staging run lists for a reader to check. They never hold a tip
   * back: a tip may use them of a day or a week ("una semana tranquila"). */
  gender?: { example: string; words: string[] };
  /** English's frequent words that are also words in this language, so one
   * in a tip here isn't an English word slipped in. */
  alsoOurs?: string[];
  /** A grammar slip that holds a tip back (why: "elision"), as a pattern:
   * French's mandatory elision missed ("te offrir" for "t'offrir"). */
  elision?: string;
  /** One more line at the end of this language's block. */
  note?: string;
  /** The block asks for every word in this language, none in English: where
   * English words leaked into staging tips (es, fr; pt alongside). */
  ownWords?: boolean;
  /** Words the app never uses for the weekly plan, held back as whole words
   * (why: "word"): a tip says "plan". A French staging tip said "budget". */
  planWords?: string[];
  /** The language's own two gentle forms, in place of the English prompt's
   * "you could…" and "maybe…", which staging tips copied word for word. */
  gentle?: [string, string];
  /** The app's own word for the savings goal, and the neutral word for a
   * weekly plan used up: a staging tip called a used-up plan a goal reached. */
  glossary?: { goal: string; fullPlan: string };
  /** The language's "this week": the block says to speak of it alone, where
   * a staging tip claimed a habit the summary can't show. */
  thisWeek?: string;
  /** The this-week line also says to claim no cause for where the goal or
   * plan stands: a French staging tip credited the week's saves with a goal
   * at 95 %. */
  noCauses?: boolean;
};

/** Before the other languages came, these were filter.ts's own lists. */
const english: LanguageRules = {
  name: "English",
  register: 'as "you"',
  avoid: [],
  numberExamples: [],
  numberWords: [
    "zero",
    "two|three|four|five|six|seven|eight|nine|ten|eleven|twelve",
    "(thir|four|fif|six|seven|eigh|nine)teen",
    "(twen|thir|for|fif|six|seven|eigh|nine)ty",
    "hundreds?|thousands?|millions?|dozens?",
    "twice|thrice",
    "third|fourth|fifth|sixth|seventh|eighth|ninth|tenth",
    "half|halfway|quarter",
  ],
  advice: [
    "invest(s|ed|ing|ment|ments)?",
    "stocks?",
    "stock market",
    "crypto(currency|currencies)?",
    "bitcoin",
    "loans?",
    "credit cards?",
    "debts?",
    "mortgages?",
    "tax(es)?",
    "legal",
    "lawyers?",
    "doctors?",
    "medic(al|ine|ines)",
    "gambl(e|ed|es|ing)",
    "betting",
    "casinos?",
    "lottery",
  ],
  common: [
    "the", "and", "you", "your", "you're", "it", "it's", "is", "this", "that", "with", "for", "of",
    "to", "be", "could", "maybe", "might", "week", "day", "days", "some", "something", "little",
    "feel", "felt", "what", "about", "now", "can", "just", "if", "or", "how", "nice", "keep",
  ],
};

// The other four: a word ends where letters end (the filter's own boundary,
// Unicode-aware), so "\p{L}*" after a stem reaches its compounds and endings.
const german: LanguageRules = {
  name: "German",
  register: 'informally, as "du"',
  planWords: ["budget", "budgets"],
  avoid: [
    "zu viel ausgegeben",
    "verschwendet",
    "überzogen",
    "versagt",
    "verpasst",
    "im Rückstand",
    "du solltest",
    "vergiss nicht",
    "Serie",
    "Schuld",
    "schlechte Gewohnheit",
    "leichtsinnig",
  ],
  numberExamples: ["zwei", "drei", "halb", "zweimal"],
  numberWords: [
    "null",
    // "acht" stays out: "achte auf…" (take care) is too common in a kind tip.
    "zwei|drei|vier|fünf|sechs|sieben|neun|zehn|elf|zwölf",
    "(drei|vier|fünf|sech|sieb|acht|neun)zehn",
    "(zwan|vier|fünf|sech|sieb|acht|neun)zig|dreißig",
    "hundert\\p{L}*|tausend\\p{L}*|million\\p{L}*|dutzend\\p{L}*",
    "(zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn)mal",
    "dritte\\p{L}*|vierte\\p{L}*|fünfte\\p{L}*|sechste\\p{L}*|siebte\\p{L}*|neunte\\p{L}*|zehnte\\p{L}*",
    "halb|halbe\\p{L}*|hälfte|drittel|viertel",
  ],
  advice: [
    "invest\\p{L}*",
    "aktie\\p{L}*",
    "börse\\p{L}*",
    "krypto\\p{L}*",
    "bitcoin\\p{L}*",
    "\\p{L}*kredit\\p{L}*",
    "darlehen\\p{L}*",
    "\\p{L}*schulden\\p{L}*",
    "hypothek\\p{L}*",
    "\\p{L}*steuer\\p{L}*",
    "rechtlich\\p{L}*|anwalt\\p{L}*|anwält\\p{L}*",
    "arzt\\p{L}*|ärzt\\p{L}*",
    "medizin\\p{L}*|medikament\\p{L}*",
    "glücksspiel\\p{L}*",
    "wette|wetten",
    "casino\\p{L}*|kasino\\p{L}*",
    "lotto\\p{L}*|lotterie\\p{L}*",
  ],
  common: [
    "und", "du", "dich", "dir", "dein", "deine", "deinen", "deiner", "ist", "die", "der", "das",
    "den", "dem", "ein", "eine", "einen", "einem", "mit", "für", "vielleicht", "könntest",
    "kannst", "diese", "dieser", "diesem", "woche", "etwas", "nicht", "auch", "noch", "sich",
    "zu", "auf", "wie", "kleine", "kleinen", "schön",
    "es", "dass", "wenn", "aber", "gut", "heute", "abend", "deinem",
  ],
};

const spanish: LanguageRules = {
  name: "Spanish (neutral, Latin American)",
  register: 'informally, as "tú"',
  planWords: ["presupuesto", "presupuestos"],
  ownWords: true,
  gentle: ["podrías…", "quizás…"],
  glossary: { goal: "meta", fullPlan: "completo" },
  thisWeek: "esta semana",
  gender: {
    example: '"que te dé calma", not "que te deje tranquilo"',
    words: [
      "contento", "contenta", "tranquilo", "tranquila", "satisfecho", "satisfecha", "orgulloso",
      "orgullosa", "cansado", "cansada", "relajado", "relajada", "listo", "lista", "agobiado",
      "agobiada", "preocupado", "preocupada", "aliviado", "aliviada", "emocionado", "emocionada",
      "ilusionado", "ilusionada",
    ],
  },
  avoid: [
    "gastaste demasiado",
    "desperdicio",
    "te pasaste",
    "fracaso",
    "atrasado",
    "deberías",
    "no olvides",
    "racha",
    "culpa",
    "mal hábito",
    "irresponsable",
  ],
  numberExamples: ["dos", "tres", "la mitad", "dos veces"],
  numberWords: [
    "cero",
    "dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|trece|catorce|quince",
    "dieci\\p{L}+|veint\\p{L}*|treinta|cuarenta|cincuenta|sesenta|setenta|ochenta|noventa",
    "cien|ciento\\p{L}*|mil|miles|millón|millones|docena\\p{L}*|decena\\p{L}*|centenar\\p{L}*",
    "tercer\\p{L}*|cuart[oa]s?|quint[oa]s?|sext[oa]s?|séptim[oa]s?|octav[oa]s?|noven[oa]s?|décim[oa]s?",
    "mitad|medio|media",
  ],
  advice: [
    "invers\\p{L}*|invert\\p{L}*",
    "bolsa de valores|mercado de valores|acciones de bolsa",
    "cripto\\p{L}*",
    "bitcoin\\p{L}*",
    "préstamo\\p{L}*",
    "crédito\\p{L}*",
    "deuda\\p{L}*",
    "hipoteca\\p{L}*",
    "impuesto\\p{L}*",
    "legal\\p{L}*|abogad\\p{L}*",
    "médic\\p{L}*|medicina\\p{L}*|medicamento\\p{L}*|doctor\\p{L}*",
    "apuesta\\p{L}*|apostar",
    "casino\\p{L}*",
    "lotería\\p{L}*",
    "juegos? de azar",
  ],
  common: [
    "y", "el", "los", "las", "del", "tu", "tus", "te", "ti", "un", "una", "unos", "para", "con",
    "quizás", "quizá", "podrías", "puedes", "esta", "este", "semana", "día", "días", "algo",
    "poco", "pequeño", "pequeña", "lo", "más", "muy", "ya", "hoy", "o", "es", "cada",
    "también", "bien", "de", "la", "que", "qué", "en", "por", "al", "se", "su", "puede", "si",
    "como", "pero", "mucho", "tiempo", "vale", "pena",
  ],
};

const french: LanguageRules = {
  name: "French",
  register: 'informally, as "tu"',
  planWords: ["budget", "budgets"],
  ownWords: true,
  gentle: ["tu pourrais…", "et si tu…"],
  thisWeek: "cette semaine",
  noCauses: true,
  // "or": gold, or literary "now/yet". ("nice" stays English: "c'est nice"
  // is a likelier slip than the city.)
  alsoOurs: ["or"],
  // je/me/te/se/le/la/de/ne/que/ce before a vowel, and "si il(s)", take an
  // apostrophe ("t'offrir", "c'est", "s'il"). Not after a hyphen
  // ("garde-le encore", "est-ce une…"), "ce à/en quoi", or before "oui" or
  // the conjunction "ou" ("peut-être que oui", "le ou les moments", "ce ou
  // cela"; "de où" is a slip and is held). Before h and y it's left alone,
  // on purpose: "le héros" and "le yoga" are right, so "le homme" or "je y
  // vais" would slip through rather than hold good tips back.
  elision:
    "(?<![\\p{L}\\p{N}'’-])(?:je|me|te|se|le|la|de|ne|que)\\s+(?!(?:oui|ou)(?!\\p{L}))[aeiouàâäéèêëîïôöùûüœæ]" +
    "|(?<![\\p{L}\\p{N}'’-])ce\\s+(?!(?:à|en|oui|ou)(?!\\p{L}))[aeiouàâäéèêëîïôöùûüœæ]" +
    "|(?<![\\p{L}\\p{N}'’-])si\\s+ils?(?!\\p{L})",
  note: 'Use French elision: "t\'offrir", "l\'idée", "s\'il", and end a question with "\u00a0?".',
  gender: {
    example: '« qui te fait du bien », not « dont tu es content »',
    words: [
      "content", "contente", "satisfait", "satisfaite", "fier", "fière", "fatigué", "fatiguée",
      "détendu", "détendue", "prêt", "prête", "serein", "sereine", "heureux", "heureuse",
      "inquiet", "inquiète", "ravi", "ravie", "soulagé", "soulagée", "motivé", "motivée",
    ],
  },
  avoid: [
    "trop dépensé",
    "gaspillé",
    "dépassement",
    "échec",
    "raté",
    "en retard",
    "tu devrais",
    "n'oublie pas",
    "série",
    "culpabilité",
    "honte",
    "mauvaise habitude",
    "irresponsable",
  ],
  numberExamples: ["deux", "trois", "la moitié", "deux fois"],
  numberWords: [
    "zéro",
    // "neuf" stays out: it's also "new".
    "deux|trois|quatre|cinq|six|sept|huit|dix|onze|douze|treize|quatorze|quinze|seize",
    "vingt\\p{L}*|trente|quarante|cinquante|soixante\\p{L}*",
    "cent|cents|mille|million\\p{L}*|douzaine\\p{L}*|centaine\\p{L}*|dizaine\\p{L}*",
    "troisième\\p{L}*|quatrième\\p{L}*|cinquième\\p{L}*|sixième\\p{L}*|septième\\p{L}*|huitième\\p{L}*|dixième\\p{L}*",
    "moitié|demi\\p{L}*|quart|quarts",
  ],
  advice: [
    "invest\\p{L}*",
    "bourse",
    "crypto\\p{L}*",
    "bitcoin\\p{L}*",
    "emprunt\\p{L}*|prêt immobilier|prêts? bancaires?",
    "crédit\\p{L}*",
    "dette\\p{L}*",
    "hypothèque\\p{L}*",
    "impôt\\p{L}*|fiscal\\p{L}*",
    "juridique\\p{L}*|avocat\\p{L}*",
    "médecin\\p{L}*|médical\\p{L}*|médicament\\p{L}*",
    "jeux? d['’]argent",
    "pari|paris|parier",
    "casino\\p{L}*",
    "loterie\\p{L}*|loto",
  ],
  common: [
    "et", "le", "la", "les", "des", "du", "tu", "te", "ton", "ta", "tes", "toi", "un", "une",
    "pour", "avec", "peut-être", "pourrais", "peux", "cette", "ce", "cet", "semaine", "jour",
    "jours", "quelque", "chose", "petit", "petite", "est", "pas", "très", "chaque", "ça", "c'est",
    "bien", "de", "en", "que", "à", "au", "aux", "se", "sa", "si", "mais", "peut", "comme", "tout",
    "temps", "faire", "t'aider", "qui", "plaisir",
  ],
};

const portuguese: LanguageRules = {
  name: "Brazilian Portuguese",
  register: 'as "você"',
  planWords: ["orçamento", "orçamentos"],
  ownWords: true,
  gentle: ["você poderia…", "talvez…"],
  // "for": ser/ir's future subjunctive ("se for possível"); "some": from
  // sumir ("o cansaço some").
  alsoOurs: ["for", "some"],
  gender: {
    example: '"que te traga calma", not "que te deixe tranquilo"',
    words: [
      "tranquilo", "tranquila", "satisfeito", "satisfeita", "orgulhoso", "orgulhosa", "cansado",
      "cansada", "relaxado", "relaxada", "pronto", "pronta", "animado", "animada", "preocupado",
      "preocupada", "aliviado", "aliviada", "empolgado", "empolgada", "motivado", "motivada",
    ],
  },
  avoid: [
    "gastou demais",
    "desperdício",
    "estourou",
    "fracasso",
    "atrasado",
    "você deveria",
    "não esqueça",
    "sequência",
    "culpa",
    "vergonha",
    "hábito ruim",
    "irresponsável",
  ],
  numberExamples: ["dois", "três", "metade", "duas vezes"],
  numberWords: [
    "zero",
    "dois|duas|três|quatro|cinco|seis|sete|oito|nove|dez|onze|doze|treze|catorze|quatorze|quinze",
    "dezesseis|dezessete|dezoito|dezenove",
    "vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa",
    "cem|cento\\p{L}*|mil|milhares|milhão|milhões|dúzia\\p{L}*|dezena\\p{L}*|centena\\p{L}*",
    "terceir[oa]s?|quart[oa]s?|quint[oa]s?|sext[oa]s?|sétim[oa]s?|oitav[oa]s?|non[oa]s?|décim[oa]s?",
    "metade|meio|meia",
  ],
  advice: [
    "invest\\p{L}*",
    "bolsa de valores|ações da bolsa",
    "cripto\\p{L}*",
    "bitcoin\\p{L}*",
    "empréstimo\\p{L}*",
    "crédito\\p{L}*",
    "dívida\\p{L}*",
    "hipoteca\\p{L}*",
    "imposto\\p{L}*",
    "jurídic\\p{L}*|advogad\\p{L}*",
    "médic\\p{L}*|medicina\\p{L}*|remédio\\p{L}*",
    "apostas?|apostar",
    "cassino\\p{L}*",
    "loteria\\p{L}*",
    "jogos? de azar",
  ],
  common: [
    "e", "o", "os", "um", "uma", "você", "seu", "sua", "seus", "suas", "para", "com", "talvez",
    "poderia", "pode", "pequeno", "pequena", "esta", "este", "essa", "esse", "semana", "dia",
    "dias", "algo", "pouco", "mais", "hoje", "muito", "também", "bem", "não", "é", "da", "dos",
    "das", "na", "em", "cada", "de", "que", "por", "se", "ao", "à", "como", "mas", "tempo", "vale",
    "pena", "sempre", "nesta", "neste",
  ],
};

export const RULES: Record<TipLanguage, LanguageRules> = {
  en: english,
  de: german,
  es: spanish,
  fr: french,
  pt: portuguese,
};

/** [alternatives] as one pattern that matches only whole words, where a
 * word ends at any letter or digit (JavaScript's \b sees only ASCII). */
export function wholeWords(alternatives: string[]): RegExp {
  return new RegExp(`(?<![\\p{L}\\p{N}])(?:${alternatives.join("|")})(?![\\p{L}\\p{N}])`, "iu");
}

/** The words of [text], lowercased: letters, apostrophes and hyphens inside. */
export function wordsOf(text: string): string[] {
  return text.toLowerCase().replaceAll("’", "'").match(/\p{L}+(?:['-]\p{L}+)*/gu) ?? [];
}

/** [text]'s gendered words about a person, in [language]'s list, for a
 * reader to check (never a reason to hold a tip back). */
export function genderedWords(text: string, language: TipLanguage): string[] {
  const words = new Set(RULES[language].gender?.words ?? []);
  return wordsOf(text).filter((w) => words.has(w));
}

/** How many of [text]'s words are each language's frequent words. */
export function commonWordCounts(text: string): Record<TipLanguage, number> {
  const words = wordsOf(text);
  const counts = {} as Record<TipLanguage, number>;
  for (const language of LANGUAGES) {
    const common = new Set(RULES[language].common);
    counts[language] = words.filter((w) => common.has(w)).length;
  }
  return counts;
}
