#!/usr/bin/env bash
# #186 (feature 44: the app icon, Plus), zone UTC. IC_MODE (the wrappers):
# free (kind=plus-rows) or plus (kind=plus-owned). Which launcher entry is on
# is read from the package manager (one alias enabled at a time: .MainActivity
# for Happy, .IconCalm, .IconDelighted, .IconSleepy); the drawer and the home
# screen from the accessibility dump and shots; the launcher is recorded.
#   IC-1  (plus, with upgrade_from) update in place: the older build with its
#         icon on the home screen and "Add a spend" on a long-press; `install
#         -r` the head's APK (the same uid): the home icon still there and
#         opens the same journal, the shortcut still in it, one entry in the
#         drawer
#   IC-2  (free) Me → App icon reads Happy; the sheet: 4 pigs, "Plus" beside
#         3, the Android line; Calm opens the paywall, back changes nothing
#   IC-3  (plus) Sleepy picked: Me's row says Sleepy at once, the launcher
#         entry unchanged while the app is in front; Home: only .IconSleepy
#         within 10 s; the drawer shows the entry (shot); opened from it, the
#         same journal and no restart loop
#   IC-4  (plus) with Sleepy, a long-press in the drawer: "Add a spend" opens
#         the Add sheet on Spent
#   IC-6  (plus, with switch_kind) Plus ended with Sleepy chosen (the no-Plus
#         build installed over): the row reads "Happy for now · Sleepy comes
#         back with Plus", the next leave turns Happy on; Plus again (the
#         head's APK back): Sleepy on the next leave
#   IC-5  (plus) Happy picked again: only .MainActivity after a leave, and the
#         shortcut works
#   IC-8  (plus) Delete all my data with Sleepy on: Happy on the next leave
#   IC-9  (plus) a backup with Sleepy chosen, restored onto a fresh install:
#         Happy (the choice isn't in the backup)
#   IC-10 (plus) the sheet in German at text x2: "Begeistert" beside its
#         picture (shot)
# Themed icons (Material You) aren't on this image: a phone row.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  A shell "rm -f /sdcard/Download/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
MODE=${IC_MODE:-plus}
LABEL=$(A shell "dumpsys package $P | grep -m1 -oE 'nonLocalizedLabel=[^ ]+'" | tr -d '\r')
LAUNCHER=$(A shell cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN 2>/dev/null | tr -d '\r' | tail -1)
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x\([0-9]*\)$/\1 \2/p' | tail -1); SW=${W% *}; SH=${W#* }
echo "$(stamp) mode $MODE | launcher $LAUNCHER | screen ${SW}x$SH | the app's label from the package: '${LABEL:-?}'"

entries(){ # the launcher entries now enabled, by class's last part
  A shell pm query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$P" 2>/dev/null \
    | tr -d '\r' | grep -oE "$P/[A-Za-z0-9_.]+" | sed -E 's/.*\.//' | sort -u | tr '\n' ' ' | sed 's/ $//'
}
wait_entries(){ # wait_entries <want> <secs>
  local k e
  for k in $(seq 1 "$2"); do e=$(entries); [ "$e" = "$1" ] && { echo "$e"; return 0; }; sleep 1; done
  echo "$e"; return 1
}
dump(){ # dump <tag>: the accessibility tree; retried while the screen settles (a dump right after
  # an app opens can fail: no file, run 46860198809)
  local k
  for k in 1 2 3 4; do
    rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/186.xml >/dev/null 2>&1; A pull /sdcard/186.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/186.xml
    [ -s "$OUT/$1.xml" ] && grep -q "<node " "$OUT/$1.xml" && return 0
    sleep 2
  done
  return 1
}
at(){ # at <tag> <regex on text or content-desc>: "x y" of the first match's centre, and the count
  python3 - "$OUT/$1.xml" "$2" <<'PY'
import re, sys, html
x = open(sys.argv[1], encoding="utf-8").read(); want = re.compile(sys.argv[2])
hits = []
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    t = re.search(r' text="([^"]*)"', n); d = re.search(r' content-desc="([^"]*)"', n)
    lab = html.unescape((t.group(1) if t else "") or (d.group(1) if d else ""))
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    if b and lab and want.fullmatch(lab):
        x1, y1, x2, y2 = map(int, b.groups()); hits.append(((x1 + x2) // 2, (y1 + y2) // 2))
print("%d %d %d" % (hits[0][0], hits[0][1], len(hits)) if hits else "0 0 0")
PY
}
home(){ A shell input keyevent KEYCODE_HOME; sleep 2; }
drawer(){ home; A shell input swipe $((SW / 2)) $((SH * 85 / 100)) $((SW / 2)) $((SH * 25 / 100)) 300; sleep 2; }
APPRE='Piggybow( Staging)?'
drawer_find(){ # drawer_find <tag>: open the drawer (a swipe can miss: run 46843692960) until Piggybow's entry shows; prints "x y count"
  local k r
  for k in 1 2 3; do
    drawer; dump "$1"; r=$(at "$1" "$APPRE")
    [ "${r##* }" != 0 ] && { echo "$r"; return 0; }
  done
  echo "$r"; return 1
}
in_front(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 topResumedActivity | grep -q "$P/"; }
same_journal(){ # the first spend from 186s on Timeline
  MF_NAME="186-j-$1" mf flows/pb1/186j_journal.yaml >/dev/null 2>&1
}
hold(){ # hold <x> <y> <ms>: a press held in place (motionevent, API 31+), then released
  local s; s=$(awk -v m="$3" 'BEGIN { printf "%.1f", m / 1000 }')
  A shell "input motionevent DOWN $1 $2; sleep $s; input motionevent UP $1 $2"
}
drag(){ # drag <x1> <y1> <x2> <y2>: press, hold 1.5 s, move in steps, release (a pin to the home screen)
  A shell "input motionevent DOWN $1 $2; sleep 1.5; input motionevent MOVE $((($1 + $3) / 2)) $((($2 + $4) / 2)); sleep 0.5; input motionevent MOVE $3 $4; sleep 0.8; input motionevent UP $3 $4"
}
longpress_add(){ # longpress_add <tag> <drawer|home>: long-press Piggybow's icon there, then "Add a spend": the Add sheet on Spent
  local tag=$1 where=$2 r x y n
  if [ "$where" = drawer ]; then r=$(drawer_find "$tag-$where"); else home; dump "$tag-$where"; r=$(at "$tag-$where" "$APPRE"); fi; read -r x y n <<<"$r"

  [ "${n:-0}" -gt 0 ] || { echo "$(stamp) $tag: no Piggybow icon on the $where"; return 1; }
  # a settle pause (the drawer may still be moving), then a held press; one
  # retry with the menu closed (the menu was missed in run 46855123940)
  local ix=$x iy=$y k
  for k in 1 2; do
    sleep 1; hold "$ix" "$iy" 1500; sleep 2; dump "$tag-menu"; snap "$tag-menu"
    r=$(at "$tag-menu" "(Add a spend|Add)"); read -r x y n <<<"$r"   # the long or the short label
    [ "${n:-0}" -gt 0 ] && break
    A shell input keyevent KEYCODE_BACK; sleep 1
  done
  [ "${n:-0}" -gt 0 ] || { echo "$(stamp) $tag: no 'Add a spend' in the menu (2 tries)"; return 1; }
  A shell input tap "$x" "$y"; sleep 3; dump "$tag-add"
  grep -oE '<node [^>]*resource-id="add-seg-spent"[^>]*>' "$OUT/$tag-add.xml" | grep -q 'selected="true"'
}

MF_NAME=186s mf flows/pb1/186s_start.yaml || { row IC-0 FAIL "the start"; exit 1; }

if [ "$MODE" = free ]; then
  if MF_NAME=186o-free mf flows/pb1/186o_open.yaml -e TAG=free; then
    dump ic2; NP=$(grep -oE '(text|content-desc)="Plus"' "$OUT/ic2.xml" | wc -l | tr -d ' ')
    ROWS=$(grep -oE 'resource-id="app-icon-(happy|calm|delighted|sleepy)"' "$OUT/ic2.xml" | sort -u | wc -l | tr -d ' ')
    NOTE=$(grep -c 'resource-id="app-icon-android-note"' "$OUT/ic2.xml")
    if MF_NAME=186w mf flows/pb1/186w_paywall.yaml; then
      E=$(entries)
      if [ "$ROWS" = 4 ] && [ "$NP" = 3 ] && [ "$NOTE" -ge 1 ] && [ "$E" = MainActivity ]; then row IC-2 PASS "Plus off: 4 pigs, Plus beside 3, the Android line; Calm opened the paywall, back: still Happy, the entry .MainActivity (shots 186-sheet-free, 186-paywall)"
      else row IC-2 FAIL "rows $ROWS (4), Plus $NP (3), the Android line $NOTE, the entry '$E' (MainActivity)"; fi
    else row IC-2 FAIL "flow 186w (Calm → the paywall → back, still Happy)"; fi
  else row IC-2 FAIL "flow 186o (the sheet)"; fi
  exit 0
fi

# IC-1 (with upgrade_from): the old build is installed (install_verify); its icon onto the home screen
if [ -n "${UPGRADE_APK:-}" ]; then
  set -- $(drawer_find ic1-drawer)
  if [ "${3:-0}" -gt 0 ]; then
    drag "$1" "$2" $((SW / 2)) $((SH / 2)); sleep 2
    home; dump ic1-home-before; snap ic1-home-before; set -- $(at ic1-home-before "$APPRE"); HB=${3:-0}
    longpress_add ic1-old home && SB=yes || SB=no
    echo "$(stamp) IC-1 before the update: home icon $HB, 'Add a spend' $SB"
    if upgrade_to_head; then
      home; dump ic1-home-after; snap ic1-home-after; set -- $(at ic1-home-after "$APPRE"); HA=${3:-0}; HX="$1 $2"
      OPEN=no; [ "$HA" -gt 0 ] && { A shell input tap $HX; sleep 4; in_front && OPEN=yes; }
      JR=no; same_journal ic1 && JR=yes
      longpress_add ic1-new home && SA=yes || SA=no
      set -- $(drawer_find ic1-drawer-after); ND=${3:-0}
      echo "$(stamp) IC-1 after: home icon $HA, opens $OPEN, the journal $JR, 'Add a spend' $SA, drawer entries $ND (launcher $LAUNCHER)"
      if [ "$HB" -gt 0 ] && [ "$HA" -gt 0 ] && [ "$OPEN" = yes ] && [ "$JR" = yes ] && [ "$SA" = yes ] && [ "$ND" = 1 ]; then
        row IC-1 PASS "update in place (the same uid): the home icon kept and opening the same journal, 'Add a spend' still in it, one drawer entry (launcher $LAUNCHER; shots ic1-home-before/-after)"
      else row IC-1 FAIL "home icon before $HB / after $HA, opens $OPEN, journal $JR, shortcut $SA, drawer entries $ND (launcher $LAUNCHER)"; fi
    else row IC-1 FAIL "install -r of the head's APK (or the uid changed)"; fi
  else row IC-1 FAIL "the old build's entry not found in the drawer"; fi
fi

# whatever IC-1 did, the rows below run on the head's build
if [ -n "${UPGRADE_APK:-}" ]; then
  HP=$(A shell pm path "$P" | head -1 | cut -d: -f2 | tr -d '\r'); A pull "$HP" "$T/now.apk" >/dev/null 2>&1
  if [ "$(sha256sum < "$T/now.apk" | cut -c1-64)" != "$(sha256sum < "$APK" | cut -c1-64)" ]; then
    echo "$(stamp) IC-1 didn't reach the update: the head's APK now, for the other rows"
    upgrade_to_head || { row IC-0 FAIL "install -r of the head's APK"; exit 1; }
  fi
  rm -f "$T/now.apk"
fi

pick(){ # pick <icon> <Name> <tag>
  MF_NAME="186o-$3" mf flows/pb1/186o_open.yaml -e TAG="$3" && MF_NAME="186p-$3" mf flows/pb1/186p_pick.yaml -e ICON="$1" -e NAME="$2"
}

# IC-3
if pick sleepy Sleepy ic3; then
  FRONT=$(entries); home
  AFTER=$(wait_entries IconSleepy 10); R=$?
  set -- $(drawer_find ic3-drawer); snap ic3-drawer; N=${3:-0}
  OK=no; if [ "$N" -gt 0 ]; then A shell input tap "$1" "$2"; sleep 4; P1=$(A shell pidof "$P" | tr -d '\r'); sleep 5; P2=$(A shell pidof "$P" | tr -d '\r'); in_front && [ -n "$P1" ] && [ "$P1" = "$P2" ] && OK=yes; fi
  JR=no; same_journal ic3 && JR=yes
  echo "$(stamp) IC-3 in front '$FRONT', after Home '$AFTER', drawer $N, opened steady $OK, journal $JR"
  if [ "$FRONT" = MainActivity ] && [ $R = 0 ] && [ "$N" -gt 0 ] && [ "$OK" = yes ] && [ "$JR" = yes ]; then
    row IC-3 PASS "Sleepy: Me's row at once, the entry unchanged in front, .IconSleepy alone after Home; from the drawer the same journal, one steady process (launcher $LAUNCHER; shot ic3-drawer)"
  else row IC-3 FAIL "in front '$FRONT' (MainActivity), after Home '$AFTER' (IconSleepy), drawer $N, steady $OK, journal $JR"; fi
else row IC-3 FAIL "flows 186o/186p (Sleepy)"; fi

# IC-4
longpress_add ic4 drawer && row IC-4 PASS "with Sleepy: a long-press in the drawer, 'Add a spend' opened the Add sheet on Spent (shot ic4-menu)" || row IC-4 FAIL "with Sleepy: the long-press menu or its Add sheet (see the log)"

# IC-6 (with switch_kind)
if [ -n "${SWITCH_APK:-}" ]; then
  if replace_with "$SWITCH_APK" "the no-Plus build"; then
    MF_NAME=186o-ic6 mf flows/pb1/186o_open.yaml -e TAG=ic6 >/dev/null 2>&1; A shell input keyevent KEYCODE_BACK; sleep 1
    dump ic6-me; ROWT=$(grep -oE '(text|content-desc)="[^"]*Happy for now[^"]*"' "$OUT/ic6-me.xml" | head -1)
    home; E1=$(wait_entries MainActivity 10); R1=$?
    replace_with "$APK" "the head's APK (Plus again)" && { A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 5; home; }
    E2=$(wait_entries IconSleepy 10); R2=$?
    echo "$(stamp) IC-6 the row '$ROWT'; Plus ended: '$E1'; Plus again: '$E2'"
    if echo "$ROWT" | grep -q "Sleepy comes back with Plus" && [ $R1 = 0 ] && [ $R2 = 0 ]; then row IC-6 PASS "Plus ended with Sleepy: '${ROWT#*=}', Happy on the next leave; Plus again: Sleepy on the next leave"
    else row IC-6 FAIL "the row '$ROWT', Plus ended '$E1' (MainActivity), Plus again '$E2' (IconSleepy)"; fi
  else row IC-6 FAIL "install -r of the no-Plus build"; replace_with "$APK" "the head's APK back (Plus on) for the rows after"; fi
fi

# IC-5
if pick happy Happy ic5; then
  home; E=$(wait_entries MainActivity 10); R=$?
  longpress_add ic5 drawer && SA=yes || SA=no
  [ $R = 0 ] && [ "$SA" = yes ] && row IC-5 PASS "Happy again: .MainActivity alone after the leave, 'Add a spend' works" || row IC-5 FAIL "the entry '$E' (MainActivity), the shortcut $SA"
else row IC-5 FAIL "flows 186o/186p (Happy)"; fi

# IC-8
if pick sleepy Sleepy ic8 && { home; wait_entries IconSleepy 10 >/dev/null; } && MF_NAME=186d mf flows/pb1/186d_delete.yaml; then
  home; E=$(wait_entries MainActivity 10); R=$?
  [ $R = 0 ] && row IC-8 PASS "Delete all my data with Sleepy on: .MainActivity (Happy) on the next leave" || row IC-8 FAIL "after Delete all my data the entry is '$E' (MainActivity)"
else row IC-8 FAIL "Sleepy then Delete all my data (flows 186o/186p/186d)"; fi

# IC-9
if pick sleepy Sleepy ic9 && MF_NAME=142b-ic9 mf flows/pb1/142b_backup_here.yaml -e TAG=ic9; then
  NAME=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  if [ -n "$NAME" ]; then
    A exec-out run-as "$P" cat "cache/export/$NAME" > "$T/$NAME"
    A shell input keyevent KEYCODE_BACK; sleep 1
    A uninstall "$P" >/dev/null 2>&1; echo "$(stamp) IC-9 reinstall: $(A install "$APK" | tail -1)"
    A push "$T/$NAME" "/sdcard/Download/$NAME" >/dev/null
    A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Download/$NAME" >/dev/null 2>&1
    if MF_NAME=186r mf flows/pb1/186r_restore.yaml; then
      home; E=$(wait_entries MainActivity 10); R=$?
      MF_NAME=186o-ic9 mf flows/pb1/186o_open.yaml -e TAG=ic9 >/dev/null 2>&1; dump ic9-sheet
      HAPPY=$(grep -c 'text="Happy"' "$OUT/ic9-sheet.xml")
      [ $R = 0 ] && row IC-9 PASS "a backup with Sleepy, restored onto a fresh install: .MainActivity (Happy); the choice isn't in the backup" || row IC-9 FAIL "after the restore the entry is '$E' (MainActivity)"
    else row IC-9 FAIL "flow 186r (the restore on the fresh install)"; fi
    rm -f "$T/$NAME"
  else row IC-9 FAIL "no backup file in cache/export after flow 142b"; fi
else row IC-9 FAIL "Sleepy then the backup (flows 186o/186p/142b)"; fi

# IC-10
A shell cmd locale set-app-locales "$P" --locales de-DE; A shell settings put system font_scale 2.0; sleep 3
if MF_NAME=186o-de mf flows/pb1/186o_open.yaml -e TAG=de-x2; then
  dump ic10; N=$(grep -cE '(text|content-desc)="Begeistert(&#10;[^"]*)?"' "$OUT/ic10.xml")   # the label may carry "Plus" after a line break
  [ "$N" -ge 1 ] && row IC-10 PASS "German at text x2: the sheet shows 'Begeistert' (shot 186-sheet-de-x2, looked at for it beside its picture)" || row IC-10 FAIL "German at text x2: no 'Begeistert' in the sheet"
else row IC-10 FAIL "flow 186o in German at text x2 (the Me row may sit lower: the step is in its log)"; fi
