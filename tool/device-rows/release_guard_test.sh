#!/usr/bin/env bash
# Host test for release-smoke-c.sh's guard (F-RC-EXIT). No device: the real
# script runs from a temp folder beside a stub lib.sh, whose adb (A) answers
# dumpsys from $FLAGS, and whose rows_exit and rows_exit_want are lib.sh's own.
# The guard must refuse any kind but prod-release, and any app id but the
# store's, before the install; and after it, a debuggable package or one whose
# flags can't be read. The control that passes: prod-release, the store's id,
# flags without DEBUGGABLE; it gets past the guard, stops at the stub, and with
# no row written, rows_exit_want 7 still fails it.
set -u
H=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp "$H/release-smoke-c.sh" "$T/"
{
  echo 'P=${APP_ID:-com.burrowsoft.piggybow.staging}; PASSES=0; FAILS=0'
  echo 'stamp(){ echo 00:00:00; }; guard_emulator(){ :; }'
  echo 'install_verify(){ echo INSTALL; }'
  echo 'A(){ case "$*" in "shell dumpsys package "*) [ -n "${FLAGS:-}" ] && echo "    pkgFlags=[ $FLAGS ]";; root) echo "PAST GUARD" > "$MARK"; exit 0;; esac; return 0; }'
  grep '^rows_exit(){' "$H/lib.sh"
  sed -n '/^rows_exit_want(){/,/^}/p' "$H/lib.sh"
} > "$T/lib.sh"
pass=0; fail=0
case_(){ # case_ <name> <want exit: 0 or nonzero> <want in output> <must not be in output> -- env…
  local name=$1 wexit=$2 has=$3 hasnt=$4; shift 5
  local out r
  rm -f "$T/mark"; out=$(env -u KIND -u APP_ID -u FLAGS MARK="$T/mark" "$@" bash "$T/release-smoke-c.sh" 2>&1); r=$?; [ -f "$T/mark" ] && out="$out
$(cat "$T/mark")"
  local ok=1
  if [ "$wexit" = 0 ]; then [ $r = 0 ] || ok=0; else [ $r != 0 ] || ok=0; fi
  printf '%s' "$out" | grep -qF -- "$has" || ok=0
  [ -z "$hasnt" ] || ! printf '%s' "$out" | grep -qF -- "$hasnt" || ok=0
  if [ $ok = 1 ]; then pass=$((pass+1)); echo "ok   $name (exit $r)"
  else fail=$((fail+1)); echo "FAIL $name: exit $r; output: $(printf '%s' "$out" | tr '\n' '|')"; fi
}
case_ "kind debug: refused before the install"        x "kind=prod-release only" INSTALL -- KIND=debug
case_ "kind unset: refused"                           x "kind is 'unset'"        INSTALL --
case_ "kind release (staging, not the store's): refused" x "kind is 'release'"   INSTALL -- KIND=release
case_ "prod-release with the staging id: refused"     x "store's app id"         INSTALL -- KIND=prod-release
case_ "prod-release, store id, debuggable: refused"   x "is debuggable"          "PAST GUARD" -- KIND=prod-release APP_ID=com.burrowsoft.piggybow "FLAGS=DEBUGGABLE HAS_CODE ALLOW_CLEAR_USER_DATA"
case_ "prod-release, store id, no flags: refused"     x "no pkgFlags"            "PAST GUARD" -- KIND=prod-release APP_ID=com.burrowsoft.piggybow
case_ "control: the store's release build gets past the guard (then 0 rows: not a pass)" x "PAST GUARD"             REFUSING -- KIND=prod-release APP_ID=com.burrowsoft.piggybow "FLAGS=HAS_CODE ALLOW_CLEAR_USER_DATA ALLOW_BACKUP"
echo "release_guard_test: $pass pass, $fail fail"
[ $fail = 0 ]
