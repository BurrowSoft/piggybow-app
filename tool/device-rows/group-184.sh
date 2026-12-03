#!/usr/bin/env bash
# #184 (the pig's outfits: the layer and the picker, Plus), kind=plus-owned,
# with upgrade_from = master (a backup with no outfit in it) and switch_kind
# = plus-rows (Plus off, the same data). Zone UTC, the CI date (December:
# the Santa hat's season). The outfit worn isn't in the accessibility tree:
# it's read from this device's prefs (device.outfit, run-as) and Me's Outfit
# row, and Home's pig is looked at in the shots.
# The backup schema number isn't asserted (on 1608ad3 the outfit takes 5,
# which master's wait list now has; after its rebase it takes the next one).
#   OF-0  (first, with upgrade_from; a train's one update row) master's build
#         with a full journal, three category plans and a challenge on, then
#         the head installed in place: the whole journal the same record by
#         record, the plans the same, no outfit
#   OF-5  (with upgrade_from) master's backup of that journal, restored on
#         the head after a fresh install: the whole journal the same, no
#         outfit (the prefs read, Me's row None)
#   OF-1  Plus on: the sheet offers None and the six outfits (the Santa hat
#         in its season); Beanie: Me's row "Beanie", the pref beanie, Home's
#         pig wears it (shot)
#   OF-3  Plus off (the plus-rows build, install -r: the same data): the pref
#         kept, Me's row "None for now · Beanie comes back with Plus", Home's
#         pig without it (shot); Bow tapped → the paywall, back: nothing
#         changed; the head again (Plus on): Beanie worn (shot)
#   OF-4  a backup with Beanie, Delete everything, Restore: the pref beanie,
#         Me's row "Beanie"; then Delete everything alone: the pref gone,
#         Me's row None
#   OF-2  the Santa hat chosen; the clock to 7 January: back to None quietly
#         (the pref gone, Me's row None), and the sheet no longer offers it
#   OF-6  (with upgrade_from) OF-4's file, made on #184 with Beanie, on
#         master's build, Me → Restore over a journal with a note: "This
#         backup was made by a newer Piggybow. Update the app, then try
#         again.", no Replace asked, the same process, the journal's records
#         as they were (as #170's CB-3)
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-184; mkdir -p "$WORK"
DL=/sdcard/Download
cleanup(){
  A shell settings put global auto_time 1 >/dev/null 2>&1
  A shell settings put global auto_time_zone 1 >/dev/null 2>&1
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

outfit_pref(){ # device.outfit; empty when the prefs were read without it, "unread" when they weren't read (no pass by not looking)
  local x; sleep 1; x=$(A shell run-as "$P" cat shared_prefs/FlutterSharedPreferences.xml 2>/dev/null | tr -d '\r')
  printf '%s' "$x" | grep -q '<map' || { echo unread; return; }
  printf '%s' "$x" | grep -oE 'name="flutter\.device\.outfit">[^<]*' | sed -E 's/.*>//'
}
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/184.xml >/dev/null 2>&1; A pull /sdcard/184.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/184.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
tiles(){ grep -oE 'resource-id="outfit-[a-z_]+"' "$OUT/$1.xml" | grep -v 'outfit-sheet' | sed -E 's/resource-id="outfit-(.*)"/\1/' | sort | tr '\n' ' '; }
backup_copy(){ # backup_copy <tag>: the file in cache/export → $WORK and Downloads; echoes its size
  local name; name=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  [ -n "$name" ] || { echo 0; return 1; }
  A exec-out run-as "$P" cat "cache/export/$name" > "$WORK/$1-$name"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  A push "$WORK/$1-$name" "$DL/$name" >/dev/null
  A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$name" >/dev/null 2>&1
  wc -c < "$WORK/$1-$name" | tr -d ' '
}

# OF-0 / OF-5: master's build first (install_verify put UPGRADE_APK on): a
# full journal (fj_full: an own category, entries with a photo, a goal, a
# repeat, a want, the pig's name), three category plans and a challenge on;
# a backup of it (master's schema); then
#   OF-0  the train's update row: the head's APK installed IN PLACE: the
#         whole journal the same record by record, the plans the same, no
#         outfit (the prefs read)
#   OF-5  master's backup restored on the head after a fresh install: the
#         same, no outfit, Me's row None
put_challenge(){ # a challenge on (wait_wants, started $1), as the journal's own settings records, the app stopped
  local last B
  A shell am force-stop "$P"; sleep 1
  printf '%s\n' "{\"key\":\"challenge\",\"store\":\"settings\",\"value\":{\"id\":\"wait_wants\",\"started_on\":\"$1\"}}" > "$WORK/challenge.jsonl"
  last=$(A exec-out run-as "$P" tail -c 1 files/journal.db | od -An -tx1 | tr -d ' \n')
  [ "$last" = 0a ] || { printf '\n' | cat - "$WORK/challenge.jsonl" > "$WORK/challenge.nl"; mv "$WORK/challenge.nl" "$WORK/challenge.jsonl"; }
  B=$(base64 -w0 < "$WORK/challenge.jsonl")
  A shell "run-as $P sh -c 'echo $B | base64 -d >> files/journal.db'"
}
plans_of(){ jq -c '.settings.category_plans // "none"' "$OUT/journal-$1.json" 2>/dev/null || echo unread; }
stores(){ printf '%s\n' "$1" | awk '{ printf "%s %s, ", $1, $2 }'; }
same(){ # same <before> <after> <PF0> <PF1>: "" when the whole journal and the prefs match and were read
  local D W=""
  D=$(journal_diff "$1" "$2")
  [ -z "$D" ] || W="$W the journal differs: $(printf '%s' "$D" | tr '\n' ';' | cut -c1-500) (journal-$1.json, journal-$2.json);"
  printf '%s' "$3" | grep -q 'pig_name=Mochi' || W="$W the prefs not read before (no pig_name=Mochi);"
  [ "$4" = "$3" ] || W="$W the prefs before '${3//$'\n'/, }', after '${4//$'\n'/, }';"
  printf '%s' "$W"
}
if [ -n "${UPGRADE_APK:-}" ]; then
  A push "$HERE/fixtures/receipt-test.jpg" /sdcard/Pictures/pb-receipt-test.jpg >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Pictures/pb-receipt-test.jpg" >/dev/null 2>&1; sleep 2
  N=0
  if MF_NAME=150s-of5 mf flows/pb1/150s_home.yaml && MF_NAME=fj-of5 mf flows/pb1/fj_full.yaml -e NOTE=Coffee -e WANT=Kettle; then
    for p in "food 50" "transport 10" "groceries 20"; do set -- $p; MF_NAME="179p-m-$1" mf flows/pb1/179p_plan.yaml -e CAT="$1" -e AMOUNT="$2" && N=$((N + 1)); done
    put_challenge "$(A shell date +%F | tr -d '\r')"; MF_NAME=137a-of5 mf flows/pb1/137a_relaunch.yaml
  fi
  S0=$(journal_all of-master); PF0=$(prefs_travel); PL0=$(plans_of of-master)
  echo "$(stamp) master's build: plans $PL0"; printf '%s\n' "$S0" | sed 's/^/  /'; echo "  prefs: ${PF0//$'\n'/, }"
  SZ=0
  if [ "$N" = 3 ] && MF_NAME=142b-of5 mf flows/pb1/142b_backup_here.yaml -e TAG=of5; then SZ=$(backup_copy of5); A shell input keyevent KEYCODE_BACK; sleep 2; fi
  echo "$(stamp) master's backup: $SZ bytes"
  # OF-0: the head in place over master's
  if [ "$N" = 3 ] && upgrade_to_head && MF_NAME=137a-of0 mf flows/pb1/137a_relaunch.yaml && MF_NAME=of0-note mf flows/pb1/163n_note.yaml -e NOTE=Coffee; then
    S1=$(journal_all of-upgraded); PF1=$(prefs_travel); W=$(same of-master of-upgraded "$PF0" "$PF1"); O=$(outfit_pref); PL1=$(plans_of of-upgraded)
    printf '%s' "$PL0" | jq -e '(.food == 5000) and (.transport == 1000) and (.groceries == 2000)' >/dev/null 2>&1 || W="$W the plans on master read as '$PL0';"
    [ "$PL1" = "$PL0" ] || W="$W the plans after: '$PL1';"
    [ -z "$O" ] || W="$W device.outfit '$O' after the update (want none, read);"
    if [ -z "$W" ]; then row OF-0 PASS "master's build with a full journal, three plans ($PL0) and a challenge on, the head installed in place (the same uid): the whole journal the same record by record ($(stores "$S1")), the plans and the prefs the same, no outfit, 'Coffee' on Timeline"
    else row OF-0 FAIL "$W"; fi
  else row OF-0 FAIL "the journal on master ($N of 3 plans), the update in place, or 'Coffee' on Timeline after it (flows 179p / 137a / 163n)"; fi
  # OF-5: master's file on a fresh install of the head
  if [ "${SZ:-0}" -gt 0 ]; then
    A uninstall "$P" >/dev/null 2>&1
    echo "$(stamp) OF-5 the head's build, a fresh install: $(A install "$APK" | tail -1)"
    if MF_NAME=186r-of5 mf flows/pb1/186r_restore.yaml && MF_NAME=of5-note mf flows/pb1/163n_note.yaml -e NOTE=Coffee \
       && MF_NAME=184r-of5 mf flows/pb1/184r_row.yaml -e ROW=None -e TAG=of5; then
      S2=$(journal_all of-restored); PF2=$(prefs_travel); W=$(same of-master of-restored "$PF0" "$PF2"); O=$(outfit_pref)
      [ -z "$O" ] || W="$W device.outfit '$O' after restoring a file with no outfit;"
      if [ -z "$W" ]; then row OF-5 PASS "master's backup ($SZ bytes) restored on the head after a fresh install: the whole journal the same record by record ($(stores "$S2")), plans and challenge included, the prefs the same, 'Coffee' on Timeline, no outfit (the prefs read), Me's row None (shot 184-row-of5)"
      else row OF-5 FAIL "$W"; fi
    else row OF-5 FAIL "the restore on the head, 'Coffee' on Timeline or Me's row None (flows 186r / 163n / 184r)"; fi
  else row OF-5 FAIL "no backup from master's build (flow 142b)"; fi
else
  row OF-5 INFO "no upgrade_from in this run: no master build"
  MF_NAME=150s-of1 mf flows/pb1/150s_home.yaml && MF_NAME=165x-of1 mf flows/pb1/165x_spends.yaml
fi

# OF-1: Plus on, Beanie
if MF_NAME=184o-of1 mf flows/pb1/184o_open.yaml -e TAG=plus && dump of1-sheet; then
  TL=$(tiles of1-sheet); echo "$(stamp) OF-1 the sheet offers: $TL"
  WANT="beanie bow none party_hat santa_hat scarf sunglasses "
  if [ "$TL" = "$WANT" ] && MF_NAME=184p-of1 mf flows/pb1/184p_pick.yaml -e ID=beanie -e ROW=Beanie && MF_NAME=184h-of1 mf flows/pb1/184h_home.yaml -e TAG=beanie; then
    O=$(outfit_pref)
    if [ "$O" = beanie ]; then row OF-1 PASS "Plus on: the sheet offers None and the six ($TL; the Santa hat in its season), Beanie: Me's row 'Beanie', device.outfit beanie, Home's pig (shot 184-home-beanie, looked at for the beanie)"
    else row OF-1 FAIL "device.outfit '$O' after Beanie"; fi
  else row OF-1 FAIL "the sheet offered '$TL' (want '$WANT'), or Beanie / Home (flows 184p / 184h)"; fi
else row OF-1 FAIL "flow 184o (Me → Outfit)"; fi

# OF-3: Plus off, the same data
if [ -n "${SWITCH_APK:-}" ]; then
  if replace_with "$SWITCH_APK" "the plus-rows build (Plus off)"; then
    A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 4
    O=$(outfit_pref)
    if [ "$O" = beanie ] && MF_NAME=184r-of3 mf flows/pb1/184r_row.yaml -e 'ROW=None for now.*Beanie comes back with Plus' -e TAG=plus-off \
       && MF_NAME=184h-of3 mf flows/pb1/184h_home.yaml -e TAG=plus-off \
       && MF_NAME=184o-of3 mf flows/pb1/184o_open.yaml -e TAG=plus-off && MF_NAME=184w-of3 mf flows/pb1/184w_paywall.yaml; then
      O2=$(outfit_pref)
      if replace_with "$APK" "the head's APK (Plus on)" && { A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 4; true; } \
         && MF_NAME=184r-of3b mf flows/pb1/184r_row.yaml -e ROW=Beanie -e TAG=plus-again && MF_NAME=184h-of3b mf flows/pb1/184h_home.yaml -e TAG=plus-again && [ "$O2" = beanie ]; then
        row OF-3 PASS "Plus off: device.outfit kept (beanie), Me's row 'None for now · Beanie comes back with Plus', Home's pig without it (shot 184-home-plus-off); Bow → the paywall, back: still beanie (shot 184-paywall); Plus again: 'Beanie', worn (shot 184-home-plus-again)"
      else row OF-3 FAIL "after the paywall device.outfit '$O2', or Plus again: Me's row / Home (flows 184r / 184h)"; fi
    else row OF-3 FAIL "Plus off: device.outfit '$O', or Me's row / Home / the paywall (flows 184r / 184h / 184o / 184w)"; fi
  else row OF-3 FAIL "install -r of the plus-rows build"; replace_with "$APK" "the head's APK back (Plus on)"; fi
else row OF-3 INFO "no switch_kind in this run: no Plus-off build"; fi

# OF-4: the outfit in a backup of a full journal (UX's rule after F-BK-1:
# every kind, the whole journal compared record by record), then Delete
# everything alone
A push "$HERE/fixtures/receipt-test.jpg" /sdcard/Pictures/pb-receipt-test.jpg >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Pictures/pb-receipt-test.jpg" >/dev/null 2>&1; sleep 2
MF_NAME=fj-of4 mf flows/pb1/fj_full.yaml -e NOTE=Round4 -e WANT=Kettle; S0=$(journal_all of4-before); PF0=$(prefs_travel)
printf '%s\n' "$S0" | sed 's/^/  /'; echo "  prefs: ${PF0//$'\n'/, }"
if MF_NAME=142b-of4 mf flows/pb1/142b_backup_here.yaml -e TAG=of4; then
  SZ4=$(backup_copy of4); A shell input keyevent KEYCODE_BACK; sleep 2
  if [ "${SZ4:-0}" -gt 0 ] && MF_NAME=142c-of4 mf flows/pb1/142c_restore.yaml -e NOTE=Coffee -e TAG=of4 && MF_NAME=184r-of4 mf flows/pb1/184r_row.yaml -e ROW=Beanie -e TAG=restored; then
    O=$(outfit_pref); S1=$(journal_all of4-after); PF1=$(prefs_travel); D=$(journal_diff of4-before of4-after)
    [ -z "$D" ] && printf '%s' "$PF0" | grep -q 'pig_name=Mochi' && [ "$PF1" = "$PF0" ] || { O="$O (the journal's differences: '$(printf '%s' "$D" | tr '\n' ';' | cut -c1-500)'; prefs '${PF0//$'\n'/, }' → '${PF1//$'\n'/, }')"; }
    if [ "$O" = beanie ] && MF_NAME=186d-of4 mf flows/pb1/186d_delete.yaml && MF_NAME=184r-of4b mf flows/pb1/184r_row.yaml -e ROW=None -e TAG=deleted; then
      O2=$(outfit_pref)
      if [ -z "$O2" ]; then row OF-4 PASS "a full journal with Beanie ($SZ4 bytes), Delete everything, Restore: the whole journal the same record by record ($(printf '%s\n' "$S1" | awk '{ printf "%s %s, ", $1, $2 }')), the prefs the same (${PF1//$'\n'/, }), Me's row 'Beanie' (shot 184-row-restored); Delete everything alone: device.outfit gone, Me's row None (shot 184-row-deleted)"
      else row OF-4 FAIL "after Delete everything device.outfit '$O2'"; fi
    else row OF-4 FAIL "after the restore device.outfit '$O', or Delete everything / Me's row None (flows 186d / 184r)"; fi
  else row OF-4 FAIL "the restore, 'Coffee' or Me's row 'Beanie' (flows 142c / 184r)"; fi
else row OF-4 FAIL "flow 142b (Back up)"; fi

# OF-2: the Santa hat out of its season
A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }; sleep 3; A wait-for-device
if MF_NAME=184o-of2 mf flows/pb1/184o_open.yaml -e TAG=december && MF_NAME=184p-of2 mf flows/pb1/184p_pick.yaml -e ID=santa_hat -e 'ROW=Santa hat' \
   && MF_NAME=184h-of2 mf flows/pb1/184h_home.yaml -e TAG=santa; then
  O=$(outfit_pref)
  A shell settings put global auto_time 0; A shell date -u 010712002027.00 >/dev/null; A shell am force-stop "$P"; sleep 3
  echo "$(stamp) OF-2 the device: $(A shell date | tr -d '\r')"
  if MF_NAME=137a-of2 mf flows/pb1/137a_relaunch.yaml && MF_NAME=184r-of2 mf flows/pb1/184r_row.yaml -e ROW=None -e TAG=january \
     && MF_NAME=184o-of2b mf flows/pb1/184o_open.yaml -e TAG=january && dump of2-sheet; then
    O2=$(outfit_pref); TL=$(tiles of2-sheet)
    if [ "$O" = santa_hat ] && [ -z "$O2" ] && [ "$TL" = "beanie bow none party_hat scarf sunglasses " ]; then
      row OF-2 PASS "the Santa hat chosen in December (device.outfit santa_hat, Home's pig: shot 184-home-santa); on 7 January: device.outfit gone, Me's row None (shot 184-row-january), the sheet offers $TL(no Santa hat)"
    else row OF-2 FAIL "December device.outfit '$O'; January '$O2', the sheet '$TL'"; fi
  else row OF-2 FAIL "on 7 January: the relaunch, Me's row None or the sheet (flows 137a / 184r / 184o)"; fi
else row OF-2 FAIL "the Santa hat in December (flows 184o / 184p / 184h)"; fi

# OF-6: #184's file on master's build (as group-170's CB-3)
jsum(){ # jsum <tag>: per store, the live records' count and a hash (sembast lines, the last per key wins)
  A exec-out run-as "$P" cat files/journal.db > "$WORK/$1.db"
  [ -s "$WORK/$1.db" ] || { echo "no journal file"; return 1; }
  python3 - "$WORK/$1.db" <<'PY'
import json, sys, hashlib
live = {}
for line in open(sys.argv[1], encoding="utf-8"):
    line = line.strip()
    if not line:
        continue
    try:
        r = json.loads(line)
    except Exception:
        continue
    if not isinstance(r, dict) or "key" not in r:
        continue
    k = (r.get("store", "_main"), json.dumps(r["key"]))
    if r.get("deleted"):
        live.pop(k, None)
    else:
        live[k] = r.get("value")
for s in ("entries", "wants", "goals", "repeats", "categories"):
    recs = sorted((k[1], json.dumps(v, sort_keys=True)) for k, v in live.items() if k[0] == s)
    print("%s %d %s" % (s, len(recs), hashlib.sha256(repr(recs).encode()).hexdigest()[:16]))
PY
}
if [ -n "${UPGRADE_APK:-}" ] && [ "${SZ4:-0}" -gt 0 ]; then
  A shell settings put global auto_time 1 >/dev/null 2>&1; sleep 5
  A uninstall "$P" >/dev/null 2>&1
  echo "$(stamp) OF-6 master's build, a fresh install: $(A install "$UPGRADE_APK" | tail -1)"
  B=$(A shell pm path "$P" | head -1 | cut -d: -f2 | tr -d '\r'); A pull "$B" "$WORK/installed.apk" >/dev/null 2>&1
  IS=$(sha256sum < "$WORK/installed.apk" | cut -c1-64); rm -f "$WORK/installed.apk"
  if [ "$IS" = "$(sha256sum < "$UPGRADE_APK" | cut -c1-64)" ] && MF_NAME=150s-of6 mf flows/pb1/150s_home.yaml && MF_NAME=165x-of6 mf flows/pb1/165x_spends.yaml; then
    J0=$(jsum of6-before); PID0=$(A shell pidof "$P" | tr -d '\r')
    if MF_NAME=170t-of6 mf flows/pb1/170t_too_new.yaml -e NOTE=Coffee; then
      PID1=$(A shell pidof "$P" | tr -d '\r'); J1=$(jsum of6-after)
      ASKED=$(find "$OUT/maestro/170t-of6" -name '170-replace-asked.png' | head -1)
      echo "$(stamp) OF-6 pid $PID0 → $PID1; before:"; printf '%s\n' "$J0" | sed 's/^/  /'; echo "  after:"; printf '%s\n' "$J1" | sed 's/^/  /'
      W=""
      [ -n "$PID0" ] && [ "$PID1" = "$PID0" ] || W="$W the process $PID0 → $PID1;"
      printf '%s\n' "$J0" | grep -qE '^entries [1-9]' || W="$W the journal not read before ('$(printf '%s' "$J0" | tr '\n' ';')');"
      [ "$J1" = "$J0" ] || W="$W the journal's records changed;"
      [ -z "$ASKED" ] || W="$W Replace was asked before the file was refused (shot 170-replace-asked);"
      if [ -z "$W" ]; then row OF-6 PASS "#184's file (with Beanie, $SZ4 bytes) on master's build, Me → Restore: 'This backup was made by a newer Piggybow. Update the app, then try again.' (shot 170-too-new), no Replace asked, the same process ($PID1), the journal's records as they were, 'Coffee' still on Timeline (shot 170-kept)"
      else row OF-6 FAIL "$W"; fi
    else row OF-6 FAIL "flow 170t: the message, or 'Coffee' on Timeline after it (the step is in its log)"; fi
  else row OF-6 FAIL "master's build fresh (installed $IS), or the start and the spends on it (flows 150s / 165x)"; fi
else row OF-6 INFO "no upgrade_from, or no file from OF-4: master's build can't be asked"; fi
