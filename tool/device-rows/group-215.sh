#!/usr/bin/env bash
# #215 (the home-screen shortcut keeps an open, half-typed spend: a no-window
# first stop, AddSpendShortcutActivity, takes the static shortcut's CLEAR_TASK
# in a task of its own), kind plus-owned, zone UTC. group-205.sh's rows as a
# regression check (every absence anchored to its screen first), with:
#   LA-6  the shortcut over a filled sheet (12, Food, a note, a photo) must
#         KEEP it in the same activity (on master it's INFO, F-LA-1)
#   S215-6 the launcher starts the non-exported first stop at all, and each
#          use's second hop is .PiggybowActivity, never a launcher alias
#   LA-6i  LA-6 with Sleepy on (Plus; .MainActivity off after the leave): the
#          same activity record and task, everything kept (the Reviewer)
#   S215-5 Recents shows one Piggybow task
LA_PART=all LA_EXPECT_KEEP=1 LA_215=1 exec bash "$(dirname "$0")/group-205.sh"
