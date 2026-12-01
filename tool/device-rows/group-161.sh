#!/usr/bin/env bash
# #161 (a row of choices: a pill, or chips when the pill would shrink too far),
# Timeline's filter, kind=debug (staging), zone UTC. The data once (a spend
# "Coffee", a save "Bike fund"); then each view after a relaunch with the
# journal kept, the app's language set per app (cmd locale), the width by the
# density (320 dp or 360 dp on the 1080 px screen) and the text size by
# font_scale. The form is read from the accessibility dump's bounds of
# tl-filter-all|spent|saved: a pill = one row of equal widths; chips = widths
# that follow their labels, the first at the start. Selected = selected="true".
#   SG-1  320 dp, text x2, German: chips, from the start (shot looked at)
#   SG-1f each chip filters (All both, Saved the save, Spent the spend), the
#         selected state following the tap
#   SG-1r rotated with Spent selected: still selected, still filtering; back
#   SG-2  360 dp, text x1, in en, de, es, fr, pt: the pill (5 shots)
#   SG-3  in both forms exactly one filter selected, the one last tapped
. "$(dirname "$0")/lib.sh"
guard_emulator
ROT0=$(A shell settings get system accelerometer_rotation | tr -d '\r')
cleanup(){
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  A shell wm density reset >/dev/null 2>&1
  A shell settings put system user_rotation 0 >/dev/null 2>&1
  A shell settings put system accelerometer_rotation "${ROT0:-0}" >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x[0-9]*$/\1/p' | tail -1)
case "$W" in ''|*[!0-9]*) row SG-0 FAIL "no screen width from wm size"; exit 1;; esac
setup_view(){ # setup_view <dp> <font scale> <locale>
  A shell wm density $(( W * 160 / $1 ))
  A shell settings put system font_scale "$2"
  A shell cmd locale set-app-locales "$P" --locales "$3"
  sleep 3
  echo "$(stamp) view: ${1} dp (density $(( W * 160 / $1 ))), font scale $2, app locale $(A shell cmd locale get-app-locales "$P" 2>&1 | tr -d '\r' | tail -1)"
}
form(){ # form <tag>: "<pill|chips|missing> widths=… x=… y=… selected=[…]"
  A shell uiautomator dump /sdcard/161.xml >/dev/null 2>&1
  A pull /sdcard/161.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/161.xml
  python3 - "$OUT/$1.xml" <<'PY'
import re, sys
try:
    x = open(sys.argv[1], encoding="utf-8").read()
except OSError:
    print("missing (no dump)"); sys.exit(0)
nodes = {}
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    rid = re.search(r'resource-id="tl-filter-(all|spent|saved)"', n)
    if not rid:
        continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    s = re.search(r'selected="(true|false)"', n)
    nodes[rid.group(1)] = (tuple(map(int, b.groups())), s.group(1) if s else "?")
keys = ("all", "spent", "saved")
if any(k not in nodes for k in keys):
    print("missing", sorted(nodes)); sys.exit(0)
ws = [nodes[k][0][2] - nodes[k][0][0] for k in keys]
xs = [nodes[k][0][0] for k in keys]
ys = [nodes[k][0][1] for k in keys]
one_row = max(ys) - min(ys) <= 4
equal = max(ws) - min(ws) <= 6
form = "pill" if (one_row and equal) else "chips"
sel = [k for k in keys if nodes[k][1] == "true"]
print(f"{form} widths={ws} x={xs} y={ys} selected={sel}")
PY
}
sel_is(){ printf '%s' "$1" | grep -q "selected=\['$2'\]"; }

# The data, in English, once
A shell cmd locale set-app-locales "$P" --locales en-US
if ! mf flows/pb1/161s_setup.yaml; then row SG-0 FAIL "the setup flow (a spend and a save)"; exit 1; fi

# SG-1: 320 dp, x2, German
setup_view 320 2.0 de-DE
if MF_NAME=161v-320x2-de mf flows/pb1/161v_view.yaml -e SHOT=161-320x2-de; then
  F1=$(form sg1); echo "$(stamp) SG-1 the filter: $F1"
  X0=$(printf '%s' "$F1" | sed -n 's/.* x=\[\([0-9]*\),.*/\1/p')
  START=$(( 24 * W / 320 ))   # 24 dp at this density: the screen's padding and a little
  case "$F1" in
    chips*) if [ -n "$X0" ] && [ "$X0" -le "$START" ]; then row SG-1 PASS "320 dp, x2, de: chips, the first at x=$X0 px (<= $START, from the start): $F1 (shot 161-320x2-de)"; else row SG-1 FAIL "chips, but not from the start (x=$X0 > $START): $F1"; fi ;;
    *) row SG-1 FAIL "320 dp, x2, de: expected chips, saw: $F1 (shot 161-320x2-de)" ;;
  esac
  # SG-1f
  if MF_NAME=161f-320x2-de mf flows/pb1/161f_filters.yaml -e TAG=161-320x2-de; then
    F1f=$(form sg1f); echo "$(stamp) SG-1f after the taps: $F1f"
    if sel_is "$F1f" spent; then
      row SG-1f PASS "each chip filters: All both, Saved the save only, Spent the spend only; the selected state follows (Spent last: $F1f)"
    else
      row SG-1f FAIL "the filters filtered, but the selected state reads: $F1f (Spent expected)"
    fi
    # SG-1r
    A shell settings put system accelerometer_rotation 0
    A shell settings put system user_rotation 1; sleep 3
    if MF_NAME=161r mf flows/pb1/161r_after_rotation.yaml; then
      F1r=$(form sg1r); echo "$(stamp) SG-1r rotated: $F1r"
      if sel_is "$F1r" spent; then row SG-1r PASS "rotated to landscape with Spent: still selected and filtering ($F1r; shot 161-rotated)"; else row SG-1r FAIL "rotated: still filtering, but the selected state reads $F1r"; fi
    else
      row SG-1r FAIL "after the rotation, Spent no longer filtering (flow 161r; shot in its log)"
    fi
    A shell settings put system user_rotation 0; sleep 2
  else
    row SG-1f FAIL "flow 161f at 320 dp, x2, de (the step is in its log)"
  fi
else
  row SG-1 FAIL "flow 161v at 320 dp, x2, de (the step is in its log)"
fi

# SG-2: 360 dp, x1, the five languages
PILLS=0; NOTE2=""; ONESEL=0
for L in en-US de-DE es-ES fr-FR pt-BR; do
  setup_view 360 1.0 "$L"
  if MF_NAME="161v-360x1-$L" mf flows/pb1/161v_view.yaml -e SHOT="161-360x1-$L"; then
    F2=$(form "sg2-$L"); echo "$(stamp) SG-2 $L: $F2"
    case "$F2" in pill*) PILLS=$((PILLS + 1)) ;; esac
    printf '%s' "$F2" | grep -qE "selected=\['(all|spent|saved)'\]" && ONESEL=$((ONESEL + 1))
    NOTE2="$NOTE2 $L:${F2%% *}"
  else
    NOTE2="$NOTE2 $L:flow-failed"
  fi
done
if [ "$PILLS" = 5 ]; then row SG-2 PASS "360 dp, x1: the pill in all 5 languages:$NOTE2 (shots 161-360x1-*)"; else row SG-2 FAIL "360 dp, x1: the pill in $PILLS of 5:$NOTE2"; fi

# SG-3: one selected, in both forms
if [ "$ONESEL" = 5 ] && sel_is "${F1f:-}" spent; then
  row SG-3 PASS "exactly one filter exposes selected in the chips (Spent, after its tap) and in the pill in all 5 languages"
else
  row SG-3 FAIL "selected exposed: chips '${F1f:-not reached}', pills with one selected: $ONESEL of 5"
fi
