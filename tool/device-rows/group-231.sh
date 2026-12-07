#!/usr/bin/env bash
# #231 (backup format v2: PBKDF2-HMAC-SHA256 from the phone, AES-256-GCM),
# kind plus-owned (an own category, so the categories store is in the
# journal), zone UTC. The journal is the full one of group-bk (flow fj_full:
# a goal, a repeat, an entry with its photo, a want, an own category, the
# pig's name). Passwords are dummies. A third implementation of v2
# (backup_v2_node.mjs: Node's crypto/OpenSSL, none of the app's code) opens
# and reseals the app's file on the runner.
#   V1-8  (with upgrade_from = master) a v1 backup made on the old build with
#         an 8-character password (its minimum then), the head installed over
#         it (an update in place), Delete all my data, Restore with the 8
#         characters: the whole journal the same, record by record
#   V2-4  a new backup with a 9-character password is refused ("Use at least
#         10 characters."), and the hint under the fields is the new line
#   V2-1  a new backup's header (plain JSON before the payload): version 2,
#         pbkdf2-hmac-sha256, 600000 rounds, a 16-byte salt, a 12-byte nonce
#   V2-2  Android → Node: the Node tool opens the app's file and its counts
#         per part (entries, goals, categories, repeats, wants, photos) are
#         the journal's
#   V2-3  Node → Android: the Node tool reseals it under a 9-character
#         password (a fresh salt and nonce); Delete all my data, Restore that
#         file with the 9 characters: the whole journal, the prefs and the
#         photo the same as before the backup
# Run on master first (the control): V2-4, V2-1, V2-2 and V2-3 fail there
# (9 characters taken, the old hint; a v1 header, argon2id; Node refuses a
# v1 file, so nothing to reseal). V1-8 needs upgrade_from (INFO without it).
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:?}/group-231; mkdir -p "$WORK"
DL=/sdcard/Download; PICS=/sdcard/Pictures
PW8=abcdefgh; PW9=abcdefghi; PW=correct-horse-battery
NODE_TOOL="$HERE/backup_v2_node.mjs"
cleanup(){
  A shell rm -f "$PICS/pb-receipt-test.jpg" >/dev/null 2>&1
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
echo "$(stamp) node: $(node --version 2>&1); the tool's sha256 $(sha256sum < "$NODE_TOOL" | cut -c1-16)"

dump(){ local k; for k in 1 2 3; do rm -f "${OUT:?}/${1:?}.xml"; A shell uiautomator dump /sdcard/231.xml >/dev/null 2>&1; A pull /sdcard/231.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/231.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
push_pic(){ A push "$HERE/fixtures/$1" "$PICS/$2" >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PICS/$2" >/dev/null 2>&1; sleep 2; }
photos(){ A shell run-as "$P" ls -A files/receipt_photos 2>/dev/null | tr -d '\r' | grep -E '\.jpg$'; }
photo_sha(){ A exec-out run-as "$P" cat "files/receipt_photos/$1" | sha256sum | cut -c1-64; }
snapshot(){ local f; f=$(photos | head -1); [ -n "$f" ] && echo "$f $(photo_sha "$f")" || echo "none none"; }
clear_exports(){ A shell run-as "$P" sh -c "'rm -f cache/export/*.piggybow'" >/dev/null 2>&1; }
backup_copy(){ # backup_copy <tag>: the file the app just made → $WORK/<tag>.piggybow; prints its size
  local name; name=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  [ -n "$name" ] || { echo 0; return 1; }
  A exec-out run-as "$P" cat "cache/export/$name" > "$WORK/$1.piggybow"
  wc -c < "$WORK/$1.piggybow" | tr -d ' '
}
to_downloads(){ # to_downloads <file>: it becomes the only backup in Downloads
  local name; name=piggybow-backup-$(date -u +%F).piggybow
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  A push "$1" "$DL/$name" >/dev/null && A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$name" >/dev/null 2>&1; sleep 1
}
header(){ # header <file>: "version= kdf= rounds= salt=<bytes> nonce=<bytes> keys=" from the plain JSON before the payload
  python3 - "$1" <<'PY'
import json, sys, base64
try:
    h = json.load(open(sys.argv[1], encoding="utf-8"))
    k = h.get("kdf", {}); c = h.get("cipher", {})
    def n(s):
        try: return len(base64.b64decode(s, validate=True))
        except Exception: return -1
    print("version=%s kdf=%s rounds=%s salt=%s nonce=%s keys=%s" % (h.get("version"), k.get("name"), k.get("iterations", "-"), n(k.get("salt", "")), n(c.get("nonce", "")), ",".join(sorted(h))))
except Exception as e:
    print("unread (%s)" % e)
PY
}
store_count(){ printf '%s\n' "$1" | awk -v s="$2" '$1 == s { print $2; f = 1 } END { if (!f) print 0 }'; }
journal_check(){ # journal_check <before tag> <after tag> <prefs before> <prefs after> <photo before> <photo after>: empty when the same
  local D W=""
  D=$(journal_diff "$1" "$2")
  [ -z "$D" ] || W="$W the journal differs: $(printf '%s' "$D" | tr '\n' ';' | cut -c1-500) (journal-$1.json, journal-$2.json);"
  printf '%s' "$3" | grep -q 'pig_name=Mochi' || W="$W the prefs not read before (no pig_name=Mochi);"
  [ "$4" = "$3" ] || W="$W the prefs before '${3//$'\n'/, }', after '${4//$'\n'/, }';"
  { [ "${5%% *}" != none ] && [ "$6" = "$5" ]; } || W="$W the photo before '$5', after '$6';"
  printf '%s' "$W"
}
seed(){ MF_NAME=150s-$1 mf flows/pb1/150s_home.yaml && MF_NAME=fj-$1 mf flows/pb1/fj_full.yaml -e NOTE=Round1 -e WANT=Kettle; }

push_pic receipt-test.jpg pb-receipt-test.jpg

# --- V1-8: the old build's v1 backup (8 characters), restored by the head
if [ -n "${UPGRADE_APK:-}" ]; then
  if seed v1; then
    S0=$(journal_all v1-before); PF0=$(prefs_travel); B0=$(snapshot)
    echo "$(stamp) V1-8 the old build's journal:"; printf '%s\n' "$S0" | sed 's/^/  /'
    if MF_NAME=231b-v1 mf flows/pb1/231b_backup.yaml -e PW=$PW8 -e TAG=v1 && SZ=$(backup_copy v1) && [ "$SZ" -gt 0 ]; then
      H=$(header "$WORK/v1.piggybow"); cp "$WORK/v1.piggybow" "$OUT/v1-master-pw8.piggybow"; echo "$(stamp) V1-8 the old build's file: $SZ bytes, $H"
      A shell input keyevent KEYCODE_BACK; sleep 2; clear_exports; to_downloads "$WORK/v1.piggybow"
      if upgrade_to_head && MF_NAME=137a-v1 mf flows/pb1/137a_relaunch.yaml && MF_NAME=231c-v1 mf flows/pb1/231c_restore.yaml -e PW=$PW8 -e NOTE=Round1 -e TAG=v1; then
        S1=$(journal_all v1-after); W=$(journal_check v1-before v1-after "$PF0" "$(prefs_travel)" "$B0" "$(snapshot)")
        printf '%s' "$H" | grep -q '^version=1 ' || W="$W the old build's file isn't v1 ($H);"
        if [ -z "$W" ]; then row V1-8 PASS "a v1 backup from the old build ($H), 8-character password, the head installed over it, Delete all my data, Restore with the 8 characters: the whole journal the same ($(printf '%s\n' "$S1" | awk '{ printf "%s %s, ", $1, $2 }')), the prefs and the photo the same"
        else row V1-8 FAIL "$W"; fi
      else row V1-8 FAIL "the update to the head, its first start (flow 137a), or the restore with 8 characters (flow 231c)"; fi
    else row V1-8 FAIL "the old build's backup with 8 characters (flow 231b)"; fi
  else row V1-8 FAIL "the seed on the old build (flows 150s / fj_full)"; fi
else
  row V1-8 INFO "no upgrade_from: the v1 restore not run here"
  seed v2 || { row V2-0 FAIL "the seed (flows 150s / fj_full)"; exit 1; }
fi
[ "${V_ONLY:-}" = V1-8 ] && exit 0   # group-231v: V1-8 alone
S0=$(journal_all v2-before); PF0=$(prefs_travel); B0=$(snapshot)
echo "$(stamp) the journal before the v2 backup:"; printf '%s\n' "$S0" | sed 's/^/  /'; echo "  the photo $B0"

# --- V2-4: 9 characters refused; the hint
clear_exports
if MF_NAME=231p-short mf flows/pb1/231p_backup_ready.yaml -e PW=$PW9; then
  dump v24-form; HINT=$(grep -c 'Longer is safer: a few words work well\.' "$OUT/v24-form.xml"); OLD=$(grep -c 'A few words together are easy to remember' "$OUT/v24-form.xml")
  BB=$(perl "$HERE/dump_in.pl" "$OUT/v24-form.xml" backup-go bounds 2>/dev/null)
  if printf '%s' "$BB" | grep -qE '^[0-9]+ [0-9]+ [0-9]+ [0-9]+$'; then
    set -- $BB; A shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); sleep 5
    dump v24-after; snap 231-V2-4
    SHARE=$(grep -ciE 'sharing 1 file' "$OUT/v24-after.xml"); ERR=$(grep -c 'Use at least 10 characters\.' "$OUT/v24-after.xml")
    MADE=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -c '\.piggybow$')
    echo "$(stamp) V2-4 the hint: new $HINT, old $OLD; after Back up with 9 characters: a share sheet $SHARE, 'Use at least 10 characters.' $ERR, files made $MADE"
    if [ "$HINT" -ge 1 ] && [ "$ERR" -ge 1 ] && [ "$SHARE" = 0 ] && [ "$MADE" = 0 ]; then row V2-4 PASS "9 characters refused: 'Use at least 10 characters.', no file made, no share sheet; the hint reads 'Longer is safer: a few words work well.' (shot 231-V2-4)"
    else row V2-4 FAIL "with 9 characters: the error shown $ERR, a share sheet $SHARE, files made $MADE; the new hint $HINT, the old hint $OLD (shot 231-V2-4)"; fi
    [ "$SHARE" -ge 1 ] && { A shell input keyevent KEYCODE_BACK; sleep 2; }
  else row V2-4 FAIL "no backup-go in the dump ($BB)"; fi
  A shell input keyevent KEYCODE_BACK; sleep 1
else row V2-4 FAIL "flow 231p (the backup form)"; fi
clear_exports

# --- V2-1 / V2-2 / V2-3
if MF_NAME=231b-v2 mf flows/pb1/231b_backup.yaml -e PW=$PW -e TAG=v2 && SZ=$(backup_copy v2) && [ "$SZ" -gt 0 ]; then
  A shell input keyevent KEYCODE_BACK; sleep 2; clear_exports
  H=$(header "$WORK/v2.piggybow"); echo "$(stamp) V2-1 the head's file: $SZ bytes, $H"
  if printf '%s' "$H" | grep -qE '^version=2 kdf=pbkdf2-hmac-sha256 rounds=600000 salt=16 nonce=12 keys=cipher,format,kdf,payload,version$'; then row V2-1 PASS "a new backup's header: $H ($SZ bytes)"
  else row V2-1 FAIL "a new backup's header: $H"; fi
  NO=$(BACKUP_PASSWORD=$PW node "$NODE_TOOL" open "$WORK/v2.piggybow" 2>&1); echo "$(stamp) V2-2 node open: ${NO//$'\n'/ | }"
  if printf '%s' "$NO" | grep -q '^parts: '; then
    W=""
    for k in entries goals categories repeats wants; do
      n=$(printf '%s' "$NO" | grep '^parts: ' | grep -oE "$k [0-9]+" | head -1 | cut -d' ' -f2); j=$(store_count "$S0" "$k")
      [ "$n" = "$j" ] || W="$W $k: Node $n, the journal $j;"
    done
    np=$(printf '%s' "$NO" | grep '^parts: ' | grep -oE 'photos [0-9]+' | cut -d' ' -f2); dp=$(photos | grep -c .)
    [ "$np" = "$dp" ] || W="$W photos: Node $np, the phone $dp;"
    [ "$(store_count "$S0" entries)" -gt 0 ] || W="$W no entries in the journal (nothing compared);"
    if [ -z "$W" ]; then row V2-2 PASS "Android → Node: the Node tool (OpenSSL) opened the app's file: $(printf '%s' "$NO" | grep '^parts: '), the journal's counts"
    else row V2-2 FAIL "Android → Node: the counts differ:$W"; fi
  else row V2-2 FAIL "Android → Node: the Node tool didn't open the app's file: ${NO//$'\n'/ | }"; fi
  NODEF="$WORK/node-$(date -u +%H%M%S).piggybow"
  NR=$(BACKUP_PASSWORD=$PW BACKUP_PASSWORD_OUT=$PW9 node "$NODE_TOOL" reseal "$WORK/v2.piggybow" "$NODEF" 2>&1); echo "$(stamp) V2-3 node reseal: ${NR//$'\n'/ | }"
  if [ -s "$NODEF" ] && printf '%s' "$NR" | grep -q '^sealed '; then
    HN=$(header "$NODEF"); echo "$(stamp) V2-3 the Node file: $HN"
    cp "$NODEF" "$OUT/v2-node-sealed-pw9.piggybow"
    to_downloads "$NODEF"
    if MF_NAME=231c-v2 mf flows/pb1/231c_restore.yaml -e PW=$PW9 -e NOTE=Round1 -e TAG=v2; then
      S1=$(journal_all v2-after); W=$(journal_check v2-before v2-after "$PF0" "$(prefs_travel)" "$B0" "$(snapshot)")
      if [ -z "$W" ]; then row V2-3 PASS "Node → Android: the file resealed by Node ($HN) under a 9-character password, restored after Delete all my data: the whole journal the same ($(printf '%s\n' "$S1" | awk '{ printf "%s %s, ", $1, $2 }')), the prefs and the photo the same"
      else row V2-3 FAIL "Node → Android:$W"; fi
    else row V2-3 FAIL "Node → Android: the restore of the Node file with 9 characters (flow 231c)"; fi
  else row V2-3 FAIL "Node → Android: nothing to restore, Node didn't reseal: ${NR//$'\n'/ | }"; fi
else row V2-1 FAIL "the backup (flow 231b)"; row V2-2 FAIL "no file"; row V2-3 FAIL "no file"; fi
