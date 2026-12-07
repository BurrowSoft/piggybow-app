#!/usr/bin/env bash
# A release pass's C-S1: group-228.sh's SB1 (phone light, app Dark) and SB2
# (phone dark, app Light, three cold starts) only. Android's own splash window
# before the app's code runs (SB3's first frame) isn't claimed.
# DIAG=1 (F-SB-PROOF): each cold start also dumps the window list beside frame 0
# and at about +0.1 s, so a first frame like SB2c's (0.3.1) is read, not inferred.
SB_ONLY=12 DIAG=1 exec bash "$(dirname "$0")/group-228.sh" "$@"
