import '../data/models.dart';

/// Legal versions. v0.1 has no consent screen and shows no version anywhere
/// (the legal texts aren't live yet), so privacy and terms are empty and none
/// is required. When a consent screen comes back, each version must match its
/// published text's. The page links are build defines (AppConfig.privacyUrl,
/// AppConfig.supportUrl), empty until each page is live.
abstract final class PolicyVersions {
  static const privacy = '';
  static const terms = '';

  /// The pig tips consent sheet's AI text and its 18+ line, recorded at its
  /// Yes (the only place either is asked today): the texts approved on
  /// 28 Nov 2026. Bump one whenever its words change, so a record always
  /// names what was agreed.
  static const ai = 'ai-tips-2026-11-28';
  static const age18 = 'age18-2026-11-28';

  /// Each language's approved versions of the consent sheet's two texts:
  /// pig tips are offered in a language only once it's here. English's are
  /// [ai] and [age18]; German's, Spanish's and Portuguese's translations were
  /// approved on 2 Dec 2026. French joins once its tips pass their staging
  /// run, with versions of its own.
  static const tipsTexts = <String, ({String ai, String age18})>{
    'en': (ai: ai, age18: age18),
    'de': (ai: 'ai-tips-de-2026-12-02', age18: 'age18-de-2026-12-02'),
    'es': (ai: 'ai-tips-es-2026-12-02', age18: 'age18-es-2026-12-02'),
    'pt': (ai: 'ai-tips-pt-2026-12-02', age18: 'age18-pt-2026-12-02'),
  };

  /// Pig tips' texts are final: the consent sheet's AI text and its 18+ line
  /// have their versions. Until then, no release build offers tips
  /// (AppConfig.aiTipsEnabled), whatever its env file says.
  static const aiTextsFinal = ai != '' && age18 != '';

  /// Needed before anything is stored: none in v0.1.
  static const Map<ConsentKind, String> required = {};
}
