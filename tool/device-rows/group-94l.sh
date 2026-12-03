#!/usr/bin/env bash
# Pig tips and the app's language, a consent gate (UX, 3 Dec): tips never
# show, are never offered and are never requested in a language whose texts
# aren't live (pig_tips.dart: offered needs the app's language 'en'). Kind
# tips-mock (AI tips on; TIPS_TEST_URL → this runner's mock, which logs every
# request: the network reading), zone UTC, the clock moved by root.
#   TLF-<lang> fresh, for de-DE pt-BR es-ES fr-FR: pm clear, the language,
#        flow 94f: the app IS in that language (Me's tab from its own ARB), no
#        AI tip on Home (subflow absent: the whole page), no pig tips switch
#        down Me's whole list; the mock heard nothing
#   TLC  the control in English: flows 94a + 94b, Yes: one signup, one tip
#        call, Home's written tip "Written by AI" (the reading works, the ids
#        are right)
#   TLS-<lang> tips ON from English, then the app switched to <lang> (not
#        cleared) on a NEW day, when a tip call is due: flow 94f as above, and
#        the mock heard no tip call, no signup
#   TLB  back to en-US on another new day: one new tip call, the written tip
#        again (flow 94h): it was the language that held the calls back
. "$(dirname "$0")/lib.sh"
guard_emulator
# Tips rows talk only to this runner's mock: never on a build with a real tips
# server (prod-release would send to PROD). Refuse any kind but tips-mock.
[ "${KIND:-}" = tips-mock ] || { echo "STOP: kind '${KIND:-?}': these rows need kind=tips-mock (the mock tips server), never a real one"; exit 1; }
ARB_DIR="${APP_DIR:-$GITHUB_WORKSPACE/app}/lib/l10n"
LOG="$OUT/tips-mock.jsonl"
CTL=http://127.0.0.1:8787
python3 "$HERE/tips_mock.py" 8787 "$LOG" "$HERE/pig-tip-request.json" &
MOCK=$!
cleanup(){
  kill "$MOCK" 2>/dev/null
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  A shell settings put global auto_time 1 >/dev/null 2>&1
  echo "$(stamp) the mock's log: $(wc -l < "$LOG" 2>/dev/null) requests (kept as evidence: tips-mock.jsonl)"
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
TIPCALL=/functions/v1/pig-tip
count(){ [ -f "$LOG" ] || { echo 0; return; }; jq -s --arg p "$1" '[.[] | select(.path == $p)] | length' "$LOG"; }
invalid(){ [ -f "$LOG" ] || { echo 0; return; }; jq -s '[.[] | select(has("INVALID"))] | length' "$LOG"; }
heard(){ echo "all $( [ -f "$LOG" ] && wc -l < "$LOG" | tr -d " " || echo 0) requests: signup $(count /auth/v1/signup), tip $(count $TIPCALL)"; }   # every request counts (a refresh too)
setclock(){ A shell date -u "${1:5:2}${1:8:2}1200${1:0:4}.00" >/dev/null; echo "$(stamp) device clock: $(A shell date -u | tr -d '\r')"; }
arb_for(){ local f; for f in "app_${1//-/_}.arb" "app_${1%%-*}.arb"; do [ -f "$ARB_DIR/$f" ] && { echo "$ARB_DIR/$f"; return 0; }; done; return 1; }
anchor(){ local v; v=$(jq -r --arg k "$2" '.[$k] // empty' "$1"); [ -n "$v" ] || return 1; printf '%s' "$v" | sed 's/[][\.*^$?+(){}|/]/\\&/g'; }
got_lang(){ A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r'; }

for i in $(seq 1 20); do curl -fsS "$CTL/__mock/log" >/dev/null 2>&1 && break; sleep 0.5; done
curl -fsS "$CTL/__mock/log" >/dev/null 2>&1 || { row TL-0 FAIL "the mock didn't start: no network reading"; exit 1; }
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
sleep 3; A wait-for-device
A shell settings put global auto_time 0
install_verify || exit $?
D0=$(date -u +%Y-%m-%d); setclock "$D0"
curl -fsS -X POST "$CTL/__mock/mode?m=tip" >/dev/null
LANGS="de-DE pt-BR es-ES fr-FR"

lang_row(){ # lang_row <row> <tag> <what>: flow 94f in <tag>, and nothing heard by the mock during it
  local arb me h0 h1
  arb=$(arb_for "$2") || { row "$1" FAIL "no ARB for $2 in $ARB_DIR"; return; }
  me=$(anchor "$arb" tabMe) || { row "$1" FAIL "no tabMe in $(basename "$arb")"; return; }
  h0=$(heard)
  if MF_NAME="94f-$1" mf flows/pb1/94f_tips_not_offered.yaml -e LANG_TAG="$1" -e ME_TAB="$me"; then
    sleep 5; h1=$(heard)
    if [ "$h1" = "$h0" ]; then row "$1" PASS "$3: the app in $2 (Me's tab '$me'), no AI tip anywhere on Home, no pig tips switch down Me's whole list (shot 94f-me-$1); the mock heard nothing ($h1)"
    else row "$1" FAIL "$3: the screens right, but the mock heard: $h0 → $h1"; fi
  else row "$1" FAIL "$3: flow 94f (the language, Home's tip or Me's list: the step is in its log); the language $(got_lang); the mock $h0 → $(heard)"; fi
}

# TLF: fresh, each language (nothing turned on)
for tag in $LANGS; do
  A shell pm clear "$P" >/dev/null; A shell cmd locale set-app-locales "$P" --locales "$tag"
  echo "$(stamp) TLF-$tag: the language $(got_lang)"
  lang_row "TLF-$tag" "$tag" "fresh in $tag"
done

# TLC: the control in English, tips turned on
A shell pm clear "$P" >/dev/null; A shell cmd locale set-app-locales "$P" --locales en-US
s0=$(count /auth/v1/signup); t0=$(count $TIPCALL)
if MF_NAME=94a-tlc mf flows/pb1/94a_tips_consent.yaml && MF_NAME=94b-tlc mf flows/pb1/94b_tips_yes.yaml -e "TIP=Try one no-spend day" \
   && [ "$(count /auth/v1/signup)" = $((s0+1)) ] && [ "$(count $TIPCALL)" = $((t0+1)) ]; then
  row TLC PASS "in English: Yes → one signup, one tip call, Home's written tip with 'Written by AI' (the mock's reading and the ids work)"
  ON=1
else
  row TLC FAIL "the English control (flows 94a / 94b; the mock: $(heard)): the language rows can't be read without it"; ON=""
fi

# TLS: tips ON, the app switched to each language on a new day (a call due)
n=1
if [ -n "$ON" ]; then
  for tag in $LANGS; do
    setclock "$(date -u -d "$D0 + $n days" +%Y-%m-%d)"; n=$((n+1))
    A shell am force-stop "$P"; A shell cmd locale set-app-locales "$P" --locales "$tag"
    echo "$(stamp) TLS-$tag: tips on in English, now $(got_lang), a new day"
    lang_row "TLS-$tag" "$tag" "tips on from English, switched to $tag on a new day (a call due)"
  done
  # TLB: back to English on another new day: the call comes (it was the language)
  setclock "$(date -u -d "$D0 + $n days" +%Y-%m-%d)"
  A shell am force-stop "$P"; A shell cmd locale set-app-locales "$P" --locales en-US
  t1=$(count $TIPCALL)
  if MF_NAME=94h-tlb mf flows/pb1/94h_tips_back_en.yaml && [ "$(count $TIPCALL)" = $((t1+1)) ]; then
    row TLB PASS "back in English on a new day: one tip call ($t1 → $(count $TIPCALL)) and the written tip with 'Written by AI' (shot 94h-back-en): the language held the calls back, nothing else"
  else row TLB FAIL "back in English: tip calls $t1 → $(count $TIPCALL), or the written tip not shown (flow 94h)"; fi
else
  for tag in $LANGS; do row "TLS-$tag" FAIL "not run: the English control (TLC) failed"; done
  row TLB FAIL "not run: the English control (TLC) failed"
fi
[ "$(invalid)" = 0 ] || row TL-contract FAIL "$(invalid) request bodies off the contract (tips-mock.jsonl)"
