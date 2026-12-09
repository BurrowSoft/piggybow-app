#!/usr/bin/env bash
# A goal that began with money in it (an external QA report on 0.3.1, M-01..M-03),
# the report's own steps: Bike, 100, with 20 already saved at setup, then saves of
# 30 and 80 from Home's Add. kind=debug (the journal read by run-as), en, USD, UTC.
#   GS-1  the save that reaches it: the celebration says what was saved,
#         "Bike: $130.00 saved. …", not the goal's $100.00; the page $130.00 of $100.00
#   GS-2  the goal's Saves list ends with an "Already saved" row, +$20.00: with only
#         the setup amount (the list is that row), after the 30 (+30, then it), and
#         after the 80 (+80, +30, then it). Read in screen order from a dump. The
#         journal: the goal's start_minor stays 2000, the entries are the two saves
#         only (the row is the goal's own amount, not an entry)
#   GS-3  the first save, to a goal that began with 20: never "Your first save. …";
#         Home's pig says the line the code gives it: 20% to 50% crosses the 40%
#         band, so "Band 2 of 5 colored in!" (it outranks "Into the rainbow it goes!")
#   GS-4  control: with no goal, the first save still gets "Your first save. …"
#         (gs_first_save: 124c's first step only, from a fresh start)
# On master (before the fix) GS-1..GS-3 fail: the celebration says $100.00, the
# list has no Already saved row, and the pig says the first-save line.
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "${KIND:-}" = debug ] || { echo "STOP: kind '${KIND:-?}': these rows read the journal by run-as: kind=debug"; exit 1; }
cleanup(){ RC=$?
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 4   # GS-1..GS-4
}
trap cleanup EXIT
install_verify || exit $?
dumpx(){ rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/gs.xml >/dev/null 2>&1; A pull /sdcard/gs.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/gs.xml; [ -s "$OUT/$1.xml" ] && grep -q "<hierarchy" "$OUT/$1.xml"; }
# saves <tag>: the labels (content-desc, else text) of the nodes from the "Saves" header
# down, in screen order (top, then left), each with its new lines as " / ", joined by " | ".
# With the header scrolled off the top (3 rows at a small screen or large text), from the
# first save row instead (a "+$" amount, or a row's own "Saved" / "Already saved" title);
# which way was used goes to $OUT/<tag>.xml.mode and the log.
saves(){
  dumpx "$1" || { echo "NO DUMP"; return; }
  perl -CSD -e '
    local $/; my $x = <>; my @n;
    while ($x =~ /<node ([^>]*?)\/?>/g) { my $a = " $1";   # a leading space: every attribute, the first too, is " name="
      my ($t) = $a =~ / text="([^"]*)"/; my ($d) = $a =~ / content-desc="([^"]*)"/;
      my ($l, $tp) = $a =~ / bounds="\[(\d+),(\d+)\]/;
      my $s = length($d // "") ? $d : ($t // ""); next unless length $s;
      for ($s) { s/&#10;|\n/ \/ /g; s/&amp;/&/g; s/&apos;/\x27/g; s/&quot;/"/g; }
      push @n, [$tp, $l, $s]; }
    @n = sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] } @n;
    my $on = 0; my @o; my $mode = "header";
    for (@n) { if (!$on) { $on = 1 if $_->[2] eq "Saves"; next } push @o, $_->[2] }
    if (!$on) { $mode = "no header on screen: from the first save row";
      for (@n) { $on = 1 if !$on && $_->[2] =~ /\+\$|^(Saved|Already saved)( \/ |$)/; push @o, $_->[2] if $on } }
    open my $m, ">", "$ARGV.mode"; print $m $mode; close $m;
    print $on ? join(" | ", @o) : "NO SAVES ROWS";' "$OUT/$1.xml"
  echo "$(stamp) saves $1: $(cat "$OUT/$1.xml.mode" 2>/dev/null)" >&2
}
# want <seq> <ERE>: the sequence matches, and "Already saved" with +$20.00 is the list's last money
want(){ printf '%s' "$1" | grep -qE "$2" && ! printf '%s' "$1" | sed -E 's/.*Already saved[^+]*[+][$][0-9.,]+//' | grep -q '+\$' ; }
# jgs <tag>: from the journal, "goals=<n named Bike> start=<its start_minor> saves=<its saves, sorted> other=<every other entry>"
jgs(){
  journal_all "$1" >/dev/null || { echo "journal not read"; return; }
  python3 - "$OUT/journal-$1.json" <<'PY'
import json, sys
j = json.load(open(sys.argv[1], encoding="utf-8"))
goals = [(k, g) for k, g in j.get("goals", {}).items() if g.get("name") == "Bike"]   # the id is the record's key
es = list(j.get("entries", {}).values())
gid = goals[0][0] if len(goals) == 1 else None
saves = sorted(e.get("amount_minor") for e in es if e.get("type") == "saved" and e.get("goal_id") == gid)
other = len(es) - len(saves)
print("goals=%d start=%s saves=%s other=%d" % (len(goals), goals[0][1].get("start_minor") if goals else None, saves, other))
PY
}
G2=""; G2E=""
if ! { MF_NAME=gs-home mf flows/pb1/150s_home.yaml && MF_NAME=gs-goal mf flows/pb1/gs_goal.yaml; }; then
  for r in GS-1 GS-2 GS-3; do row $r FAIL "flows 150s or gs_goal (a fresh start, the goal Bike 100 with 20)"; done
else
  # GS-2, with only the setup amount
  J0=$(jgs gs0); S0=""; MF_NAME=gs-saves-start mf flows/pb1/gs_saves.yaml -e TAG=start && S0=$(saves gs-saves-start)
  echo "$(stamp) GS-2 start: [$S0] $J0"
  if want "$S0" '^Already saved.*\+\$20\.00' && [ "$J0" = "goals=1 start=2000 saves=[] other=0" ]; then G2="$G2 setup only: [$S0];"; else G2E="$G2E setup only: [${S0:-not reached}] $J0;"; fi
  # GS-3: the first save, 30, from Home
  if MF_NAME=gs-save30 mf flows/pb1/gs_home_save.yaml -e AMOUNT=30 && MF_NAME=gs-pig mf flows/pb1/gs_pig.yaml -e "LINE=Band 2 of 5 colored in!"; then
    row GS-3 PASS "the first save (30) to a goal that began with 20: never the first-save line; Home's pig says 'Band 2 of 5 colored in!' (20% to 50% crosses the 40% band, whose line outranks the after-save one) (shot gs-pig)"
  else row GS-3 FAIL "after the first save (30) to Bike (began with 20): the first-save line showed, or not the band line (flows gs-save30, gs-pig; shot in their logs)"; fi
  J1=$(jgs gs1); S1=""; MF_NAME=gs-open1 mf flows/pb1/gs_open_goal.yaml && MF_NAME=gs-saves-30 mf flows/pb1/gs_saves.yaml -e TAG=30 && S1=$(saves gs-saves-30)
  echo "$(stamp) GS-2 after 30: [$S1] $J1"
  if want "$S1" '\+\$30\.00.*Already saved.*\+\$20\.00' && [ "$J1" = "goals=1 start=2000 saves=[3000] other=0" ]; then G2="$G2 after 30: [$S1];"; else G2E="$G2E after 30: [${S1:-not reached}] $J1;"; fi
  # GS-1: the 80 reaches it
  if MF_NAME=gs-save80 mf flows/pb1/gs_home_save.yaml -e AMOUNT=80 && MF_NAME=gs-done mf flows/pb1/gs_done.yaml; then
    row GS-1 PASS "the save of 80 reaches Bike: the celebration says 'Bike: \$130.00 saved. Every bit of it was you.', not \$100.00 (shot gs-done); the page \$130.00 of \$100.00 (shot gs-page)"
  else row GS-1 FAIL "the celebration after the 80 (flows gs-save80, gs-done: the step and shot are in their logs)"; fi
  J2=$(jgs gs2); S2=""; MF_NAME=gs-saves-end mf flows/pb1/gs_saves.yaml -e TAG=end && S2=$(saves gs-saves-end)
  echo "$(stamp) GS-2 after 80: [$S2] $J2"
  if want "$S2" '\+\$80\.00.*\+\$30\.00.*Already saved.*\+\$20\.00' && [ "$J2" = "goals=1 start=2000 saves=[3000, 8000] other=0" ]; then G2="$G2 after 80: [$S2];"; else G2E="$G2E after 80: [${S2:-not reached}] $J2;"; fi
  if [ -z "$G2E" ]; then row GS-2 PASS "the Saves list ends with Already saved, +\$20.00, newest save first above it:$G2 the journal: start_minor 2000 throughout, the entries only the saves (3000, 8000) (shots gs-saves-start, -30, -end)"
  else row GS-2 FAIL "not as wanted:$G2E as wanted:${G2:- none}"; fi
fi
# GS-4, the control: the plain first save, from a fresh start
if MF_NAME=gs-ctl mf flows/pb1/gs_first_save.yaml; then row GS-4 PASS "control: with no goal, the first save still says 'Your first save. Your rainbow has begun.' (gs_first_save, shot gs-ctl-first-save)"
else row GS-4 FAIL "control: gs_first_save (the first save with no goal: the step is in its log)"; fi
