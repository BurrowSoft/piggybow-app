#!/usr/bin/env bash
# Backup v2 on a release build (0.3.1's release pass, part B; group-231's
# V2-4/V2-1/V2-2 without run-as): the app's files are read as root on a
# release build (run.sh roots adbd on google_apis images), with run-as on a
# debug one, as pr87 does. Zone UTC.
#   RV-4 a new backup with a 9-character password is refused ("Use at least
#        10 characters."): no share sheet, no file in cache/export
#   RV-1 a new backup's header: version 2, pbkdf2-hmac-sha256, 600000 rounds,
#        salt 16, nonce 12 (its sha256 in the row)
#   RV-2 C-B1(b): the Node tool (backup_v2_node.mjs, OpenSSL) opens the
#        release build's own file; its parts match the seed (fj_full: entries
#        2, goals 1, categories 1 with Plus and 0 without, repeats 1, wants 1)
#        and the phone's photos
# Control: master before #231 (a v1 build): RV-4 red (9 characters take,
# the minimum there is 8), RV-1 red (version 1), RV-2 red (Node can't open v1).
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:?}/group-231r; mkdir -p "$WORK"
PICS=/sdcard/Pictures
PW9=abcdefghi; PW=correct-horse-battery
NODE_TOOL="$HERE/backup_v2_node.mjs"
# fj_full adds its own category only with Plus (categories-add shows only then):
# a plus kind seeds 1, every other kind (prod-release, the store build, no Plus) 0.
case "${KIND:-}" in plus-*) CATS=1;; *) CATS=0;; esac
SEED="entries 2, goals 1, categories $CATS, repeats 1, wants 1"
cleanup(){ RC=$?
  A shell rm -f "$PICS/pb-receipt-test.jpg" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 3   # RV-4, RV-1, RV-2
}
trap cleanup EXIT
if [ "$(A shell id -u | tr -d '\r')" = 0 ]; then
  appsh(){ A shell "cd /data/data/$P && $*"; }; appcat(){ A exec-out cat "/data/data/$P/$1"; }; HOW=root
else
  appsh(){ A shell run-as "$P" "$@"; }; appcat(){ A exec-out run-as "$P" cat "$1"; }; HOW=run-as
fi
install_verify || exit $?
echo "$(stamp) the app's files read as $HOW; node: $(node --version 2>&1); the tool's sha256 $(sha256sum < "$NODE_TOOL" | cut -c1-16)"

dump(){ local k; for k in 1 2 3; do rm -f "${OUT:?}/${1:?}.xml"; A shell uiautomator dump /sdcard/231r.xml >/dev/null 2>&1; A pull /sdcard/231r.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/231r.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
exports(){ appsh ls cache/export 2>/dev/null | tr -d '\r' | grep -E '\.piggybow$'; }
clear_exports(){ if [ "$HOW" = root ]; then appsh "rm -f cache/export/*.piggybow"; else A shell run-as "$P" sh -c "'rm -f cache/export/*.piggybow'"; fi >/dev/null 2>&1; }   # run-as: the glob in the app's sh (Reviewer's nit)
header(){ # the same reader as group-231's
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

A push "$HERE/fixtures/receipt-test.jpg" "$PICS/pb-receipt-test.jpg" >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PICS/pb-receipt-test.jpg" >/dev/null 2>&1; sleep 2
MF_NAME=150s-rv mf flows/pb1/150s_home.yaml && MF_NAME=fj-rv mf flows/pb1/fj_full.yaml -e NOTE=Round1 -e WANT=Kettle || { row RV-0 FAIL "the seed (flows 150s / fj_full)"; exit 1; }
PH=$(appsh ls -A files/receipt_photos 2>/dev/null | tr -d '\r' | grep -c '\.jpg$')
echo "$(stamp) the seed: $SEED (kind ${KIND:-unset}: an own category only with Plus); photos on the phone $PH"

# --- RV-4
clear_exports
if MF_NAME=231p-rv4 mf flows/pb1/231p_backup_ready.yaml -e PW=$PW9; then
  dump rv4-form; BB=$(perl "$HERE/dump_in.pl" "$OUT/rv4-form.xml" backup-go bounds 2>/dev/null)
  if printf '%s' "$BB" | grep -qE '^[0-9]+ [0-9]+ [0-9]+ [0-9]+$'; then
    set -- $BB; A shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); sleep 5
    dump rv4-after; snap 231r-RV-4
    SHARE=$(grep -ciE 'sharing 1 file' "$OUT/rv4-after.xml"); ERR=$(grep -c 'Use at least 10 characters\.' "$OUT/rv4-after.xml"); MADE=$(exports | grep -c .)
    echo "$(stamp) RV-4 after Back up with 9 characters: a share sheet $SHARE, 'Use at least 10 characters.' $ERR, files made $MADE"
    if [ "$ERR" -ge 1 ] && [ "$SHARE" = 0 ] && [ "$MADE" = 0 ]; then row RV-4 PASS "9 characters refused on the release build: 'Use at least 10 characters.', no share sheet, no file (read as $HOW; shot 231r-RV-4)"
    else row RV-4 FAIL "with 9 characters: the error $ERR, a share sheet $SHARE, files made $MADE (read as $HOW; shot 231r-RV-4)"; fi
    [ "$SHARE" -ge 1 ] && { A shell input keyevent KEYCODE_BACK; sleep 2; }
  else row RV-4 FAIL "no backup-go in the dump ($BB)"; fi
  A shell input keyevent KEYCODE_BACK; sleep 1
else row RV-4 FAIL "flow 231p (the backup form)"; fi
clear_exports

# --- RV-1, RV-2
if MF_NAME=231b-rv mf flows/pb1/231b_backup.yaml -e PW=$PW -e TAG=rv; then
  NAME=$(exports | head -1)
  if [ -n "$NAME" ]; then
    appcat "cache/export/$NAME" > "$WORK/rv.piggybow"; SZ=$(wc -c < "$WORK/rv.piggybow" | tr -d ' '); SH=$(sha256sum < "$WORK/rv.piggybow" | cut -c1-64)
    cp "$WORK/rv.piggybow" "$OUT/rv-release-own.piggybow"
    A shell input keyevent KEYCODE_BACK; sleep 2; clear_exports
    H=$(header "$WORK/rv.piggybow"); echo "$(stamp) RV-1 the release build's file: $SZ bytes, sha256 $SH, $H"
    if printf '%s' "$H" | grep -qE '^version=2 kdf=pbkdf2-hmac-sha256 rounds=600000 salt=16 nonce=12 keys=cipher,format,kdf,payload,version$'; then row RV-1 PASS "a new backup's header on the release build: $H ($SZ bytes, sha256 $SH)"
    else row RV-1 FAIL "a new backup's header on the release build: $H (sha256 $SH)"; fi
    NO=$(BACKUP_PASSWORD=$PW node "$NODE_TOOL" open "$WORK/rv.piggybow" 2>&1); echo "$(stamp) RV-2 node open: ${NO//$'\n'/ | }"
    if printf '%s' "$NO" | grep -q '^parts: '; then
      PARTS=$(printf '%s' "$NO" | grep '^parts: ' | head -1); W=""
      for kv in "entries 2" "goals 1" "categories $CATS" "repeats 1" "wants 1" "photos $PH"; do
        k=${kv% *}; want=${kv#* }; n=$(printf '%s' "$PARTS" | grep -oE "$k [0-9]+" | head -1 | cut -d' ' -f2)
        [ "$n" = "$want" ] || W="$W $k: Node '${n:-none}', expected $want;"
      done
      [ "$PH" -ge 1 ] || W="$W no photo on the phone (nothing compared);"
      if [ -z "$W" ]; then row RV-2 PASS "C-B1(b): the Node tool opened the release build's own file (sha256 $SH): $PARTS, the seed's counts"
      else row RV-2 FAIL "C-B1(b): the Node tool opened it, the counts differ:$W ($PARTS)"; fi
    else row RV-2 FAIL "C-B1(b): the Node tool didn't open the release build's file (sha256 $SH): ${NO//$'\n'/ | }"; fi
  else row RV-1 FAIL "no file in cache/export while the share sheet was open (read as $HOW)"; row RV-2 FAIL "no file"; fi
else row RV-1 FAIL "the backup (flow 231b)"; row RV-2 FAIL "no file"; fi
