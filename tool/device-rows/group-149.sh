#!/usr/bin/env bash
# #149 on master (a spend with no note names its category once), kind=debug,
# zone UTC, en-US. Four spends in Food (flow 149a); each Timeline row's label
# read from the accessibility dump (what a screen reader hears), its amount
# naming the row:
#   CO-1  $1.00, no note, no feeling: "Food & drinks" once, no " · "
#   CO-2  $2.00, no note, Worth it: "Food & drinks" once, "Worth it" once
#   CO-3  $3.00, the note Lunch, Worth it: "Lunch", "Food & drinks · Worth it"
#   CO-4  $4.00, the note Lunch, no feeling: "Lunch", "Food & drinks" once
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

if ! mf flows/pb1/149a_entries.yaml; then row CO-0 FAIL "flow 149a (four spends; the step is in its log)"; exit 1; fi
A shell uiautomator dump /sdcard/149.xml >/dev/null 2>&1
A pull /sdcard/149.xml "$OUT/149-ui.xml" >/dev/null 2>&1; A shell rm -f /sdcard/149.xml
python3 - "$OUT/149-ui.xml" > "$OUT/149-rows.txt" <<'PY'
import html, re, sys
x = open(sys.argv[1], encoding="utf-8").read()
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    if not re.search(r'resource-id="tl-row-[^"]*"', n):
        continue
    t = re.search(r' text="([^"]*)"', n).group(1)
    d = re.search(r'content-desc="([^"]*)"', n).group(1)
    label = html.unescape(t or d).replace("\n", " | ")
    amt = re.search(r"\$(\d+)\.00", label)
    print(f"{amt.group(1) if amt else '?'}\t{label}")
PY
echo "$(stamp) the rows (amount, label):"; cat "$OUT/149-rows.txt"
lbl(){ awk -F'\t' -v a="$1" '$1 == a { print $2; exit }' "$OUT/149-rows.txt"; }
cnt(){ printf '%s' "$1" | grep -o "$2" | wc -l | tr -d ' '; }
FD='Food & drinks'

L=$(lbl 1); if [ -n "$L" ] && [ "$(cnt "$L" "$FD")" = 1 ] && ! printf '%s' "$L" | grep -q ' · '; then row CO-1 PASS "\$1.00, no note, no feeling: '$L'"; else row CO-1 FAIL "\$1.00: '$L' (Food & drinks $(cnt "$L" "$FD") times)"; fi
L=$(lbl 2); if [ -n "$L" ] && [ "$(cnt "$L" "$FD")" = 1 ] && [ "$(cnt "$L" 'Worth it')" = 1 ]; then row CO-2 PASS "\$2.00, no note, Worth it: '$L'"; else row CO-2 FAIL "\$2.00: '$L'"; fi
L=$(lbl 3); if [ -n "$L" ] && printf '%s' "$L" | grep -q 'Lunch' && printf '%s' "$L" | grep -q "$FD · Worth it" && [ "$(cnt "$L" "$FD")" = 1 ]; then row CO-3 PASS "\$3.00, Lunch, Worth it: '$L'"; else row CO-3 FAIL "\$3.00: '$L'"; fi
L=$(lbl 4); if [ -n "$L" ] && printf '%s' "$L" | grep -q 'Lunch' && [ "$(cnt "$L" "$FD")" = 1 ] && ! printf '%s' "$L" | grep -q ' · '; then row CO-4 PASS "\$4.00, Lunch, no feeling: '$L'"; else row CO-4 FAIL "\$4.00: '$L'"; fi
