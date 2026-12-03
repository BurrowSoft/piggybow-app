#!/usr/bin/env bash
# #179 (category plans: Me's page and Summary's Monthly plans card),
# kind=debug, zone UTC. The app's language English with the region Thailand
# (per-app locale en-TH, set after pm clear), so amounts are in baht, as UX's
# "฿0.00 of" reads. Three plans: Food 50 (a spend of 20: under it), Transport
# 10 (a spend of 15: past it), Groceries 20 (untouched).
#   CP-1  the three plans set on Me → Category plans; each row shows its amount
#   CP-2  Summary's Monthly plans: Food "฿20.00 of ฿50.00"
#   CP-3  Transport past its plan: "Plan reached", never "15.00 of"
#   CP-4  Groceries untouched: "฿0.00 of ฿20.00"
#   CP-5  no red: the card's pixels hold none of a strong red (R > 150,
#         G < 70, B < 70; the app's berry is A8456A, an error red is B3261E),
#         and the shot is looked at
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

A shell am force-stop "$P"; A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales en-TH
MF_NAME=179-start mf flows/pb1/150s_keep_locale.yaml || { row CP-0 FAIL "the start (en-TH)"; exit 1; }

N=0
for p in "food 50" "transport 10" "groceries 20"; do
  set -- $p
  MF_NAME="179p-$1" mf flows/pb1/179p_plan.yaml -e CAT="$1" -e AMOUNT="$2" && N=$((N + 1))
done
[ "$N" = 3 ] && row CP-1 PASS "Food 50, Transport 10, Groceries 20 set on Me → Category plans; each row shows its amount" || row CP-1 FAIL "$N of 3 plans set (flow 179p; the step is in its log)"

MF_NAME=179-food mf flows/pb1/179a_spend.yaml -e AMOUNT=20 -e CAT=food || row CP-0 FAIL "the Food spend"
MF_NAME=179-transport mf flows/pb1/179a_spend.yaml -e AMOUNT=15 -e CAT=transport || row CP-0 FAIL "the Transport spend"

if ! MF_NAME=179s mf flows/pb1/179s_summary.yaml; then
  row CP-2 FAIL "flow 179s (Summary's card)"; exit 1
fi
A shell uiautomator dump /sdcard/179.xml >/dev/null 2>&1; A pull /sdcard/179.xml "$OUT/cp.xml" >/dev/null 2>&1; A shell rm -f /sdcard/179.xml
A shell screencap -p /sdcard/179.png; A pull /sdcard/179.png "$OUT/shots/179-card.png" >/dev/null 2>&1; A shell rm -f /sdcard/179.png
A exec-out screencap > "$OUT/179-card.raw"
# the texts inside each sum-plan-<id>'s bounds, and the card's bounds
python3 - "$OUT/cp.xml" > "$T/cp.txt" <<'PY'
import re, sys, html
x = open(sys.argv[1], encoding="utf-8").read()
nodes = []
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    rid = re.search(r'resource-id="([^"]*)"', n); rid = rid.group(1) if rid else ""
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    tm = re.search(r' text="([^"]*)"', n); dm = re.search(r' content-desc="([^"]*)"', n)
    t = " ".join(s for s in ((tm.group(1) if tm else ""), (dm.group(1) if dm else "")) if s)
    if b: nodes.append((rid, tuple(map(int, b.groups())), html.unescape(t)))
def inside(a, o): return a[0] >= o[0] and a[1] >= o[1] and a[2] <= o[2] and a[3] <= o[3]
for rid, b, _ in nodes:
    if rid.startswith("sum-plan-") and rid != "sum-plan-bar":
        words = " | ".join(t for r2, b2, t in nodes if t and inside(b2, b))
        # a merged row's label holds a line break ("Food & drinks\n฿20.00 of ฿50.00",
        # run 47038311381): one line per row, or the shell reads only its first part
        print("%s\t%s" % (rid[len("sum-plan-"):], " / ".join(words.split("\n"))))
    if rid == "sum-plans":
        print("CARD\t%d,%d,%d,%d" % b)
PY
cat "$T/cp.txt"
line(){ awk -F'\t' -v k="$1" '$1 == k { print $2 }' "$T/cp.txt"; }
FOOD=$(line food); TR=$(line transport); GR=$(line groceries); CARD=$(line CARD)

echo "$FOOD" | grep -qE '20\.00 of [^|]*50\.00' && row CP-2 PASS "Food under its plan: '$FOOD'" || row CP-2 FAIL "Food: '$FOOD' ('…20.00 of …50.00' expected)"
if echo "$TR" | grep -q 'Plan reached' && ! echo "$TR" | grep -qE '15\.00 of'; then row CP-3 PASS "Transport past its plan: '$TR'"
else row CP-3 FAIL "Transport: '$TR' ('Plan reached', never '15.00 of', expected)"; fi
echo "$GR" | grep -qE '0\.00 of [^|]*20\.00' && row CP-4 PASS "Groceries untouched: '$GR'" || row CP-4 FAIL "Groceries: '$GR' ('…0.00 of …20.00' expected)"
case "$FOOD$GR" in *฿*) echo "$(stamp) the amounts carry the baht sign" ;; *) echo "$(stamp) no baht sign in the card's texts (the format: '$FOOD')" ;; esac

# CP-5: strong red pixels inside the card, and in the whole shot
RED=$(python3 - "$OUT/179-card.raw" "${CARD:-0,0,99999,99999}" <<'PY'
import sys, struct
d = open(sys.argv[1], "rb").read()
w, h = struct.unpack("<II", d[:8])
head = len(d) - w * h * 4
assert head in (12, 16), (w, h, len(d))
x1, y1, x2, y2 = map(int, sys.argv[2].split(","))
card = whole = 0
for y in range(0, h, 2):
    base = head + y * w * 4
    for x in range(0, w, 2):
        i = base + x * 4
        R, G, B = d[i], d[i + 1], d[i + 2]
        if R > 150 and G < 70 and B < 70:
            whole += 1
            if x1 <= x <= x2 and y1 <= y <= y2:
                card += 1
print(card, whole)
PY
)
rm -f "$OUT/179-card.raw"
echo "$(stamp) strong red samples (every 2nd pixel): card ${RED% *}, whole screen ${RED#* }"
# no pass by not looking: the card itself must be in the dump (else the
# check would read the default whole-screen box)
if [ -z "$CARD" ]; then row CP-5 FAIL "the Monthly plans card (sum-plans) isn't in the dump: no card to read for red (shot 179-card)"
elif [ "${RED% *}" = 0 ]; then row CP-5 PASS "no strong red in the Monthly plans card at $CARD (whole screen: ${RED#* }; shot 179-card, looked at)"
else row CP-5 FAIL "strong red in the card: ${RED% *} samples (shot 179-card)"; fi
