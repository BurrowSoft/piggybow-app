#!/usr/bin/env bash
# Pig tips are offered in English only (pig_tips.dart: offered needs the
# app's language to be 'en'). On the store's build (kind=prod-release, tips
# on since #101), the app's language set per app by Android's own setting:
#   TL-<lang> flow 94f for de-DE, pt-BR, es-ES, fr-FR: no pig tips switch in Me,
#             no AI label on Home's tip
#   TL-en     flow 94g for en-US, the control: the switch is there, off
# Nothing is turned on, so nothing is sent (R1 covers the bytes).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

for tag in de-DE pt-BR es-ES fr-FR; do
  A shell cmd locale set-app-locales "$P" --locales "$tag"
  got=$(A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r')
  echo "$(stamp) app locales for $P: $got"
  if MF_NAME="94f-$tag" mf flows/pb1/94f_tips_not_offered.yaml -e LANG_TAG="$tag"; then
    row "TL-$tag" PASS "flow 94f ($tag): no pig tips switch down Me's whole list; no AI label on Home's tip"
  else
    row "TL-$tag" FAIL "flow 94f ($tag)"
  fi
done

A shell cmd locale set-app-locales "$P" --locales en-US
if mf flows/pb1/94g_tips_offered_en.yaml; then
  row TL-en PASS "flow 94g (en-US, the control): Me's pig tips switch is there, 'Off: your pig's built-in tips.'"
else
  row TL-en FAIL "flow 94g (en-US, the control): the switch isn't offered in English, so the other rows prove nothing"
fi
