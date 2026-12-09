#!/usr/bin/env bash
# F-SB-PROOF: group-228.sh's SB1 and SB2 (SB_ONLY=12) with DIAG=1, as its own
# dispatch, never inside a release pass (the dumps add load beside the first
# frames, so a pass keeps group-228c without them). Each cold start dumps the
# window list at about +0.1 s, and brackets frame 0 with a dump just before
# and just after it in one phone-shell line (part 2); sb_proof.sh --bracket
# prints "app proven", "splash proven", "system window (…)" or "not proven"
# for frame 0.
SB_ONLY=12 DIAG=1 exec bash "$(dirname "$0")/group-228.sh" "$@"
