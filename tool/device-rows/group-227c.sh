#!/usr/bin/env bash
# A release pass's C-K1: group-227.sh's KR-1 (the Add sheet's category tile)
# and KR-5 (the tab bar), each with its touch row, on the build dispatched
# (kind prod-release). The keyboard rows need no run-as.
KR_ONLY="KR-1 KR-5" exec bash "$(dirname "$0")/group-227.sh" "$@"
