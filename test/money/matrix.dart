/// PB Mobile Tester's matrix for the money tests (check plan, PR 2).
const locales = [
  'en_US', 'en_GB', 'de_DE', 'fr_FR', 'th_TH', 'ja_JP', 'en_IN', //
  'vi_VN', 'de_CH', 'sv_SE', 'he_IL', 'pt_BR', 'es_AR', //
  // The phones the shipped languages run on most (decision 97): Spain,
  // Mexico, Portugal, Canada's French, Austria.
  'es_ES', 'es_MX', 'pt_PT', 'fr_CA', 'de_AT', //
];

/// Minor units; for 0-digit currencies these are whole units.
const amounts = [1, 5, 99, 100, 123456, 100000000, 999999999999];
