#!/usr/bin/env bash
# #227's KR-3 alone (the lock's keypad key 5 and its touch row): group-227.sh
# with KR_ONLY=KR-3, for a re-run of that row by itself. Kind debug, zone UTC.
KR_ONLY=KR-3 exec bash "$(dirname "$0")/group-227.sh" "$@"
