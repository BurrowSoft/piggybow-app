#!/usr/bin/env bash
# Pig tips are offered in English only (pig_tips.dart: offered needs the
# app's language to be 'en'). On the store's build (kind=prod-release, tips
# on since #101), the app's language set per app by Android's own setting:
#   TL-<lang> flow 94f for de-DE, pt-BR, es-ES, fr-FR: the app IS in that
#             language (Me's tab label from its own ARB, a positive check),
#             and there's no pig tips switch in Me, no AI label on Home's tip
#   TL-en     flow 94g for en-US, the control: the switch is there, off
# Order per language: pm clear, THEN set the language (clearing an app's data
# also drops its per-app language: the first version cleared after setting it
# and the app came up in English), then a launch that doesn't clear. The
# language is read back before and after each flow.
# Nothing is turned on, so nothing is sent (R1 covers the bytes).
. "$(dirname "$0")/lib.sh"
guard_emulator
ARB_DIR="${APP_DIR:-$GITHUB_WORKSPACE/app}/lib/l10n"
cleanup(){
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

arb_for(){ # arb_for <de-DE>: app_de_DE.arb, else app_de.arb
  local f
  for f in "app_${1//-/_}.arb" "app_${1%%-*}.arb"; do
    [ -f "$ARB_DIR/$f" ] && { echo "$ARB_DIR/$f"; return 0; }
  done
  return 1
}
anchor(){ # anchor <arb> <key>: the string, escaped for Maestro's regex
  local v
  v=$(jq -r --arg k "$2" '.[$k] // empty' "$1")
  [ -n "$v" ] || return 1     # a missing key never becomes an empty, match-all anchor
  printf '%s' "$v" | sed 's/[][\.*^$?+(){}|/]/\\&/g'
}
set_lang(){ # set_lang <tag>: clear the app, then its language; prints the read-back
  A shell pm clear "$P" >/dev/null
  A shell cmd locale set-app-locales "$P" --locales "$1"
  A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r'
}
got_lang(){ A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r'; }

for tag in de-DE pt-BR es-ES fr-FR; do
  arb=$(arb_for "$tag") || { row "TL-$tag" FAIL "no ARB for $tag in $ARB_DIR"; continue; }
  me=$(anchor "$arb" tabMe) || { row "TL-$tag" FAIL "no tabMe in $(basename "$arb")"; continue; }
  echo "$(stamp) $tag before: $(set_lang "$tag") | Me's tab should read: $me"
  if MF_NAME="94f-$tag" mf flows/pb1/94f_tips_not_offered.yaml -e LANG_TAG="$tag" -e ME_TAB="$me"; then
    row "TL-$tag" PASS "flow 94f ($tag): the app in $tag (Me's tab '$me'); no pig tips switch down Me's whole list; no AI label on Home's tip"
  else
    row "TL-$tag" FAIL "flow 94f ($tag); the language after it: $(got_lang)"
  fi
  echo "$(stamp) $tag after: $(got_lang)"
done

echo "$(stamp) en-US before: $(set_lang en-US)"
if mf flows/pb1/94g_tips_offered_en.yaml; then
  row TL-en PASS "flow 94g (en-US, the control): Me's pig tips switch is there, 'Off. Home shows your pig's built-in tips.'"
else
  row TL-en FAIL "flow 94g (en-US, the control): the switch isn't offered in English, so the other rows prove nothing"
fi
