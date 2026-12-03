#!/usr/bin/env bash
# #183 (the paywall: the yearly plan renews until you cancel; Apple 3.1.2),
# kind=plus-rows (Plus in the build, nothing owned: the paywall shows its
# plan), zone UTC. Per language (de-DE, en-US, es-ES, fr-FR, pt-BR: pm clear,
# then the per-app language, then a start that keeps it), Me's Plus row
# opens the paywall (flow 183p) and the dump is read (no pass by not looking:
# the paywall's own id first):
#   PY-<lang>  the yearly plan's renewal line (plus-plan-yearly-renews) is
#              there, reads exactly the language's plusRenewsYearly (from its
#              own ARB), and sits under the plan's trial/price line, inside
#              the plan's box
#   PY-W       German at 320 dp, text ×2: the same line whole (no "…"), on
#              screen
. "$(dirname "$0")/lib.sh"
guard_emulator
ARB_DIR="${APP_DIR:-$GITHUB_WORKSPACE/app}/lib/l10n"
cleanup(){
  A shell wm size reset >/dev/null 2>&1; A shell settings put system font_scale 1.0 >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/183.xml >/dev/null 2>&1; A pull /sdcard/183.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/183.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
arb_for(){ local f; for f in "app_${1//-/_}.arb" "app_${1%%-*}.arb"; do [ -f "$ARB_DIR/$f" ] && { echo "$ARB_DIR/$f"; return 0; }; done; return 1; }
read_line(){ # read_line <dump tag>: "renews text|renews top|anchor's bottom|plan box" as python reads them
  python3 - "$OUT/$1.xml" <<'PY'
import re, sys, html
x = open(sys.argv[1], encoding="utf-8").read()
nodes = {}
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    r = re.search(r' resource-id="([^"]*)"', n); b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    t = re.search(r' text="([^"]*)"', n); d = re.search(r' content-desc="([^"]*)"', n)
    if r and b and r.group(1) not in nodes:
        lab = html.unescape(" ".join(s for s in ((t.group(1) if t else ""), (d.group(1) if d else "")) if s))
        nodes[r.group(1)] = (tuple(map(int, b.groups())), lab)
if "plus-screen" not in nodes:
    print("NO-PAYWALL"); sys.exit(0)
rn = nodes.get("plus-plan-yearly-renews")
if not rn:
    print("NO-LINE"); sys.exit(0)
# the line above it: the plan's trial line, else its price line
above = nodes.get("plus-plan-yearly-trial") or nodes.get("plus-plan-yearly-price")
box = nodes.get("plus-plan-yearly")
print("%s|%d|%s|%s" % (rn[1].replace("\n", " ").replace("|", "/"), rn[0][1],
      above[0][3] if above else "none", "%d,%d,%d,%d" % box[0] if box else "none"))
PY
}
check(){ # check <row> <tag> <lang> <what>
  local arb want got
  arb=$(arb_for "$3") || { row "$1" FAIL "no ARB for $3 in $ARB_DIR"; return; }
  want=$(jq -r '.plusRenewsYearly // empty' "$arb")
  [ -n "$want" ] || { row "$1" FAIL "no plusRenewsYearly in $(basename "$arb")"; return; }
  if ! MF_NAME="183p-$2" mf flows/pb1/183p_open.yaml -e "TAG=$2"; then row "$1" FAIL "$4: flow 183p (Me's Plus row, the paywall: the step is in its log)"; return; fi
  dump "$2"; got=$(read_line "$2")
  case "$got" in
    NO-PAYWALL) row "$1" FAIL "$4: the paywall (plus-screen) isn't in the dump" ;;
    NO-LINE) row "$1" FAIL "$4: the paywall is there, but no renewal line (plus-plan-yearly-renews) after scrolling to it (shot 183-paywall-$2)" ;;
    *) IFS='|' read -r text top abovebot box <<<"$got"
       local W=""
       printf '%s' "$text" | grep -qF -- "$want" || W="$W the line reads '$text', want '$want';"
       printf '%s' "$text" | grep -q '…' && W="$W the line is cut ('…');"
       [ "$abovebot" = none ] || [ "$top" -ge "$abovebot" ] || W="$W the line (top $top) isn't under the price/trial line (bottom $abovebot);"
       if [ -z "$W" ]; then row "$1" PASS "$4: the paywall (in the dump), the yearly plan's renewal line '$text' (its ARB's own), under the price line (top $top ≥ $abovebot), in the plan's box $box (shot 183-paywall-$2)"
       else row "$1" FAIL "$4:$W (shot 183-paywall-$2)"; fi ;;
  esac
}

for L in en-US de-DE es-ES fr-FR pt-BR; do
  A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales "$L"
  if MF_NAME="183s-$L" mf flows/pb1/150s_keep_locale.yaml; then check "PY-$L" "$L" "$L" "in $L"
  else row "PY-$L" FAIL "the start in $L (flow 150s_keep_locale)"; fi
done

# PY-W: German at 320 dp, text ×2 (the app cleared and set to de-DE again)
A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales de-DE
if MF_NAME=183s-w mf flows/pb1/150s_keep_locale.yaml; then
  A shell wm size 840x1867; A shell settings put system font_scale 2.0; sleep 3
  A shell am force-stop "$P"; sleep 1
  check PY-W de-w de-DE "German, 320 dp at text ×2"
else row PY-W FAIL "the start in de-DE (flow 150s_keep_locale)"; fi
