#!/usr/bin/env bash
# F-SB-PROOF: group-228.sh's SB1 and SB2 (SB_ONLY=12) with DIAG=1, as its own
# dispatch, never inside a release pass (the dumps add load beside the first
# frames, so a pass keeps group-228c without them). Each cold start dumps the
# window list at about +0.1 s and right after frame 0; sb_proof.sh prints
# "splash proven", "app proven" or "not proven" for frame 0.
SB_ONLY=12 DIAG=1 exec bash "$(dirname "$0")/group-228.sh" "$@"
