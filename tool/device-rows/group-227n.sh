#!/usr/bin/env bash
# #227's KR-7 (onboarding's TextButton) and KR-8 (Home's + Add FAB) alone:
# group-227.sh with KR_ONLY="KR-7 KR-8", for their master control (the ring
# there but kept after a touch: KR-7t, KR-8t red). Kind debug, zone UTC.
KR_ONLY="KR-7 KR-8" exec bash "$(dirname "$0")/group-227.sh" "$@"
