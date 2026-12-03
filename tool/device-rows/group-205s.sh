#!/usr/bin/env bash
# #205's rows over an open sheet, with master's build as the control (run it
# with upgrade_from = master, kind plus-owned): LA-6-master and LA-6w-master
# on master's build, then the head's build in place and LA-6, LA-5w, LA-6w on
# it. The rows themselves are group-205.sh's (LA_PART=control).
LA_PART=control exec bash "$(dirname "$0")/group-205.sh"
