#!/usr/bin/env bash
# #271 (F-WIPE-PROGRESS: "Deleting everything…" over the app while Delete
# everything runs, once it has taken 300 ms). kind=tips-mock, upgrade_from =
# a master sha before #271 (WP-0's control, built in the same job as
# tips-mock), zone UTC, en unless a row sets the app's language.
#
# The slow wipe: the wipe's first step turns pig tips off and waits for the
# anonymous id's server delete (pig-tip/forget, a 15 s timeout). Tips are on
# (flow 94b) before each wipe and THIS RUNNER'S MOCK (tips_mock.py on
# 10.0.2.2:8787, its local /__mock/forget switch) holds that answer 10 s, as
# a slow network would. The hold exists only in the mock: never against a
# real tips server, and these rows refuse any kind but tips-mock.
# Through each wipe the script dumps the screen back to back from the
# confirm's tap until onboarding, and times tap → onboarding: every row
# wants ≥ 9 s, so "no card" is read through a real 10 s wipe.
#   WP-0  master's APK: Me → Delete everything → confirm: no *-deleting card
#         in any dump, Me (me-delete) in every dump before onboarding; the
#         duration recorded. Anything else: STOP.
#   WP-1  the head: me-delete-deleting reading "Deleting everything…" from
#         the second dump at the latest; Back and a tap on Delete
#         everything's place while it's up: the card stays (every dump until
#         onboarding), and no confirm comes back on onboarding
#   WP-2  #260 PC-4's setup (finger 1, the PIN damaged) → Change PIN →
#         Forgot PIN → Erase → confirm: lock-erase-deleting, the same checks
#         (Back and a tap high on the page), no lock screen in any dump
#   WP-3  the lock screen's Forgot PIN → Erase → confirm: no *-deleting card
#         in any dump, the lock screen in every dump before onboarding (as
#         before #271)
#   WP-4  tips on in en, then the app in de-DE, then in fr-FR (a wipe each):
#         the card reads "Alles wird gelöscht…" / "Suppression de toutes les
#         données…"
. "$(dirname "$0")/lib.sh"
. "$(dirname "$0")/fp_lib.sh"
guard_emulator
[ "${KIND:-}" = tips-mock ] || { echo "STOP: kind '${KIND:-?}': these rows need kind=tips-mock (the mock tips server), never a real one"; exit 1; }
HERE=$(dirname "$0")
LOG="$OUT/tips-mock.jsonl"
CTL=http://127.0.0.1:8787
python3 "$HERE/tips_mock.py" 8787 "$LOG" "$HERE/pig-tip-request.json" &
MOCK=$!
cleanup(){ RC=$?
  kill "$MOCK" 2>/dev/null
  A shell rm -f /data/local/tmp/pc-fss.xml >/dev/null 2>&1
  echo "$(stamp) the mock's log: $(wc -l < "$LOG" 2>/dev/null) requests (kept as evidence: tips-mock.jsonl)"
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 5   # WP-0..WP-4
}
trap cleanup EXIT
DIN="perl $HERE/dump_in.pl"
FSS=shared_prefs/FlutterSecureStorage.xml
WORK=$T/group-wipeprogress; mkdir -p "$WORK"
REASON='Unlock Piggybow'
TIP="(Try one no-spend day|Look back at what felt worth it|Put a small amount toward your goal)"   # any of the mock's three (it rotates them per call: run 48248074619)
E=""

held(){ jq -s '[.[] | select(.path == "/functions/v1/pig-tip/forget" and (.held // 0) >= 10)] | length' "$LOG"; }
lang(){ A shell cmd locale set-app-locales "$P" --locales "$1" >/dev/null 2>&1; }

# tips_on <tag>: on Me (en), 94b: Yes → on, the written tip on Home; one more
# signup at the mock
tips_on(){ local s0 s1
  s0=$(jq -s '[.[] | select(.path == "/auth/v1/signup")] | length' "$LOG")
  MF_NAME="$1-tips" mf flows/pb1/94b_tips_yes.yaml -e "TIP=$TIP" || { E="$E tips didn't turn on (flow 94b);"; return 1; }
  s1=$(jq -s '[.[] | select(.path == "/auth/v1/signup")] | length' "$LOG")
  [ "$s1" -gt "$s0" ] || { E="$E no signup at the mock for tips;"; return 1; }
}

dumpx(){ rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/wp.xml >/dev/null 2>&1; A pull /sdcard/wp.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/wp.xml; grep -q "<node " "$OUT/$1.xml" 2>/dev/null; }
centre_of(){ local b; b=$($DIN "$OUT/$1.xml" "$2" bounds 2>/dev/null); case "$b" in [0-9]*) set -- $b; echo "$(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 ))" ;; *) return 1 ;; esac; }

# wipe_watch <tag> <confirm id> <card id|-> <want text|-> <poke: "x y"|->:
# taps the confirm (read from a dump), then dumps back to back until two
# dumps show onboarding (60 at most). With a card id: the first dump that
# shows it is answered with Back, then a tap at <poke>. Sets DUR (s, tap →
# the first onboarding dump), PRE (dumps before onboarding), CARD (of them
# with <card>), TEXT (card dumps with <want text>), ANYDEL (dumps with any
# *-deleting id), ME (pre dumps with me-delete), LOCK (pre dumps with
# lock-screen or lock-cover), GONE (pre dumps after the first card without
# it), ONBX (onboarding dumps with a card or a delete confirm). E on a failure
# to run.
wipe_watch(){ local tag=$1 cid=$2 card=$3 want=$4 poke=$5 xy n=0 onb=0 d ids t0 tend="" poked=""
  DUR=""; PRE=0; CARD=0; TEXT=0; ANYDEL=0; ME=0; LOCK=0; GONE=0; ONBX=0
  dumpx "$tag-confirm" || { E="$E no dump of the confirm;"; return 1; }
  xy=$(centre_of "$tag-confirm" "$cid") || { E="$E $cid not in dump $tag-confirm;"; return 1; }
  A shell screenrecord --time-limit 30 "/sdcard/$tag.mp4" >/dev/null 2>&1 & local REC=$!
  sleep 1
  t0=$(date +%s.%N); A shell input tap $xy; echo "$(stamp) $tag: $cid tapped at $xy"
  while [ $n -lt 60 ] && [ $onb -lt 2 ]; do
    n=$((n + 1)); d=$(printf '%s-wipe-%02d' "$tag" $n)
    dumpx "$d" || { echo "$(stamp) $d: no dump"; continue; }
    ids=$(grep -oE 'resource-id="(onb-start|lock-screen|lock-cover|me-delete|me-delete-confirm|lock-erase-confirm|[a-z-]+-deleting)"' "$OUT/$d.xml" | sed 's/resource-id=//' | tr -d '"' | sort -u | tr '\n' ' ')
    echo "$(stamp) $d: ${ids:-(none of the watched ids)}"
    case " $ids " in *"-deleting "*) ANYDEL=$((ANYDEL + 1)) ;; esac
    case " $ids " in
      *" onb-start "*) onb=$((onb + 1)); [ -n "$tend" ] || tend=$(date +%s.%N)
        case " $ids " in *"-deleting "*|*"-confirm "*) ONBX=$((ONBX + 1)) ;; esac ;;
      *) PRE=$((PRE + 1))
        case " $ids " in *" me-delete "*) ME=$((ME + 1)) ;; esac
        case " $ids " in *" lock-screen "*|*" lock-cover "*) LOCK=$((LOCK + 1)) ;; esac
        if [ "$card" != - ]; then
          if case " $ids " in *" $card "*) true ;; *) false ;; esac; then
            CARD=$((CARD + 1))
            [ "$want" = - ] || ! grep -qF "$want" "$OUT/$d.xml" || TEXT=$((TEXT + 1))
            if [ -z "$poked" ] && [ "$poke" != - ]; then
              A shell input keyevent 4; sleep 0.5; A shell input tap $poke; poked=yes
              echo "$(stamp) $d: the card up: Back, then a tap at $poke"
            fi
          elif [ $CARD -gt 0 ]; then GONE=$((GONE + 1)); fi
        fi ;;
    esac
  done
  wait $REC 2>/dev/null; sleep 2
  A pull "/sdcard/$tag.mp4" "$OUT/shots/$tag.mp4" >/dev/null 2>&1; A shell rm -f "/sdcard/$tag.mp4"
  [ -n "$tend" ] && DUR=$(awk -v a="$t0" -v b="$tend" 'BEGIN { printf "%.1f", b - a }')
  echo "$(stamp) $tag: DUR=${DUR:-none} PRE=$PRE CARD=$CARD TEXT=$TEXT ANYDEL=$ANYDEL ME=$ME LOCK=$LOCK GONE=$GONE ONBX=$ONBX poked=${poked:-no}"
  [ $onb -ge 1 ] || { E="$E no onboarding within $n dumps;"; return 1; }
}
long(){ awk -v d="${DUR:-0}" 'BEGIN { exit !(d >= 9) }'; }
# the checks a card row shares (WP-1, WP-2, WP-4): E gets each problem
card_ok(){ # card_ok <want text>
  long || E="$E the wipe took ${DUR:-?} s (< 9: the hold didn't stretch it);"
  [ $CARD -ge 2 ] || E="$E the card in $CARD dump(s) of $PRE;"
  [ $((PRE - CARD)) -le 1 ] || E="$E $((PRE - CARD)) dumps before onboarding without the card (one, before 300 ms, allowed);"
  [ $GONE = 0 ] || E="$E the card gone in $GONE dump(s) before onboarding;"
  [ $TEXT = $CARD ] || E="$E '$1' in $TEXT of $CARD card dumps;"
  [ $ONBX = 0 ] || E="$E a card or a confirm on onboarding ($ONBX dumps);"
}

# The #260 PC-4 setup, as group-pincorrupt.sh has it (key_names,
# damage_pin, in_by_finger, setup_lock: the same text).
key_names(){ grep -oE 'name="[^"]*"' "$1" | sed -E 's/^name="[^_]*_//; s/"$//' | tr '\n' ' '; }
damage_pin(){ local in="$WORK/$1-in.xml" out="$WORK/$1-out.xml" back="$WORK/$1-back.xml" r rc
  A shell am force-stop "$P" >/dev/null 2>&1; sleep 2
  A exec-out run-as "$P" cat "$FSS" > "$in" 2>/dev/null
  echo "$(stamp) $1: $FSS keys: $(key_names "$in")"
  r=$(perl -e '
    use Digest::SHA qw(sha256_hex);
    my ($i, $o) = @ARGV; local $/; open my $h, "<", $i or exit 2; my $x = <$h>; close $h;
    my ($pin) = $x =~ /name="[^"]*_app_lock\.pin_hash">([^<]+)</ or exit 3;
    my ($set) = $x =~ /name="[^"]*_app_lock\.settings">([^<]+)</ or exit 4;
    $pin ne $set or exit 5;
    $x =~ s/(name="[^"]*_app_lock\.pin_hash">)[^<]+</$1$set</ or exit 6;
    open my $w, ">", $o or exit 7; print $w $x; close $w;
    printf "pin_hash %s -> %s (settings%s)\n", substr(sha256_hex($pin),0,8), substr(sha256_hex($set),0,8), "";' "$in" "$out"); rc=$?
  case $rc in 0) ;; 3) E="$E no app_lock.pin_hash in $FSS;"; return 1 ;; 4) E="$E no app_lock.settings in $FSS;"; return 1 ;;
    *) E="$E the prefs copy couldn't be edited (perl exit $rc);"; return 1 ;; esac
  echo "$(stamp) $1: $r"
  A push "$out" /data/local/tmp/pc-fss.xml >/dev/null 2>&1; A shell chmod 644 /data/local/tmp/pc-fss.xml
  A shell run-as "$P" cp /data/local/tmp/pc-fss.xml "$FSS" 2>&1 | tr -d '\r' | sed "s/^/$(stamp) $1: cp: /"
  A exec-out run-as "$P" cat "$FSS" > "$back" 2>/dev/null
  if ! cmp -s "$out" "$back"; then
    echo "$(stamp) $1: cp didn't land; exec-in instead"
    A exec-in run-as "$P" sh -c "cat > $FSS" < "$out"
    A exec-out run-as "$P" cat "$FSS" > "$back" 2>/dev/null
  fi
  A shell run-as "$P" rm -f "$FSS.bak" >/dev/null 2>&1   # a .bak would be restored over it at the next load
  A shell rm -f /data/local/tmp/pc-fss.xml >/dev/null 2>&1
  cmp -s "$out" "$back" || { E="$E the edited prefs didn't read back byte-equal;"; return 1; }
  echo "$(stamp) $1: written and read back byte-equal: the PIN is damaged"
}
in_by_finger(){
  MF_NAME="$1-cold" mf flows/pb1/pc_cold_locked.yaml || { E="$E no lock screen on the cold start (flow pc_cold_locked);"; return 1; }
  fp_prompt_up "$1-prompt" "$REASON" || { E="$E no fingerprint prompt on the lock screen (dump $1-prompt);"; return 1; }
  fp_touch 1
  MF_NAME="$1-in" mf flows/pb1/pc_in.yaml || { E="$E finger 1 didn't open the app (flow pc_in);"; return 1; }
}
setup_lock(){
  MF_NAME="$1-setup" mf flows/pb1/lo8a_setup.yaml || { E="$E the lock's setup (flow lo8a_setup);"; return 1; }
  fp_prompt_up "$1-setup-prompt" "$REASON" || { E="$E no prompt after the setup (dump $1-setup-prompt);"; return 1; }
  fp_touch 1
  MF_NAME="$1-on" mf flows/pb1/pc_bio_on.yaml || { E="$E not back on App lock with both switches on (flow pc_bio_on);"; return 1; }
}

for i in $(seq 1 20); do curl -fsS "$CTL/__mock/log" >/dev/null 2>&1 && break; sleep 0.5; done
curl -fsS -X POST "$CTL/__mock/mode?m=tip" >/dev/null
curl -fsS -X POST "$CTL/__mock/forget?s=10" >/dev/null || { row WP-0 FAIL "the mock's hold couldn't be set: STOP"; exit 1; }
A shell svc power stayon true >/dev/null 2>&1
A shell settings put system screen_off_timeout 1800000 >/dev/null 2>&1

if [ -z "${UPGRADE_APK:-}" ]; then
  row WP-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's tips-mock APK (UPGRADE_APK)
lang en-US

# me_wipe <tag>: Me ready (its me-delete place read), the confirm, the watch
me_wipe(){ local tag=$1 card=$2 want=$3 poke=-
  MF_NAME="$tag-ready" mf flows/pb1/wp_me_ready.yaml || { E="$E Me → Delete everything (flow wp_me_ready);"; return 1; }
  if [ "$card" != - ]; then
    dumpx "$tag-ready" && poke=$(centre_of "$tag-ready" me-delete) || { E="$E me-delete's place not read (dump $tag-ready);"; return 1; }
  fi
  MF_NAME="$tag-confirm" mf flows/pb1/wp_me_confirm.yaml || { E="$E the confirm (flow wp_me_confirm);"; return 1; }
  wipe_watch "$tag" me-delete-confirm "$card" "$want" "$poke"
}

# WP-0
E=""; h0=$(held)
MF_NAME=wp0 mf flows/pb1/wp_fresh_me.yaml && tips_on wp0 && me_wipe wp0 - - || true
h1=$(held)
if [ -z "$E" ]; then
  long || E="$E the wipe took ${DUR:-?} s (< 9: the hold didn't stretch master's);"
  [ $ANYDEL = 0 ] || E="$E a *-deleting id in $ANYDEL dump(s) on master;"
  [ $PRE -ge 3 ] && [ $ME = $PRE ] || E="$E Me (me-delete) in $ME of $PRE dumps before onboarding;"
  [ $((h1 - h0)) -ge 1 ] || E="$E the mock held no forget;"
fi
if [ -z "$E" ]; then row WP-0 PASS "master's APK, tips on, the mock holding forget 10 s: Delete everything confirmed → onboarding after $DUR s; $PRE dumps before it, every one on Me (me-delete), none with a *-deleting id (wp0-wipe-NN, shots/wp0.mp4): the control sees no card through a real 10 s wipe"
else row WP-0 FAIL "control:$E STOP, no other row"; exit 1; fi

upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

# WP-1
E=""
MF_NAME=wp1 mf flows/pb1/wp_fresh_me.yaml && tips_on wp1 && me_wipe wp1 me-delete-deleting "Deleting everything…" && card_ok "Deleting everything…"
if [ -z "$E" ]; then row WP-1 PASS "the head: Delete everything confirmed → onboarding after $DUR s; me-delete-deleting with 'Deleting everything…' in $CARD of $PRE dumps before it; Back then a tap on Delete everything's place while it was up: the card stayed in every dump until onboarding, no confirm on onboarding (wp1-wipe-NN, shots/wp1.mp4)"
else row WP-1 FAIL "$E"; fi

# WP-4 (before the fingerprint: a plain Me wipe each)
E=""; W4=""
for L in de-DE:"Alles wird gelöscht…" fr-FR:"Suppression de toutes les données…"; do
  loc=${L%%:*}; want=${L#*:}; tag=wp4-${loc%%-*}
  lang en-US
  MF_NAME="$tag" mf flows/pb1/wp_fresh_me.yaml && tips_on "$tag" || { E="$E [$loc] setup;"; continue; }
  lang "$loc"
  MF_NAME="$tag-keep" mf flows/pb1/wp_keep_me.yaml || { E="$E [$loc] the cold start in $loc (flow wp_keep_me);"; continue; }
  e0=$E; me_wipe "$tag" me-delete-deleting "$want" && card_ok "$want"
  [ "$E" = "$e0" ] && W4="$W4 $loc: '$want' in $CARD of $PRE dumps, $DUR s;" || E="$E [$loc]"
done
lang en-US
if [ -z "$E" ]; then row WP-4 PASS "tips on in en, then the app's language:$W4 the card held to onboarding (wp4-de-wipe-NN, wp4-fr-wipe-NN)"
else row WP-4 FAIL "$E"; fi

# WP-3 (no finger enrolled yet: the lock screen opens no prompt)
E=""
if MF_NAME=wp3 mf flows/pb1/wp_fresh_me.yaml && tips_on wp3 && MF_NAME=wp3-lock mf flows/pb1/wp_set_lock.yaml \
   && MF_NAME=wp3-cold mf flows/pb1/pc_cold_locked.yaml && MF_NAME=wp3-forgot mf flows/pb1/wp_lock_forgot.yaml; then
  wipe_watch wp3 lock-erase-confirm - - - && {
    long || E="$E the wipe took ${DUR:-?} s (< 9);"
    [ $ANYDEL = 0 ] || E="$E a *-deleting id in $ANYDEL dump(s);"
    [ $PRE -ge 3 ] && [ $LOCK = $PRE ] || E="$E the lock screen in $LOCK of $PRE dumps before onboarding;"
  }
else E="$E up to the lock screen's confirm (flows wp_fresh_me, 94b, wp_set_lock, pc_cold_locked, wp_lock_forgot);"; fi
if [ -z "$E" ]; then row WP-3 PASS "the lock screen's Forgot PIN → Erase → confirmed → onboarding after $DUR s; the lock screen in all $PRE dumps before it, no *-deleting id in any (wp3-wipe-NN, shots/wp3.mp4): as before #271"
else row WP-3 FAIL "$E"; fi

# WP-2 (#260 PC-4's setup)
E=""
if ! fp_enroll; then E="$E finger 1 not enrolled on the emulator (fp-NN dumps);"
else
  setup_lock wp2 && MF_NAME=wp2-me mf flows/pb1/wp_from_app_lock_to_me.yaml && tips_on wp2 \
    && damage_pin wp2 && in_by_finger wp2 && { MF_NAME=wp2 mf flows/pb1/pc4_erase_open.yaml || E="$E up to the confirm (flow pc4_erase_open);"; }
  if [ -z "$E" ]; then
    S=$(A shell wm size | tr -d '\r' | grep -oE "[0-9]+x[0-9]+" | tail -1); W=${S%x*}; H=${S#*x}
    wipe_watch wp2 lock-erase-confirm lock-erase-deleting "Deleting everything…" "$((W / 2)) $((H / 6))" && card_ok "Deleting everything…"
    [ $LOCK = 0 ] || E="$E a lock screen in $LOCK dump(s);"
  fi
fi
if [ -z "$E" ]; then row WP-2 PASS "the PIN damaged, in by finger 1; Change PIN → Forgot PIN → Erase → confirmed → onboarding after $DUR s; lock-erase-deleting with 'Deleting everything…' in $CARD of $PRE dumps; Back then a tap at the top sixth, mid-width: the card stayed to onboarding; no lock screen in any dump (wp2-wipe-NN, shots/wp2.mp4)"
else row WP-2 FAIL "$E"; fi
