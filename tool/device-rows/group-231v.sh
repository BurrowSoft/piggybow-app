#!/usr/bin/env bash
# #231's V1-8 alone (a v1 backup from the old build, 8 characters, restored by
# the head after an update in place): group-231.sh with V_ONLY=V1-8. Needs
# upgrade_from. Kind plus-owned, zone UTC.
V_ONLY=V1-8 exec bash "$(dirname "$0")/group-231.sh" "$@"
