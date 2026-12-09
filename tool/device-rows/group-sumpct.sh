#!/usr/bin/env bash
# #262 (Summary, By category: whole percents by largest remainder, equal
# amounts at equal percents, "<1%" under 1%). kind=debug, zone UTC,
# upgrade_from = a master sha before #262: that APK is SP-0's control, built
# in the same job. All spends today (this week). Planted in en (the amounts'
# decimal point); each set read in en and de-DE from a uiautomator dump
# (sp_read.pl), with a screenshot each.
# Data (flows sp_plant_a..d):
#   A  food, groceries, transport: 10 each                 → 33/33/33 (99)
#   B  food 50.50, groceries 48, transport/shopping/other 0.50 (of 100.00)
#                                                          → 51/48/<1%/<1%/<1%
#   C  home 100, food 12.50, transport 3.20 (S1, as the goldens) → 86/11/3
#   D  food 10, groceries 10, transport 9.95               → 33/33/33
#      (by remainder alone, 34/33/33: the equal pair split)
#   SP-0  master's APK, en: A 33/33/33, B 50/48/0/0/0, C 86/10/2, D 33/33/33
#         (the old floors). Anything else: STOP. C stays, and the head is
#         installed over it: SP-3 reads the same journal.
#   SP-1  A, SP-2 B, SP-3 C, SP-4 D on the head, en and de-DE each. In B the
#         "<1%" rows read "less than 1%" / "weniger als 1 %" in the tree
#         (the screen's "<1%" is under ExcludeSemantics: judged from the
#         shots sp-b-en, sp-b-de).
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 5   # SP-0..SP-4
}
trap cleanup EXIT
SPR="perl $(dirname "$0")/sp_read.pl"
E=""   # the problems a check finds

lang(){ A shell cmd locale set-app-locales "$P" --locales "$1" >/dev/null 2>&1; echo "$(stamp) app locale $1"; }

sp_dump(){ local k
  for k in 1 2 3; do
    rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/sp.xml >/dev/null 2>&1
    A pull /sdcard/sp.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/sp.xml
    grep -q "<node " "$OUT/$1.xml" 2>/dev/null && return 0; sleep 2
  done; return 1; }

# sp_check <tag> <last id> <id=share>...: Summary opened (relaunch in the
# current locale), dumped, each row's share compared. A row out of view in
# the first dump is read from a second one, scrolled back up. Adds to E.
sp_check(){ local tag=$1 last=$2; shift 2
  local ids="" want got s id w
  for want in "$@"; do ids="$ids ${want%%=*}"; done
  MF_NAME="sp-$tag" mf flows/pb1/sp_summary.yaml -e LAST="$last" -e SHOT="$tag" || { E="$E $tag: Summary (flow sp_summary);"; return 1; }
  sp_dump "sp-$tag" || { E="$E $tag: no dump;"; return 1; }
  got=$($SPR "$OUT/sp-$tag.xml" $ids)
  if echo "$got" | grep -q " NOID"; then
    A shell input swipe 540 700 540 1500 300; sleep 2
    if sp_dump "sp-$tag-up"; then
      for id in $(echo "$got" | awk '$2=="NOID"{print $1}'); do
        got=$(printf '%s\n' "$got" | grep -v "^$id NOID"; $SPR "$OUT/sp-$tag-up.xml" "$id")
      done
    fi
  fi
  echo "$(stamp) $tag:"; printf '%s\n' "$got" | sed 's/^/    /'
  for want in "$@"; do
    id=${want%%=*}; w=${want#*=}
    s=$(printf '%s\n' "$got" | awk -v i="$id" '$1==i{print $3; exit}')
    [ "$s" = "$w" ] || E="$E $tag: $id reads '${s:-NOID}', not '$w';"
  done
}

# sp_both <tag> <last> <id=share>...: en, then de-DE, then en again.
sp_both(){ local tag=$1; shift
  lang en-US; sp_check "$tag-en" "$@"
  lang de-DE; sp_check "$tag-de" "$@"
  lang en-US
}

A_HEAD="food=33 groceries=33 transport=33"
B_HEAD="food=51 groceries=48 transport=lt1 shopping=lt1 other=lt1"
C_HEAD="home=86 food=11 transport=3"
D_HEAD="food=33 groceries=33 transport=33"

if [ -z "${UPGRADE_APK:-}" ]; then
  echo "$(stamp) no upgrade_from in this run: no master APK for SP-0's control. STOP"
  row SP-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's APK on (UPGRADE_APK)
lang en-US

# SP-0: master, en, each set planted on a fresh install; C last (kept)
E=""
if MF_NAME=sp0-a mf flows/pb1/sp_plant_a.yaml; then sp_check m-a transport food=33 groceries=33 transport=33; else E="$E plant A (flow sp_plant_a);"; fi
if MF_NAME=sp0-b mf flows/pb1/sp_plant_b.yaml; then sp_check m-b other food=50 groceries=48 transport=0 shopping=0 other=0; else E="$E plant B (flow sp_plant_b);"; fi
if MF_NAME=sp0-d mf flows/pb1/sp_plant_d.yaml; then sp_check m-d transport food=33 groceries=33 transport=33; else E="$E plant D (flow sp_plant_d);"; fi
if MF_NAME=sp0-c mf flows/pb1/sp_plant_c.yaml; then sp_check m-c transport home=86 food=10 transport=2; else E="$E plant C (flow sp_plant_c);"; fi
if [ -z "$E" ]; then row SP-0 PASS "master's APK, en: A 33/33/33, B 50/48/0/0/0, D 33/33/33, C 86/10/2 (the old floors, dumps sp-m-a/b/d/c)"
else row SP-0 FAIL "control:$E STOP, no other row"; exit 1; fi

upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

# SP-3 first: the same journal (C) master just showed
E=""; sp_both c transport $C_HEAD
if [ -z "$E" ]; then row SP-3 PASS "C (S1, master's journal kept over the update): home 86, food 11, transport 3 in en and de-DE, where master read 86/10/2 (dumps sp-c-en, sp-c-de)"
else row SP-3 FAIL "$E"; fi

E=""; { MF_NAME=sp-a mf flows/pb1/sp_plant_a.yaml || E="$E plant A (flow sp_plant_a);"; } && sp_both a transport $A_HEAD
if [ -z "$E" ]; then row SP-1 PASS "A (three equal): 33/33/33, total 99, in en and de-DE (dumps sp-a-en, sp-a-de)"
else row SP-1 FAIL "$E"; fi

E=""; { MF_NAME=sp-b mf flows/pb1/sp_plant_b.yaml || E="$E plant B (flow sp_plant_b);"; } && sp_both b other $B_HEAD
if [ -z "$E" ]; then row SP-2 PASS "B: food 51 (50.5%, rounded up), groceries 48; transport, shopping, other read 'less than 1%' / 'weniger als 1 %' in the tree, no '0%' and no '<' text in it (dumps sp-b-en, sp-b-de; the screen's '<1%' in shots sp-b-en, sp-b-de)"
else row SP-2 FAIL "$E"; fi

E=""; { MF_NAME=sp-d mf flows/pb1/sp_plant_d.yaml || E="$E plant D (flow sp_plant_d);"; } && sp_both d transport $D_HEAD
if [ -z "$E" ]; then row SP-4 PASS "D (food 10, groceries 10, transport 9.95): 33/33/33 in en and de-DE, the equal pair at one percent (dumps sp-d-en, sp-d-de)"
else row SP-4 FAIL "$E"; fi
