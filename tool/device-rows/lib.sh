# Piggybow device-row helpers for the CI emulator. Source from a prN.sh.
#
# - Emulator only: the guard refuses any serial that isn't an emulator, and
#   any device that doesn't report itself as one.
# - Every adb call names the device: A …  (adb -s "$SERIAL" …). Never a bare adb.
# - No server and no fixtures to delete: flows start from clearState or a
#   launch-argument fixture (test builds only).
# - Rows print "ROW <id> PASS|FAIL: <evidence>". The tester reads the log
#   and looks at every screenshot that decides a row; the exit code is not
#   the verdict.
#
# env: APK (the APK under test, built by the SAME job from HEAD_SHA:
#      public artifacts hold no installable builds, decision 31 amended),
#      HEAD_SHA (the commit built and tested; required, so every row names it),
#      WANT (an expected APK sha256; optional), OUT (log, screenshots, maestro
#      output), SERIAL (default emulator-5554), APP_ID (default
#      com.burrowsoft.piggybow.staging), FLOWS (the .maestro folder; default
#      ../../.maestro from here)
set -u
[ -n "${HEAD_SHA:-}" ] || { echo "HEAD_SHA missing: the rows must name the commit they test"; exit 2; }
SERIAL=${SERIAL:-emulator-5554}
P=${APP_ID:-com.burrowsoft.piggybow.staging}
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
FLOWS=${FLOWS:-$HERE/../../.maestro}
T=${RUNNER_TEMP:-/tmp}
mkdir -p "$OUT/shots" "$OUT/maestro"
# Only the outermost script opens log.txt: a child (a group's `bash x.sh`)
# writes to its parent's output, which is already in it. Opened again, each
# child truncated the file and the parent's tee wrote over it (#137's group
# run kept only its last child's rows, twice).
if [ -z "${ROWS_LOG_OPEN:-}" ]; then
  export ROWS_LOG_OPEN=1
  exec > >(tee "$OUT/log.txt") 2>&1
fi

A(){ adb -s "$SERIAL" "$@"; }
stamp(){ date -u +%T; }
snap(){ A exec-out screencap -p > "$OUT/shots/$1.png"; echo "$(stamp) shot $1.png"; }

PASSES=0; FAILS=0
row(){ # row <id> PASS|FAIL|INFO <evidence>   (INFO: recorded, not counted)
  echo "$(stamp) ROW $1 $2: $3"
  case "$2" in PASS) PASSES=$((PASSES + 1)) ;; INFO) ;; *) FAILS=$((FAILS + 1)) ;; esac
}

# The run's exit status follows the rows: call it last in the script's EXIT
# trap. Any failed row makes the run fail, so a green run never hides a ❌;
# the workflow uploads the evidence either way. With no failed row, a
# script's own exit code (an early STOP) is kept.
rows_exit(){ [ "$FAILS" -eq 0 ] || exit 1; }

# Refuse anything that isn't an emulator (a real phone may be attached to a
# machine that runs this by mistake).
guard_emulator(){
  local q
  case "$SERIAL" in emulator-*) ;; *) echo "REFUSING: '$SERIAL' is not an emulator serial"; exit 9 ;; esac
  q=$(A shell getprop ro.kernel.qemu 2>/dev/null | tr -d '\r')
  [ "$q" = 1 ] || q=$(A shell getprop ro.boot.qemu 2>/dev/null | tr -d '\r')
  [ "$q" = 1 ] || { echo "REFUSING: $SERIAL does not report an emulator"; exit 9; }
  echo "$(stamp) emulator $SERIAL, Android $(A shell getprop ro.build.version.release | tr -d '\r') (API $(A shell getprop ro.build.version.sdk | tr -d '\r'))"
}

# One Maestro flow, with its own output folder. Returns Maestro's exit code.
# Decision 45: Maestro's logs/ (the whole device logcat) stays in the evidence
# only when the flow fails; on a pass it's deleted.
mf(){ # mf <path under .maestro> [extra maestro args…]   (MF_NAME=… names the output folder when one flow runs twice)
  local f=$1; shift
  local name; name=${MF_NAME:-$(basename "$f" .yaml)}
  echo "$(stamp) flow $f"
  if maestro --device "$SERIAL" test -e APP_ID="$P" --test-output-dir "$OUT/maestro/$name" "$@" "$FLOWS/$f"; then
    find "$OUT/maestro/$name" -type d -name logs -prune -exec rm -rf {} + 2>/dev/null
    return 0
  else
    echo "$(stamp) flow $f FAILED: its logs/ are kept in the evidence"
    return 1
  fi
}

# The APK: built from HEAD_SHA in this job; its sha256 logged (and checked
# against WANT when given); then the installed base.apk byte-equal to it.
# Any mismatch stops the run before a row.
install_verify(){
  local S IS B
  # upgrade_from (the workflow): the older APK goes on first; the rows call
  # upgrade_to_head for the update in place
  if [ -n "${UPGRADE_APK:-}" ]; then
    [ -f "$UPGRADE_APK" ] || { echo "UPGRADE_APK missing: $UPGRADE_APK"; return 2; }
    S=$(sha256sum < "$UPGRADE_APK" | cut -c1-64)
    echo "upgrade_from: the old APK sha256 $S (built in this job); the head's APK sha256 $(sha256sum < "$APK" | cut -c1-64)"
    A uninstall "$P" >/dev/null 2>&1
    echo "the old APK | install: $(A install "$UPGRADE_APK" | tail -1)"
    B=$(A shell pm path "$P" | head -1 | cut -d: -f2 | tr -d '\r')
    A pull "$B" "$T/installed.apk" >/dev/null 2>&1
    IS=$(sha256sum < "$T/installed.apk" | cut -c1-64); rm -f "$T/installed.apk"
    if [ "$IS" = "$S" ]; then echo "INSTALLED = the old APK ($IS)"; return 0; else echo "INSTALLED $IS DIFFERS from the old APK: STOP"; return 8; fi
  fi
  [ -f "$APK" ] || { echo "APK missing: $APK"; return 2; }
  S=$(sha256sum < "$APK" | cut -c1-64)
  echo "head $HEAD_SHA | APK sha256 $S (built in this job)"
  if [ -n "${WANT:-}" ] && [ "$S" != "$WANT" ]; then echo "APK sha $S != posted $WANT: STOP"; return 8; fi
  A uninstall "$P" >/dev/null 2>&1
  echo "APK $S | install: $(A install "$APK" | tail -1)"
  B=$(A shell pm path "$P" | head -1 | cut -d: -f2 | tr -d '\r')
  A pull "$B" "$T/installed.apk" >/dev/null 2>&1
  IS=$(sha256sum < "$T/installed.apk" | cut -c1-64); rm -f "$T/installed.apk"
  if [ "$IS" = "$S" ]; then echo "INSTALLED = APK ($IS)"; else echo "INSTALLED $IS DIFFERS: STOP"; return 8; fi
}

# The app's uid.
app_uid(){ A shell dumpsys package "$P" | grep -m1 -oE 'userId=[0-9]+' | cut -d= -f2; }

# Sum of rb + tb over netstats' UID-stats buckets whose ident line names uid
# $1. Prints nothing if netstats can't be read at all, so callers fail closed.
uid_bytes(){
  A shell dumpsys netstats detail 2>/dev/null | tr -d '\r' | awk -v u="uid=$1" '
    /ident=/ { mine = (index($0, " " u " ") > 0 || $0 ~ (" " u "$")); seen = 1 }
    mine && /rb=/ { for (i = 1; i <= NF; i++) { if ($i ~ /^rb=/) s += substr($i, 4); if ($i ~ /^tb=/) s += substr($i, 4) } }
    END { if (seen) print s + 0 }'
}
# A positive control for the parser: the bytes of all uids together (the
# emulator's own services use the network). 0 or empty = the parser is blind.
all_bytes(){
  A shell dumpsys netstats detail 2>/dev/null | tr -d '\r' | awk '
    /rb=/ { for (i = 1; i <= NF; i++) { if ($i ~ /^rb=/) s += substr($i, 4); if ($i ~ /^tb=/) s += substr($i, 4) } }
    END { print s + 0 }'
}

# The app's private files, as a sorted list (debuggable builds only).
app_files(){ A shell run-as "$P" find . -type f 2>/dev/null | tr -d '\r' | sort; }

# replace_with <apk> <label>: `install -r` over what's installed (an update in
# place: the data and the uid kept); 0 when installed = that APK and the uid
# didn't change
# the app's uid (`dumpsys package` says appId= on Android 14, not userId=:
# run 46852178227 read nothing)
uid_of(){ A shell pm list packages -U "$P" 2>/dev/null | tr -d '\r' | grep -E "^package:$P " | grep -oE 'uid:[0-9]+' | head -1; }
replace_with(){
  local f=$1 label=$2 S IS B U0 U1
  [ -f "$f" ] || { echo "$label missing: $f"; return 2; }
  S=$(sha256sum < "$f" | cut -c1-64)
  U0=$(uid_of)
  echo "$(stamp) $label | install -r: $(A install -r "$f" | tail -1)"
  B=$(A shell pm path "$P" | head -1 | cut -d: -f2 | tr -d '\r')
  A pull "$B" "$T/installed.apk" >/dev/null 2>&1
  IS=$(sha256sum < "$T/installed.apk" | cut -c1-64); rm -f "$T/installed.apk"
  U1=$(uid_of)
  echo "$(stamp) $label: installed $IS (want $S); $U0 -> $U1"
  [ "$IS" = "$S" ] && [ -n "$U0" ] && [ "$U0" = "$U1" ]
}
upgrade_to_head(){ replace_with "$APK" "the head's APK"; }

# Backup rows (UX's rule after F-BK-1, 2 Dec: a backup row builds a journal
# with every kind the schema carries and checks each one after restore).
# journal_all <tag>: the whole journal (debuggable builds: run-as): every
# store's live records (sembast, one JSON record per line, the last per key
# wins), less the settings that stay on the phone; written to
# $OUT/journal-<tag>.json and summed per store ("store count hash") on stdout.
journal_all(){
  rm -f "$OUT/journal-$1.json"   # never a stale file under this name (journal_diff then says "not read")
  A exec-out run-as "$P" cat files/journal.db > "$T/journal-$1.db" 2>/dev/null
  [ -s "$T/journal-$1.db" ] || { echo "no journal file"; return 1; }
  python3 - "$T/journal-$1.db" "$OUT/journal-$1.json" <<'PY'
import json, sys, hashlib
STAYS = {"format", "yesterday_feel_hidden", "year_review_hidden"}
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
stores = {}
for (store, key), v in live.items():
    if store == "settings" and json.loads(key) in STAYS:
        continue
    stores.setdefault(store, {})[str(json.loads(key))] = v
json.dump(stores, open(sys.argv[2], "w", encoding="utf-8"), indent=1, sort_keys=True)
for s in sorted(stores):
    print("%s %d %s" % (s, len(stores[s]), hashlib.sha256(json.dumps(stores[s], sort_keys=True).encode()).hexdigest()[:12]))
PY
}
# journal_diff <tagA> <tagB>: what differs between two journal_all dumps,
# record by record ("store/key: missing after | new after | changed");
# nothing printed when they're the same
journal_diff(){ # prints each difference; never empty unless both journals were read and match (no pass by not looking)
  python3 - "$OUT/journal-$1.json" "$OUT/journal-$2.json" <<'PY'
import json, sys, os
for p in sys.argv[1:3]:
    if not os.path.isfile(p):
        print("the journal not read: %s" % os.path.basename(p)); sys.exit(0)
try:
    a = json.load(open(sys.argv[1], encoding="utf-8")); b = json.load(open(sys.argv[2], encoding="utf-8"))
except Exception as e:
    print("the journal not read: %s" % e); sys.exit(0)
if not isinstance(a, dict) or not isinstance(b, dict) or not a or not b:
    print("an empty journal read (before %d stores, after %d)" % (len(a or {}), len(b or {}))); sys.exit(0)
for s in sorted(set(a) | set(b)):
    ra, rb = a.get(s, {}), b.get(s, {})
    for k in sorted(set(ra) | set(rb)):
        if k not in rb:
            print("%s/%s: missing after" % (s, k))
        elif k not in ra:
            print("%s/%s: new after" % (s, k))
        elif ra[k] != rb[k]:
            print("%s/%s: changed" % (s, k))
PY
}
# prefs_travel: the device prefs a backup carries (language, appearance,
# theme, the pig's name, the outfit), as sorted "key=value" lines
prefs_travel(){ A shell run-as "$P" cat shared_prefs/FlutterSharedPreferences.xml 2>/dev/null | tr -d '\r' | grep -oE 'name="flutter\.device\.(language|appearance|palette|pig_name|outfit)">[^<]*' | sed -E 's/name="flutter\.device\.([a-z_]+)">/\1=/' | sort; }

# rows_exit_want <n> (an EXIT trap's last call, with the trap's entry status in RC): a fail → 1; fewer than <n> PASS/FAIL
# rows written (an early exit, a failed install) → the entry status, or 1 if that was 0; else 0, whatever the last
# command returned (F-RV-1: a bare `exit 0` turned a row-less early exit into a pass)
rows_exit_want(){
  rows_exit
  local got=$((PASSES + FAILS))
  if [ "$got" -lt "$1" ]; then echo "$(stamp) only $got of $1 rows written: not a pass"; [ "${RC:-1}" = 0 ] && exit 1; exit "${RC:-1}"; fi
  exit 0
}
