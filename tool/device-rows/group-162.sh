#!/usr/bin/env bash
# #162 (Me → Language: the app's language chosen in the app), kind=debug
# (staging, run-as), zone UTC; the emulator in en-US. Setup: a first spend of
# 5 in Food and the reminder on. The reminder's language is read without the
# shade: its channel's name in `dumpsys notification` and the scheduled
# notification the plugin keeps in the app's shared_prefs ("Daily reminder" /
# "Tägliche Erinnerung").
#   LP-0  the control, in English: the Me tab, $5.00, the month in English,
#         the reminder's channel "Daily reminder"
#   LP-1  Me → Language → Deutsch: at once, the same process (no restart); the
#         Me tab "Ich", the money still $5.00 (the phone's format), the month
#         in German
#   LP-3  the reminder follows: the channel and the scheduled notification
#         in German
#   LP-2  → Phone's language: English again at once, the same process; the
#         reminder back in English
#   LP-4  Deutsch, then Delete everything: Welcome in English, and Me's
#         Language reads Phone's language
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

app_pid(){ A shell pidof "$P" 2>/dev/null | tr -d '\r'; }
chan(){ A shell dumpsys notification --noredact 2>/dev/null | tr -d '\r' | grep -m1 "mId='daily_reminder'" | grep -oE "mName=[^,]*" ; }
stored(){ # what the app's shared_prefs hold of the reminder's two channel names
  local f out=""
  for f in $(A shell run-as "$P" ls shared_prefs 2>/dev/null | tr -d '\r'); do
    out="$out$(A shell run-as "$P" cat "shared_prefs/$f" 2>/dev/null | tr -d '\r' | grep -oE 'Tägliche Erinnerung|Daily reminder' | sort -u | tr '\n' ' ')"
  done
  echo "${out:-none}"
}
M=$(A shell date +%m | tr -d '\r'); M=$((10#$M))
EN=(January February March April May June July August September October November December)
DE=(Januar Februar März April Mai Juni Juli August September Oktober November Dezember)
MEN=${EN[$((M - 1))]}; MDE=${DE[$((M - 1))]}
echo "$(stamp) the device's month: $M ($MEN / $MDE)"

if ! mf flows/pb1/162s_setup.yaml; then row LP-0 FAIL "the setup (a first spend, the reminder on)"; exit 1; fi
sleep 2
C0=$(chan); S0=$(stored); echo "$(stamp) LP-0 the reminder: channel '$C0', shared_prefs: $S0"

# LP-0
if MF_NAME=162t-en mf flows/pb1/162t_check.yaml -e TAG=en -e TABME=".*Me.*" -e MONTH="$MEN" \
   && [ "$C0" = "mName=Daily reminder" ]; then
  row LP-0 PASS "the control, in English: the Me tab, \$5.00 on Timeline, Summary's month '$MEN', the reminder's channel 'Daily reminder' (shared_prefs: $S0)"
else
  row LP-0 FAIL "the English control: the flow or the channel ('$C0'; shared_prefs: $S0)"
fi

# LP-1, LP-3
P1=$(app_pid)
if mf flows/pb1/162c_choose.yaml -e CODE=de; then
  sleep 2; P2=$(app_pid); C1=$(chan); S1=$(stored)
  echo "$(stamp) LP-1 pid before $P1, after $P2; the reminder: channel '$C1', shared_prefs: $S1"
  if [ -n "$P1" ] && [ "$P1" = "$P2" ] && MF_NAME=162t-de mf flows/pb1/162t_check.yaml -e TAG=de -e TABME=".*Ich.*" -e MONTH="$MDE"; then
    row LP-1 PASS "Me → Language → Deutsch: at once in the same process (pid $P1): the Me tab 'Ich', \$5.00 still in the phone's format, Summary's month '$MDE' (shots 162-de-*)"
  else
    row LP-1 FAIL "Deutsch: pid $P1 → '$P2', or the German checks failed (flow 162t-de's log)"
  fi
  case "$C1|$S1" in
    "mName=Tägliche Erinnerung|"*Tägliche*) row LP-3 PASS "the reminder follows: its channel 'Tägliche Erinnerung', the scheduled notification kept in German ($S1)" ;;
    *) row LP-3 FAIL "the reminder after Deutsch: channel '$C1', shared_prefs: $S1" ;;
  esac
else
  row LP-1 FAIL "flow 162c with Deutsch (the step is in its log)"
  row LP-3 FAIL "not reached"
fi

# LP-2
P3=$(app_pid)
if MF_NAME=162c-phone mf flows/pb1/162c_choose.yaml -e CODE=phone; then
  sleep 2; P4=$(app_pid); C2=$(chan); S2=$(stored)
  echo "$(stamp) LP-2 pid before $P3, after $P4; the reminder: channel '$C2', shared_prefs: $S2"
  if [ -n "$P3" ] && [ "$P3" = "$P4" ] && MF_NAME=162t-en-2 mf flows/pb1/162t_check.yaml -e TAG=en-again -e TABME=".*Me.*" -e MONTH="$MEN" \
     && [ "$C2" = "mName=Daily reminder" ]; then
    row LP-2 PASS "→ Phone's language: English again at once (pid $P3): the Me tab, Summary's month '$MEN', the reminder's channel 'Daily reminder' ($S2)"
  else
    row LP-2 FAIL "Phone's language: pid $P3 → '$P4', channel '$C2' ($S2), or the English checks failed"
  fi
else
  row LP-2 FAIL "flow 162c with Phone's language (the step is in its log)"
fi

# LP-4
if MF_NAME=162c-de-2 mf flows/pb1/162c_choose.yaml -e CODE=de && mf flows/pb1/137b_delete_everything.yaml \
   && mf flows/pb1/162w_welcome.yaml; then
  row LP-4 PASS "Deutsch, then Delete everything: Welcome in English ('Meet your money pig'), and Me's Language reads 'Phone's language' (shot 162-welcome-after-delete)"
else
  row LP-4 FAIL "Deutsch → Delete everything → Welcome/Language (the step is in the flows' logs)"
fi
