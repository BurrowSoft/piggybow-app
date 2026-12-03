// The no-guilt copy check: no user-facing English string may judge, blame or
// pressure. Dependency-free (dart:convert and dart:io only), so CI can run it
// before the Flutter tests.
//
// Usage: dart run tool/no_guilt.dart [path/to/app_<lang>.arb] (default: every ARB)
// Exit codes: 0 = clean, 1 = banned phrases found (each hit listed),
//             2 = the file is missing or holds no messages (fails closed).
import 'dart:convert';
import 'dart:io';

/// A banned pattern and the reason it's banned. Patterns are matched
/// case-insensitively and on word boundaries, so "dismissed" never matches
/// "missed" and "later" never matches "late".
class Banned {
  const Banned(this.pattern, this.why);

  final String pattern;
  final String why;

  RegExp get regExp => RegExp(pattern, caseSensitive: false);
}

/// Apostrophes: ASCII ' and the typographic ’ are both matched.
const List<Banned> bannedPhrases = [
  Banned(r'\bover budget\b', 'judges a spend'),
  Banned(r'\bbehind\b', 'implies being late on money'),
  Banned(r'\bmissed\b', 'counts what was not done'),
  Banned(r'\bfail(s|ed|ing|ure|ures)?\b', 'failure language'),
  Banned(r'\byou should\b', 'tells the person what to do'),
  Banned(r'\boverspen(t|d|ds|ding)\b', 'judges a spend'),
  Banned(r'\bover (your|the|my) (plan|budget|limit)\b', 'judges a spend against a plan'),
  Banned(r"\bshould(n['’]t)? have\b", 'hindsight blame'),
  Banned(r'\bstreaks?\b', 'no streaks'),
  Banned(r'\bwast(e|ed|es|ing|eful)\b', 'judges a spend'),
  Banned(r'\bguilt(y)?\b', 'guilt'),
  Banned(r'\b(shame|shameful|ashamed)\b', 'shame'),
  Banned(r'\btoo much\b', 'judges a spend'),
  Banned(r'\bbad (habit|habits|spend|spends|spending|choice|choices)\b', 'judges the person'),
  Banned(r'\b(irresponsible|careless|reckless)\b', 'judges the person'),
  Banned(r"\bdon['’]t forget\b", 'a nag'),
  Banned(r'\byou only\b', 'a nag ("you only saved…")'),
];

/// Each shipped language's banned phrases (decision 97), in the English
/// list's spirit: judging a spend or the person, counting what wasn't done,
/// nagging, streaks, guilt and shame. Dart's \b sees only ASCII letters, so
/// a pattern uses it only next to one, and plain stems elsewhere ("disculpa"
/// never matches \bculpa\b). Every ARB the app bundles needs a list here.
/// The pig-tip function filters tips in each language with the same lists:
/// supabase/contracts/no-guilt.json carries them (by_language), kept equal
/// to these by test/no_guilt_contract_test.dart.
const Map<String, List<Banned>> bannedByLanguage = {
  'en': bannedPhrases,
  'de': [
    Banned(r'zu viel ausgegeben', 'judges a spend'),
    Banned(r'verschwend', 'judges a spend'),
    Banned(r'überzogen|überschritten', 'judges a spend against a plan'),
    Banned(r'\bversag|\bverpasst\b|versäum', 'counts what was not done'),
    Banned(r'im rückstand', 'implies being late on money'),
    Banned(r'\bdu solltest\b|\bdu hättest\b', 'tells the person what to do'),
    Banned(r'\bvergiss nicht\b', 'a nag'),
    Banned(r'\bserien?\b|strähne', 'no streaks'),
    Banned(r'\bschuld|schäm', 'guilt and shame'),
    Banned(r'schlechte (gewohnheit|ausgabe|entscheidung)', 'judges the person'),
    Banned(r'unverantwortlich|leichtsinnig', 'judges the person'),
  ],
  'pt': [
    Banned(r'gastou demais|gasto excessivo', 'judges a spend'),
    Banned(r'desperd[ií]', 'judges a spend'),
    Banned(r'\bestourou\b|ultrapassou', 'judges a spend against a plan'),
    Banned(r'\bfracass|\bfalhou\b', 'counts what was not done'),
    Banned(r'\batrasad', 'implies being late on money'),
    Banned(r'você deveria|você devia', 'tells the person what to do'),
    Banned(r'não (se )?esqueça', 'a nag'),
    Banned(r'\bsequ[eê]ncia', 'no streaks'),
    Banned(r'\bculpa\b|vergonha', 'guilt and shame'),
    Banned(r'(hábito|gasto|escolha) ruim|\bmaus? hábito', 'judges the person'),
    Banned(r'irresponsáve|\bdescuidad', 'judges the person'),
  ],
  'es': [
    Banned(r'gastaste demasiado|gasto excesivo', 'judges a spend'),
    Banned(r'desperdici|derroch', 'judges a spend'),
    Banned(r'\bte pasaste\b|\bexcediste\b|\bsobrepasaste\b', 'judges a spend against a plan'),
    Banned(r'\bfracas|\bfallaste\b', 'counts what was not done'),
    Banned(r'\batrasad', 'implies being late on money'),
    Banned(r'deberías|\bdebiste\b', 'tells the person what to do'),
    Banned(r'\bno (te )?olvides\b', 'a nag'),
    Banned(r'\brachas?\b', 'no streaks'),
    Banned(r'\bculpa\b|vergüenza', 'guilt and shame'),
    Banned(r'\bmal(os)? h[aá]bito|\bmal gasto\b|\bmala decisi', 'judges the person'),
    Banned(r'\birresponsable|\bdescuidad', 'judges the person'),
  ],
  'fr': [
    Banned(r'trop dépensé|dépensé trop', 'judges a spend'),
    Banned(r'gaspill', 'judges a spend'),
    Banned(r'dépassé ton|dépassement', 'judges a spend against a plan'),
    Banned(r'échec|échou|\braté|manqué', 'counts what was not done'),
    Banned(r'\ben retard\b', 'implies being late on money'),
    Banned(r'\btu devrais\b|tu aurais dû', 'tells the person what to do'),
    Banned(r"n['’]oublie pas", 'a nag'),
    Banned(r'\bsérie', 'no streaks'),
    Banned(r'culpabil|\bhonte\b', 'guilt and shame'),
    Banned(r'mauvaise (habitude|dépense|décision)|mauvais (choix|achat)', 'judges the person'),
    Banned(r'irresponsable|imprudent', 'judges the person'),
  ],
};

/// Message keys exempt from the scan, each with its reason. Empty on purpose:
/// an entry needs the product owner's OK in the PR that adds it.
const Map<String, String> allowed = {};

/// Every banned-phrase hit in [arb], an ARB map. Metadata keys ("@…",
/// "@@locale") and non-string values are skipped.
List<String> findGuilt(
  Map<String, Object?> arb, {
  List<Banned> banned = bannedPhrases,
  Map<String, String> allow = const {},
}) {
  final hits = <String>[];
  for (final entry in arb.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key.startsWith('@') || value is! String || allow.containsKey(key)) {
      continue;
    }
    for (final b in banned) {
      final match = b.regExp.firstMatch(value);
      if (match != null) {
        hits.add('$key: "$value" (matched "${match[0]}": ${b.why})');
      }
    }
  }
  return hits;
}

/// The number of messages (non-metadata string entries) in [arb].
int messageCount(Map<String, Object?> arb) => arb.entries
    .where((e) => !e.key.startsWith('@') && e.value is String)
    .length;

/// The language of an ARB file, from its name (`app_<lang>.arb`), or null.
String? arbLanguage(String path) =>
    RegExp(r'app_([A-Za-z_]+)\.arb$').firstMatch(path)?.group(1);

/// Every hit in the ARB at [path], with its language's list; exits 2 (fails
/// closed) for a file that's missing, not an ARB, empty, or in a language
/// with no list.
List<String> scanArb(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('no-guilt check: $path not found');
    exit(2);
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    stderr.writeln('no-guilt check: $path is not valid JSON (${e.message})');
    exit(2);
  }
  if (decoded is! Map<String, Object?>) {
    stderr.writeln('no-guilt check: $path is not a JSON object');
    exit(2);
  }
  final language = arbLanguage(path);
  final banned = bannedByLanguage[language];
  if (banned == null) {
    stderr.writeln('no-guilt check: no banned list for $path (failing closed)');
    exit(2);
  }
  if (messageCount(decoded) == 0) {
    stderr.writeln('no-guilt check: no messages read from $path (failing closed)');
    exit(2);
  }
  return findGuilt(
    decoded,
    banned: banned,
    allow: language == 'en' ? allowed : const {},
  );
}

/// With a path, that ARB; without, every ARB in lib/l10n.
void main(List<String> args) {
  final paths = args.isNotEmpty
      ? [args.first]
      : ([
          for (final f in Directory('lib/l10n').listSync())
            if (arbLanguage(f.path) != null) f.path.replaceAll(r'\', '/'),
        ]..sort());
  var total = 0;
  for (final path in paths) {
    final hits = scanArb(path);
    if (hits.isEmpty) {
      stdout.writeln('no-guilt check: $path, 0 hits');
      continue;
    }
    total += hits.length;
    stderr.writeln('no-guilt check: ${hits.length} hit(s) in $path');
    for (final hit in hits) {
      stderr.writeln('  $hit');
    }
  }
  if (total > 0) exit(1);
}
