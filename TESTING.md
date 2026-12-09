# Piggybow app: test log

One writer: the mobile tester. Rows land through **docs-only PRs off a fresh `master`**, never on a code branch. Newest PR first.

- A 🟢 names the exact head sha. It never carries over to a new head unless the patch is proven identical, and the row names the method.
- Every row reads CI **per test** (passed, failed, skipped), not just the job's colour.

Legend: 🟢 seen and passing · ❌ failing (repro in the row) · ⏳ not provable here (who checks it, and on which build) · ⚪ not applicable

## Row format

```
### #<PR> <title> — <sha7> — <🟢|❌|⏳> — <YYYY-MM-DD HH:MM UTC>
Build: <flavor> <debug|release> built in the job from <sha7> · Device: CI emulator, Android <API>, <WxH>, en-US
Flows: `maestro test -e APP_ID=<id> <paths or --include-tags …>`
| Flow / check | Result | Notes |
|---|---|---|
| <flow or check> | 🟢 | <what was seen> |
| <flow or check> | ❌ | step N: expected …, saw … Repro: … |
| ⏳ store build (owner) | | <what only a store build on a real phone proves> |
History: <older sha7 ❌ reason> → <newer sha7 🟢>
```

A run on master with no PR of its own (such as a smoke on the final master) takes `### master: <title>` in place of `### #<PR> <title>`; the other three fields stay.

Rules for a row:
- **Only what was observed.** Anything a debug build or an emulator can't prove is ⏳, with who checks it and on which build.
- **A ❌ points at a flow step** ("step N: expected …, saw …") and at the failure's screenshot.
- **Earlier ❌ heads stay in History.**
- **Public-safe:** rows name the sha, the CI emulator, the build kind, the flows and what was seen. They never name people, devices, serials, emails or internal notes.
- The file is LF.

Harness note: **undo snacks stay up while Maestro drives the app.** A snack that closes by itself after about 8 s by touch can still be up 12 s or more while a Maestro flow runs and polls the screen, because the app then keeps it up as it does for a screen reader. This is an unverified explanation: the tree Maestro reads may make Flutter see accessible navigation, though the phone's accessibility settings read off. A flow doesn't wait for such a snack to close: it swipes it away and goes on. Its closing is timed separately, by plain uiautomator dumps with Maestro idle (#280 WD-8).

---

<!-- rows start here -->

### #282 Goals: name what was saved, list what was already saved, no first-save line into a started goal — 649ad579 — 🟢 — 2026-12-09 17:05 UTC
Build: debug built in the job from 649ad579 (`APK sha256 1fd449f7ed0a09a4e94c1d58523e434272d6cd158db3e06009eb22ee2e64488c`) · Device: CI emulator, Android 14, zone UTC, en-US (home currency USD)
Rows: `group-gs.sh` (run 48354412707, flows tests/retro 25ff1bb0), `END: 4 pass, 0 fail`. From a fresh start: a goal Bike of 100 with 20 already saved, then saves of 30 and 80 from Home's Add. The Saves list read in screen order from a uiautomator dump
| Row / check | Result | Notes |
|---|---|---|
| GS-1: the save that reaches the goal | 🟢 | the celebration says "Bike: $130.00 saved. Every bit of it was you.", not $100.00; the reached goal's page shows $130.00 of $100.00 |
| GS-2: the Saves list | 🟢 | ends with "Already saved · Today · +$20.00": alone under its header after the setup; after 30: +$30.00, then that row; after 80: +$80.00, +$30.00, then that row. Journal: start_minor stays 2000 and the only entries are the two saves (3000, 8000), so the row isn't an entry |
| GS-3: the first save (30) into a goal that began with 20 | 🟢 | the first-save line never shows; Home's pig says "Band 2 of 5 colored in!" (20% to 50% crosses the 40% band, whose line outranks the after-save one, by design) |
| GS-4: control, no goal | 🟢 | the first save still says "Your first save. Your rainbow has begun." |
Runs before the counted one: none.
History: none; 649ad579 🟢 (PR comment 7559310347), landed as master 649ad579.

### #280 Add sheet: Wait a day instead, for a new spend — f30a3ad5 — 🟢 — 2026-12-09 15:23 UTC
Build: debug built in the job from f30a3ad5 (`APK sha256 bfeda3dd9c7dae3a4dee4948ac06f3d4a0f3cc9d69d4842a0b2bb6d7e09db73c`) · Device: CI emulator, Android 14, zone UTC until WD-7's last case moved the clock to the next local day, en-US (home currency USD)
Rows: `group-l72.sh` (run 48329721832, flows tests/retro bf1b2abd), `END: 8 pass, 0 fail`. Each want read from the journal by run-as (kind debug)
| Row / check | Result | Notes |
|---|---|---|
| WD-1: shown for a new spend, and its state | 🟢 | the sheet ends with "Wait a day instead": empty → off; 12 without a name → off (`enabled=false`, `clickable=false`: unavailable to TalkBack); with Food & drinks → on |
| WD-3: tapped (12, Food & drinks, no note) | 🟢 | the snack "On your wait list. I'll ask you tomorrow." with Undo, the sheet gone; the want "Food & drinks", amount_minor 1200, USD, wait_days 1, waiting, added_on 2026-12-09, due_on 2026-12-10; no entry; the wait list's row asks tomorrow, Timeline has none |
| WD-2: with a note | 🟢 | the note is the name ("Concert tickets", 4500); the same list and Timeline checks |
| WD-4: another currency (20 EUR at 1.10) | 🟢 | amount_minor null, currency USD: never converted |
| WD-5: Undo on the snack | 🟢 | the want goes; the wants and entries record for record as before; the sheet doesn't come back |
| WD-6: a 45-character note, an emoji at 38 | 🟢 | the name is 39 characters and "…", the emoji whole |
| WD-8: the snack by touch, timed | 🟢 | closes by itself: the wait snack gone 9 s after the flow saw it, the plain Add "Added" snack (control) 4 s after its flow ended (about 8 s wanted from the tap). The phone's accessibility settings, read before and after: `accessibility_interactive_ui_timeout_ms=null touch_exploration_enabled=0 enabled_accessibility_services=null` (accessibility_enabled=0) |
| WD-7: hidden | 🟢 | looked for down the whole form on Saved, with Repeat on, on an entry's edit sheet, and from Home's "Yes, add it" the next day; WD-1's sheet is the positive control |
| WD-SNACK (INFO, not counted) | | in WD-3 and WD-2 the wait snack was still up 12 s after the tap while Maestro drove the app, and was swiped away to go on; timed with Maestro idle (WD-8) it closes on time: the automation, not the app (see the harness note above) |
Runs before the counted one: 48317579792 3/4 on the pre-merge head 3606684d, harness only (the snack still up under Maestro; a `hideKeyboard` acted as Back and closed the sheet; the edit sheet's button is `edit-save`): fixed in the flows above; not counted.
History: none; f30a3ad5 🟢 (PR comment 7556001470), landed as master f30a3ad5.

### #281 Pig tips: Me keeps the switch wherever tips are on, so Off is always there — 2fe139a4 — 🟢 — 2026-12-09 14:16 UTC
Build: tips-mock built in the job from 2fe139a4 (`APK sha256 361ff144010178d7aff4c19b3097b86fa9cae39643abb58cb9c2ef9b48662d94`); the control: tips-mock from c37d2cb9, master before this PR (`APK sha256 13dead3133a9e6c89b193291c3dd30ba36a4b0575ded4da0d7feb869e6dd607f`), installed first, then upgraded in place to the head · Device: CI emulator, Android 14, zone UTC
Rows: `group-tipsoff.sh` (run 48318720063, flows tests/retro 16b7c630), `END: 4 pass, 0 fail`. The runner's own tips mock answers signups and tips
| Row / check | Result | Notes |
|---|---|---|
| TO-0: master's APK (control) | 🟢 | tips on in English (a signup and a written tip from the mock), then the app in German: no Pig tips row anywhere on Me, so Off can't be reached: what this PR fixes |
| TO-1: the head over master's, same data, still German | 🟢 | Me keeps the row, on, "Pausiert, solange die App nicht auf Englisch ist." |
| TO-2: tapped in German | 🟢 | off at once, no consent sheet, "Schweinchen-Tipps sind aus.", the row gone; after a cold start in German still no row; forget calls at the mock 0 → 1 |
| TO-3: back in English | 🟢 | Me's row there and off, Home's idea the built-in one; on again from Me through the consent sheet, "On: one idea a day…", a new signup at the mock (1 → 2); no new tip the same day, by design |
| Your privacy's tips line | ⚪ | not a device row: covered by the widget test `test/tips/tips_ui_test.dart` |
Runs before the counted one: none.
History: none; 2fe139a4 🟢 (PR comment 7553924057), landed as master 2fe139a4.

### #276 The off Repeat row is heard as unavailable — dd7368a7 — 🟢 — 2026-12-09 11:08 UTC
Build: debug built in the job from dd7368a7, the merge on master d9a46249 (`APK sha256 b61ef0f8c5d673eaa6006f798b681f5182b269270398664e1199b4f9883d5904`); the control: debug from d9a46249, master before this PR (`APK sha256 b1f1a8155837c6d2f72060b610085ba76fac63f3acb92e230ad45830aea41662`), installed first, then upgraded in place to the head · Device: CI emulator, Android 14, zone UTC, en-US (home currency USD)
Rows: `group-repeatoff.sh` (run 48286084195, flows tests/retro b8201eac), `END: 3 pass, 0 fail`. The Add sheet with a $20 spend in EUR at 1.10; add-repeat's own node read from a uiautomator dump
| Row / check | Result | Notes |
|---|---|---|
| RF-0: master's APK (control) | 🟢 | "Repeats work in your home currency for now." under the row; its node reads `enabled=true`, `clickable=false`: what this PR fixes |
| RF-1: the head, EUR | 🟢 | `enabled=false`, `clickable=false`, content-desc "Repeat / Doesn't repeat / Repeats work in your home currency for now."; a tap opens no choices |
| RF-2: the head, back to USD on the same sheet | 🟢 | `enabled=true`, `clickable=true`, content-desc "Repeat / Doesn't repeat" (no home-currency line); a tap opens the choices |
| ⏳ TalkBack, VoiceOver (owner) | | the words actually spoken: only a real screen reader proves it |
Runs before the counted one, same head: 48283600017 2/1 (RF-0 and RF-1 as above; RF-2 stopped in the test flow, a `hideKeyboard` with no keyboard up closed the sheet: fixed in b8201eac).
History: none; dd7368a7 🟢 (PR comment 7549028845).

### #269 Repeats in a category of your own — 1e4840ba — 🟢 — 2026-12-09 09:44 UTC
Build: plus-owned built in the job from 1e4840ba, the merge of ef8dc82a on master ccd0ce7d (`APK sha256 845370f83086e42d0a7947e40e01abcc65f1a04eded3af98ed3faff27e18ffcd`); Plus off: plus-rows from 1e4840ba, the same job (`APK sha256 788c17c840bad7374bdcd79e5b3ba70853bf3a51107dc6380fdfc07af1bb6eb1`), installed in place over it (the same uid); the control: plus-owned from ccd0ce7d, master before this PR (`APK sha256 03669ac06a42c9997ee7dfc4f4e5f70ada92a95c1afe59903f6ba8a0e147a558`), installed first, then upgraded in place to the head · Device: CI emulator, Android 14, zone UTC
Rows: `group-repeatown.sh` (run 48270817107, flows tests/retro 70745e18), `END: 5 pass, 0 fail`. The device clock moved forward by root, one month a step (the 10th, noon UTC). After each row the journal itself is read: the $9 entries in Coffee runs' category id, and the repeats in it
| Row / check | Result | Notes |
|---|---|---|
| RO-0: master's APK (control) | 🟢 | two own categories (Coffee runs, Book club); a spend in Coffee runs: the Repeat row reads "Repeats use the built-in categories for now." and a tap opens no choices |
| RO-1: a monthly repeat in Coffee runs | 🟢 | the list row and the repeat page's title read Coffee runs; its picker has Coffee runs picked and offers Book club (Plus on); journal 1 entry, 1 repeat |
| RO-2: a month later | 🟢 | "Added from your repeats"; a Coffee runs row marked repeating on Timeline; journal 2 entries, 1 repeat |
| RO-4: backup and restore on the same build | 🟢 | a 1070-byte backup, Delete everything, restore: the repeat back in Coffee runs (list, page, picker); the repeats and categories records the same before and after; journal 2, 1 |
| RO-3: Plus off (plus-rows in place) | 🟢 | Me no longer "On"; a month later the repeat still adds in Coffee runs (journal 3, 1); its page keeps Coffee runs picked and no longer offers Book club, at the scroll where RO-1 and RO-4 showed it and after a full scroll (shots ro1-picker-plus-on, ro3-picker-plus-off) |
Runs before the counted one, on ef8dc82a (the merge on master 902b1802): 48266360423 and 48268335268 stopped at RO-0 on the test flows, not the app (a YAML escape, fixed in 09e98b7c; an `enabled` check, while master's off Repeat row reads enabled in the accessibility tree and only not clickable, fixed in 70745e18).
History: none; 1e4840ba 🟢 (PR comment 7546933346).

### #271 Delete everything: "Deleting everything…" over the app while the wipe runs — 748397c2 — 🟢 — 2026-12-09 08:17 UTC
Build: tips-mock built in the job from 748397c2, based on master e0b66e83 (`APK sha256 6bdbc9195f61962804d1e32b6bee7294aa9b5f20456b015dec4fbd703ac73ced`); the control: tips-mock from e0b66e83, master before this PR (`APK sha256 0feed8c757e0b04a277979d4b0274e2beec23f60228d5f634d30cc7150a3cbfb`), installed first, then upgraded in place to the head · Device: CI emulator, Android 14, zone UTC
Rows: `group-wipeprogress.sh` (run 48255259473, flows tests/retro 03f33c02), `END: 5 pass, 0 fail`. The card shows only after 300 ms, so each wipe was made slow on purpose: tips on before it, and the runner's own tips mock held the anonymous id's delete (`pig-tip/forget`, which the wipe's first step awaits) for 10 s. Every wipe took 13.7 to 14.4 s from the confirm's tap to onboarding. The screen was dumped back to back through each wipe, and recorded
| Row / check | Result | Notes |
|---|---|---|
| WP-0: master's APK (control) | 🟢 | 13.7 s; Me (`me-delete`) in 5 of 5 dumps before onboarding, no `*-deleting` id in any |
| WP-1: Me → Delete everything | 🟢 | 14.0 s; `me-delete-deleting` "Deleting everything…" in 3 of 3 dumps; Back, then a tap on Delete everything's place while it was up: the card stayed to onboarding, no confirm over onboarding. A frame of the recording: centred, the page dimmed, a spinner |
| WP-2: Change PIN, the PIN damaged (#260 PC-4's setup) → Forgot PIN → Erase | 🟢 | 14.0 s; `lock-erase-deleting` in 3 of 3 dumps; Back and a tap: the card held; no lock screen in any dump |
| WP-3: the lock screen's Forgot PIN → Erase | 🟢 | 13.7 s; the lock screen in 5 of 5 dumps, no card: as before this PR |
| WP-4: de-DE, fr-FR | 🟢 | "Alles wird gelöscht…" in 3 of 3 dumps (14.4 s); "Suppression de toutes les données…" in 3 of 3 (14.1 s) |
| ⏳ TalkBack, VoiceOver (owner) | | the card read once as it appears: only a real screen reader proves it |
Runs before the counted one, same head: 48248074619 1/4 (the tips setup expected one fixed tip, the mock rotates three: fixed in 03f33c02); 48251271193 4/1 (WP-3: Maestro quit before its first command; the same flow passed four times in that run).
History: none; 748397c2 🟢 (PR comment 7544839505), landed as master 748397c2.

### #268 Back up: the same-password-again field gets its own eye — e0b66e83 — 🟢 — 2026-12-09 06:17 UTC
Build: debug built in the job from e0b66e83, the merge of 4ceaffbf on master 33557369 (`APK sha256 9881cfe87cdf03c35fb2d1c09e400f45bc5b452f454a902fb61e15f14484b46b`); the control: debug from 33557369, master before this PR (`APK sha256 6d1f2ced75a5de55b5b7f39b655e94a487317fa8ba2807439ece0298fde3d4f2`), installed first, then upgraded in place to the head · Device: CI emulator, Android 14, zone UTC
Rows: `group-againeye.sh` (run 48240687732, flows tests/retro 0896e564), `END: 3 pass, 0 fail`. The two fields hold different texts ("correct horse battery", "staple again ninety"), so each check says which field is shown
| Row / check | Result | Notes |
|---|---|---|
| AE-0: master's APK (control) | 🟢 | no eye on the again field; the one eye showed both passwords (shot 91g0-master-both) |
| AE-1: the two eyes | 🟢 | two nodes of their own: `backup-show` "Show password" / "Hide password", `backup-again-show` "Show password again" / "Hide password again", read on both at every step. The again eye alone showed only the again field; both on showed both; the again eye off hid only its own; the first off hid the first (shots 91g-again-shown, 91g-both-shown, 91g-first-shown, 91g-both-hidden, looked at) |
| AE-2: the first eye as before | 🟢 | flow 91f: its own labelled node; it shows and hides the typed password |
History: none; e0b66e83 🟢 (PR comment 7542303974).

### #267 PIN pad: the dots say "n of 4 digits"; semantics tests for Change PIN and the new-PIN pad — 33557369 — 🟢 — 2026-12-09 05:50 UTC
Build: debug built in each job from 33557369, the merge of feba45b9 on master a1f896bd (`APK sha256 de968cbcd1b0f49eda28cdf6a0b067a814e251d091b2e086409ee4d4a0e366c1`); the controls, each from the master before the feature its group checks, installed first, then upgraded to the head: ddd7676c for group-autosubmit (`APK sha256 e12fd49304d6eb1b6cfdd0263a72ed72c85b769dde7af58da2d41a58a7e5fb7b`), e561cc87 for group-lockoff (`APK sha256 9a78ad1a52615790e86f942d9fb23e3446ba13e714e714611119536e4c2cc465`) · Device: CI emulator, Android 14, zone UTC
Rows: `group-autosubmit.sh` (run 48234348239, flows tests/retro 0896e564), `END: 13 pass, 0 fail`; `group-lockoff.sh` (run 48233988536, flows tests/retro 9881abe8), `END: 13 pass, 0 fail`. The dots' label is read whole from the accessibility tree after 1, then 2 digits typed by adb
| Row / check | Result | Notes |
|---|---|---|
| AS-11c: master's APK, the lock screen (control) | 🟢 | "1", "2": the bare count |
| AS-11: a v2 PIN carried over from master (length unknown, 6 circles) | 🟢 | "1 digit", "2 digits"; never "of 6" |
| AS-11: the lock screen, a PIN of 4 | 🟢 | en-US "1 of 4 digits", "2 of 4 digits"; de-DE "1 von 4 Ziffern", "2 von 4 Ziffern"; fr-FR "1 chiffre sur 4", "2 chiffres sur 4" |
| AS-11: Change PIN, the new PIN's first entry (length not fixed), en | 🟢 | "1 digit", "2 digits" |
| AS-0 … AS-10: PIN auto-submit | 🟢 | as in #257's rows, each reading the dots by the count the label starts with; AS-0 (master needs OK) and AS-9 (a v2 PIN after the update) included |
| LO-0 … LO-11: Turn off app lock | 🟢 | as in #254's rows; LO-5's wait: on the lock screen 1, 3, 5 and 7 each typed with 5 s or more left on the countdown, each refused (dots 0); OK left out once under 5 s; after the wait 1357 opened, the lock still on |
| ⏳ TalkBack on an Android phone, VoiceOver on an iPhone (owner) | | the words actually spoken: only a real screen reader proves it |
Runs before the counted ones, on the test flows: with the dots read by their leading count (tests/retro d7608275) both groups ran on master f6de1ffb with the old label: group-autosubmit 48222832851 11/0; group-lockoff 48222983675 11/2, its first run on an auto-submit build (LO-9 read "App lock is off." too late after the PIN, LO-5 tapped as the wait ended: flows fixed in 0956b2f1 and 9881abe8), then 48228280172 13/0. group-autosubmit on feba45b9 (48232016914, 11/0) was an early signal; the counted runs are on the merge.
History: none; 33557369 🟢 (PR comment 7541813453).

### #262 Summary: category percents by largest remainder; "<1%" under 1% — f6de1ffb — 🟢 — 2026-12-09 03:37 UTC
Build: debug built in the job from f6de1ffb, the merge of d51a80c0 on master ad7f9db6 (`APK sha256 a613caba78d85346cedb3b7d0d922f0857b90d3cd824f0dddb5e66024cdfc0c0`); the control: debug from ad7f9db6, master before this PR (`APK sha256 9d104ed9edb6d9e9caea00607d16677cb4e34aea35f5c4bcbecb3ea65ec0870f`), installed first, then upgraded in place to the head · Device: CI emulator, Android 14, zone UTC, en-US and de-DE
Rows: `group-sumpct.sh` (run 48218659212, flows tests/retro 9adaf997), `END: 5 pass, 0 fail`. Each share is read from the screen's accessibility tree by `sp_read.pl` and compared with values worked out by hand from the PR's code. A row under 1% must carry only the spoken label ("less than 1%" / "weniger als 1 %"); a "<1%" or "· 0%" node in the tree fails it
| Row / check | Result | Notes |
|---|---|---|
| SP-0: master's APK, en (control) | 🟢 | the old rounding down, so the check can see the change: A 33/33/33, B 50/48/0/0/0, D 33/33/33, C 86/10/2 |
| SP-3: C (home 100, food 12.50, transport 3.20), master's journal kept over the update | 🟢 | 86 / 11 / 3 in en and de (master: 86 / 10 / 2) |
| SP-1: A (three spends of 10) | 🟢 | 33 / 33 / 33 in en and de |
| SP-2: B (food 50.50, groceries 48, three of 0.50) | 🟢 | food 51, groceries 48; the three small rows read "less than 1%" / "weniger als 1 %", with no "0%" and no "<" text in the tree. On screen (shots sp-b-en, sp-b-de): "$0.50 · <1%" and "0,50 $ · <1 %" (a no-break space), each with a short bar |
| SP-4: D (food 10, groceries 10, transport 9.95) | 🟢 | 33 / 33 / 33 in en and de: the two equal amounts get their points together |
History: none; f6de1ffb 🟢 (PR comment 7539447969).

### #260 Forgot PIN on Change PIN and Turn off when the saved PIN can't be read — d1571ca0 — 🟢 — 2026-12-08 22:21 UTC
Build: debug built in the job from d1571ca0 (`APK sha256 1ecefd873fcd07d82f50c1ed266d99518fdaa5100ff2d73b7fb40a63032dab4e`) · Device: CI emulator, Android 14, zone UTC; device screen lock PIN set and fingerprint 1 enrolled by the harness
Rows: `group-pincorrupt.sh` (run 48171439165, flows tests/retro d104312e), `END: 5 pass, 0 fail`. The damage is made on the device with no app change: with the app stopped, in the secure-storage plugin's prefs file, the saved PIN's ciphertext is replaced by another of the app's values (one key, no associated data), read back byte-equal. The app decrypts it to something that is not a PIN
| Row / check | Result | Notes |
|---|---|---|
| PC-0: a good PIN (control) | 🟢 | no Forgot PIN on Change PIN; a wrong PIN reads the plain "Wrong PIN. Try again.", no "can't be read" |
| PC-1: Change PIN with the damaged PIN | 🟢 | "Your saved PIN can't be read." and "Forgot PIN?" |
| PC-2: Forgot PIN → the phone's screen lock → a new PIN | 🟢 | in by fingerprint; new PIN 2468; after a cold start 2468 submits itself and opens the app |
| PC-3: Turn off app lock with the damaged PIN | 🟢 | "can't be read" and "Forgot PIN?"; Forgot → the system prompt → the phone's PIN: the lock off; no lock screen on the next cold start |
| PC-4: Change PIN → Forgot → Erase | 🟢 | ends on onboarding with no lock screen: none in the dumps (0 before the wipe, 2 on onboarding) and none in the screen recording's 22 frames (0–5.9 s, one per screen change), each looked at |
Runs not counted: 48167333324, 3/2: PC-2 and PC-4 stopped on the harness (the lock screen's fingerprint prompt hides the app's own tree); the flow now waits for either. Seen, not a fail: during the in-app erase (about 1 s) Change PIN still shows "can't be read" with no progress sign.
History: none on the app; d1571ca0 🟢 (PR comment 7533123243).

### #259 Back to Categories, Back to Me on the pages with two ways in — cde2fbe4 — 🟢 — 2026-12-08 22:10 UTC
Build: staging debug (kind plus-owned) built in the job from cde2fbe4 (`APK sha256 40bf138232a9a9eeab2950897e1ff0714e3d4a6aa038f96fd19d21df10d13692`); the control: the same kind from af92baae, master before this PR (`APK sha256 8e6b8d54c85eef50e7e424b831219cfe372410c7bb50371f0b663d1cd5d7c7d8`), installed first, then upgraded to the head · Device: CI emulator, Android 14, zone UTC
Rows: `group-backmulti.sh` (run 48170202456, flows tests/retro 3336e019), `END: 7 pass, 0 fail`
| Row / check | Result | Notes |
|---|---|---|
| BM-0: master's APK (control) | 🟢 | the plain arrow, no round back with a label |
| BM-1: Categories → + New | 🟢 | the round back reads "Back to Categories" and returns there |
| BM-2: Categories → a category | 🟢 | "Back to Categories", and returns there |
| BM-3: Me → Currency | 🟢 | "Back to Me", and returns there |
| BM-4 / BM-5: the Add sheet → a new category, → currency | 🟢 | the plain "Back" kept, back to the sheet |
| BM-6: onboarding → currency | 🟢 | the plain "Back" kept |
Runs not counted: 48166543287, 6/1: BM-4 stopped on the harness (back leaves the sheet scrolled to Add category, the amount above the fold); the flow now waits for Add category.
History: none on the app; cde2fbe4 🟢 (PR comment 7532845156).

### #257 PIN auto-submit: check the PIN at its last digit — 2ac7db86 — 🟢 — 2026-12-08 18:16 UTC
Build: debug built in the job from 2ac7db86 (`APK sha256 f7891fd7f9190ae3bb7cf73518e878a3884437bbb0a3136c602183d9e25729e1`); the control: debug from ddd7676c, master before this PR (`APK sha256 e12fd49304d6eb1b6cfdd0263a72ed72c85b769dde7af58da2d41a58a7e5fb7b`), installed first, then upgraded to the head · Device: CI emulator, Android 14, zone UTC
Rows: `group-autosubmit.sh` (run 48120896094, flows tests/retro 395fd722), `END: 11 pass, 0 fail`; `group-241.sh` again on the head (run 48120788341), `END: 9 pass, 0 fail`
| Row / check | Result | Notes |
|---|---|---|
| AS-0: master's APK (control) | 🟢 | 1357 with no OK: 3 s later still the lock screen, dots 4; OK opened (the old behaviour) |
| AS-1: the lock screen | 🟢 | 1357 with no OK: the lock screen gone within 3 s |
| AS-2: three digits | 🟢 | 1, 3, 5: 3 s later still the lock screen, dots 3, no "Wrong PIN"; the 7 then opened |
| AS-3: wrong PINs and the wait | 🟢 | 2468 with no OK 4 times: each "Wrong PIN. Try again.", dots 0, counted once; the 5th: the countdown, digits in it ignored; after it 1357 with no OK opened |
| AS-4: typing on during the check | 🟢 | 2, 4, 6, 8, 9, 9 in 382 ms by adb: "Wrong PIN. Try again." and the dots at 0; the 9s typed during the check are ignored |
| AS-5 / AS-6: Change PIN | 🟢 | the current PIN with no OK goes to the new PIN; the new PIN's first entry still needs OK (a 4–6 digit choice); the confirm submits itself: "PIN changed."; after a cold start the new PIN with no OK opened |
| AS-7: a mismatch | 🟢 | "The PINs don't match", back to the first entry; nothing saved |
| AS-8: Turn off app lock | 🟢 | 1357 with no OK: the lock off; no lock screen on a cold start |
| AS-9: a PIN saved by master | 🟢 | the head on top of master: OK needed once (6 circles); after a cold start 1357 with no OK opened (4 circles; shots as9-v2-pad, as9-v3-pad) |
| AS-10: keys and the keyboard | 🟢 | all 12 keys clickable and labelled; a hardware keyboard's 1, 3, 5, 7 with no Enter opened the app |
| group-241 on the head | 🟢 | Change PIN as before, CP-1 … CP-8 |
Runs not counted: group-241 48082036000, 5/4: the harness tapped OK after the pad had gone, so the message was over before it was read; the flows now read it after the 4th digit.
History: none on the app; 2ac7db86 🟢 (PR comment 7526537808).

### #254 Turning App lock off asks for the PIN, or the fingerprint or face — e8416229 — 🟢 (landed as ddd7676c) — 2026-12-08 12:26 UTC
Build: debug built in the job from e8416229 (`APK sha256 bcca9ff3f5671d808d8325bfdf8ea98d2f7ed959c628f5c81d4e8b4c73cb4b8d`); the control: debug from e561cc87, master before this PR (`APK sha256 9a78ad1a52615790e86f942d9fb23e3446ba13e714e714611119536e4c2cc465`), installed first, then upgraded to the head · Device: CI emulator, Android 14, zone UTC; device screen lock PIN set and fingerprint 1 enrolled by the harness
Rows: `group-lockoff.sh` (run 48053316669, flows tests/retro 27c6987d), `END: 13 pass, 0 fail`
| Row / check | Result | Notes |
|---|---|---|
| LO-0: master's APK (control) | 🟢 | the switch turns the lock off at once |
| LO-1: the switch tapped off | 🟢 | the "Turn off app lock" page: "Enter your current PIN", no Forgot PIN, no fingerprint button (fingerprint off) |
| LO-11: the page's accessibility tree | 🟢 | all 12 keys clickable, enabled, labelled; the back reads "Back to App lock" |
| LO-2: a wrong PIN | 🟢 | "Wrong PIN. Try again."; Back: the switch still on; the lock screen on a cold start |
| LO-3: the right PIN | 🟢 | "App lock is off.", the switch off, no Change PIN row; no lock screen after the background or a cold start |
| LO-4: back | 🟢 | the arrow and Android back: the switch on, the lock screen still comes |
| LO-5: the wait | 🟢 | 5 wrong PINs start the wait (the 5th at 12:09:12.13, the countdown at :14.66); it holds after Back and on the lock screen, where 1, 3, 5 and 7 typed in it each left the dots at 0 (OK at :41.84); after it 1357 opened, the switch still on |
| LO-6: wrong PINs count across screens | 🟢 | 3 wrong here, then the lock screen's 5th starts the wait |
| LO-7: Lock after | 🟢 | changed at once, no Turn off page |
| LO-8: fingerprint | 🟢 | finger 1 on the page's prompt: "App lock is off." read from a screen dump right after; no lock screen on a cold start |
| LO-9: a refused finger | 🟢 | finger 2 refused, cancel: still on the page; Back: the switch on; with the fingerprint switch off, no prompt and the PIN turns it off |
| LO-10: de-DE, fr-FR | 🟢 | the page's title and the off message in each, no English |
Runs not counted: 48042329827 (LO-5 a flow syntax error; LO-8's message gone before it was read) and 48047637282, 12/13 (LO-5 timing: the 7 landed after the wait and counted, correctly). The message is now read by a screen dump, and LO-5 types only while the countdown shows.
History: none on the app; e8416229 🟢 (PR comment 7516867567).

### #250 Change PIN: the current-PIN step as its own widget (no change in behaviour) — fa4ffa51 — 🟢 (carried to b3cc9560) — 2026-12-08 07:51 UTC
Build: debug built in the job from fa4ffa51 (`APK sha256 b02a5ec7b791f3d6c0462701770a45467e66cb2effac026db8b7978681c92fb3`) · Device: CI emulator, Android 14, zone UTC
Rows: `group-241.sh` (run 48009703287, flows tests/retro 9c9aa2ba), `END: 9 pass, 0 fail`
| Row / check | Result | Notes |
|---|---|---|
| CP-1 … CP-7 | 🟢 | Change PIN as in #241: the row, the flow, a mismatch, wrong PINs across both screens, the wait, the count cleared, back |
| CP-8: de-DE, fr-FR | 🟢 | the texts in each |
| Carry to b3cc9560 | 🟢 | the merge differs from fa4ffa51 only by #251's three CI files, no app code |
History: none; fa4ffa51 🟢 (PR comment 7510092794).

### #251 Emulator: stop the emulator within a bound, so a passing run keeps its evidence — 91aa5033 — 🟢 — 2026-12-08 06:56 UTC
Build: the workflow from fix/emu-shutdown (91aa5033); app debug built in the job from 57ffeb87 (`APK sha256 74c425df5692736f51e3eebc787b721475bff49a57880e16d06c8ed43687110b`) · Device: CI emulator, Android 14, zone UTC
Rows: `group-227k.sh` (run 48004591369, flows tests/retro 9c9aa2ba), `END: 2 pass, 0 fail`
| Row / check | Result | Notes |
|---|---|---|
| KR-3 / KR-3t (the rows the run carried) | 🟢 | the keypad key's focus ring, and gone after a touch |
| The emulator stops after the rows | 🟢 | "OK: killing emulator, bye bye" at 06:55:41.11, "emulator stopped" at 06:55:44.10 (3.0 s, clean, not killed); the action's own stop then reads "Connection refused", as expected |
| The evidence is uploaded | 🟢 | 337659 bytes, 53 files; the run ends "success" |
| The hang it fixes | 🟢 | before: run 47988665895, cancelled at the job's time limit after `END` |
A second live check: run 48009703287 on master 8658d71d stopped the same way.
History: none; 91aa5033 🟢 (PR comment 7508893655).

### #248 The PIN pad: each key can be pressed with a screen reader — 57ffeb87 — 🟢 (TalkBack / VoiceOver ⏳) — 2026-12-08 06:05 UTC
Build: debug built in the job from 57ffeb87 (`APK sha256 74c425df5692736f51e3eebc787b721475bff49a57880e16d06c8ed43687110b`); the control: debug from 06c57d3b, master before this PR (`APK sha256 80a96c37fe278f60152c9e0513792bd4a30924de48413cce8c3775bc071ba43c`), installed first, then upgraded to the head · Device: CI emulator, Android 14, zone UTC
Rows: `group-pinpad.sh` (run 47988665895, flows tests/retro c0634771). Each row dumps the screen and reads every key's `clickable`, `enabled` and `content-desc` (`pad_keys.sh`, host-tested: 27 checks, red controls included)
| Row / check | Result | Notes |
|---|---|---|
| PP-0: master's APK, the lock screen (control) | 🟢 | all 12 keys clickable=false, enabled=true: the bug, so the check can see it |
| PP-1: the head, the lock screen | 🟢 | all 12 keys clickable=true, enabled=true; content-desc `1` … `9`, `0`, `Delete`, `OK` |
| PP-2: the lock screen's wait (5 wrong PINs) | 🟢 | digits and OK clickable=false, enabled=false; Delete clickable=true, enabled=true; after the wait all 12 on again |
| PP-3: Change PIN's pad | 🟢 | all 12 on at its first step; in its wait digits and OK off, Delete on; after it all 12 on |
| PP-4: the taps still work | 🟢 | 1357 opens the app after the lock screen's wait; on Change PIN after its wait, 1357 then 2468 twice: "PIN changed." |
| ⏳ TalkBack on an Android phone, VoiceOver on an iPhone (owner) | | a key spoken as a button, pressed by a double-tap, spoken as disabled in the wait: only a real screen reader proves it |
The run shows "cancelled", not green: after `END: 5 pass, 0 fail` (04:59:02Z) the emulator's shutdown hung until the job's time limit, so the evidence upload was skipped and the job log is the record. The hang came after every row; it is fixed in CI separately (#251).
History: none; 57ffeb87 🟢 (PR comment 7507776812).

### #247 App lock page: a margin, the round back, whole words in German and French — 06c57d3b — 🟢 — 2026-12-08 04:29 UTC
Build: debug built in the job from 06c57d3b (`APK sha256 403e29dfa647c209abccfa2d17a2aa0bbbe65c56f42ae22913f37a3cfeac92bb`) · Device: CI emulator, Android 14, 1080 px at 420 dpi, zone UTC
Rows: `group-alp.sh` (run 47984881567, flows tests/retro f54574e7), `END: 5 pass, 0 fail`
| Row / check | Result | Notes |
|---|---|---|
| AL-1: margins | 🟢 | the switch, Change PIN and the first Lock after choice each 16.0 dp from both edges (bounds 42..1038 of 1080) |
| AL-2: back returns to Me | 🟢 | the round back, then system back: each to Me, the page gone |
| AL-3: one Lock after choice selected | 🟢 | Immediately → 1 minute → 5 minutes → Immediately, each the only one selected |
| AL-4: the choice kept and obeyed | 🟢 | 1 minute kept over a cold start; away 10 s: no lock screen; away 65 s: the lock screen; Immediately, away 2 s: the lock screen |
| AL-5: shots | 🟢 | the page in light and dark, for review |
Runs not counted, both stopped on the harness and fixed before the counted run: 47980259973 (the shared lock-setup step looked for "Back"; this PR makes it "Back to Me": 3c3c8f44) and 47982733001 (a flow expected the App lock page where that step ends on Me: f54574e7). Rule kept from here: a subflow's end screen is part of its contract; its header says it, and each caller's next step is checked against it.
History: none on the app; 06c57d3b 🟢 (PR comment 7505949019).

### #241 App lock: Change PIN — a0251d76 — 🟢 (landed as 6542ef6f) — 2026-12-08 03:02 UTC
Build: debug built in the job from a0251d76 (`APK sha256 6df9d7dd46af8cb2b0d8373de791631a4fdc38b8982f69f27493049f478f0feb`) · Device: CI emulator, Android 14, zone UTC
Rows: `group-241.sh` (run 47971027497, flows tests/retro 72955e29), `END: 9 pass, 0 fail`
| Row / check | Result | Notes |
|---|---|---|
| CP-1: the row only while the lock is on | 🟢 | no row with the lock off; with it on, "Change PIN" under the switch |
| CP-2: the flow | 🟢 | current PIN first, no "Forgot PIN?"; new PIN twice; "PIN changed."; a cold start refuses the old PIN and opens with the new one |
| CP-3: a mismatch starts over | 🟢 | two different new PINs start the new PIN over; nothing saved until they match |
| CP-4: wrong PINs count across both screens | 🟢 | 3 wrong on Change PIN + 2 on the lock screen start the wait; keys do nothing in it; the right PIN opens after it |
| CP-5: the wait holds | 🟢 | 5 wrong on Change PIN start the wait; it holds after Back and coming in again, and on the lock screen after a cold start |
| CP-6: an unlock clears the count | 🟢 | on both screens |
| CP-7: back | 🟢 | both back arrows and system back return to the App lock page, nothing saved |
| CP-8 de-DE | 🟢 | "PIN ändern", "Gib deine aktuelle PIN ein", "PIN geändert." whole |
| CP-8 fr-FR | 🟢 | "Changer le code PIN", "Saisis ton code PIN actuel", "Code PIN modifié." whole |
The wait is checked by what a tap does: in it, a tap on 1 leaves the PIN dots at 0; after it, the same tap makes them 1 (the control). Run 47966002994 failed CP-4/5/6 on the harness (it asserted the keys' `enabled`, which they didn't report before #248) and isn't counted. Rule kept from here: a PIN key's state is checked by its effect on the dots, or by the node's own attributes (#248), never by Maestro's `enabled` alone. The landing head 6542ef6f added only a master merge (`ios/` and tests), not built by this run; it landed on a written waiver.
History: none on the app; a0251d76 🟢 (PR comment 7504246265).

### Release 0.3.1 (5): the pre-internal pass on the version bump (#238) — 0355549d — 🟢 (SB2c's first frame waived) — 2026-12-07 19:17 UTC
Build: master a66756f9 plus `version: 0.3.0+4` → `0.3.1+5` (pubspec.yaml only; #238 landed by fast-forward, so the head is master). All kind prod-release (com.burrowsoft.piggybow, release, R8, not debuggable), built in each job; each run names its APK: A `fbdef53e…`, B31 `d4465c67…`, C `0615da4c…`, C-new `9343ccdf…` · Device: CI emulator, Android 14, zone UTC; the clock moved by root for the reminder and the wait list
Rows: `release-smoke-a.sh`, `release-smoke-b31.sh`, `release-smoke-c.sh`, `release-smoke-c31n.sh`, run one after another. No run-as on a release build: the app's files are read as root (group-231r), every other row reads the screen or Android's own records
| Row / check | Result | Notes |
|---|---|---|
| CI on the bump head, read per test (run 47859389517) | 🟢 | `+4492: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; no tracking dependencies |
| The iOS compile (run 47859389602) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` |
| A: R1-1, R1-1b, R1-2 (run 47860586055, flows dccebca0) | 🟢 | the core flows, a backup and the restore screen; the store build sent and received nothing (rx 0, tx 0) |
| A: the 6c smoke (12 rows) | 🟢 | com.burrowsoft.piggybow at 0.3.1, not debuggable, INTERNET requested (pig tips), no ACCESS_NETWORK_STATE |
| B31: pig tips English-only, TL ×4 + the control (run 47874469469, flows d2c5b86b) | 🟢 | no switch and no AI label in de, pt, es, fr; in English the switch, off: "Off. Home shows your pig's built-in tips." |
| B31: the backup rows BK-1..9 (10 rows) | 🟢 | back up, restore, the wrong password, bad and huge files refused with no crash |
| B31: RV-4 / RV-1 / RV-2, backup v2 on the release build | 🟢 | 9 characters refused; a new file's header version 2, pbkdf2-hmac-sha256, 600000 rounds (sha256 c78fe609bdc5cf92ea88842a4270c06691a949a5de8141d1628dcd0d36a5c457); the Node tool (OpenSSL) opens it, every part's count right (no own category: the store build has no Plus) |
| C: RC-1..RC-7 (run 47885663094, flows c030fe59) | 🟢 | 0.3.0's release rows again, 7 of 7 counted from the log; RC-3's goal now starts at 100 of 100 |
| C-new: KR-1 / 1t, KR-5 / 5t, the focus ring (run 47895493236, flows 3e9216fa) | 🟢 | a ring by Tab, gone after a touch, the focus kept |
| C-new: K-1..K-4, a PIN typed on a keyboard | 🟢 | digits, Backspace, Delete and Enter work; a touch leaves no ring |
| C-new: SB1, SB2, SB2b, the status bar | 🟢 | the app's theme from the first frame |
| C-new: SB2c (phone dark, app Light, the third cold start) | ❌ | first frame, waived: white icons at +0.00 s, 1 of 3 cold starts, the right colour from +0.72 s (run 47890547910) and +0.59 s (run 47895493236); the white first frame was the same in both runs (shots f040ca76, 07b64f69). UX rules the +0.00 s frame to be Android's splash window (inferred: the first captured frame of a cold start, and the same family as SB3's dumpsys-proven splash frame; no window dump at that frame). No text claims the icons; the 0.3.1 notes claim only the launch screen's background. The written waiver: PR comment 7493418190 on #238 (naming 0355549d) |
| C-new: T-B / T-R / T-R1, backup timing | 🟢 | Back up, a full journal with a photo: 3.3–3.7 s (the fast probe). Restore of fixtures/v2-node-pw9.piggybow (sha256 5c418009…): ≤4.8 s. Restore of fixtures/v1-master-pw8.piggybow (sha256 28ddef01…): ≤4.0 s. No ANR from the app (the emulator's launcher showed one at the job's start, closed by the harness) |
| The goal form's above-goal refusal on the release build (run 47880767730) | 🟢 | Already saved 120 over a goal of 100: "That's more than the goal amount.", the form kept open (shot sha256 ae3d6d375b129aba) |
Runs that failed first, each on the harness, fixed and read by the reviewer before its re-run: B31 47866634848 (TL-en asserted the old Off line; RV-2 expected an own category the store build can't make: d2c5b86b), C 47880767730 (RC-3 started a goal above its amount, now refused: c030fe59), C-new 47890547910 (group-227's shots through /sdcard left a media row the photo picker then took, so T-B never ran: 3e9216fa).
After the pass, SB2c again with a window dump at the first frame (group-228p on 0355549d): run 47929003381 (flows 336cbee4): SB1, SB2, SB2b 🟢, SB2c ❌ at the first frame again (3 of 3 runs on 0355549d); run 47936304004 (flows c619d803): 4 pass, but SB2c passed only because the frame burst started late (its first frame was still the launcher), so it is not a fix and the waiver stands. Neither run proves which window drew the first frame: the dump starts after it, with no window focused and Android's splash on top. That check is parked until the 0.3.2 cycle.
History: none on the app; 0355549d 🟢 (PR comment 7493376245). #238 itself landed on a waiver for the landing only, before this pass.

### #233 Backup on iPhone: the phone's own cryptography for version 2 — a29848b4 — 🟢 (Android side; iPhone ⏳, waiver) — 2026-12-07 15:48 UTC
Build: staging debug (plus-owned) built in the job from a29848b4, upgrade from master 80654135 (a v1 build) · Device: CI emulator, Android 14 (API 34), en-US, zone UTC
Rows: `tool/device-rows/group-231.sh` (tests/retro @ dccebca0), the same rows as #231, run again on #233's head to show the Android side unchanged
| Row | Result | Notes |
|---|---|---|
| V1-8: a v1 backup from the old build, the head installed over it, Delete all my data, Restore | 🟢 | the whole journal, the prefs and the photo the same |
| V2-4: 9 characters refused for a new backup | 🟢 | "Use at least 10 characters.", no file, no share sheet, the new hint shown |
| V2-1: a new backup's header | 🟢 | version 2, pbkdf2-hmac-sha256, 600000 rounds, salt 16, nonce 12 |
| V2-2: Android → Node | 🟢 | Node opened the app's file, every part's count right |
| V2-3: Node → Android, resealed under 9 characters | 🟢 | the whole journal, the prefs and the photo the same |
| ⏳ the iPhone's own v2 cryptography | | not reachable on this emulator; covered by a written waiver on the PR |
Runs: 47854144041 (5/0). PR comment 7487542332 (🟢).

### #231 Backup format v2: the key made by the phone — 1e885527 — 🟢 (carried from 1a7083b9) — 2026-12-07 12:04 UTC
Build: staging debug (plus-owned, upgrade from master) and staging release (R8) built in the job from 1a7083b9; 1e885527 merges master into it and its diff over 1a7083b9 is TESTING.md only, so the 🟢 carries · Device: CI emulator, Android 14 (API 34), en-US, zone UTC
Rows: `tool/device-rows/group-231.sh` (data, kind plus-owned) and `group-231t.sh` (timing, kind release). A third implementation of v2, `backup_v2_node.mjs` (Node's crypto, none of the app's code), opens and reseals the app's file on the runner. Passwords are dummies
| Row | Result | Notes |
|---|---|---|
| V1-8: a v1 backup (argon2id, 8-character password) from the old build, the head installed over it, Delete all my data, Restore | 🟢 | the whole journal the same, record by record; the control: n/a (needs upgrade_from) |
| V2-1: a new backup's header | 🟢 | version 2, pbkdf2-hmac-sha256, 600000 rounds, salt 16, nonce 12; the control: version 1 |
| V2-2: Android → Node, the Node tool opens the app's file | 🟢 | every part's count right; the control: Node refuses a v1 file |
| V2-3: Node → Android, a file resealed by Node (9 characters) restores | 🟢 | the whole journal, the prefs and the photo the same; the control: nothing to reseal |
| V2-4: 9 characters refused for a new backup | 🟢 | "Use at least 10 characters.", no file, no share sheet; the control took them |
| T-B: Back up, a full journal with a photo, tap → share sheet | 🟢 | 5.1–5.7 s; master 7e56ddab 2.0–2.4 s; 0fc481d5 before the fix 8.0–23.3 s. Bar: FAIL past 30 s or on an ANR, over 10 s flagged |
| T-R: Restore of fixtures/v2-node-pw9.piggybow on a fresh install | 🟢 | ≤4.6–5.9 s; master refuses it ("made by a newer Piggybow"), as expected |
| T-R1: Restore of fixtures/v1-master-pw8.piggybow (made by master's build) | 🟢 | ≤4.0–5.0 s; master ≤4.2 s |
| ⏳ a phone's timing | | one sample per build on the CI emulator; a phone may differ |
Timing: each wait is bracketed by the device clock (/proc/uptime) before and after each look; for T-B a fast probe (every ~0.2 s, the share sheet focused) gives a ±0.2 s bracket.
Runs: data head 47796131112, control master 4547d4d7 47764170337; timing head 47812132755 and 47802693181, master 47805466351. PR comments 7479872446 (🟢), 7481275405 (timing), 7481432622 (carried to 1e885527).
History: 0fc481d5 ❌ (T-B 8.0–23.3 s, the key step slow) → 1a7083b9 🟢 → 1e885527 🟢 (carried)

### #235 A PIN typed on a keyboard (F-KEY-1) — 6462dc7a — 🟢 (after landing) — 2026-12-07 11:37 UTC
Build: staging debug built in the job from 6462dc7a (#235's landing, now master); control 1007b3b9 (master before #235) · Device: CI emulator, Android 14 (API 34), en-US, zone UTC
Rows: `tool/device-rows/group-235.sh` (tests/retro @ 9b4242ce). Keys go in with `input keyevent`. The digit count is read from the dots' label (`pin-dots`, its content-desc). PIN 1357
| Row | Result | Notes |
|---|---|---|
| K-1: 1 and 3 typed on a fresh lock screen | 🟢 | dots 0 → 2; the control: 0 → 0 (typed digits did nothing) |
| K-2: Backspace, then Delete | 🟢 | dots 2 → 1 → 0; the control: 0 → 0 → 0 |
| K-3: 1 3 5 7, then Enter | 🟢 | unlocked, Home's tabs shown; the control stayed locked |
| K-4: key 5 by touch | 🟢 | 1 dot, no focus ring round the key (dark pixels 555 → 555); the same on the control |
Runs: control 47808621968 (3 red for the right reason, K-4 passing), head 47810390593 (4/0). #235 had already landed; these rows are its device proof after landing, not a merge gate.

### #227 The keyboard focus ring — 67c5822e — 🟢 (16 rows; KR-7 closed on master) — 2026-12-07 08:33 UTC
Build: staging debug built in the job from 67c5822e · Device: CI emulator, Android 14 (API 34), en-US, zone UTC
Rows: `tool/device-rows/group-227.sh` (KR-1..KR-8), `group-227k.sh` (KR-3 alone), `group-227n.sh` (KR-7, KR-8). Each row Tabs to a target and takes three raw captures: focused by key, not focused, and focused again after a touch. `ring_px.pl` counts the new dark pixels round the target's box and sets them against its perimeter. KR-<n>t: after a touch the ring is gone and the focus kept. Flutter doesn't report key focus in uiautomator dumps, so KR-3 is read by pixels over 16 Tab stops
| Row | Result | Notes |
|---|---|---|
| KR-1 / 1t: the Add sheet's Food & drinks tile | 🟢 / 🟢 | a ring inside the tile (+4772, perimeter 1014) / gone after a touch (+0), focus kept; master: no ring (+11) |
| KR-2 / 2t: Home's goal card | 🟢 / 🟢 | +12323 / +0; master +96 |
| KR-3 / 3t: the lock keypad's key 5 | 🟢 / 🟢 | +2813 at one Tab stop / +0; master +4 (perimeter 758) |
| KR-4w / 4wt: Summary, the selected Week | 🟢 / 🟢 | +5653, more outside the segment (4620) than inside (1178) / −187; master +0 |
| KR-4m / 4mt: Summary, the unselected Month | 🟢 / 🟢 | +5456 inside / +0; master +49 |
| KR-5 / 5t: the tab bar's Timeline | 🟢 / 🟢 | +2124 / +0; master +0 |
| KR-6 / 6t: the Add sheet's Spent/Saved (Saved focused) | 🟢 / 🟢 | +11124 (the focused half's tint −31.7, recorded) / +0 |
| KR-8 / 8t: Home's + Add | 🟢 / 🟢 | +3811 / +0 in all three runs; master kept the ring after a touch (+3801) |
| ⏳ KR-7 / 7t: onboarding's Restore (a TextButton) | | not reached: in all three head runs the emulator launcher's own "isn't responding" dialog covered onboarding. The TextButton family is covered by #227's widget tests, with a red control; master kept the ring after a touch (+11109) |
Runs: head 47772218694, 47777708419, 47779434453; controls master 775d1c31 (KR-1..KR-6, runs 47755763193 and 47759962055) and master 182a83b4 (KR-7/KR-8, run 47768473251), every row red for the right reason.
History: fbfb91e2 ❌ (KR-6t: the Spent/Saved ring stayed after a touch, +11112) → 67c5822e 🟢
KR-7 closed (2026-12-07 13:02 UTC) on master 80654135, after landing: `group-227n.sh` (debug, tests/retro @ dccebca0), run 47824379317: KR-7 🟢 (+11109 inside, perimeter 2160), KR-7t 🟢 (+0, focus kept), KR-8 / 8t 🟢. The control: master 182a83b4, run 47768473251 (KR-7t kept the ring, +11109). The harness can now close the launcher's "isn't responding" dialog, but no dialog came up in this run, so that path wasn't exercised.

### #228 The launch screen and status bar follow the app's theme — 7e56ddab — ❌ SB3's first frame (landed on a UX waiver: a first frame drawn by Android's own splash window is accepted) — 2026-12-07 07:01 UTC
Build: staging debug (kind plus-owned) built in the job from 7e56ddab · Device: CI emulator, Android 14 (API 34), en-US, zone UTC
Rows: `tool/device-rows/group-228.sh`. Each cold start reads 9 raw frames, 8 to about +1.6 s and one at about +3 s. For each, `sb_read.pl` reads the status bar's background (cream or ink), whether its icons read on it, and whether the page is the flat launch screen (frames before the app's window, such as the launcher's, are skipped)
| Row | Result | Notes |
|---|---|---|
| SB1: phone light, app Dark | 🟢 | ink from the first frame; master 775d1c31: cream in all 9 |
| SB2 / SB2b / SB2c: phone dark, app Light, three cold starts | 🟢 | cream from the first frame in 3 of 3; master: ink in all 9 |
| SB3: phone light, app Light | ❌ | the first frame: Android's own splash window, its icons not reading; later frames right. The system draws that window before the app's code runs (seen on master too on 4 Dec) |
| SB4 / SB5 / SB6: dark Dark, light System, dark System | 🟢 | |
| SB7: light, Light then Dark in Me, a cold start | 🟢 | ink from the start; master: cream in all 9 |
| SB8: after SB1, Delete all my data, a cold start | 🟢 | the phone's theme again |
| SB9: phone dark, app Light | 🟢 | the home-screen widget stays the phone's (luma 40) |
Runs: control master 775d1c31 (run 47753637327); head run 47766250929 on 7e56ddab, 10/1.
History: 3542ffac 🟢 (9/9; master 4ba37542 5/9) → e2f355e5 ❌ (SB2's first frame, a race) → 7e56ddab ❌ SB3's first frame only, the system splash window; landed on a UX waiver (a first frame drawn by Android's own splash window is accepted). The 4 Dec shots expired under the 3-day artifact retention, so the pair was re-run to get pictures.

### Release 0.3.0 (4): the pre-internal pass on the version bump (#226) — 4ba37542 — 🟢 — 2026-12-04 02:44 UTC
Build: master d98d4cb plus `version: 0.2.1+3` → `0.3.0+4` (pubspec.yaml only). All kind prod-release (com.burrowsoft.piggybow, release, R8, not debuggable), built in each job; the build isn't byte-identical across jobs, so each run names its APK: A `0a13ccc2…`, B `fd0ca12b…`, C `4adce02a…`, RC-5c `226bf4f9…` · Device: CI emulator, Android 14, zone UTC; the clock moved by root for the reminder and the wait list
Rows: `release-smoke-a.sh`, `release-smoke-b.sh`, `release-smoke-c.sh`, `release-smoke-c5c.sh`. No run-as on a release build: every row reads the screen or Android's own records
| Row / check | Result | Notes |
|---|---|---|
| CI on the bump head, read per test (run 47145489217) | 🟢 | `+4386: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; no tracking dependencies |
| The iOS compile (run 47145489186) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` |
| A: R1-1, R1-1b, R1-2 (run 47145523699) | 🟢 | the core flows, a backup and the restore screen; the store build sent and received nothing (rx 0, tx 0) |
| A: the 6c smoke (12 rows) | 🟢 | com.burrowsoft.piggybow at 0.3.0, not debuggable, INTERNET requested (pig tips), no ACCESS_NETWORK_STATE; the smoke, journal, goal, onboarding and lock flows; the reminder posted |
| B: pig tips English-only, TL ×4 + the control (run 47145567367) | 🟢 | no switch and no AI label in de, pt, es, fr; the switch in English |
| B: the backup rows BK-1..9 | 🟢 | back up, restore, the wrong password, bad and huge files refused with no crash |
| C: RC-1 a challenge, RC-2 a receipt photo, RC-3 the share sheet, RC-4 the language switch, RC-6 the shortcut, RC-7 the wait list (run 47151414727) | 🟢 | this release's new native paths on the store build |
| RC-5c the reminder's "Add a spend" (run 47251511680) | 🟢 | `dumpsys alarm` holds the app's 20:00 alarm after the start's re-plan (an inexact alarm: window +1m47s); the reminder posts inside it; its "Add a spend" opens the Add sheet |
History: RC-5 ran twice before RC-5c and is counted inconclusive: first on a day that already had an entry (no reminder is due then), then with a poll that ended about 5 s short of the alarm's window.

### Train G2 (#221, #222, #217) on its head train/g2 — caf198a4 — 🟢 #221, #217 (#222 by waiver) — 2026-12-03 15:28 UTC
Build: the train on master 5f58670 (0 behind): `9e313e3` #221 at 39001f94, `05428e5` #222 at 2675ac37, `073a007` #217 at 4568e6bd, `caf198a` the train's goldens. #221's merge identical to Git's automatic merge; #222's and #217's differ in test/goldens/manifest.json only, read by the Reviewer. Debug APK built in each job from caf198a: `ee844b175c331e0e504e4550f7db3d9e606fa8020173bfb5f0ffc17fa3d80b52` · Device: CI emulator, Android 14; group-221 in zone Asia/Bangkok with the clock moved by root, group-217 in UTC with the hardware keyboard's own key events
Rows: `group-221.sh` and `group-217.sh`, flows at f8b3d76e. Each first ran on master and went red there (the control)
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47134097271) | 🟢 | `+4382: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; the draft, focus-ring and paywall tests named |
| The iOS compile on the train's head (run 47134106000) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` |
| #221 WD-1 the draft names the want (run 47135781860) | 🟢 | `"want"` = the Shoes want's key while the picker is open. On master: none |
| #221 WD-2 force-stopped with the picker open | 🟢 | the process gone; the next start rebuilt the sheet from the draft (50, the note Shoes), and Add saved it |
| #221 WD-3 the want answered | 🟢 | `added`, its `entry_id` the one new spend; Home asks no more, also after a relaunch. On master (run 47133069390): left `waiting`, Home asking again |
| #217 FR-4 / FR-5 / FR-6 the ring on Me's rows (run 47135793891) | 🟢 | on the two switch rows and the currency row, each focused by Tab. On master (run 47133167943): no ring |
| #217 FE-4 / FE-5 / FE-6 the ring off the screen's edges | 🟢 | its side lines 3.8 dp from the left (the 2 dp line's anti-aliased edge) and 4.2 dp from the right. On the PR's earlier head 2e1fac8f: 0 dp |
History: group-221's first WD-2 used "Don't keep activities"; on master it passed too (run 47130088459), as that setting keeps the process and the sheet with it, so the row now force-stops instead. Rule since then: a row proving a fix runs on master first and must go red there.

### Train G1 (#215, #216) on its head train/g1 — 5f586706 — 🟢 ×2 — 2026-12-03 14:41 UTC
Build: the train on master 4a34400 (0 behind): `dde5ecd` #215 at 1e514bbd, `0b92c4b` #216 at 2126d6cb, `5f58670` the train's goldens (test/goldens/manifest.json only). Both merges identical to Git's automatic merge. APKs built in each job from 5f58670: plus-owned `6b6bca4d61e25169cf59a034a90731c129a06d2e0a70a787b8756496c6e89a07`, debug `4418a5f5eb635625d2b647de3a4cee1bf5f10d6a29d15f63906810af1be9a2e2` (`switch_kind`: no Plus in the build) · Device: CI emulator, Android 14, zone UTC, Pixel Launcher; a real home-screen widget placed
Rows: `group-215.sh` over `group-205.sh` (flows at e033f540), `group-213.sh` (flows at ce8653e0)
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47122302445) | 🟢 | `+4360: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; the shortcut, widget and platform-text tests named |
| The iOS compile on the train's head (run 47122312496) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` (#216's iPhone side) |
| #215 LA-6 the shortcut over an open, filled sheet (run 47122406606) | 🟢 | the same activity and the sheet with everything kept, the photo too (F-LA-1's fix) |
| #215 LA-6i the same with Sleepy as the icon (Happy's entry off) | 🟢 | the same activity record and task before and after, everything kept |
| #215 S215-6 / S215-5 | 🟢 | the non-exported first stop starts, then `.PiggybowActivity` each time (never an alias); Recents unchanged by a use |
| #215 LA-1..LA-7, LA-3c/3w, LA-5c/5w, LA-6w | 🟢 | the shortcut, the reminder, the widget, the lock and a plain launch as before |
| #216 WG-1 / WG-0 / WG-2 (Android's widget through the changed bridge; run 47122414805) | 🟢 | the Plus build's snapshot with "$5.00" (the widget shows it); still there after the build without Plus; gone after Delete everything |

### Train F1b (#207, #214) on its head train/f1b — 4a34400c — 🟢 #207 (#214 by waiver) — 2026-12-03 13:53 UTC
Build: the train on master 593e922 (0 behind): `c9e99af` #207 at d72a4813, `3c0723f` #214 at e03247fe, `4a34400` the train's goldens (test/goldens/manifest.json only). Both merges identical to Git's automatic merge. Debug APK built in the job from 4a34400: `5085e8adc01a73567916730c25a1177c3f9cafb5b568c08a289d0a99df5e475e` · Device: CI emulator, Android 14, zone UTC; the hardware keyboard's own key events
Rows: `group-207.sh`, flows at cd30bbb7. The message's life read from the screen's pixels (raw screen captures), not through accessibility
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47115155016) | 🟢 | `+4353: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; the action-message tests named |
| The iOS compile on the train's head (run 47115164140) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` |
| #207 UT-1 by touch (run 47117839588) | 🟢 | the wait list's "Removed." on screen at 7.8 s, gone at 8.6 s: 8 s |
| #207 UT-2 Android's "Time to take action" at 30 s | 🟢 | on screen at 29.7 s, gone at 30.3 s: the phone's answer through PiggybowActivity's `actionTimeout` |
| #207 UT-3 by keyboard | 🟢 | Undo takes the focus, the message stays (on screen at 16.7 s), and Enter on Undo brings the row back as it was |
History: on the PR's earlier head 2f36c05, run 47106874430 timed the message through accessibility dumps and read it wrong both ways (a dump can hold a half-built tree); timed by pixels (run 47110099740) it read as here. On this head, run 47115238561's UT-3 read the focus from a dump 1 s in, which had no Undo node while the shot showed its ring; the focus is now read from the settled screen.

### Train D (#210, #211, #212, #213) on its head train/d — 593e922a — 🟢 #213 (the others by waiver) — 2026-12-03 12:12 UTC
Build: the train on master cd8fea1 (0 behind): `b541c22` #210 at 8684824b, `27417ca` #211 at 48793f2f, `066ee18` #212 at d5a84cd6, `3bfc3ec` #213 at 37b73e0b, `593e922` the train's goldens (test/goldens/manifest.json only). All four merges identical to Git's automatic merge (`git merge-tree --write-tree`). APKs built in the job: plus-owned `7057c20204a31d43b2baa207c5acaa67c1e21a452a0690369744ae8daae32896`, debug `d0d3245916b4d1a8043150ee0d824b5c6aace409aa485bfb9b10b2798fd75558` (`switch_kind`: no Plus in the build) · Device: CI emulator, Android 14, zone UTC; a real home-screen widget placed
Rows: `group-213.sh`, flows at ce8653e0
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47100547217) | 🟢 | `+4294: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `widget_clear_test.dart` and `widget_sync_test.dart` named |
| The iOS compile on the train's head (run 47100554460) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` |
| #213 WG-1 Plus on (run 47101078501) | 🟢 | a first spend of 5, the widget placed: `shared_prefs/piggybow_widget.xml` holds the snapshot with `"spentToday":"$5.00"` |
| #213 WG-0 the build without Plus, in place | 🟢 | the same uid; the snapshot still there with the spend (the case F-WG-1 is about) |
| #213 WG-2 Delete everything in it | 🟢 | shared_prefs listed: no `piggybow_widget.xml`. On master cd8fea1 (the control, run 47101085088): still there with the spend |
History: run 47099265288 (the control) used plus-rows as "without Plus"; its widget sync rewrote the snapshot to the plus state, not the case. The rows now use the debug build; run 47100628502 was cancelled for the same reason.

### Train E (#186, #168) on its head train/e — cd8fea1d — 🟢 ×2 — 2026-12-03 11:07 UTC
Build: the train on master ff409a4 (0 behind): `1bcc7f0` #186 at 020bcdad, `a752643` #168 at 4a6f177c, `cd8fea1` the train's goldens (test/goldens/manifest.json only). Merges checked against Git's automatic merge (`git merge-tree --write-tree`): #186's identical; #168's differs only in test/goldens/manifest.json, read by the Reviewer. APKs built in each job: plus-owned `857c7fb128754c3939d97f1ad81c2d07fb2e7a145217137074b3af626cacca21`, plus-rows `14a07755e6b6fb1720004e613b7b753f086dcbde5559ece546cc83e0998c93fc` (`switch_kind`, Plus off); master ff409a4 plus-owned `3bc3780576ecb31ece52cc8d0c0d4c63f2b5e2ef14d2944605e1ac79969972de` as `upgrade_from` · Device: CI emulator, Android 14, zone UTC, Pixel Launcher; for the reminders the clock moved by root
Rows: `group-186p.sh` and `group-186n.sh` (flows at 9078b6bf), `group-168.sh` (flows at 89ebef09)
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47081616872) | 🟢 | `+4274: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; every changed test file named (the app icon's four, the goal share's two with both outfit tests, the goal share goldens, the backup snapshot) |
| The iOS compile on the train's head (run 47081625687) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` |
| #186 IC-1 update in place from master (run 47081771676) | 🟢 | the same uid; the home-screen icon kept and opening the same journal; "Add a spend" on its long-press; one drawer entry |
| #186 IC-3 / IC-4 Sleepy | 🟢 | Me's row at once; the launcher entry unchanged while the app is in front, `.IconSleepy` alone after Home; one steady process; the long-press shortcut works |
| #186 IC-6 / IC-5 / IC-8 / IC-9 | 🟢 | Plus ended: "Happy for now · Sleepy comes back with Plus" and Happy on the next leave, Sleepy again with Plus; Happy picked again; Delete all my data → Happy; a backup restored → Happy (the choice isn't in it) |
| #186 IC-10 the sheet in German at text ×2 | 🟢 | each name beside its picture with its Plus pill, "Begeistert" whole (shot looked at) |
| #186 IC-7b / IC-7r a reminder posted while the switch waited, tapped after it (run 47084086706) | 🟢 | its body and its "Add a spend": the Add sheet on Spent, in the same activity record and task as at the leave; Back: nothing saved. On the PR's earlier head 7d38f450 (the control, run 47079861545): Android started the disabled `.MainActivity` and nothing opened |
| #186 IC-7i the pending intents at each post | 🟢 | `PiggybowActivity` and the plugin's receiver, never a launcher alias (on 7d38f450: `MainActivity`) |
| #186 IC-7w / IC-7d / IC-7s / IC-7n | 🟢 | the widget's "+" after the switch; one Piggybow in the drawer after the switch, an app restart and a launcher restart; App info → Open; a reminder posted after the switch |
| #168 GS-1 / GS-2 / GS-2a / GS-4 / GS-5 (run 47088804518) | 🟢 | Share between "Start a new goal" and "Done"; the card "Rainy day / Reached in December 2026 with Mochi", no amount or day until Show amounts ("$120.00 saved"); the same card from Me → Reached goals; no Share on a goal not reached |
| #168 GS-3 / GS-3p Share | 🟢 | the system's sheet; `cache/export/piggybow-goal.png` (1163×1494, IHDR, sBIT, IDAT, IEND) while it's open, gone after Back; the sheet's preview an image, no text |
| #168 GS-6 / GS-6c the outfit on the card | 🟢 | Beanie with Plus on: another picture (shot: the pig in the beanie); None again: the plain card byte for byte; Beanie kept with Plus off: the plain card byte for byte |
| #168 GS-3c / GS-3d the share plugin's own copy (F-SHARE-1) | 🟢 | `cache/share_plus/piggybow-goal.png` after Back; none after a force-stop and a cold start; cache/ empty after Delete everything |
History: group-186n's first IC-7b/IC-7r opened the app before the tap, which cancels a shown reminder (runs 47073082139, 47075215489: not counted); run 47076776344 on 21c4fed (the fix) read the body tap's Add sheet as "no tabs" (the row fixed). group-168: runs 47072464491 (on a4fecc78) and 47085439151 failed on the row script (the device's month quoted; a tab's own pages left open); each fixed.

### master: the year-in-review card's shared file (F-SHARE-1) — ff409a49 — 🟢 — 2026-12-03 09:40 UTC
Build: debug built in the job from ff409a49, APK sha256 `e92515036add9e96be42c35a496b49ac7639f1440774bf7d5c66fd74c36adae3` · Device: CI emulator, Android 14, zone Asia/Bangkok, the date set by root to 1 Dec 2026; fixture YEAR_FULL
Rows: `group-122s.sh` (flows 122s, 122x, 122y, 122z), flows at cc05e220
| Row / check | Result | Notes |
|---|---|---|
| GS-3y Send (run 47076415529) | 🟢 | the system's sheet; `cache/export/piggybow-2026.png` (52591 bytes) while it's open, gone after Back |
| GS-3ys the share plugin's own copy | ⚪ | `cache/share_plus/piggybow-2026.png` after Back (kept on purpose for the receiving app) |
| GS-3yc the cold-start sweep | 🟢 | after a force-stop and a cold start, cache/ holds no share_plus or export |
| GS-3yd Delete everything | 🟢 | cache/ empty; files/ only a fresh journal and the profile marker |

### Train C (#181, #164, #169) on its head train/c — 99a53c6e — 🟢 ×3 — 2026-12-03 08:53 UTC
Build: the train on master 66cbe1ef (0 behind): `7ad2ec7` #181's head (its branch already merged with master), `89af8f6` #164 at aca7397a, `99a53c6` #169 at 67ac392c. All three merges identical to Git's automatic merge (`git merge-tree --write-tree`). Debug APK built in each job: `e92515036add9e96be42c35a496b49ac7639f1440774bf7d5c66fd74c36adae3` · Device: CI emulator, Android 14, zone UTC; for #181 a low-RAM emulator (`ram` 2048, MemTotal 2534120 kB, heapgrowthlimit 192m)
Rows: `group-lowram2x.sh` and `group-169.sh` (flows at 904a6a1d), `group-164.sh` (flows at 8f080a88)
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47057525039) | 🟢 | `+4138: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; master 66cbe1ef's 4095 plus exactly the 43 test declarations the train adds (the two quick #169 files that don't print by name are in the count) |
| The iOS compile on the train's head (run 47057531024) | 🟢 | "Xcode build done"; `package:cryptography: not in the binary` |
| #181 LR-2 Delete everything → Restore, 16 photos, a 31.7 MB file (run 47057652912) | 🟢 | "Your journal is back.", 16 photos back, each opened in the viewer; alive, no ANR |
| #181 LR-2m the restore's rise under 2× the file | 🟢 | PSS +38 MB = 1.19×, RSS +60 MB = 1.88× (on #177's master build: 2.86× / 3.14×) |
| #181 LR-3 / LR-4 the restore's copy | 🟢 | none left in cache/restore after a restore; gone after Back with no restore |
| #181 LR-1 Back up | 🟢 | the file made, alive, no ANR |
| #181 LR-1m the backup's rise under 2× the file | ❌ not this PR | PSS 3.17×, RSS 3.30×: as on #177 (F-LR-1, waived there); this PR leaves the backup side as it was |
| #164 DR-1 the draft while the picker is open (run 47066654199) | 🟢 | `entry_draft.json` written as the pick begins (12, "Lunch receipt"), gone once it answers |
| #164 DR-2 an ordinary pick, then Add | 🟢 | Timeline's row with "Has a receipt photo"; stored photo 5f136abc510e0405, 122459 bytes, 750×1600 |
| #164 DR-3 closed during the pick | 🟢 | the next start reopens the sheet as typed; Add saves it; the draft gone |
| #164 DR-3d "Don't keep activities" on (emulator only) | 🟢 | the pick comes back to a new screen with the sheet as typed and the photo; Add saves it |
| #164 DR-3c that photo stored like an ordinary pick | 🟢 | byte for byte DR-2's |
| #164 DR-4 / DR-6 / DR-5 | 🟢 | the lock first, then the sheet; Delete all my data removes a waiting draft; a draft 25 hours old is dropped |
| #164 DR-3k killed while paused under the picker | ⚪ | the emulator drops the screen, so the pick goes nowhere; the sheet back without the photo. The camera's full-screen path is a phone row |
| #169 AL-1 / AL-2 / AL-3 Android's app lock (run 47061124085) | 🟢 | a PIN set and asked after a cold start; the old PIN refused after a change ("Wrong PIN. Try again."); lock off, no lock screen after a cold start. The iPhone side is a row on a real iPhone before any iPhone release |
History: group-164's runs 47057658771 (DR-6) and 47062579821 (DR-3d) failed on the row scripts (Back pressed before the sheet appeared; the amount read while the restored sheet was scrolled to its photo). Each fixed in the rows, then run again.

### Train B (#183, #184) on its head train/b — 66cbe1ef — 🟢 ×2 — 2026-12-03 07:04 UTC
Build: the train on master 25065ea (0 behind): `08f1b03` #183 at 705b1f69, `ad5f145` #184 at a36a57c8, `66cbe1e` the train's goldens (the outfit sheet's shots). Merges checked against Git's automatic merge (`git merge-tree --write-tree`): #184's identical; #183's differs only in test/goldens/manifest.json's provenance header, read by the Reviewer. APKs built in each job: plus-rows `90590c261af884550cef321639b17250402eb99beab04dca9e1441129d25f68c` (also #184's `switch_kind`, Plus off), plus-owned `362a99b7de00d0c1d8d336c76ede1a8e493b56cd9ec5e3a367c5ff6178ada4ba`; master 25065ea plus-owned `5051e9b57f8051dfdfcf3853ca5c6a898f58913bee4857271d25b1a7b5231ef7` as `upgrade_from` · Device: CI emulator, Android 14, zone UTC; December (the Santa hat's season), then the clock moved to 7 January by root
Rows: `group-183.sh`, `group-184.sh`, flows at 0ce97939
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47049826854) | 🟢 | `+4095: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `plus_screen_test.dart` and the three outfit tests named |
| #183 PY-en-US / de-DE / es-ES / fr-FR / pt-BR (run 47051197426) | 🟢 | the yearly plan's renewal line in each language, the ARB's own words, under the price line inside the plan's box (the paywall's id read first) |
| #183 PY-W German, 320 dp, text ×2 | 🟢 | the same line, whole, under the price line (shot looked at) |
| #184 OF-0 master (schema 7) → the train in place (run 47049951270) | 🟢 | the same uid; the whole journal the same record by record, the plans and the prefs too; no outfit |
| #184 OF-5 master's backup on the train | 🟢 | a fresh install, Restore: the whole journal the same, plans and challenge included; no outfit |
| #184 OF-1 Plus on | 🟢 | None and the six offered; Beanie: Me's row, the pref, and Home's pig wears it (shot looked at) |
| #184 OF-3 Plus off (the plus-rows build, in place) | 🟢 | the pref kept, Me's row "None for now · Beanie comes back with Plus", the pig without it; Bow opens the paywall; Plus again: Beanie worn |
| #184 OF-4 the outfit through a backup round trip | 🟢 | Delete everything, Restore: the journal and the prefs the same; then Delete everything alone: the outfit gone |
| #184 OF-2 the Santa hat out of season | 🟢 | chosen and worn in December; on 7 January the pref gone, Me's row None, not offered |
| #184 OF-6 the schema-8 file on master's build | 🟢 | "This backup was made by a newer Piggybow."; no Replace; the journal as it was |

### #215 The home-screen shortcut keeps an open, half-typed spend — 21f6dbd1 — 🟢 — 2026-12-03 06:36 UTC
Build: plus-owned built in the job from 21f6dbd1 (master cdf51fe3, 0 behind then; a landing head needs its own run), APK sha256 `5cd8562347075577d384d233eb54b5561c738d2528671caaf7386503fd46a38a` · Device: CI emulator, Android 14, zone UTC; a real home-screen widget placed
Rows: `group-215.sh` over `group-205.sh`'s rows, flows at 212d0c5e
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 47023422653) | 🟢 | `+3945: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `add_shortcut_test.dart` 11 → 13 tests (quick tests don't print by name) |
| LA-6 the shortcut over an open, filled sheet (run 47047154083) | 🟢 | the same activity (the same record and pid before and after) and the same sheet, everything in it read in view, the photo too. On master: a new activity, all of it lost (F-LA-1) |
| S215-6 the launcher starts the non-exported first stop | 🟢 | Android's START lines: `.AddSpendShortcutActivity` with `flg=0x1000c000`, which starts MainActivity with NEW_TASK alone; no permission denial |
| S215-5 a shortcut use adds nothing to Recents | 🟢 | Piggybow's Recents entries 2 → 2 around one more warm use; the first stop never listed |
| LA-6w the widget's "+" over a filled sheet | 🟢 | the same activity, the sheet kept |
| LA-1 / LA-2, LA-4w / LA-4c, LA-7w / LA-7c | 🟢 | the sheet on Spent, empty, one sheet; Back: Home with its tab selected; nothing saved |
| LA-3c / LA-3w the app lock on | 🟢 | the lock first with no sheet in view, then the sheet after the PIN |
| LA-5c / LA-5w a plain launch, cold / warm | 🟢 | Home, no sheet |
History: run 47029977668: LA-6, LA-6w and S215-5 failed on the row script's reading (the photo read at different scroll positions; the overview's cards counted, which carry no names), each fixed. Run 47046061538 stopped in its set-up on another app's "isn't responding" dialog.

### Train A (#178, #179, #180) on its head train/a — f7f23eba — 🟢 ×3 — 2026-12-03 05:54 UTC
Build: the train on master b14833f (0 behind): `bc17b38` #178 at b8ca38c, `4b91569` #179 at 4c70c64, `a376656` #180 at e58509b, `f7f23eb` the train's goldens. Merges checked against Git's automatic merge (`git merge-tree --write-tree`): #178's identical; #179's and #180's differ only in test/goldens/manifest.json's provenance header, read by the Reviewer. APKs built in each job: plus-owned `aaa4ae5e9f409046e0426461746eee9dbfeced147b95e8296c99203a557b211f`, debug `d0020e520ebed0cc26b9002279c4f66fa20bafb7427b91394e8d2ff0a9e7870e`, plus-rows `5c4b795de4ebf9e7a594ef518c522dbf8fb2623b433b103a8a545b406696dc6b`; master b14833f plus-owned `3de0cc8c82f04826f89684339d77f1fcd1b21e435e482462d285c4748097e655` as `upgrade_from` · Device: CI emulator, Android 14, zone UTC
Rows: `group-178.sh`, `group-179.sh`, `group-180.sh` (180f / 180p), flows at 3a40da8c / 212d0c5e
| Row / check | Result | Notes |
|---|---|---|
| CI on the train's head, read per test (run 47035239030) | 🟢 | `+4060: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; the category plans and month calendar tests named |
| #178 PL-0 master (schema 6) → the train in place (run 47038345338) | 🟢 | the same uid; the whole journal the same record by record; no plans |
| #178 PL-1 master's schema-6 backup on the train | 🟢 | a fresh install, Restore: the whole journal the same |
| #178 PL-2 the train's round trip with plans | 🟢 | three plans read back as 5000/1000/2000 minor units; Back up (schema 7), Delete everything, Restore: the journal and the plans the same; Summary's Monthly plans card on Month |
| #178 PL-3 the schema-7 file on master's build | 🟢 | "This backup was made by a newer Piggybow."; no Replace; the journal as it was |
| #179 CP-1..CP-5 (run 47039794662, en-TH) | 🟢 | the plans set on Me; Summary on Month: "฿20.00 of ฿50.00", "Plan reached" (never "15.00 of"), "฿0.00 of ฿20.00"; no red in the card (the card in the dump) |
| #180 CAL-1 without Plus (run 47042483009) | 🟢 | the calendar toggle opens Plus's paywall; back, the list |
| #180 CAL-2..CAL-4 with Plus (run 47043917596) | 🟢 | the month calendar, today ringed; the day's sheet over the tabs; Back closes it |
History: on this head, runs 47035376786 (PL-2) and 47038311381 (CP-2..4) failed on the row scripts (the plans card looked for on Week; a row's label read only to its line break); 47035421723 was cancelled for the same flow. Each fixed in the rows, then run again.

### #174 Gentle challenges: the page, Home's line and the pig's moment — b4478c8a — 🟢 — 2026-12-03 03:26 UTC
Build: plus-owned built in the job from b4478c8a (master cdf51fe3, 0 behind), APK sha256 `b5b5d41aeaa86de7535e5ae266cff3db4f92fa90ebdd64aba62b2e0d781a56ff` · Device: CI emulator, Android 14, zone UTC; the clock set by root (Thu 3 Dec on); hardware keys as the keyboard's own events
Rows: `group-174.sh` (flows 174s, 174n, 174l, 174o, 174b, 174x, 174h, 174w, 174st, 174k, 174d, fj_full, 142b, 142c, 162c), flows at 54038ece
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 47019036151) | 🟢 | `+3977: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `challenges_ui_test.dart` named |
| CH-1 / CH-2 / CH-5 Start, a spend, a day with nothing (run 47022054171) | 🟢 | "0 of 7 days" → "1 of 7 days" on the page and Home's line, and the same after a day with nothing; no guilt word |
| CH-9h / CH-9m Back from the page | 🟢 | Home again (its tab selected), Me again (its tab selected) |
| CH-3 / CH-4 Stop | 🟢 | one tap, no question or Undo; no line on Home where it sits (the week card in view with room below) |
| CH-6 the pig's moment | 🟢 | "You did it: No-spend weekend." once; not again after a relaunch; Done lists it with its month |
| CH-7 a full-journal backup | 🟢 | every store the same record by record, one challenge on and one done kept |
| CH-8n / CH-8k / CH-8w | 🟢 | each control its own node; the keyboard ring on Stop and Start; German at 320 dp, text ×2, no text cut (the page in every dump) |
History: 7f9a89d: CI red (a test helper's timing). 48ae196: run 47010597508's CH-8w read Me, not the page (the row script never reached it), so it didn't count; run 47016184769's CH-4/CH-6 failed on the row script's capture (dumps: the line truly absent). b4478c8a: the merge of master cdf51fe3, app code unchanged.

### master: pig tips in English only, as a consent gate — cdf51fe3 — 🟢 — 2026-12-03 03:00 UTC
Build: tips-mock built in the job from cdf51fe3 (AI tips on, sent to a mock tips server on the runner that logs every request), APK sha256 `9c27c18f86461e833f23d6fe0ded52df5f8cc5880969349a927a4d26f51bfed8` · Device: CI emulator, Android 14, zone UTC; the clock moved a day at a time by root
Rows: `group-94l.sh` (flows 94f, 94a, 94b, 94h; subflow absent), flows at 4a2203da
| Row / check | Result | Notes |
|---|---|---|
| TLF-de-DE / pt-BR / es-ES / fr-FR, fresh (run 47019033564) | 🟢 | the app in that language (Me's tab from its own ARB: Ich, Eu, Yo, Moi); no AI tip anywhere on Home (the whole page scrolled); no pig tips switch down Me's whole list; the mock heard nothing |
| TLC the English control | 🟢 | Yes: one signup, one tip call (language "en"), the written tip with "Written by AI" |
| TLS-de-DE / pt-BR / es-ES / fr-FR, tips on from English, then each language on a new day (a call due) | 🟢 | the same checks; no request of any kind in those four sessions (the mock's whole log read) |
| TLB back to English on a new day | 🟢 | one new tip call and the written tip again: the language held the calls back |
History: flow 94f's Home check now scrolls the whole page before calling the AI tip absent (its earlier runs looked at Home's top only). While tips are on and the app is in another language, Me offers no switch to turn them off (F-TIPS-OFF-1, for #189).

### #205 Siri's "Add a spend in Piggybow" (iOS); Android's shared Add path — cdf51fe3 — 🟢 — 2026-12-03 02:19 UTC
Build: plus-owned built in the job from cdf51fe3 (master a4cf11d6, 0 behind), APK sha256 `571f573dbc18a915bc8dd0ae9f4df18870990648bf4243fce532e59f5359df77`; master a4cf11d6 as the control (`upgrade_from`), APK sha256 `b055d525cc46e45ce3429e2d42a8987d7e7bb3a8d11b63369082b6ba9f9fdaa0` · Device: CI emulator, Android 14, zone UTC; a real home-screen widget placed; the reminder made to post by moving the clock
Rows: `group-205.sh` (flows at 73e61a95) and `group-205s.sh` (flows at a901fd30)
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 47005707184) | 🟢 | `+3943: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `add_shortcut_test.dart` and `voice_add_test.dart` named |
| LA-5c / LA-5w a plain launch from the icon, cold / warm (runs 47008248987, 47012912950) | 🟢 | Home, no sheet |
| LA-1 / LA-2 the launcher's shortcut, cold / warm from Me | 🟢 | the sheet on Spent, empty, one sheet; Back: Home with its tab selected; nothing saved |
| LA-4w / LA-4c the reminder's "Add a spend", warm / cold | 🟢 | the same |
| LA-7w / LA-7c the widget's "+", warm / cold | 🟢 | the same |
| LA-3c / LA-3w the app lock on: the shortcut cold; the "+" | 🟢 | the lock first with no sheet in view, then the sheet after the PIN (the locked widget has no "+": its own intent sent) |
| LA-6w the "+" over an open, filled sheet | 🟢 | the same activity on master and here; the original sheet kept (note, Food, photo), nothing over it (read from the dump and the shots: the row's helper wanted the scrolled-away amount) |
| LA-6 the shortcut over an open, filled sheet | ⚪ | the same as master: a new activity, what was typed lost (F-LA-1, pre-existing; #215, not landed yet, is its fix) |

### master: #206's backup with the wait list — 76070e9 — 🟢 (post-landing) — 2026-12-03 00:15 UTC
Build: plus-owned built in the job from 76070e9, APK sha256 `02a002159fdda84416f43b0d13410ee5623190f455492e60bcfb5a213644996f` (the same as on #206's head: the same commit) · Device: CI emulator, Android 14, zone UTC
Rows: `group-bk.sh`, flows at 037e27f5
| Row / check | Result | Notes |
|---|---|---|
| BK-1 a full round trip (run 46996722042) | 🟢 | Back up (52645 bytes), Delete everything, Restore: every store the same record by record (categories 1, entries 2, goals 1, repeats 1, settings 5, wants 1), the pig's name, the photo's name and sha256. F-BK-1 closed |

### #170 The gentle challenges' rules and the backup's schema 6 — fa12b127 — 🟢 — 2026-12-03 00:03 UTC
Build: plus-owned built in the job from fa12b127 (merges master 76070e9; 0 behind), APK sha256 `8166609b070756bb311a8ccba741d024a1d5dbc0cd226d45012d50176d428fed`; the older build master 76070e9 (schema 5) as `upgrade_from`, plus-owned, APK sha256 `c8bd2cb05c215fc11bf8ccb40f093816865ee75b228bfb5767458c1b99ebfd49` · Device: CI emulator, Android 14, zone UTC
Rows: `group-170.sh` (flows 150s, fj_full, 142b, 142c, 186r, 163n, 170w, 137a, 142e, 170t), flows at 037e27f5; a generated test receipt the only picture. #170 has no challenge screen: a challenge is put on by writing the journal's own settings records with the app stopped. The journal is compared store by store, record by record
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46933980557) | 🟢 | `+3926: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; `challenges_test.dart` and `backup_snapshot_test.dart`'s "a schema 5 file, from before the gentle challenges, still restores" named |
| CB-1 a schema-5 backup on this build (run 46996672728) | 🟢 | a full journal on master's build, Back up (52649 bytes); this build freshly installed, Restore: every store the same (categories 1, entries 2, goals 1, repeats 1, settings 5, wants 1), the pig's name, the photo's name and sha256; no challenge on, none done |
| CB-2 this build's round trip with a challenge on | 🟢 | wait_wants on, note_seven_days done; Back up (52713 bytes), Delete everything, Restore: every store the same (settings 7 with both challenge records, wants 1) |
| CB-3 this build's schema-6 file on master's build | 🟢 | "This backup was made by a newer Piggybow. Update the app, then try again." (shot looked at), no Replace asked, the same process, the journal as it was |
History: an earlier CB-1 on this PR led to F-BK-1 (a want missing after a restore), seen in the file's size and the code, then confirmed on master's build; fixed by #206 and merged in here.

### #206 A backup keeps the wait list (F-BK-1) — 76070e9 — 🟢 — 2026-12-02 17:29 UTC
Build: plus-owned built in the job from 76070e9 (master 479f8ec, 0 behind), APK sha256 `02a002159fdda84416f43b0d13410ee5623190f455492e60bcfb5a213644996f` · Device: CI emulator, Android 14, zone UTC
Rows: `group-bk.sh` (flows 150s, fj_full, 142b, 142c), flows at 037e27f5; a generated test receipt the only picture. The journal is read from its file before and after and compared store by store, record by record
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46930332074) | 🟢 | `+3914: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; `backup_snapshot_test.dart`'s "every part of the journal comes back through a sealed file" and `backup_photos_test.dart`'s "backUpToFile keeps the wait list" named |
| BK-1 a full round trip (run 46932429346) | 🟢 | a record of every kind: an own category, an entry with its photo, a repeating spend and its entry, a goal, a want, the round-up switch, the pig's name; Back up (52645 bytes), Delete everything, Restore: every store the same (categories 1, entries 2, goals 1, repeats 1, wants 1, settings 5), the pig's name the same, the photo the same name and sha256 |
History: F-BK-1 was found on #170's backup rows. The same BK-1 on master 479f8ec (runs 46923380275 and 46925991592) differed only in `wants/<id>: missing after`, the want this PR keeps. #163's own backup rows (WB-1/2) had checked only an entry and its photo, so they missed it; since then every backup row compares the whole journal.

### master: #198's Timeline search close, its own node — ba78225 — 🟢 (post-landing) — 2026-12-02 15:26 UTC
Build: debug built in the job from ba78225, APK sha256 `d7475df60367f74ab30b9084a0b98da6260f646eff4ae55e1ff4c9ca1c38b2e0` · Device: CI emulator, Android 14, zone UTC
Rows: `group-198.sh` (flows 198o, 198c, 84a), flows at 4e97e1c1
| Row / check | Result | Notes |
|---|---|---|
| TS-1 the ✕ its own node (run 46911845428) | 🟢 | with Search open, `tl-search-close` a clickable Button, "Close search", [943,275][1070,401]; the field (`tl-search-field`, [42,275][1070,401]) no longer carries it; a tap on it by its node closes the search, Search and the row back (shots looked at) |
| TS-2 typing by the field's id (the id now a container) | 🟢 | flow 84a: "coffee", "transport", a Thai note, no match, Back, as before |

### #165 The wait list's screens, Home's card and what let go counts — 0e057cc — 🟢 (F-165-1 found on ba9b91e, fixed here) — 2026-12-02 14:10 UTC
Build: debug built in each job from 0e057cc (master eb7dd18, 0 behind), APK sha256 `8e573520de1b0cf7299d1a425abff498a2c2837a0a5fcaff3516550932e6aa1b` · Device: CI emulator, Android 14; the clock moved day by day by root, zone Asia/Bangkok; keys as the hardware keyboard's own events
Rows: `group-165.sh` (flows 165a, 165n, 165h, 165l, 165y, 165t, 165w, 165q, 165r, 165u, 165k), flows at f51fe8eb; `group-165u.sh`, flows at a14c2ad3
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46889710121) | 🟢 | `+3909: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; `wants_ui_test.dart`'s "for a screen reader, the row and its menu are two stops" named |
| WL-1..WL-6 (run 46892718454) | 🟢 | add with "Asks tomorrow"; no card the same day; the card, Let it go, "Wants you let go: $80.00"; Yes → the Add sheet with 50 and the note; Ask me tomorrow, back the next day, $100.00; 7 days → "Asks on …", no card the next day |
| WL-7n the row's menu | 🟢 | `want-row-menu-<id>` its own clickable node "Remove" inside the row's bounds; the row's label as before; a tap on the row opens the question |
| WL-7t / WL-7k Remove by touch, by keyboard | 🟢 | touch: gone, Undo, back as it was; keyboard: the ring on ⋮ and on Remove (shots looked at), Enter removes |
| Summary after a Remove that stayed | 🟢 | "Wants you let go: $100.00" before and after |
| WL-7u-t / WL-7u-k Undo, timed (run 46897152709) | 🟢 | Undo 1.3 s after a touch Remove and 1.6 s after a keyboard Remove: the row back as it was |
| A Remove left alone, after a relaunch | ⏳ | not reached: while a Maestro flow runs Flutter sees a screen reader and keeps the snack up by design, so the flow's wait for it to close timed out |
History: run 46877990540 on ba9b91e: F-165-1 (the menu folded into the row's node: MergeSemantics), fixed in 0e057cc; WL-5/6 failed there on the row script (a 14 px sliver of the card counted as visible). Run 46892718454's keyboard Undo came after the snack's own close (~4 s): the tap, not the app. Keyboard users and the Undo time limit, app-wide: F-UNDO-1 (not this PR).

### #163 The wait list's data and the backup's schema 5 — e0c8c16 — 🟢 — 2026-12-02 11:07 UTC
Build: staging debug built in the job from d172f239 (e0c8c16 is d172f239 plus master ae0d097, which brings only #192's pig-tip server files: `lib/`, `android/`, `ios/`, the assets and the pubspec unchanged), APK sha256 `b539ee1993707e3674a4505a28773147665a4a63f6081299890720fca9e6bf79`; the older build master cddb5ba (schema 4) as `upgrade_from`, APK sha256 `c2d6e2986183e2612b600f219a2fe8f3581d15a024f9ecfc8aa636d97366b74a` · Device: CI emulator, Android 14, zone UTC
Rows: `group-163.sh` (flows 163n and the backup flows), flows at 521bbc0d; a generated test receipt the only picture
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46865165756) | 🟢 | `+3855: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; `backup_snapshot_test.dart` named with the schema 4 file cases |
| WB-1 a schema-4 backup on the new build (run 46864849053) | 🟢 | on the older build "Older1" with the receipt, Back up (51977 bytes); #163's build freshly installed, Restore from onboarding: "Older1" on Timeline, its photo back under the same name and sha256 |
| WB-2 #163's own round trip | 🟢 | "Round2" with the photo, Back up (51989 bytes), Delete everything, Restore: back, the photo's name and sha256 the same |

### #187 The emulator workflow's `upgrade_from` and `switch_kind` inputs — b5b03af — 🟢 — 2026-12-02 10:19 UTC
Build: the workflow from `ci/emulator-upgrade-switch` (its files byte-identical between the head the dispatches ran from and b5b03af) · Device: CI emulator, Android 14, zone UTC
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46857370491) | 🟢 | `+3840: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; `emulator_workflow_test.dart` named |
| With the new inputs (run 46855123940) | 🟢 | head 7d38f450 (#186, plus-owned), upgrade_from 7aa1ef43, switch_kind plus-rows, rows group-186p: three APKs built and their sha256 logged; `UPGRADE_APK` and `SWITCH_APK` set; the older build installed first; `install -r` of the head's APK kept the uid (10192 → 10192) and the older build's journal; the plus-rows APK over it and back, the uid kept; 16 min inside the 80-minute timeout these inputs set; no installable in the evidence |
| Without them (run 46843732041) | 🟢 | master 7aa1ef43, kind debug, tags smoke: one APK, the two variables empty, `2/2 Flows Passed` |
History: runs 46843692960 and 46852178227 failed on the row script (the drawer's first swipe; Android 14 prints the uid as appId=), not the workflow. The other icon rows in 46855123940 are #186's.

### #162 Me → Language, the app's language chosen in the app — 57009ad — 🟢 — 2026-12-02 09:33 UTC
Build: staging debug built in the job from 57009ad (master 7aa1ef43 merged in, then the goldens), APK sha256 `f72d8478a31294d34a495762195bca7a197e23f4575296c51f10fd019ed502c4` · Device: CI emulator, Android 14 in en-US, zone UTC
Rows: `group-162.sh`, flows at 0784a45b; the reminder's language read without the shade: its channel name from `dumpsys notification --noredact`, and the scheduled notification in the app's shared_prefs
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46845201514) | 🟢 | `+3838: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; `language_choice_test.dart` named |
| LP-0 the English control (run 46849823894) | 🟢 | Me, $5.00 on Timeline, "December", the channel "Daily reminder" |
| LP-1 → Deutsch | 🟢 | at once, the same process (pid 5610): "Ich", $5.00 still in the phone's format, "Dezember" |
| LP-3 the reminder follows | 🟢 | the channel "Tägliche Erinnerung", the scheduled notification in German |
| LP-2 → Phone's language | 🟢 | English again at once, the same process |
| LP-4 Delete everything | 🟢 | Welcome in English, Language reads "Phone's language" |
The Language sheet looked at: over the tab bar, all six choices without scrolling. History: run 46847230098 read the channel without `--noredact` (names cut to "Dai…"), so LP-0/2/3 failed on the script there.

### tests/retro: a public-repo hygiene fix — cb9651bf — done — 2026-12-02 08:39 UTC
A comment added to a row script in tests/retro (commit a602ef0) held a personal detail. The fix: the line removed (8c1dfaf), then the branch rewritten. The two commits were folded into one, cb9651bf, with the same tree as 8c1dfaf (an empty diff) and the commit identity the noreply one. The branch was force-pushed with a lease on 8c1dfaf, after checking that no open pull request or running workflow used that history. The tester's commits now go through only when a scan of their added lines finds nothing.

### master: #158's focus ring on a device — b4de0855 — retro 🟢 (Me's switch rows: out of scope, F-158-1 → the focus work) — 2026-12-02 07:27 UTC
Build: debug built in the job from b4de0855: APK sha256 `f56c51b9cd154c549af10f09ee11e7c8cd196a904b29485fbf65bb1d9a28689a` · Device: CI emulator, Android 14, zone UTC; the on-screen keyboard off beside the hardware one
Rows: `group-158.sh` (flows 158a, 158c, 158t, 158s, 158m), flows at 052a5e8b; Tab as the hardware keyboard's own events; per target a shot (looked at) and the dark pixels round it, focused against a Tab later
| Row / check | Result | Notes |
|---|---|---|
| FR-1 Categories' back button (run 46830075474) | 🟢 | the ring round the arrow (dark px 1899 focused, 399 after; perimeter 504) |
| FR-2 the add sheet's Worth it chip | 🟢 (the shot) | the dark outline and grey fill drawn; the pixel check skipped (the chip's box grows 5 px while focused) |
| FR-3 Timeline's + button | 🟢 | the ring round the + (dark px 2893 focused, 325 after; perimeter 588) |
| FR-4 Me's "Ask how yesterday's spends felt" switch | ❌ (not #158's) | the row takes the focus: a light grey band, no ring on the switch's track. List tiles were out of #158's scope: F-158-1, triaged to the post-0.3.0 focus work |

### master: #157's arrow keys with real key events — b4de0855 — 🟢 (YK-1's first press: still Android's touch mode) — 2026-12-02 07:15 UTC
Build: debug built in the job from b4de0855: APK sha256 `f56c51b9cd154c549af10f09ee11e7c8cd196a904b29485fbf65bb1d9a28689a` · Device: CI emulator, Android 14; the clock set by root to 1 Dec 2026 noon in Asia/Bangkok, YEAR_FULL
Rows: `group-157r.sh` (`group-157.sh` with the keys as the hardware keyboard's own events), flows at 8476b441
| Row / check | Result | Notes |
|---|---|---|
| Why | | the earlier #157 rows sent `input keyevent`, which leaves Flutter out of its keyboard highlight mode; this run asks whether YK-1's lost first press was the harness |
| YK-1 opened with a tap, → ×6, ← (run 46829770072) | ⚪ platform | the first → still turns nothing (intro, intro, noted … calm; ← goals); 0 focused nodes before it, 1 after: Android's touch-mode exit, as before (F-157-1 stays closed) |
| YK-2 Tab to →, Enter ×6 | 🟢 | the last card, the focus on Share my year |
| YK-1k opened with Tab + Enter, → ×6, ← | 🟢 | intro … thanks; ← calm |

### master: #166's fix seen on a device (a demo) — 985b3f4d before, 471063ce with it — 🟢 — 2026-12-02 07:02 UTC
Build: debug built in each job · Device: CI emulator, Android 14, zone UTC; 320 dp wide (`wm size 840x1867` at density 420), text ×2 after onboarding, the on-screen keyboard off beside the hardware one
Rows: `group-166z.sh` (flows 150s, 166o), flows at d2b907bd; Tab sent as the hardware keyboard's own key events
| Row / check | Result | Notes |
|---|---|---|
| KF-Z on 985b3f4d, before #166 (run 46826551700) | ❌ (expected) | Worth it's bottom (y 1557) on the list's bottom (1557): the ring's bottom edge cut where the list meets the bar (shot looked at) |
| KF-Z on 471063ce, with #166 (run 46826582289) | 🟢 | Worth it's bottom (y 1536) 21 px (8 dp) clear of the list's bottom and Add; the ring whole (shot looked at) |
Note: `input keyevent` moves the focus but leaves Flutter out of its keyboard highlight mode (no ring, so `RevealFocused` stays off); runs 46823783155 and 46823814857 used it and read the same on both builds. #166's retro KF-1 and KF-1h used it too (the focus order only); KF-1r used the hardware keyboard's events.

### #114 The daily reminder's "Add a spend" action — 08137b72 (landed; first 🟢 on 0d8fc120) — 🟢 — 2026-12-02 06:08 UTC
Build: staging debug built in each job: 0d8fc120 (master 985b3f4d merged in), APK sha256 `95acab99b2167a7e58050bc1ce9d323690f69460c5f0d3934b4c863eaef67b97`; the landing head 08137b72 (master 0fdd8125 merged in), APK sha256 `98fb6dc17fecc15d15cd59178fe77ba0be6a770582d4d996fa5973f9f6125779` · Device: CI emulator, Android 14, zone UTC; the clock moved by root
Rows: `group-114.sh` (flows 114r, 114l), `group-114b.sh`; the reminder posted by moving the clock to a few minutes before the first one scheduled and restarting Piggybow (an inexact alarm's window is fixed when it's scheduled); title, text and action from `dumpsys notification`
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46794206150) | 🟢 | `+3725: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `reminder_scheduler_test.dart` and `add_shortcut_test.dart` named |
| RA-1 en-US, de-DE, es-ES, fr-FR, pt-BR (run 46800661944) | 🟢 5/5 | each posted, its one action "Add a spend" / "Ausgabe hinzufügen" / "Agregar gasto" / "Ajouter une dépense" / "Adicionar gasto"; texts "Anything to note today?", "Eine Minute für dein Geldtagebuch?", "¿Gastaste o ahorraste algo hoy? Anótalo.", "Quelque chose à noter aujourd'hui ?", "Um minutinho para o seu diário financeiro?"; the es-ES shade looked at (run 46794314016) |
| RA-2w warm, RA-2c cold (run 46800661944) | 🟢 | the action from the shade: the Add sheet on Spent; cold with the process gone before the tap |
| RA-2t the reminder's own tap, RA-2l the lock on (run 46809682615) | 🟢 | the own tap: Add; with the lock: the lock screen first (looked at), the PIN, then Add on Spent |
| The landing head 08137b72: RA-2w, RA-2c, RA-2l (run 46817924314; CI 46817716757 `+3758`) | 🟢 | its master merge brought #176's sheets on the root navigator, so the action's paths ran again: Add on Spent warm and cold, the lock first with it on (the Add sheet's shot looked at); the texts and the own tap unchanged |
History: run 46794314016 posted only es-ES (the script's 30 s lead against an inexact alarm's window); run 46800661944 ran past the job's 60 minutes before its evidence was uploaded, so its rows rest on the log.

### #115 The store's rating prompt at a happy moment — 0fdd8125 — 🟢 (the dialog itself: phone row P11) — 2026-12-02 05:30 UTC
Build: staging debug built in the job from 0fdd8125 (master 376c889 merged in): APK sha256 `2ef28bdb157c06965fe6f9efad8b0b8f7b11c0808792b99fca915425d5c7319d` · Device: CI emulator, Android 14 (no Play Store, no account), zone UTC; the clock moved by root
Rows: `group-115.sh` (flows 115g, 115c), flows at 8d94f9c; the app's debug lines (`review: asked`, `review: flow unavailable|done`) and `device.rating_first_seen` / `device.rating_last_asked`; each goal reached read after its celebration closes, when the app asks
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46814186375) | 🟢 | `+3749: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `rating_rules_test.dart` and `rating_test.dart` named (b705ed42, run 46793860365) |
| RV-0 the 14-day minimum (run 46814453604) | 🟢 | the first day: no ask; first_seen that day, last_asked unset |
| RV-1 the ask, 14 days on | 🟢 | one `review: asked`, last_asked that day, then `review: flow unavailable`; Play Core's ReviewService binding in the log |
| RV-2 harmless | 🟢 | Piggybow alive, no ANR, in front on Home's goal card |
| RV-3 once | 🟢 | a second goal the same day: no ask, last_asked unchanged |
| RV-4 the 90 days | 🟢 | 90 days after the ask: one ask again |
History: run 46811443663 (b705ed42) failed RV-1..RV-4 on the row script (a Back after each clock move closed Piggybow), not the app.

### #166 A keyboard focus fully in view above the add sheet's pinned bar — b6e2347a — retro 🟢 (landed on a UX waiver; KF-1 the soft-keyboard case ❌) — 2026-12-02 05:16 UTC
Build: staging debug built in the job from b6e2347a, the landed head: APK sha256 `b2588d97a25cbe6b9a303b11bbc038ada5187119bfff167523b27571bbef5969` · Device: CI emulator, Android 14, zone UTC; it has a hardware keyboard ("AT Translated Set 2"), with the on-screen keyboard shown beside it by this image's setting
Rows: `group-166.sh` (focus_box.py; flows 166s, 166h, 166t), flows at cc38f25; Shift+Tab sent as the hardware keyboard's own events
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46800657314) | 🟢 | `+3721: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!" |
| The goldens (d1b50b03, the same `lib/` and `test/goldens`) | 🟢 | 442 PNGs: 440 byte-identical to master 985b3f4d, the 2 FR2 shots byte-identical to render 46789251692 (source 0b0b2bd9); the manifest 442 with 0 mismatches; FR2 looked at |
| KF-1r Tab to Add, Shift+Tab back to Worth it (run 46813396549) | 🟢 | 6 presses (Repeat, the photo, the date, Not really, Not sure, Worth it); the chip and 8 dp clear of the list's bottom and Add; the ring whole (shot looked at) |
| KF-1h Tab down, the on-screen keyboard off beside the hardware one | 🟢 | the note, then Worth it, its ring clear |
| KF-2 the touch control | 🟢 | a touch on Worth it scrolls nothing |
| KF-1 Tab down, the on-screen keyboard showing | ❌ | with the note focused the sheet is short and the items under the note aren't built, so Tab goes from the note to Add. The same on master before #166 (985b3f4d, run 46815949781): pre-existing, F-166-1, for the post-0.3.0 focus work |
| The same rows on master before #166 (run 46815949781) | ⚪ | KF-1r, KF-1h and KF-2 pass there too: on this screen size Worth it lands well clear of the bar either way, so these rows show no regression rather than #166's fix, which rests on its widget tests and the FR2 golden (320 dp, text ×2) |
History: runs 46791694241, 46793909129, 46796108984 and 46802231297 failed on the row script (disabling input methods didn't hold; `input keycombination` didn't hold Shift; a hideKeyboard with no keyboard pressed Back and closed the sheet), not the app.

### master: #157 on master, Year in review's arrow keys — 879cefc9 — 🟢 (YK-1's first press: Android's touch mode) — 2026-12-02 02:02 UTC
Build: debug built in each job: master b5e7206d (#157 landed on a UX waiver), then 879cefc9 · Device: CI emulator, Android 14; the clock set by root to 1 Dec 2026, 12:00 in Asia/Bangkok, YEAR_FULL
Rows: `group-157.sh` (flows 157o, 157h; keys through `input keyevent`, the card and the focus from the accessibility dump), flows at a738a915, then 9cdf1a0f
| Row / check | Result | Notes |
|---|---|---|
| Build lines | 🟢 | b5e7206d (run 46780220394): APK sha256 `c2669b1a983f7e13cf7214a85b6e4e37fd06960689d6e18e37ff67455671c02e`; 879cefc9 (run 46786877011): `5b1db8a293dbaa20c47b023ee7dd14b3879936c28e0eb4855326882a0cb51689`; both built in the job |
| YK-2 Tab to →, Enter ×6 | 🟢 | both runs: the last card (thanks), the focus on Share my year |
| YK-1k opened with Tab + Enter, → ×6, ← | 🟢 | intro, noted, saved, worth, goals, calm, thanks; ← calm (run 46786877011) |
| YK-1 opened with a tap, → ×6, ← | ⚪ platform | both runs: the first → turns nothing (intro, intro, noted … calm; ← goals). No view has input focus before it (0 focused nodes), the app's view has it after. In a window started by touch with nothing focused, Android's touch-mode exit uses up the first navigation key, as in native apps. Not changed for 0.3.0 (F-157-1, closed) |

### #177 Backup and restore streamed — 985b3f4d — ❌ on the 2× memory target, waived by UX (every other row 🟢) — 2026-12-02 01:57 UTC
Build: debug built in the job from ccbe6143 (985b3f4d adds only #158's `lib/theme/theme.dart` and its tests; `android/` and the rest of `lib/` identical) · Device: CI emulator, Android 14, zone UTC, `ram 2048` (raised to 2560 MB), heapgrowthlimit 192m; 16 generated noise photos (24859680 bytes), the backup file 33247765 bytes
Rows: `group-lowram2x.sh` (flows 142e, 142b, 142c, lrv_view, lrc_pick, lrc_leave), flows at dbd4e3c5; dumpsys every second, VmRSS / RssAnon every 200 ms; rises over the lowest of the first samples
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46787989746) | 🟢 | `+3716: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; `backup_stream_test.dart` named in ccbe6143's run 46785501462; the goldens byte-identical to master d3f38b34's |
| Build line (run 46785737707) | 🟢 | `head ccbe614379e955e786627a38863c56501211a621 \| APK sha256 36c57013d9d92863ee0b580c4a503421657d8375574c70804f8a6ab6e0e51a60 (built in this job)` |
| LR-1, LR-2 | 🟢 | the file made; "Your journal is back.", 16 photos back, each opened in the viewer; alive, no ANR |
| LR-3, LR-4 the restore's copy | 🟢 | none left in `cache/restore` after a restore; while Restore is open the copy is there (33247765 bytes, the file's size), and gone after Back with no restore |
| LR-1m the backup's rise under 2× the file | ❌ | RSS +109 MB = 3.42×, PSS +99 MB = 3.13× (the file 31.7 MB); Dart's heap +54 MB |
| LR-2m the restore's rise under 2× the file | ❌ | RSS +99 MB = 3.14×, PSS +91 MB = 2.86×; Dart's heap +82 MB; the Java heap's peak 7 MB (70 before) |
| Against earlier builds (RSS at 200 ms) | | backup +456 (before #175) → +210 (#175) → +109; restore +219 → +160 → +99 |
Note: a debug build compiles code as it first runs, inside each step's rise, and a streamed pipeline leaves garbage until a collection; a release build may rise less. This harness needs `run-as` (a debug build) to take the file. UX waived the two 2× rows (+109 / +99 MB being inside the 100–150 MB budget); F-LR-1 is mitigated, and closes on a phone row with the release build.

### #175 Backup: the sealed payload in one byte buffer — 879cefc9 — 🟢 (F-LR-1 stays open) — 2026-12-02 01:12 UTC
Build: debug built in each job: this PR at f69a91b3 (879cefc9 adds only #157's year-review screen and its test; `lib/backup` identical) and master d7ec5daa before it · Device: CI emulator, Android 14, zone UTC, `ram 2048` (raised to 2560 MB), heapgrowthlimit 192m; 16 generated noise photos (24859680 bytes), the backup file 33247757 bytes on both
Rows: `group-lowram.sh`, flows at a738a915: `dumpsys meminfo` every second, and VmRSS / RssAnon every 200 ms by a loop on the device; rises from the app at rest (the lowest of the first samples)
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46777456341) | 🟢 | `+3677: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; the two fixture tests (version 1's bytes, byte for byte; version 1 files open in every later build) named in f69a91b3's run 46773092750, `test/backup` unchanged since |
| Build lines | 🟢 | f69a91b3 (run 46775543643): APK sha256 `9e9f530828ceb9a16139cedb1a0bb05c2b0eca739d12ef6e8d19b0646fdbbfa5`; d7ec5daa (run 46775673218): `05fa892852111283d9e868efa4f8a6f94a52b15f67f611e004a5d3987b4c018a`; both built in the job |
| LR-1, LR-2 on both builds | 🟢 | the file made; "Your journal is back.", 16 photos back, each opened in the viewer; alive, no ANR |
| The backup's peak rise | 🟢 | RSS at 200 ms +456 → +210 MB; PSS at 1 s +367 → +208; Dart's heap ("Unknown") +364 → +154. Three runs before the fix spread by 80 MB at 1 s: the drop is past it |
| The restore's peak rise | 🟢 | RSS +219 → +160 MB; PSS +203 → +191; the Java heap's peak 70 MB on both (the picked file's read; the streamed restore's part) |
| What's left (F-LR-1) | | the backup's rise still ~6.6× the file, against the 100–150 MB estimate: the streamed backup and restore are the follow-up |

### master: the photo backup with a 128 MB app heap — ff032c56 — 🟢 — 2026-12-01 23:57 UTC
Build: the same APK as the run above (debug, ff032c56) · Device: as above, with `dalvik.vm.heapgrowthlimit` 128m (set by root, the framework restarted)
Rows: `group-lowram128.sh`, flows at 31169691
| Row / check | Result | Notes |
|---|---|---|
| LR-1 (run 46768936538) | 🟢 | the file made, alive, no ANR; PSS 346 → 682 MB, Dart's heap ("Unknown") 147 → 493, the Java heap at most 12 MB |
| LR-2 | 🟢 | 16 back, each opened, alive, no ANR; PSS 345 → 553 MB; the Java heap at most 70 MB, under the 128 MB limit: no out-of-memory |

### #172 CI: the NDK in place before Gradle, and downloads that retry — 88962a0e — 🟢 — 2026-12-01 23:21 UTC
Build: debug built in the job from 88962a0e (master 69411353 merged in) · Device: CI emulator, Android 14, zone UTC
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46764272299) | 🟢 | `+3671: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL, deno and trackers green; named in `android_ndk_workflow_test.dart`: the action installs the NDK Flutter builds with, every job that runs Gradle has the NDK first with the cache its workflow may use, three tries each checked, every download retries; `workflow_bash_test.dart`: every run step parses |
| The workflow from this branch (run 46764460912) | 🟢 | `--ref ci/ndk-preinstall`, kind debug, tags smoke: the restore-only cache missed (`Cache not found for input keys: android-ndk-Linux-X64-28.2.13676358`), then `NDK 28.2.13676358: installed (try 1)` in 27 s, before the build |
| Build line | 🟢 | `head 88962a0e3fad26115bb87c48978473f394f8c3e6 \| APK sha256 05fa892852111283d9e868efa4f8a6f94a52b15f67f611e004a5d3987b4c018a (debug, built in this job)`; installed = built |
| Smoke | 🟢 | `2/2 Flows Passed in 3m 35s` (flows 00 and 10); no installable in the evidence |
Note: this run proved the install path; "in place" shows once a workflow that saves the cache has run.

### master: the photo backup on a low-RAM emulator — ff032c56 — 🟢 rows, F-LR-1 open on the memory peak — 2026-12-01 23:08 UTC
Build: debug built in the job from ff032c56 · Device: CI emulator, Android 14, zone UTC, `ram 2048` raised by the image to 2560 MB (MemTotal 2534120 kB), heapgrowthlimit 192m; 16 generated noise photos (24859680 bytes kept)
Rows: `group-lowram.sh` (flows 142e, 142b, 142c, lrv_view), flows at 9634c4ac; `dumpsys meminfo` every second in the background
| Row / check | Result | Notes |
|---|---|---|
| Build line (run 46760808055) | 🟢 | `head ff032c56ca6fde33c90f27c71287412f120fbcb0 \| APK sha256 aedf5283ecd9214e66fb8d1d21d1d86a268056157b0e4cde4793adb3c9c69bcb (built in this job)` |
| LR-1 Back up | 🟢 | a 33247733-byte file; Piggybow alive, no ANR |
| LR-2 Delete everything → Restore | 🟢 | "Your journal is back.", 16 photos back, each of the 16 opened in the viewer; alive, no ANR |
| The memory peaks (F-LR-1) | ❗ | Back up: TOTAL PSS 331 MB at rest → 760 MB in about 20 s, then about 500 MB held: +429 MB, ~13× the file, against the 100–150 MB estimate; the Java heap 7 MB and Native Heap 35 MB at that sample, Private Dirty 594 MB (anonymous memory: most likely Dart's own heap). Restore: 346 → 540 MB, one sample at Java heap 101 MB. Swap ~128 MB all through. A debug (JIT) build: its at-rest number is above a release build's; the rise is data |
Run (b), the same rows with a 128 MB app heap: run 46768936538.

### #151 A keyboard ring on menu items — 69411353 — 🟢 (device-free) — 2026-12-01 22:49 UTC
Build: none of its own here · Device: —
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46760797836) | 🟢 | `+3665: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; named in `menu_keyboard_ring_test.dart` and `add_again_goldens_test.dart`: with a keyboard the focused item has the ring, by touch no ring even while the item has the focus, the ring at least 3:1 against the menu, RG1–RG4 |
| The goldens | 🟢 | 436 PNGs: 434 byte-identical to master ff032c56, the 2 RG4 shots byte-identical to render 46756601786 (source 71fe8a88); the manifest 436 with 0 mismatches; RG4 looked at (the edit sheet's menu at 320 dp, text ×2: the ring drawn whole around "Add again today") |
| ⚪ On the emulator | | not needed for a drawn ring: the keyboard and touch cases are widget tests, and RG4 shows the focused state |

### #171 The emulator workflow's Inputs step parses again — ff032c56 — 🟢 — 2026-12-01 22:31 UTC
Build: staging debug built in the job from ff032c56 · Device: CI emulator, Android 14, zone UTC, `ram 2048`
| Row / check | Result | Notes |
|---|---|---|
| Why | | the Inputs step from #147 failed in a second on master (`unexpected EOF while looking for matching '`): an apostrophe inside a double-quoted default |
| CI on this head, read per test (run 46757558344) | 🟢 | `+3658: All tests passed!`, 0 failed, 0 `[E]`; named in `workflow_bash_test.dart`: the reader finds a step that does not parse (the control), and every run step in the workflows and the composite actions parses |
| The workflow from this branch (run 46757643939) | 🟢 | `--ref fix/emulator-inputs-quote`, kind debug, tags smoke, ram 2048: Inputs passes, its line ends `ram 2048M` |
| Build line | 🟢 | `head ff032c56ca6fde33c90f27c71287412f120fbcb0 \| APK sha256 aedf5283ecd9214e66fb8d1d21d1d86a268056157b0e4cde4793adb3c9c69bcb (built in this job)` |
| The ram input | 🟢 | `hw.ramSize=2048M` in the AVD's config; the memory line: `hw.ramSize 2048M \| MemTotal 2534120 kB \| dalvik.vm.heapgrowthlimit 192m \| dalvik.vm.heapsize 576m` |
| Smoke (JUnit) | 🟢 | 2 tests, 0 failures: flow 00 (the start, every tab, alive after 60 s) and flow 10 (the journal loop); no installable in the evidence |
Note: the emulator logged `Increasing RAM size to 2560MB`. This system image raises any smaller setting to 2560 MB, so a low-RAM row here runs at about 2.4 GB whatever `ram` says.

### #142 Receipt photos in the backup file — 3cc9c65e — 🟢 (the left-out line ⏳) — 2026-12-01 21:43 UTC
Build: staging debug built in the job from 3cc9c65e (master 47b5ae60 merged in, plus the goldens) · Device: CI emulator, Android 14, zone UTC; generated pictures only: the test receipt, and a 1600 × 1600 noise image that doesn't compress
Flows: `group-142.sh` (flows 142e, 142b, 142c), flows at 5840bd44
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46736452920) | 🟢 | `+3654: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; named in `backup_photos_test.dart` and `backup_photos_ui_test.dart`: newest first by the entry's day up to the cap, the real cap (25 MiB exactly all go, the next one left out), a restore leaves exactly the file's photos, the left-out line read out and Done back to Me, nothing said when the share sheet is dismissed |
| The goldens | 🟢 | 434 PNGs: 416 byte-identical to master 47b5ae60, the 18 changed shots byte-identical to render 46734734091 (source a99fcf7a); the manifest 434 with 0 mismatches; `backup_photos-left-out` and `restore_replace` looked at |
| Build line (run 46745158544) | 🟢 | `head 3cc9c65e14e46f55ae4d7acf5fa319b8126bd1a7 \| APK sha256 aedf5283ecd9214e66fb8d1d21d1d86a268056157b0e4cde4793adb3c9c69bcb (built in this job)` |
| BP-1 one photo, the round trip | 🟢 | the receipt's copy 122459 bytes; Back up made a 51985-byte file (the payload is gzip inside the seal, and the receipt compresses); Delete all my data → Restore: "Receipt1" back, its photo under the same name with the same sha256 |
| BP-2 past the 25 MiB cap | 🟢 | 18 noise photos (1553730 bytes each, 27967140 in all): newest first, 16 fit (24859680 bytes), 2 don't; the file 33247869 bytes, 1.337 per photo byte that fits, against ~37.4 MB had all 18 gone in |
| BP-3 that file restored | 🟢 | 16 photos back of 18: the count the cap leaves; which 16 rests on the unit test |
| ⏳ The left-out line | | shows only after a backup that went somewhere; this image's share sheet offers no target that stays on the device (Nearby Share, Drive, Gmail) and account-backed targets are never used, so the backup was dismissed; the line rests on the widget tests |
History: run 46738624531 failed 3 of 3 on the row script (a size floor that didn't allow for the gzip; a stat format adb's shell split), not the app: the app kept 16 of 18 and restored 16 there too. No installable in either run's evidence.

### #150 Snack bars float above the + instead of lifting it — 978f91e3 — 🟢 (TalkBack ⏳) — 2026-12-01 19:56 UTC
Build: staging debug built in the job from 978f91e3 (master 60004777 merged in) · Device: CI emulator, Android 14, zone UTC
Flows: `group-150.sh` (places from the accessibility dump, `snack_pos.py`), flows at 045b0346
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46723330614) | 🟢 | `+3622: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; named: "Added" floats above the +, "Added" is read out (a live region), and the controls a fixed snack bar lifts the + / a floating one leaves it |
| The goldens | 🟢 | 428 PNGs: 416 byte-identical to master 60004777, 12 byte-identical to render 46721537416 (source 23bded62); the manifest 428 with 0 mismatches; the round-up offer and Add again looked at |
| Build line (run 46728728365) | 🟢 | `head 978f91e30ca295b5b1944698515b5025f69bf3f8 \| APK sha256 d21fdfaaae0896445d576a7c811e5255c18266aa9014bf7523d143f01e377375 (built in this job)` |
| FS-1, FS-2 "Added" | 🟢 | floats above "+ Add" and the tab bar (shot looked at), the + where it was; goes by itself within 15 s |
| FS-3, FS-3b, FS-3u, FS-4 Add again | 🟢 | the Undo snack above the + and the tab bar, the + unmoved; left alone it goes (no screen reader on this driver); Undo removes only the copy; a swipe down closes it within 1 s |
| FS-5, FS-6, FS-7 the round-up offer | 🟢 | "Added." / "Hinzugefügt." on its own line, then the question, above the + and the tab bar, at text ×1, ×2 and in German |
| ⏳ TalkBack | | the snack read out, the offer waiting with TalkBack on: the tester, in the TalkBack row on a phone |
History: run 46725648762 failed three rows on the row script (the Undo snack expected to stay under this driver, a swipe right, onboarding at ×2), not the app.

### master: #149 on master, a spend's category once on Timeline — 60004777 — 🟢 — 2026-12-01 19:08 UTC
Build: staging debug built in the job from 60004777 · Device: CI emulator, Android 14, zone UTC, en-US
Flows: `group-149.sh` (flow 149a), flows at 82c85bd5
| Row / check | Result | Notes |
|---|---|---|
| Build line (run 46720982437) | 🟢 | `head 600047774ecfa514f1d8b756f52d1a80f24d15d9 \| APK sha256 72e32a4d39b00df660fe6c506c8e1b8ec3b75becfee5757a860503a34f03f04f (built in this job)` |
| CO-1 no note, no feeling | 🟢 | the row's spoken label: "Food & drinks \| $1.00" |
| CO-2 no note, Worth it | 🟢 | "Food & drinks \| Worth it \| $2.00" |
| CO-3 a note, Worth it | 🟢 | "Lunch \| Food & drinks · Worth it \| $3.00" |
| CO-4 a note, no feeling | 🟢 | "Lunch \| Food & drinks \| $4.00" (shot looked at: the same four rows) |

### #149 Timeline: a spend with no note names its category once — 60004777 — 🟢 (device-free; the emulator rows on master above) — 2026-12-01 18:57 UTC
Build: none of its own here · Device: —
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46717173064) | 🟢 | `+3620: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; master e9049b61's 3608 plus this PR's 12 (`timeline_category_once_test.dart` 7, `timeline_category_goldens_test.dart` 5), the rest proved by the count |
| The goldens | 🟢 | 428 PNGs: 423 byte-identical to master e9049b61, the 5 TC1 shots byte-identical to render 46715159290 (source 22d781a3); the manifest 428 with 0 mismatches; TC1 looked at in English and German |

### #140 Receipt photos: picking, the app's copy, the sheet and the Timeline mark — e9049b61 — 🟢 (the camera on a phone ⏳) — 2026-12-01 18:26 UTC
Build: staging debug built in the job from e9049b61 (67125d55 on master 75d9fbb1, plus the keyboard fix and its test) · Device: CI emulator, Android 14, zone UTC; a generated 1500 × 3200 test receipt with an Exif segment and a comment as markers
Flows: `group-140.sh` (MF-1 `manifest-components.sh`; flows 140a, 140p_pick, 140b, 140c, 140k/140k2, 140d1/140d2, 137b), flows at f247170d
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46708149999) | 🟢 | `+3608: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; deno, SQL and trackers green; `receipt_photo_keyboard_test.dart` named. Its control: red on 52f4f142 (run 46705347439, `+3607 -1`: photo-take at 656, expected ≤ 480) |
| The goldens | 🟢 | none changed after 67125d55; there, 423 PNGs: 407 byte-identical to master 75d9fbb1, the 16 RC1–RC4 shots byte-identical to render 46685434037 (source c3984746); the manifest 423 with 0 mismatches |
| MF-1 the merged manifest | 🟢 | `aapt2` on each job's APK, master 75d9fbb1 (run 46691529114) against this PR: only `ImagePickerFileProvider` (exported=false) and `ModuleDependencies` (enabled=false, exported=false) added; `<queries>` and permissions unchanged |
| Build line (run 46710629919) | 🟢 | `head e9049b61a05825b2e44f9c5e1bd7459406237b41 \| APK sha256 206fba4a8dd9278039bd1585b02065e0f9d53343bae859ea34aad8b5289ac35c (built in this job)` |
| RP-1 the pick | 🟢 | Add a receipt photo → Choose from gallery → Android's photo picker → the test receipt; the thumbnail, Replace, Remove; the viewer; after Add, Timeline: "Has a receipt photo" |
| RP-2 the app's copy | 🟢 | one `<v4 id>.jpg`, 750 × 1600 (long side ≤ 1600, the shape kept), no Exif and neither marker (the source's are the control); no picker copy in `cache/`; the original unchanged |
| RP-3, RP-4 | 🟢 | Remove photo + Save changes: the mark and the file gone; Delete everything with a photo: the folder gone, the original unchanged |
| RP-6 the keyboard up | 🟢 3/3 | the amount's keyboard shown at every tap: the Take a photo / Choose from gallery / Cancel sheet above it 3 of 3 (shots looked at) |
| RP-7 Don't keep activities (evidence) | INFO | on while the picker was up: Piggybow paused under the picker's sheet, not closed (the same process); back, the draft whole with the photo; the unsaved photo swept at the next start |
| ⏳ the camera | | the emulator image's camera app crashes at start (no camera device) and Android closes the screen under it; the round trip on a phone: the tester, with a person there |
History: F-140-1 on 67125d55 (the choices behind the keyboard: 1 of 3 in RP-6, run 46699342293) → fixed here. Runs 46691518306 and 46695866585 failed on the row script (a focus check that named the launcher over the picker's sheet; the keyboard), not the app.

### master: the goal-screen flows after #146 — 2b104eb9 — 🟢 (86a ❌ on its own stale step, 🟢 on the fixed flow) — 2026-12-01 15:52 UTC
Build: staging debug built in each job from 2b104eb9 · Device: CI emulator, Android 14, zone UTC
Rows: `group-146m.sh` (flows at e1c47ff2), `pr60.sh` with fake_now 2026-11-28T05:00:00Z (e1c47ff2), `pr61.sh` (ef56e0af)
| Row / check | Result | Notes |
|---|---|---|
| Why | | #146 puts the goal's name as a heading at the top of the goal's detail, so the rest of that screen sits lower |
| GM-21 flow 21 (run 46672007445) | 🟢 | the celebration once; "You reached Bike!" at once, never the first-save line; the reached goal read-only; the same after a relaunch |
| GM-93b flow 93b (same run) | 🟢 | a euro save on a goal with a take-out; the "Saved Today" row tapped with no scroll; editing below the taken-out amount refused, above kept |
| TD-1..3 flows 79a–c (run 46672016628) | 🟢 3/0 | the target date, the pace line (79a's outlook asserted with no scroll), 79b at font scale 2.0, 79c no line |
| TO-1, TO-2 flows 86a, 86b (run 46677675420) | 🟢 2/0 | Take out refused over the saved amount, $50 out on the goal, Timeline and Summary, deleted again; the refusal at font scale 2.0 (shots looked at) |
History: GM-86a ❌ in run 46672007445 on the flow, not the app: it still tapped the take-out's delete confirmation, gone since "Undo after a delete" (#123, 29 Nov); the app deleted at once with "Deleted." and Undo, the goal back. The flow fixed (ef56e0af), and every literal id in the flows checked against master's code: no other stale one.

### #137 Receipt photos: the store, its deletes and the backup rules (no UI yet) — 22954b0b — 🟢 — 2026-12-01 15:43 UTC
Build: staging debug built in the job from 22954b0b (the final head, master 2b104eb9 merged in) · Device: CI emulator, Android 14, zone UTC
Flows: `group-137.sh` (`group-137ps.sh`, `group-137flows.sh`, `pr87.sh`), flows at 87e75288
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46671905588) | 🟢 | `+3554: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; `receipt_photos_test.dart` and `receipt_photos_platform_test.dart` named per case (the start's sweep, Delete all my data, Undo keeps the photo, a restore replaces the folder, no photo id in a backup, Android's backup rules name only the journal and the settings) |
| Build line (run 46674834057) | 🟢 | `head 22954b0b4d22e44c6202540648cdde5a433ec952 \| APK sha256 83738437f8690c232ac49924a769ae42bea3c0dfbbd2b3bb1d2de155df7c2b9b (built in this job)` |
| PS-1 the folder | 🟢 | after the first start, `files/` holds `journal.db` and `receipt_photos`; the folder empty |
| PS-2 the start's sweep | 🟢 | planted with `run-as`, the app stopped: a `.jpg` with a valid photo id no entry names, a `.jpg.part`, `stray.txt`, a `junk/` folder (4 listed: the control); after a start, the folder there and empty |
| PS-3 Delete everything | 🟢 | a photo planted while the app runs (listed); after Delete everything, gone, with its folder (back, empty, at the next start) |
| 137-10, 137-76 | 🟢 | flow 10 (delete with Undo), flow 76 (Add again; Undo removes only the copy) |
| BK-1..9, BK-4c | 🟢 10/0 | `pr87.sh`: the backup file's rows, a restore replacing the journal included |
| ⏳ a photo added and kept | | the picker, the camera and the viewer come with the PR that brings the UI |
History: the run's `log.txt` kept only the last child's rows (each child reopened it); the rows were read from the job's log. Fixed in the flows at 7952aa93.

### #146 Chips wrap whole words; the goal's name is the detail's heading — 2b104eb9 — 🟢 (read out as a heading ⏳) — 2026-12-01 14:48 UTC
Build: staging debug built in the job from 2b104eb9 (the final head, master df597ba1 merged in) · Device: CI emulator, Android 14, zone UTC
Flows: `group-146.sh` (flows 146a, 146b, the accessibility dump), flows at 064b5582
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46667210358) | 🟢 | `+3528: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; SQL and deno green; named in `test/goal_screens_test.dart`: "the bar says Savings goal; the goal's name is the heading, whole" |
| Build line (run 46669759205) | 🟢 | `head 2b104eb9ff98c67d4a2df03514e81ea6f64485be \| APK sha256 c292cf60b6877bbcad170d7d8757f8cc41fbea4d339a13714d2c0f6acbaaa122 (built in this job)` |
| HD-1 font scale 1.0 | 🟢 | a 40-character name, "Unforgettable mountain holidays together": the bar says "Savings goal"; the name is the heading, whole over two lines (shot looked at) |
| HD-2 320 dp wide, font scale 2.0 | 🟢 | the bar one line, "Savings goal"; the heading four lines, one word each; "Unforgettable" scaled down to fit whole; no word cut, no "…" (shot looked at) |
| HD-3 the accessibility dump | 🟢 | the `goal-name-heading` node reads the whole name, x 54–1026 of 1080 px, under the bar's node |
| ⏳ read out as a heading | | the dump has no heading attribute; the header flag rests on the widget test (`isSemantics(isHeader: true)`). TalkBack on a phone: the tester, in the TalkBack row on the store build |

### #143 Delete everything: the phone's currency again, as a fresh install — 7999edce — 🟢 — 2026-12-01 09:23 UTC
Build: staging debug built in the job from 7999edce (the post-merge head, master b6c2362f merged in) · Device: CI emulator, Android 14, zone UTC
Flows: `group-143.sh` (flow 143a), flows at 4d7cc80
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46609351545) | 🟢 | `+3521: All tests passed!`, 0 failed, 0 `[E]`; analyze clean; named in `test/me_test.dart`: "Delete everything on a th_TH phone: the currency is the region's again, THB" and the de_DE one (EUR) |
| Build line (run 46612680945) | 🟢 | `head 7999edceabc9a8344ce62126952f966473175c0b \| APK sha256 5ebe1149662a6126594cf136596b197ac08993c1c9a78b7e9aec5caca50f7c32 (built in this job)` |
| DA-1 the currency after Delete everything | 🟢 | Piggybow's per-app language set to th-TH (logged `[th-TH]`), so its region is TH and its text stays English: the first Welcome offers "Amounts in Thai baht (฿)"; after onboarding and Delete everything → Delete everything, Welcome offers "Amounts in Thai baht (฿)" again, and no "US dollar" (shot looked at) |
History: F-DA-1, seen on 0.2.0 (2) from Play on a phone in Thailand (the "0.2.0 (2) from Play on a phone" entry below): Thai baht at first install, "US dollar ($)" after Delete everything → fixed here.

### #145 Android: Sentry's start-up provider removed — ef3ea0df — 🟢 — 2026-12-01 09:15 UTC
Build: the store's build (`kind=prod-release`: prod, release, R8) built in the job from ef3ea0df (the post-merge head, on #144's 7c2d5023) · Device: CI emulator, Android 14, zone UTC
Flows: `group-145.sh` (SP-1, then `r1-net-backup.sh`: flows 95a, 95b), flows at 4d7cc80
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46609424995) | 🟢 | `+3524: All tests passed!`, 0 failed, 0 `[E]`; analyze clean; #144's 3523 plus this PR's test in `test/release_no_network_test.dart` |
| Build line (run 46611158155) | 🟢 | `head ef3ea0df6e46f895bd099b8d550c54993adb182f \| APK sha256 46fd02a33071302649b4a3e008353ee5472be732c552aec4f894bd0e1ba493e9 (built in this job)` |
| SP-1 the installed package's providers | 🟢 | `dumpsys package` lists two: `androidx.startup.InitializationProvider` and `dev.fluttercommunity.plus.share.ShareFileProvider` (the control that providers show at all); no `SentryPerformanceProvider`. The same as the PR's APK listing on this head (run 46609424622) |
| R1-1, R1-1b | 🟢 | flow 95a (cold start, a spend and a save, every tab, an export, background and resume) and flow 95b (Back up and Restore's screen) |
| R1-2 the network | 🟢 | the store build sent and received nothing: rx 0 tx 0 before and after the session, with the control seen both times |

### #144 Milestones: a goal reached outranks every milestone of the same Add — 7c2d5023 — 🟢 — 2026-12-01 09:03 UTC
Build: staging debug built in the job from 7c2d5023 (the post-merge head, on #143's 7999edce) · Device: CI emulator, Android 14, zone UTC
Flows: `group-144.sh` (flow 144a), flows at 4d7cc80
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46609414874) | 🟢 | `+3523: All tests passed!`, 0 failed, 0 `[E]`; analyze clean; #143's 3521 plus this PR's 2 tests in `test/milestones_test.dart` |
| Build line (run 46611141283) | 🟢 | `head 7c2d502332e1c58ebad73dbecead2047c09ae91f \| APK sha256 4bde725774f692075472e65db3a4027d07b5e5c69294b40cc8247fb7a189d886 (built in this job)` |
| GL-1 the goal line first | 🟢 | the first save reaches the goal "Bike": the celebration once; Home's pig delighted with "You reached Bike!" at once, and no "Your first save…" line; the same after a relaunch, with no second celebration |
History: the same case on 0.2.1 (run 46580501967) showed "Your first save. Your rainbow has begun." in that place (the 0.2.1 entry below). Since this landed, flow 21 itself expects the goal line at once (flows at 0f8cac0, flow 144a folded into it).

### #79 iPhone, first build: its own words, Open settings, the share origin, and the journal out of every backup — b6c2362f — 🟢 (the Android paths; an iPhone ⏳) — 2026-12-01 08:40 UTC
Build: the staging flavour, release, R8 (`kind=release`) built in the job from b6c2362f (the post-merge head, master b7c3c3b2 merged in) · Device: CI emulator, Android 14, zone UTC
Flows: `group-79.sh` (`pr87.sh`, then flows 00, 10, 42), flows at 9c43bc7
| Row / check | Result | Notes |
|---|---|---|
| Scope | | 28 files of shared Dart (backup, the journal store, the lock, Me, all five ARBs). The iPhone-only parts are gated at compile time (`kBackupFileBuilt`, true by default) or by platform (`excludeFromBackup` returns false on Android); these rows check that Android behaves as before |
| CI on this head, read per test (run 46592844408) | 🟢 | `+3519: All tests passed!`, 0 failed, 0 `[E]`; analyze clean; `test/platform_text_test.dart` ran; no golden changes |
| Build line (run 46594537296) | 🟢 | `head b6c2362fba1d46d65ff2e61ad7bbf50d1f02de61 \| APK sha256 2bcc337050b34688aeb439b0daa2a8fb11474e2d897f5857e53b86cb07402283 (built in this job)` |
| BK-1, BK-5 | 🟢 | Back up opens the share sheet with the file (701 bytes); dismissed, the screen keeps both passwords; nothing left in the cache |
| BK-2 | 🟢 | Delete all my data → "Moving from another phone?" → the file → Restore → "Your journal is back." → the entry on Timeline |
| BK-3, BK-6 | 🟢 | the wrong password, and a copy with one byte changed: "This password doesn't open this backup…", the password kept, no crash |
| BK-4, BK-4c, BK-8 | 🟢 | 1 GB, 52 MB and 49 MB random files, a PNG, a CSV and an empty file: "This isn't a Piggybow backup file.", no crash or ANR; the 49 MB file not read in (Java heap +32 KB) |
| BK-7, BK-9 | 🟢 | nothing kept from the picks; "Show password" is its own node, and it shows and hides |
| 79-00, 79-10, 79-42 | 🟢 | flow 00 (launch), flow 10 (the journal loop: add, edit, delete), flow 42 (the lock with its PIN) |
| ⏳ on an iPhone | | not run here: there's no iOS lane in CI yet; the tester, on the first iPhone build |

### master: the 0.2.1 (3) release smoke on the store's build — a5c8e207 — 🟢 (run A: R1 and the 6c smoke, 6C-21 on its re-run; run B: the language rows and the backup rows; 0.2.1 from Play on a phone ⏳) — 2026-12-01 06:21 UTC
Build: the store's build (`kind=prod-release`, `com.burrowsoft.piggybow`) built in each job from a5c8e207 (#141's fast-forward, `version: 0.2.1+3`); the release APK's bytes differ from job to job · Device: CI emulator, Android 14, zone UTC
Rows: `release-smoke-a` (`r1-net-backup.sh`, `smoke6c.sh`) and `release-smoke-b` (`tips-lang.sh`, `pr87.sh`), flows at 6bcd38b; `group-6c21.sh` at acb46f6
| Row / check | Result | Notes |
|---|---|---|
| CI on this sha, read per test (run 46580438150) | 🟢 | `+3494: All tests passed!`, 0 failed, 0 `[E]`; analyze clean; every job green, including "no tracking dependencies" and the staging debug APK. Every commit since 0.2.0's 9aaad272 has a noreply author and committer |
| Build line (run A 46580501967) | 🟢 | `head a5c8e207cb369613ca0c0dd98bed4ce4326bd2fb \| APK sha256 d09d971e38ab3a5fa722b91788733759f0d13814e688ca7f35881d22c468faa4 (built in this job)` |
| R1 (run A) | 🟢 3/0 | flow 95a (a spend, a save, every tab, an export, background and resume), flow 95b (Back up and Restore's screen); the store build sent and received nothing, rx 0 tx 0 before and after, with the control seen both times |
| The 6c smoke (run A) | 🟢 11/0 | `versionName=0.2.1`; not debuggable; INTERNET (pig tips) and no ACCESS_NETWORK_STATE; flows 00, 10, 11, 13, 14, 30, 42; the reminder posted in the berry colour (shade looked at) |
| 6C-21, flow 21 alone (run 46588316061, flows at acb46f6) | 🟢 1/0 | the celebration once; Home's pig delighted; after a relaunch "You reached Bike!" and no second celebration |
| TL (run B 46580517243) | 🟢 5/0 | de-DE, pt-BR, es-ES, fr-FR show no pig-tips switch and no AI label; en-US (the control) shows the switch, "Off: your pig's built-in tips." |
| The backup rows (run B) | 🟢 10/0 | BK-1 the share sheet with the file; BK-5 dismissed; BK-2 Delete all → restore → "Your journal is back."; BK-3 the wrong password; BK-4/4c 1 GB, 52 MB and 49 MB random files refused, not read in (Java heap +36 KB); BK-8 a PNG, a CSV and an empty file refused; BK-6 one byte changed; BK-7 nothing left in the cache; BK-9 Show/Hide password |
| ⏳ 0.2.1 from Play on a phone | | the tester, once Play updates the test phone: versionCode 3, Play's signer, the permissions; P1 again (the Add-again snack closes by itself with #134 in this build) |
History: 6C-21 ❌ in run A on the flow's expectation, not the app: when the first save also reached the goal, Home's line that visit was the first-save milestone (the pig-moments design then), and the goal's line came on the next visit. The flow allowed for it; its first re-run (46584937858) stopped on a YAML escape in the flow, before the app started → 🟢 in 46588316061. Since #144 the goal's line wins at once (#144's entry above).

### master: 0.2.0 (2) from Play on a phone — 9aaad272 — ❌ (P1: "Added again for today" stays up on this build, fixed since by #134; P0, P2 and P5 🟢 with one finding, F-DA-1, fixed by #143; P3, P4, P6–P8 ⏳) — 2026-12-01 06:06 UTC
Build: the store's 0.2.0 (2), installed by Play from the closed test (built from 9aaad272) · Device: a physical Android 13 phone, test data only
Rows: read over `adb` (the package's facts, its signer and permissions, the app in front, shots); input only inside Piggybow while it's in front; the system's share sheet and file picker done by hand
| Row / check | Result | Notes |
|---|---|---|
| P0 the Play install | 🟢 | versionName 0.2.0, versionCode 2, installed by Play; the signing certificate matches Play Console's app-signing key; the 8 permissions of 9aaad272's manifest, plus CHECK_LICENSE, which Play adds |
| P2 a real install's first run | 🟢 | onboarding, a spend, a save, Timeline, Summary and Me, each shot looked at |
| P1 "Added again for today" | ❌ | Timeline → long-press a spend → "Add again today": the snack still up at 25 s with nothing touched (shot). This build predates #134 (2ae7172a), which closes it after 4 s; see the 0.2.1 entry's ⏳ |
| P5 the backup file round trip | 🟢 | Back up with a test password → the file saved through the share sheet → Delete everything → Restore from that file → the goal, both spends and the save back as before; the file deleted afterwards |
| F-DA-1 the currency after Delete everything | ❌ | the first install offered Thai baht by the phone's region; after Delete everything, Welcome offered "US dollar ($)". Fixed by #143 (its entry above) |
| ⏳ P3 the reminder, P4 the app lock, P6 Piggybow's theme against the phone's mode, P7 the themed icon, P8 TalkBack | | the tester, on this phone with 0.2.0 or 0.2.1, when it's next available |

### #130 German: Gifts in full, "Geschenke & Spenden" — c80e7662 — 🟢 (device-free) — 2026-12-01 04:34 UTC
Build: none of its own here · Device: —
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46575029498) | 🟢 | `+3485: All tests passed!`, 0 failed, 0 skipped, 0 `[E]`; analyze "No issues found!"; master's 3483 plus the two LG2b goldens |
| The German Add sheet's layout | 🟢 | `languages_layout_test.dart` de "the Add sheet: a spend, its category and feeling picked" at 320 × 1, 320 × 2, 360 × 1 named (360 × 2 by the count, 0 failed and 0 skipped): the whole sheet scrolled to its end, every screenful checked for whole words, no overflow and 48 dp targets |
| LG2b the grid at Gifts | 🟢 | `add_de-gifts` light and dark at 320 × 2, byte-identical to render run 46574073477; the other 403 PNGs byte-identical to master f51704da; the manifest 405 with matching sha256s. Looked at: one column at text × 2, "Geschenke & Spenden" wraps between its words |

### #135 Note suggestions scroll into view when they show — f51704da — 🟢 — 2026-12-01 04:08 UTC
Build: staging debug built in the job from f51704da (the post-merge head on master c80ff431) · Device: CI emulator, Android 14, zone UTC
Flows: `group-135ns.sh` (flow 123a, then `group-ns2b.sh` unchanged), flows at 6bcd38b
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46570273439) | 🟢 | `+3483: All tests passed!`, 0 failed, 0 skipped; analyze "No issues found!"; `test/note_suggestions_test.dart` ran. No golden changes: the diff is `entry_sheet.dart`, the English ARB's descriptions and the test |
| Build line (run 46571756449) | 🟢 | `head f51704da6b938e35bbeba855b44ce64dfdfcce7c \| APK sha256 b939d2edbf839beed6a369da05678e309a467eea7472daaf20142831913d2120 (built in this job)` |
| NS-1 adding | 🟢 | nothing at "C"; at "Co" in Food: "Coffee with Mai", "Cookies", "Coffee beans" (newest first), no 4th; a tap fills the note |
| NS-2 editing | 🟢 | editing "Coffee with Mai" with "Coffee" typed: "Coffee beans" offered, never the entry's own note |
| NS-2b editing, real key input | 🟢 | the same with key events in place of the test driver's text: "Coffee beans" offered, the own note never |
| NS-2b+1 one more character | 🟢 | "Coffee ": "Coffee beans" still offered, the own note never |
| The chip's place | 🟢 | looked at with the keyboard up: the chip sits in full above the pinned Delete / Save changes bar (F-NS-1, under the bar before) |
History: F-NS-1 (found on #123's 9fe3f881 and 68a16189: the edit sheet's chips built but under the pinned bar) → fixed here; an early run on 6d24fa15 was 7/7.

### #122 Year in review — c80ff431 — 🟢 — 2026-12-01 03:40 UTC
Build: staging debug built in the job from c80ff431 · Device: CI emulator, Android 14, zone Asia/Bangkok, each year fixture on its own day (the device date set by root)
Flows: `group-122.sh` (flows 122a–f, `subflows/year_fixture.yaml`) at f3c5d88; `group-122d.sh` (flow 122b) at 6bcd38b
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46558935512) | 🟢 | `+3481: All tests passed!`, 0 failed, 0 skipped; analyze "No issues found!"; the four year test files ran (`year_fixture_test`, `year_review_test`, `summary/year_review_test`, `layout/year_review_goldens_test`) |
| The goldens | 🟢 | 403 PNGs: 385 byte-identical to master a4a0015e; the 18 year-review PNGs byte-identical to render run 46359429118 (from df1a874); the manifest lists all 403 with matching sha256s. The share card looked at: no amount with "Show amounts" off, no goal names |
| Build line (runs 46567000754, 46569004001) | 🟢 | `head c80ff431973d99026a6b1a00baba543508bb4fa7 \| APK sha256 b22f78a7db1746943f967409b2ede4dbbed0240b778dcbf707335ae8dca762dd (built in this job)` |
| YR-A0 the real clock | 🟢 | YEAR_FULL's journal, then a plain launch (no fixture) on 1 Dec 2026, noon Bangkok: Home shows "Your 2026 with Pip" |
| YR-B every card | 🟢 | YEAR_FULL: Home's card opens the review; 40 things on 40 days; $500.00 put aside; Food & drinks with 6 worth it; a goal reached (Bike); October calmest; thanks with 2027; Back and Done; "Not now" hides the card and Me keeps "Your year in review" |
| YR-D, YR-D2 the share card | 🟢 | "2026 with Pip" with amounts hidden; "Show amounts" adds $500.00; "Share my year" puts Android's share sheet ("Sharing image", with the card) on screen (YR-D2, run 46569004001) |
| YR-B2 the variants | 🟢 | YEAR_NOGOAL: "Trip is 15% of the way." in the goals card's place; YEAR_TIE: no worth card |
| YR-C, YR-A2 none | 🟢 | YEAR_NINE (9 entries) and YEAR_JAN16 (16 Jan 2026): no card on Home, no row in Me |
| YR-A1 January | 🟢 | YEAR_JAN on 10 Jan 2026: the card reviews 2025, "Your 2025 with your pig", 12 things |
History: runs 46561652160 (0/7) and 46564849229 (4/7) failed on the flows only (the launcher's ANR dialog after the clock change; asserts that didn't allow for the scrolled Home); the app was right in their screenshots.

### #124 Pig moments: the worth-it face, Nothing today, gentle milestones — a4a0015e — 🟢 — 2026-12-01 02:09 UTC
Build: staging debug with Plus built in (`kind=plus-owned`) built in the job from a4a0015e · Device: CI emulator, Android 14, zone UTC, the device clock set by root
Flows: `group-124.sh`, `group-124nt0.sh`
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46457754775) | 🟢 | `+3403: All tests passed!`, 0 failed, 0 `[E]`; analyze "No issues found!"; deno 37/0; the SQL asserts pass |
| The goldens | 🟢 | 385 PNGs: 379 byte-identical to master's; the 6 new ones (the milestone, Nothing today on the week card, the worth-it moment, light and dark) byte-identical to render run 46455574435; the manifest lists exactly those 385; the 6 looked at |
| Build line (runs 46460648477, 46465085432) | 🟢 | `head a4a0015e500f9577790f98866b35c59f1b0fe70c \| APK sha256 0882dce0c592d2cb829b9d6cc0761206f6a65f9ab953477dfe28d88f52375d3e (built in this job)` |
| NT-0 before 18:00 | 🟢 | at 17:30 on a day with no entries: no "Nothing today" button (run 46465085432) |
| NT-1 from 18:00 | 🟢 | the button on the week card; a tap → the pig's "A no-spend day. Nice and calm." and "Noted: a no-spend day." with Undo |
| NT-U Undo | 🟢 | Undo clears the day's mark; the button is back |
| NT-2 a spend the same day | 🟢 | noted again, then a spend: the mark goes, no button |
| GM-1 milestones | 🟢 | the first save → "Your first save. Your rainbow has begun."; the 10th entry → "Your 10th entry. A lovely start."; not shown again after a relaunch |
| NB-1, NB-2, NB-3 the night pig | 🟢 | the night line before 04:00 and the day's pig at 04:00 with no tap; the day's pig on a cold start at 05:00; "+ New goal" under the goal card |
History: NT-0 ❌ in run 46460648477 (the row set 17:59, the launch took over a minute, and the button rightly showed at 18:00) → the row checks at 17:30, 🟢 in run 46465085432.

### #125 Round-up saves — 68a16189 — 🟢 — 2026-11-30 15:39 UTC
Build: staging debug built in the job from 68a16189 · Device: CI emulator, Android 14
Flows: `group-125.sh` (flows 125a, 125b)
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46446929662) | 🟢 | `+3299: All tests passed!`, 0 failed, 0 `[E]`; analyze "No issues found!"; deno 37/0; the SQL asserts pass |
| The goldens | 🟢 | 379 PNGs: 371 byte-identical to master's; the 8 round-up shots (the Home offer in English and German, Me with the switch on, the pig-name dialog over the longer list) byte-identical to render run 46359133172; the manifest lists exactly those 379; the 8 looked at |
| Build line (run 46449439510) | 🟢 | `head 68a1618912831b20b443fcf8e1563acec1fdece5 \| APK sha256 7449602afa6aa817fadf98ce7f4bc86a64c880d9bfb2b4a2013b1615ffa91fb6 (built in this job)` |
| RU-1 offered and saved | 🟢 | switch on, a goal "Bike": a $12.40 spend → "Round up and save $0.60 toward Bike?" → Save → a $0.60 save on Timeline |
| RU-2 a round amount | 🟢 | $12.00 → no offer |
| RU-3 the switch off | 🟢 | $12.40 → no offer |
| RU-4 no decimals | 🟢 | home JPY: ¥437 → ¥63 offered and saved; home KRW: ₩4,350 → ₩650 offered and saved |
| Another currency; the switch through a backup | 🟢 | this PR's own tests (`round_up_test.dart`, `backup_snapshot_test.dart`), in the CI above |

### #134 Added again for today: goes by itself after 4 seconds — 2ae7172a — 🟢 (device-free; recorded after the landing) — 2026-11-30 15:07 UTC
Build: none of its own here · Device: —
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46444140039) | 🟢 | `+3253: All tests passed!`, 0 failed, 0 `[E]`; analyze "No issues found!"; deno 37/0; the SQL asserts pass; the base's 3250 plus this PR's 3 tests |
| The fix's tests (`add_again_test.dart`) | 🟢 | "'Added again for today' goes by itself after its 4 seconds, with no screen reader"; the control (a snack bar with an action and no persist, as before) never closes by itself; Undo takes back only the copy; the long-press and edit-menu paths |
| The goldens after the merge of master | 🟢 | 373 PNGs: 371 byte-identical to master's; `timeline_added-again` light and dark byte-identical to render run 46397305578; the manifest 373 with 0 mismatches; both looked at (Undo on its own row under the message) |
| ⏳ on a device | | under the emulator's test driver the app reads a screen reader as on, where the message stays by design; the snack closing by itself rests on the widget tests. Before the fix, on 0.2.0 from the store on a real phone with no test driver, the message was still up at 25 s (see the 0.2.0 phone rows) |

### #123 Add and Edit sheet: Undo after a delete, note suggestions, haptics — 9fe3f881 — 🟢 (device rows carried from 999eed8b; NS-2 waived) — 2026-11-30 14:42 UTC
Build: staging debug built in the job from 999eed8b · Device: CI emulator, Android 14
Flows: flow 10, flow 123a, the haptics rows HP-1/HP-2
| Row / check | Result | Notes |
|---|---|---|
| Carry | 🟢 | 9fe3f881's only parent is 999eed8b, and it changes `test/note_suggestions_test.dart` only (0 files outside `test/`) |
| CI on 9fe3f881, read per test (run 46440383002) | 🟢 | `+3244: All tests passed!`, 0 failed, 0 `[E]`; analyze "No issues found!"; deno 37/0; the SQL asserts pass |
| Build line (run 46398471128) | 🟢 | `head 999eed8bd97ad5dd83ba12a3bae843a735808986 \| APK sha256 53572902d8b9a7109009e2b7599d255afac6f0ec9a57c0efe8641ab8f19782e7 (built in this job)` |
| UD-1 delete with Undo | 🟢 | delete → "Deleted." with Undo → Undo brings the entry back as it was; delete again, the snack swiped away → gone, and still gone after a relaunch. The 5 s close is the widget tests' (`undo_delete_test.dart`): under the test driver the app reads a screen reader as on and keeps the snack by design |
| NS-1 adding | 🟢 | nothing at one letter; "Co" in Food offers "Coffee with Mai", "Cookies", "Coffee beans" (newest first, at most 3; another category's "Coach fare" left out); a tap fills the note |
| NS-2 editing | waived | the chips didn't show in the edit sheet; the widget test passes. Found as F-NS-1 (the chips under the pinned bar), fixed in #135 |
| HP-1 a save vibrates | 🟢 | one new vibration from the app with status "finished" |
| HP-2 touch feedback off | 🟢 | with the system's touch feedback off, the save's vibration is recorded as "ignored_for_settings"; the setting put back |

### master: groups E and the captain's risks again, and C+F's quick amounts and trip — 5fb308b4, 03bfe9b — 🟢 (RE-1..3 on 5fb308b4; RK-1..5, QA-1/2 and CU-1 on 03bfe9b, with Add tapped where it's drawn while F-AS-1 is open; by node ⏳) — 2026-11-30 00:46 UTC
Build: staging debug (`kind=debug`), built in each job from the sha named; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, zone UTC, the device clock moved by root
Rows: `group-e.sh` (run 46329925435 on 5fb308b4, flows `tests/retro` @ 50a7a75, APK c0cf8e9c…): 3/0; `e-risk.sh` (run 46183337423 on 03bfe9b, flows @ bb0ca0e, APK d877d924…): group-risk 4/0, pr57 2/0, group-f 1/0 (its group-e part ❌, then re-run on 5fb308b4)
| Row / check | Result | Notes |
|---|---|---|
| RE-1 a weekly repeat | 🟢 | flow 88a: a $12 Food spend with Repeat every week; Me → Repeating entries lists it |
| RE-2 eight days later | 🟢 | flow 88b: a cold start adds the week's $12 spend; Home says "Added from your repeats" until OK; Timeline marks both entries with the repeat's icon; the added one's edit sheet reads "Added by your repeat: Every week on …" |
| RE-3 changed, then stopped | 🟢 | flow 88c: $15 from the next one; stopped; "None yet"; the added entries stay |
| RK-1, RK-2 | 🟢 | as on 7d2806d (the entry above): another currency in the Add sheet; a euro save with a take-out |
| RK-3 a backup with a repeat and a euro spend | 🟢 | flows 93c + 93d: a backup (957 bytes) with a weekly repeat and a €20 spend at 1.10, restored on a fresh start: the repeat in Me, the €20 with "= $22.00" on Timeline |
| RK-5 catching up from the background | 🟢 | flows 93e + 93f: back from the background 8 days later, no restart: "Added from your repeats" |
| QA-1, QA-2 quick amounts (C+F's re-run) | 🟢 | flow 75: Food's chips 80, 45, 125 (each once, at most 3, "Use $80.00"); a tap fills the amount, the caret at the end, saving nothing; Add saves it; Transport's own chip; none for Groceries, Saved or an edit. Flow 75b: the three at font scale 2.0 |
| CU-1 a trip abroad (C+F's re-run) | 🟢 | flow 89a: ฿300 at 1 THB = 0.028 → $8.40; flipped 1 USD = 35.71 → $8.40; Summary $8.40; Timeline ฿300; the last rate comes back |
| ⏳ RE-1, RK-3, RK-5 by node | | the flows tap Add where it's drawn after a Repeat choice (F-AS-1); by its id again once F-AS-1's fix lands |
History: on 03bfe9b, RE-1 ❌ at flow 88a's Repeat choice (the amount's keyboard still covered Repeat; the taps reported done, the row never changed) → 88a closes the keyboard first. On 5fb308b4: RE-2 ❌ twice in the flow (the first Timeline row, then the repeat's line below the fold, under the pinned buttons, not scrolled to), RE-3 ❌ after it (88c waited for Home; 88b ends on Timeline) → each fixed in the flow, then 3/0. No app fault

### master: the 0.2.0 release smoke on the store's build — 9aaad272 — 🟢 (two runs: R1 with a backup and the 6c smoke; pig tips in English only and the backup rows; a Play-installed build on a phone ⏳) — 2026-11-30 00:03 UTC
Build: the store's flavour and build (`kind=prod-release`: release + R8, no crash-report DSN, a throwaway signing key made in each job, so the APK's sha differs per job), built in each job from 9aaad272, the 0.2.0 app (master since only moved for build config and TESTING.md); installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, zone UTC
Rows: `tool/device-rows/release-smoke-a.sh` (`r1-net-backup.sh`, `smoke6c.sh`) and `release-smoke-b.sh` (`tips-lang.sh`, `pr87.sh`); the runs named per row
| Row / check | Result | Notes |
|---|---|---|
| R1-1 a session on the store build | 🟢 | run 46318250482 (flows `tests/retro` @ e201b15, APK 176a44f1…), flow 95a: a cold start; a spend and a save; Timeline, Summary, Me; an export to the share sheet and back; to the background and back |
| R1-1b a backup in the same session | 🟢 | flow 95b: Me → Back up with a password, the share sheet and back, no error; Restore's screen opened and closed |
| R1-2 the bytes | 🟢 | the app's uid: rx 0 tx 0 after the install (before the first launch) and after the session and a minute's wait. The control in the same readings: the shell's uid, just after fetching a file from the runner, rx 410 tx 545 before, rx 820 tx 2746 after; netstats entries 43 → 87 |
| 6C-pkg, 6C-debug | 🟢 | run 46323335985 (flows @ 8290c29, APK f77122ec…): `com.burrowsoft.piggybow`, versionName 0.2.0; not debuggable |
| 6C-net the permissions asked for | 🟢 | the requested list (kept in the evidence): INTERNET, RECEIVE_BOOT_COMPLETED, VIBRATE, POST_NOTIFICATIONS, USE_BIOMETRIC, USE_FINGERPRINT, com.android.vending.BILLING and the app's own receiver permission; INTERNET once (pig tips, since #95), no ACCESS_NETWORK_STATE |
| 6C the flows | 🟢 | 00 the smoke launch, 10 the journal loop, 11 a save with no goal, 13 a double tap on Add, 14 Timeline's filters, 30 the onboarding paths, 21 a goal reached once, 42 the lock's PIN |
| 6C-48 the reminder | 🟢 | posted within 6 minutes of the time set, in the app's berry (0xffa8456a); the shade and status bar shot |
| TL-de-DE, TL-pt-BR, TL-es-ES, TL-fr-FR pig tips not offered | 🟢 | run 46320719888 (flows @ 5de01de, APK 92c163b4…), flow 94f per language: Android's per-app language read back as set before and after each flow; the app in that language (Me's tab "Ich", "Eu", "Yo", "Moi", from its own ARB files); no pig tips switch anywhere down Me; no AI label on Home's tip |
| TL-en the control | 🟢 | flow 94g in en-US: the switch is there, "Off: your pig's built-in tips." |
| BK-1…BK-9, BK-4c the backup rows | 🟢 | run 46317806782 (flows @ e201b15, APK 388978be…), `pr87.sh`: 10 pass, 0 fail; BK-4c +24 KB at the refusal (3424 → 3448 KB) |
| ⏳ a Play-installed build | | 0.2.0 (2) from internal testing on a phone: the Play app-signing certificate, versionCode 2, the 8 permissions (read-only checks), with the owner's word |
History: run A first stopped at the build (Maven Central answered HTTP 429 for Flutter's release engine; no row ran) → re-run 46318250482: R1 3/0, 6C 10/2, both 6c failures the script's (6C-net counted INTERNET twice, the requested and the granted lists; flow 42 wasn't on the flows branch) → fixed, 6c re-run 46323335985: 12/0. Run B (46317806782, the job red from this first TL pass; its BK part 10/0) ran every language in English (the flow cleared the app's data after its language was set, which drops it) → the order fixed and a positive check added, re-run 46320719888: 5/0

### #101 Pig tips on: the approved texts, and tips in prod's build — 9aaad272 — 🟢 (CI and the goldens; the store build's rows in the release smoke above) — 2026-11-29 22:24 UTC
Build: none of its own here; the store build's rows are in "the 0.2.0 release smoke" above · Device: —
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46296759084) | 🟢 | `+3169: All tests passed!`, 0 failed, 0 `[E]` lines; analyze "No issues found!"; the l10n parity step green; deno 37/0; the SQL asserts pass |
| The goldens against their render | 🟢 | at 4f28b206: render run 46295677555 (from a43f303a) and `test/goldens/` identical both ways, 370 files by name and sha256, manifest included; 9aaad272 is a pure merge of master 0319f892 into 4f28b206 (its tree = `git merge-tree`, the same patch-id) with no change in `test/goldens/` |
| The two goldens that change (TP1) | 🟢 | `me_tips-sheet` light and dark at 320 × 2: the bullet now reads "It sends a short summary in numbers with a random ID, never your …"; wraps cleanly, nothing clipped; looked at, old against new |

### master: #104 on master, the store's build — f038ca37 — 🟢 (R1 with a backup; the backup rows on the store build) — 2026-11-28 20:50 UTC
Build: the store's flavour and build (`kind=prod-release`), built in the job from f038ca37, APK ccb6d5fe…; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, zone UTC
Rows: `tool/device-rows/store-backup.sh` → `r1-net-backup.sh` then `pr87.sh` (emulator run 46185107077, flows `tests/retro` @ 1e55215): 3/0 and 10/0
| Row / check | Result | Notes |
|---|---|---|
| R1-1, R1-1b, R1-2 | 🟢 | flows 95a and 95b (a backup to the share sheet, Restore's screen); the app's uid rx 0 tx 0 before and after; the control: the shell's uid rx 410 tx 1357 before, rx 820 tx 6910 after, both fetches arrived |
| BK-1…BK-9, BK-4c | 🟢 | 10 pass, 0 fail; BK-4c +32 KB at the refusal (3500 → 3532 KB); BK-9 the eye toggles (F-87-1 closed) |

### #104 Backup in the store build: TalkBack eye, header check, plural, final cost — f038ca37 — 🟢 (carried from 323f1a0a: a pure merge of master with the same patch; the backup rows on a release build, before landing; on master after it, release and the store's build ⏳) — 2026-11-28 20:08 UTC
Build: staging release (`kind=release`), built in the job from 323f1a0a, APK sha256 7b2ac035…; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, zone UTC
Rows: `tool/device-rows/pr87.sh` (emulator run 46181666172, flows `tests/retro` @ 802b0b3): 10 pass, 0 fail. The app's files are read as root (adbd runs as root on this image), since `run-as` doesn't work on a release build
| Row / check | Result | Notes |
|---|---|---|
| Carried to the merge head f038ca37 | 🟢 | its parents 323f1a0a and master c10f6771; its tree equals `git merge-tree --write-tree` of the two (a pure merge); `git patch-id --stable` 87e302ed… for 5124a80a → 323f1a0a and for c10f6771 → f038ca37 (the same patch on master); master's side adds 3 commits in `supabase/` and `.github/` only. CI on f038ca37 read per test (run 46183928254): `+2800: All tests passed!`, 0 failed, 0 skipped; analyze "No issues found!"; deno 37/0; the SQL asserts pass |
| CI on 323f1a0a, read per test (run 46179668099) | 🟢 | `+2800: All tests passed!`, 0 failed, 0 skipped; analyze "No issues found!". The one commit since 26fc31c8 changes `test/backup_ui_test.dart` only |
| BK-1 Back up opens the share sheet | 🟢 | flow 91a: `piggybow-backup-2026-11-28.piggybow` (693 bytes), copied to Downloads for the restore rows |
| BK-5 the share sheet dismissed | 🟢 | flow 91b: the screen stays, both passwords kept (read by text, with the fields' new containers), no message; the export cache empty after |
| BK-2 Restore on a fresh start | 🟢 | flow 91c: Delete all my data → "Moving from another phone?" → the file → Restore → "Your journal is back." → the noted spend on Timeline; Restore → done 96 ms (an emulator: information only) |
| BK-3 a wrong password | 🟢 | flow 91d: "This password doesn't open this backup. Check it and try again."; the password kept |
| BK-4 too big, or not a backup | 🟢 | flow 91e ×3: 1 GB, 52 MB and 49 MB of random bytes, each "This isn't a Piggybow backup file.", no crash or ANR |
| BK-4c the 49 MB file not read in | 🟢 | the Java heap's PSS before the pick → at the refusal: 3524 → 3560 KB (+36 KB; the row fails at 16 MB). meminfo's summary: 3544 → 4508 → 3524 KB ten seconds later. On 7d2806d, before the header check: 6732 → 107400 → 6640 |
| BK-8 other files renamed .piggybow | 🟢 | flow 91e ×3: a PNG, a CSV and an empty file, each "This isn't a Piggybow backup file.", no crash; looked at |
| BK-6 one byte changed | 🟢 | flow 91d on a copy with one byte changed: the wrong-password line, no crash |
| BK-7 nothing left behind | 🟢 | the cache holds no copy of the picked files and no random-id folder (listed) |
| BK-9 the password's eye | 🟢 | flow 91f: "Show password" is its own node (TalkBack reaches it); a tap shows the typed password and "Hide password", a second tap hides it; both shots looked at (F-87-1, fixed here) |
| On master, the store's build | 🟢 | run 46185107077 on f038ca37 (`kind=prod-release`): R1 with a backup 3/0 and the backup rows 10/0 ("master: #104 on master" above); f038ca37 is the very sha this entry's 🟢 was carried to |

### master: #87 backup to a file, group E's repeats (#70, #73, #77), the captain's riskiest checks after #92 — 7d2806d — ❌ (one finding, F-AS-1: after a Repeat choice, the Add button's accessibility node stays ~700 px above where it's drawn; RE-1, RK-3 and RK-5 tapped it by its node and missed. The backup rows, RK-1 and RK-2 🟢; re-run by node after the fix ⏳) — 2026-11-28 19:18 UTC
Build: staging debug (`kind=debug`), built in each job from 7d2806d, APK sha256 d877d924… in both; installed = built. 7d2806d is 093ca12f's app with TESTING.md only (a docs merge) · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, zone UTC, the device clock moved by root
Rows: `tool/device-rows/e87-risk.sh` → `group-e87.sh` (`group-e.sh`, `pr87.sh`) then `group-risk.sh` (emulator run 46177707916, flows `tests/retro` @ 89d2c24): 9 pass, 3 fail; `group-risk.sh` alone, earlier (run 46174997888, flows @ 705e483): 3 pass, 1 fail
| Row / check | Result | Notes |
|---|---|---|
| CI on this app tree, read per test (093ca12f's push CI, run 46173400441) | 🟢 | `+2793: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; deno 32/0; the SQL asserts pass |
| BK-1 Back up opens the share sheet | 🟢 | flow 91a: the file `piggybow-backup-2026-11-28.piggybow` (689 bytes), copied to Downloads for the restore rows |
| BK-5 the share sheet dismissed | 🟢 | flow 91b: the screen stays, both passwords kept, no message; the export cache empty after |
| BK-2 Restore on a fresh start | 🟢 | flow 91c: Delete all my data → "Moving from another phone?" → the file → Restore → "Your journal is back." → Done → the noted spend on Timeline; Restore → done 103 ms (an x86 emulator, not a phone: information only) |
| BK-3 a wrong password | 🟢 | flow 91d: "This password doesn't open this backup. Check it and try again."; the password kept |
| BK-4 too big, or not a backup | 🟢 | flow 91e ×3: 1 GB, 52 MB and 49 MB of random bytes, each "This isn't a Piggybow backup file.", no crash or ANR. The Java heap (KB), before → at the message → 10 s later: 1 GB 7596 → 6956 → 6712; 52 MB 6732 → 6856 → 6716; 49 MB (under the size cap) 6732 → 107400 → 6640 (a counted row for it, BK-4c, comes with the header check) |
| BK-6 one byte changed | 🟢 | flow 91d on a copy with one byte changed: the wrong-password line, no crash |
| BK-7 nothing left behind | 🟢 | the cache holds no copy of the picked files and no random-id folder (listed) |
| RK-1 the Add sheet in another currency | 🟢 | flow 93a, both runs: the chip, the rate, "That's $4.20 at this rate.", the baht quick amounts top to bottom; Repeat off with "Repeats work in your home currency for now."; a quick amount keeps the rate ($8.40) |
| RK-2 a euro save with a take-out | 🟢 | flow 93b, both runs: €100 at 1.10 ($110), $50 out ($60); an edit to €10 refused ("Some of this money was taken out of Bike…"); €120 kept with its rate: $82.00 |
| RE-1 a weekly repeat | ❌ | flow 88a: after Repeat → every week, the tap on Add by its id didn't save and the sheet stayed. The hierarchy puts Add at [42,1455][1038,1591], over the note; it's drawn at about y 2160–2295, under Repeat (F-AS-1). RE-2 and RE-3 need RE-1's repeat and didn't run |
| RK-3 a backup with a repeat and a euro spend | ❌ | flow 93c, both runs: the same tap on Add after the Repeat choice (F-AS-1); its restore half (93d) didn't run |
| RK-5 a repeat catching up from the background | ❌ | run 46177707916: flow 93e's tap on Add after the Repeat choice (F-AS-1). The earlier run 46174997888 passed it (93e + 93f: back from the background 8 days later, no restart, "Added from your repeats") on the same APK |
| ⏳ RE-1..3, RK-3, RK-5 by node | | after F-AS-1's fix, tapping Add by its id. Meanwhile the flows tap Add where it's drawn (`e-risk.sh`, on a later master) |
History: 4ed3184 (run 46172275693): RE-1 ❌ at the same tap, then taken for timing (a wait and a retry added) → 7d2806d: the hierarchy shows the node in the wrong place (F-AS-1). BK-3 and BK-6 ❌ there were the flow's exit (Back only closed the keyboard), fixed in the flow

### master: group D — the home-screen widget (#71, #72) — f038ca37 — 🟢 (WD-1 and WD-2 on master f038ca37; the ❌ on 093ca12f and 5124a80a was the row's own count, not the app) — 2026-11-29 18:52 UTC
Build: staging debug with Plus built in, `kind=plus-owned`, built in each job from the sha named: 093ca12f and 5124a80a; both jobs built the same APK, sha256 1b69b3bb…; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, Pixel Launcher, zone UTC
Rows: `tool/device-rows/group-d.sh`, first as a child of `group-d-po1.sh` (emulator run 46173528728 on 093ca12f, flows `tests/retro` @ 11594eb), then on its own (emulator run 46178559210 on 5124a80a, flows @ f73edee)
| Row / check | Result | Notes |
|---|---|---|
| WD-1 on 093ca12f | ❌ | flow 92a passed: Pixel Launcher's picker lists Piggybow with its preview, "Today's spending and your goal" and "3 × 2". Then the row script's drag, and its count of bound widgets read 0 → 0. This version of the row took no shot after the drag. The run concluded failure on this row (group-d exit 1); its other children passed (PO-1, NB-1 to NB-3) |
| WD-1 on 5124a80a (the same APK) | ❌ | the drag (`input draganddrop`), then a shot: **the widget is on the home screen, in the launcher's resize frame, drawn with the pig, "Spent today", "$12.00", "No goal yet" and its "+"** (looked at). The count still read 0 → 0, so the row's fallback ran 92a again: its long press at (50%, 45%) landed on the placed widget (the failure's shot shows the resize frame), so there was no "Widgets" to tap and the flow stopped |
| The cause | | the row script, not the app: the count grepped `dumpsys appwidget` for `provider=ComponentInfo{` and read 0 with the widget on the screen. The row now counts any `provider=…ComponentInfo{<app id>/` line. A control stops the row if the dump doesn't name the app's provider at all, so an empty dump can't read as 0. The dump's lines naming the app are kept as evidence. Back closes the resize frame before flow 92b (`tests/retro` @ 802b0b3) |
| WD-1 re-run on 03bfe9b | 🟢 | emulator run 46181692459 (flows @ 802b0b3, APK 1b69b3bb…): the count with its control, 0 → 1 (the dump's lines kept); flow 92b read "Spent today"; a tap opens Piggybow. WD-2 ❌ in that run at flow 92c's last step: the flow expected Home after the PIN, but the widget's tap opens the app as it was left (by design) → the flow fixed |
| WD-1 on f038ca37 | 🟢 | emulator run 46296571533 (flows @ 1e55215, APK 8f3de9ee…): the first drag didn't bind (0 → 0), the held long press did (0 → 1); "Spent today"; a tap opens Piggybow |
| WD-2 the widget with the lock on | 🟢 | the same run, flow 92c: only the pig and "Tap to open" (no amount, no "+"); a tap shows the lock first, nothing past it; after the PIN, the app as it was left |

### master: #96 Night ends at 04:00, "+ New goal" as a text button, no amount echo abroad — 093ca12f — 🟢 (retroactive; the night pig at 05:00, F-B1, closed) — 2026-11-28 18:28 UTC
Build: staging debug with Plus built in, built in each job from the sha named: `kind=plus-owned` (093ca12f, the row's sha) and `kind=plus-rows` (4ed3184, #96's own landing); installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, zone UTC, the device clock set by root
Rows: `tool/device-rows/fb1-night.sh`, run as a child of `group-d-po1.sh` (emulator run 46173528728, flows `tests/retro` @ 11594eb; that run concluded failure on another child, group D's WD-1, above) and of `fb1-pa3.sh` (emulator run 46168828824 on 4ed3184, flows @ 785c7e2)
| Row / check | Result | Notes |
|---|---|---|
| Master's push CI, read per test (run 46173400441, this sha) | 🟢 | `+2793: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; server tests (deno) 32 passed, 0 failed; the SQL asserts pass |
| #96's own landing, 4ed3184: push CI read per test (run 46168710983) | 🟢 | `+2787: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; deno 32/0; the SQL asserts pass |
| The commits since deba760c | 🟢 | 12, every one authored and committed by the noreply identity |
| NB-1 Home open across 04:00 | 🟢 | flow 96a: a fresh journal with one spend, hidden and reopened, at 03:56: the sleepy pig's "It's getting late. I'll be here tomorrow."; at 04:00:02 the day's pig, with no tap |
| NB-2 a cold start at 05:00 | 🟢 | flow 96b: the day's pig ("Small steps count, even tiny ones."), where F-B1 had the night line; on 4ed3184 and on 093ca12f |
| NB-2 the Add sheet in euros | 🟢 | €12.34 typed with the EUR chip: no "= €12.34" echo under the amount; looked at |
| NB-3 "+ New goal" | 🟢 | flow 96c: a text button at the right, under the goal card (builds with Plus only: a second goal is Plus's); on 4ed3184 (plus-rows) and on 093ca12f (plus-owned); looked at |
History: NB-1 ❌ on 4ed3184 (run 46168828824): right after the flow's own spend, Home showed the pig's reaction ("Noted. Thanks for writing it down.") in place of the night line. The flow now hides and reopens Home first, as #53's rows do; a fault in the flow, not the app

### #95 Pig tips in the release build: INTERNET for them only, behind their texts — 093ca12f — 🟢 (R1: the store build sends nothing, shown with a positive control; the Plus probe as data; real Play Billing and its hosts ⏳) — 2026-11-28 17:58 UTC
Build: the store's flavour and build (`kind=prod-release`: release + R8, no crash-report DSN, a throwaway signing key made in the job, so the APK's sha differs from job to job), built in the job from 093ca12f, APK sha256 fbf5794e…; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Rows: `tool/device-rows/r1-net.sh` (emulator run 46172236564, flows `tests/retro` @ 11594eb): 2 pass, 0 fail. The app's own bytes are read with `ci/tool/emulator/net_bytes.sh` (that uid's netstats lines only). Each reading has a positive control: the device's shell fetches a small file from the runner just before it, and the run stops, never reading as zero, if the dump is empty, the fetch didn't arrive, the shell's uid shows no bytes, or its bytes didn't grow
| Row / check | Result | Notes |
|---|---|---|
| CI on this head, read per test (run 46168835731) | 🟢 | `+2793: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; deno 32/0; the SQL asserts pass |
| R1-1 a session on the store build | 🟢 | flow 95a: a cold start; a spend and a save; Timeline, Summary, Me; an export to the share sheet ("Sharing 1 file: piggybow-2026-11-28.csv") and back; to the background and back; looked at. Me has no Back up, Restore or Pig tips rows, as a store build should |
| R1-2 the bytes | 🟢 | the app (uid 10192): rx 0 tx 0 after the install, before the first launch; rx 0 tx 0 after the session and a minute's wait |
| R1-2 the control, the same readings | 🟢 | before: netstats entries 52; the shell's uid 0 (shared with root daemons), just after its fetch, rx 410 tx 1365. After: entries 91; rx 820 tx 3614. Both fetches arrived (HTTP 200, 20 bytes) |
| The Plus probe, on fa9c6a6c (the head before the merge with master) | ⚪ data | emulator run 46168735175, `kind=plus-probe` on a Play Store image: the app stayed up 120 s after Play Billing started, 0 crashes; its permissions are exactly the store build's (INTERNET, no ACCESS_NETWORK_STATE); Play Billing's logging couldn't schedule its upload without that permission (3 warnings, no upload attempted); billing didn't connect (no account on the image); the uid's bytes 0 before and after (read before the control existed) |
| ⏳ real Play Billing | | a billing session with the store's product on a phone, and the hosts it talks to, before any Plus release |
| ⏳ pig tips switched on in a store build | | the texts and the switch-on are their own PR; tips are off here |
History: R1 first passed on this head without a control (run 46169651800, rx 0 tx 0 both times, but an empty dump would read the same) → the control was added and R1 run again (run 46172236564)

### master: pig tips, the app's side (#93 the client, #94 the screens) — deba760c — 🟢 (one finding, F-TI-1: a second tip call after off → on the same day, fixed in #95, 🟢 on master 7d2806d; other languages ⏳) — 2026-11-28 16:53 UTC
Build: staging debug with pig tips on, their server pointed at a mock on the runner (`kind=tips-mock`), built in the job from deba760c, APK sha256 1fa4dc48…; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US; root moves the device clock for the following days
Rows: `tool/device-rows/group-tips.sh` (emulator run 46166682735, flows `tests/retro` @ 1a06c8f): 5 pass, 1 INFO (TI-7b), 0 fail. The mock (`tool/device-rows/tips_mock.py`) checks every tip request against the contract (`pig-tip-request.json`) and logs every request (`tips-mock.jsonl` in the evidence)
| Row / check | Result | Notes |
|---|---|---|
| Master's push CI, read per test (run 46166156562, this sha) | 🟢 | `+2786: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; server tests (deno) 32 passed, 0 failed; the SQL asserts pass |
| The commits since e80101ed | 🟢 | 11, every one authored and committed by the noreply identity |
| Goldens at deba760c (render 46164465290 on 28ed141) | 🟢 | my own download: 361 PNGs = manifest = committed at deba760c, both ways, by sha256; against e80101ed: 353 identical, 8 new (the written tip, the report sheet, the tips sheet, Me with tips on; light and dark), all looked at |
| TI-1a nothing leaves before Yes | 🟢 | flow 94a: the built-in tip first; Your privacy names pig tips; Me's switch asks first; "Not now" leaves it off; the mock heard nothing |
| TI-1b Yes, and TI-6 the labels | 🟢 | flow 94b: one signup, one tip call with a contract-valid body; Home shows the written tip with "Written by AI", Report and Another idea |
| What a tip request carries | 🟢 | every body: language, weekday, category shares, feelings, saves, active goals, picks; no notes, no amounts |
| TI-4 Report | 🟢 | flow 94c: Report → Not helpful → thanks; one report with the tip, model and sig that were served; the built-in tip after it, also after a restart, with no new tip call |
| TI-2 off and on | 🟢 | flow 94d: off at once (forget accepted); on asks again and signs up a new id |
| TI-7b one written tip a day, whatever the toggles | ❌ seen | after off → on the same day, the new id made a second tip call (1 → 2): F-TI-1, fixed in #95 |
| TI-7b again, after #95, on master 7d2806d | 🟢 | emulator run 46176331902 (flows `tests/retro` @ a22ab66, a pass/fail row now): off → on the same day made no new tip call (1 → 1); TI-1a, TI-1b, TI-4, TI-2 and TI-3's six days pass again (6 pass, 0 fail) |
| TI-3 no tip from the server's side | 🟢 | flow 94e on six days: a timeout, 429, 503, 204, a 200 without sig, a 200 without x-tip-model → the built-in tip, nothing left loading, exactly one tip call each day; the session refreshed each day |
| ⏳ TI-5 other languages | | pig tips are in English only for now |
| ⏳ the real tips server | | a build with tips on against the real server, on a phone, with the release that turns tips on |
History: run 46164524390 on 28ed141 (#94's head) failed for the tests' own reasons: the mock didn't read chunked request bodies, and Me had grown past the flows' scroll (both fixed in the tests). Its APK was byte-identical to this one (1fa4dc48…)

### master: group B — Home's turns, the pig's name, the night pig, days noted, yesterday, the monthly letter — c6940f6 — 🟢 (retroactive, on master after the landing; one finding, F-B1) — 2026-11-28 15:06 UTC
Build: staging debug, built in the job from c6940f6, **no fake_now**: before each PR's rows, root sets the device's zone and clock to the moment those rows were written for, and each PR's rows script runs unchanged; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, en-US
Rows: `tool/device-rows/group-b.sh` (emulator run 46155006260, flows `tests/retro` @ 523fe1f): 15 pass, 1 INFO, 0 fail
| Row / check | Result | Notes |
|---|---|---|
| The commits since 10a2bc9 | 🟢 | 30, every one authored and committed by the noreply identity |
| Goldens at c6940f6 (render 46151694713 on 3d2a069) | 🟢 | my own download: 229 PNGs = manifest = committed, both ways, by sha256; against 10a2bc9: 185 identical, 24 changed (Home's end and the themed Homes with the noted line; Me with the pig's name and the yesterday and letter switches), 20 new (the letter, the night pig, the named pig, days noted, yesterday), all looked at, light and dark |
| #55 the pig's name (UTC, 28 Nov 12:00) | 🟢 | PN-light, PN-dark: named on Me and Home; Cancel keeps it; empty removes it; 24 pasted → 20 kept; kept after a relaunch |
| #59 days noted (Bangkok, Wed 25 Nov 12:00) | 🟢 | DN-1, DN-2: one day no line; 2 days; a save counts; last Sunday doesn't; ×2 wraps |
| #53 the night pig (Bangkok, 28 Nov 23:00) | 🟢 | NP1 (C14 sleepy with the night line; C3 happy with its day line), NP2 light and dark (a save's reaction across a tab switch; the night line after hide and reopen) |
| #64 yesterday (UTC, 28 Nov 05:00) | 🟢 | YF-1 to YF-3: three rows at most, answers set the feelings, the fourth comes in; ×2; Me's switch; Not now for the day, also after a relaunch |
| #67 the monthly letter (UTC, 2 Dec 05:00) | 🟢 | ML-1 to ML-3: none without last month; "Your November" with its three lines; ×2; Thanks! puts it away for the month |
| #62 Home's turns (UTC, the clock moved by root) | 🟢 | TU-1: Home open across midnight reads the new day's idea with no tap; TU-2: back from the background days later, same process, the new day's idea; TU-3 INFO: 06:00 and 22:00 left to test/home_turns_test.dart |
| Finding F-B1 (the night pig at 05:00) | ❌ seen | sets at 05:00 local show the sleepy pig saying "It's getting late. I'll be here tomorrow." (night is 22:00 to 05:59): logged as a finding, a narrower window to follow |
| The C3 fixture's letter | ⚪ by design | the fixture freezes its own clock at 2 Dec, so its Home shows November's letter |
History: each PR's own rows ran earlier on its head with fake_now (in its PR's comments); this is the first run of all six on master, in one build

### master: groups A and A′ — the Plus line (yearly only), the Help and privacy links, themes, Patterns — 10a2bc9 — 🟢 (retroactive, on master after the landing; Plus is off in release builds; PO-1's run ❌ at the flow's own last check, its re-run 🟢 on master 093ca12f; PA-3 🟢 on master 4ed3184) — 2026-11-28 14:30 UTC
Build: staging debug, built in each job from 10a2bc9: `kind=plus-rows` (Plus enabled, the rows' fake store: Plus stays off) and `kind=plus-owned` (the same, reporting one active yearly purchase with nothing bought); installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Rows: `tool/device-rows/group-a.sh` (emulator run 46152479393, flows `tests/retro` @ ecda764): 4 pass, 1 fail (PA-3); `group-a-owned.sh` (run 46153951980, flows @ 2f0e48a): 0 pass, 1 fail (PO-1)
| Row / check | Result | Notes |
|---|---|---|
| Master's push CI, read per test (run 46152426300, this sha) | 🟢 | `+2023: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; all four jobs green |
| The commits since 31d7ae3 | 🟢 | 89, every one authored and committed by the noreply identity |
| Goldens at 10a2bc9 (render 46150795750 on 5195356) | 🟢 | my own download: 209 PNGs = manifest = committed, both ways, by sha256; against 6287372: 171 identical, 4 changed (Delete everything with Plus: the dialog the same, Me's list behind it longer), 34 new (Patterns, the four themes on Home, the picker, the swatches), all looked at, light and dark |
| PA-1 the paywall (Plus off) | 🟢 | Me's Plus row opens it: "Everything you have now stays free", three benefits, **one plan, yearly** ("Free for 7 days, then … a year"; no monthly plan), Restore, the store's cancel line, the Privacy Policy link; Start and Restore buy nothing; Back closes it |
| PA-2 the gates (Plus off) | 🟢 | a second goal and Add category each open the paywall and change nothing; hiding a built-in category is free (gone from Add, shown again) |
| PA-5 the themes' gate (Plus off) | 🟢 | Me → Theme: Strawberry, Plum, Apricot, Blueberry; Plum opens the paywall; the theme stays |
| PA-3 the paywall at font scale 2.0 | 🟢 on 4ed3184 | not proven at 10a2bc9 (two tries there stopped in the flow before the paywall). Then on a later master, 4ed3184 (`kind=plus-rows`, emulator run 46168828824, `fb1-pa3.sh` → `group-a-x2.sh`): the yearly plan only, "Start your free week", Restore, the cancel line and the Privacy Policy link, whole at ×2; 3 shots looked at |
| PA-4 the smoke and the journal, Plus enabled | 🟢 | flows 00 and 10 |
| PO-1 Plus on (with nothing bought) | ❌ | flow 90a's last step: `Assertion 'id: me-plus is visible' failed` after Cancel, with Me still scrolled down to Delete everything: a fault in the flow (it now waits for `me-delete`). Every assertion about the app before that step passed: Me "On. Thanks for your support!" with Manage subscription; the paywall "You have Piggybow Plus", Manage, no plans; a second goal opens the goal form with no paywall (two goals on Home); "Coffee runs" made in Categories and offered in Add; **Delete everything says "Your Plus subscription keeps running until you cancel it in Google Play." with Manage subscription**, and Cancel erases nothing |
| PO-1 re-run | 🟢 on 093ca12f | `group-a-owned.sh` with the fixed flow, on a later master, 093ca12f (`kind=plus-owned`, emulator run 46173528728, `group-d-po1.sh`): every step above, through Delete everything's Plus line and Cancel. That run concluded failure on another child, group D's WD-1 (its own entry) |
| Patterns (#68, #69) | ⚪ device-free | the goldens above and the widget tests; Summary's teaser shows only once enough spends have a feeling |
| ⏳ Plus bought for real | | Play Billing on a device with the store's product (the Plus probe), before Plus can ship |
History: dry runs on #49 (Plus off, flows only) and an `adb root` flake (retried since, in #89)

### master: the store's build, the smoke before internal testing (6c) — 31d7ae3 — 🟢 (a store install on a real phone ⏳) — 2026-11-28 09:12 UTC
Build: prod release (R8, the workflow's throwaway signing key), built in the job from 31d7ae3; installed = built (APK sha256 `f84aa078…`) · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, the real clock, en-US
Rows: `tool/device-rows/smoke6c.sh` (emulator run 46127091775, flows `tests/smoke-6c` @ c95d54f); 12 of 12 rows
| Row / check | Result | Notes |
|---|---|---|
| Master's push CI, read per test (run 46126344816, this sha) | 🟢 | `+1720: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; all four jobs green |
| The installed package | 🟢 | `com.burrowsoft.piggybow`, versionName 0.1.0; not debuggable; no INTERNET and no ACCESS_NETWORK_STATE requested |
| `00` smoke | 🟢 | every tab; alive after 60 s |
| The journal: `10`, `11`, `13`, `14` | 🟢 | add, edit, delete; a save with no goal; a double tap on Add; Timeline's filters |
| `30` onboarding | 🟢 | O1 to O3, the currency, the plan, Maybe later |
| `21` a goal reached once | 🟢 | the celebration |
| `42` the app lock | 🟢 | a PIN set; a cold start asks; a wrong PIN, then the right one. The lock screen's status bar: the clock, Wi-Fi, signal and battery all dark on the cream page |
| `48` the reminder | 🟢 | set through Me for 9:06 AM, posted by 09:08:15 UTC; `color=0xffa8456a` |
| ⏳ the store's build on a real phone (owner) | | the internal-testing install from Play |
History: 817805b 🟢 (run 46122239068, 12 of 12 rows; push CI 46122088415 `+1715`, 0 failed, 0 skipped; its shots showed the lock screen's Wi-Fi and signal icons white while the clock and battery were dark, fixed by #65) → 31d7ae3 🟢

### #65 Lock: dark status-bar icons from the first frame, on its own style — 31d7ae3 — 🟢 (Piggybow's own theme against the phone's mode ⏳) — 2026-11-28 08:32 UTC
Build: staging debug, built in the job from 31d7ae3; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US · light mode, then night mode; the app on its default (System) theme
Rows: `tool/device-rows/pr65.sh` (emulator run 46125280256, flows `tests/pr-65` @ 6f25a6c); 14 frames looked at, with the window's appearance from `dumpsys window`
| Row / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46124822999, this head) | 🟢 | `+1720: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| LB1 light: a cold start with the lock on | 🟢 | three quick frames of the splash, the lock as it appears, and 3 s later: in all five the clock, Wi-Fi, signal and battery are dark; `LIGHT_STATUS_BARS` over the whole window at the lock and at +3 s |
| LB2 light: unlock, background, come back | 🟢 | the cover, the lock and 3 s later: all four icons dark; the same appearance |
| LB1 night: a cold start with the lock on | 🟢 | the splash on the dark background, the lock and 3 s later: all four icons white; no `LIGHT_STATUS_BARS` |
| LB2 night: unlock, background, come back | 🟢 | the lock and 3 s later: all four icons white |
| Before this PR | ❌ seen | the prod-release smoke on 817805b (run 46122239068): the lock's Wi-Fi and signal white while the clock and battery were dark; no frame on this head shows that mix |
| ⏳ Piggybow's own theme against the phone's mode | | Piggybow Light on a dark phone and Piggybow Dark on a light phone: the tester, a CI-emulator run on 31d7ae3 (`pr65b`); this PR covers the default System theme |
History: 31d7ae3 🟢 (landed as is, fast-forward)

### #52 Home and Timeline: each Add button has its own hero tag — dfd4452 — ⚪ (debug-only, UX waiver) — 2026-11-28 07:34 UTC
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46121138120, this head) | 🟢 | `+1715: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| Tester row | ⚪ | UX waiver naming dfd4452 (issuecomment-7236025327): a debug-only assert after both tabs were visited; nothing changes in release builds or on screen; the new test fails on the old code and passes here |

### #50 CI: cache Gradle's downloads, keyed on pubspec.lock too — 00f962b — 🟢 — 2026-11-28 07:24 UTC
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46118287646, this head) | 🟢 | `+1714: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; the new gradle_cache_workflow_test among them |
| The cache saved on master | 🟢 | master's push run 46119091496 saved `gradle-Linux-apk-1e1acfd8…` (2.26 GiB) from merged code |
| The emulator restores it | 🟢 | emulator run 46120010855 (#48's row): "Cache restored from key: gradle-Linux-apk-1e1acfd8…", no download from Maven |

### #48 Reminder: the notification's accent is the app's berry — 9b4c7ad — 🟢 — 2026-11-28 07:24 UTC
Build: staging debug, built in the job from 9b4c7ad (b20fe4a merged with master 00f962b); installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Rows: `tool/device-rows/pr48.sh` (emulator run 46120010855, flows `tests/pr-48` @ 18aa3cf)
| Row / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46119130171, this head) | 🟢 | `+1714: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| The reminder posted | 🟢 | set through Me for 7:21 AM (the Time row read back); posted by 07:22 UTC |
| Its colour | 🟢 | `dumpsys notification`: `color=0xffa8456a` (berry #A8456A) |
| The shade, light and night | 🟢 | the small icon's circle in berry (teal before), a lighter berry at night; the eared silhouette |
| The header's app name | ⚪ | stays grey: Android 12 and later tint only the icon's circle |
History: two runs on b20fe4a tested nothing: one stopped at the APK build (Maven Central's 429), one before the install on the test's own fault (a variable name shared with the install check) → 9b4c7ad 🟢

### #44 The pig's ears: one up, one flopped — 6bc7303 — 🟢 (themed icon ⏳, UX waiver) — 2026-11-28 05:53 UTC
Build: staging debug, built in each job from 6bc7303; installed = built · Device: CI emulator, Android 14 (API 34), Pixel Launcher, 1080 × 2400, 420 dpi, UTC, en-US
Rows: `tool/device-rows/pr44.sh` (emulator run 46111109015, flows `tests/pr-44` @ b051191), then `tool/device-rows/pr44b.sh` for the two rows left open (run 46112948061, flows `tests/pr-44` @ 9f596a0)
| Row / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46110721146, this head) | 🟢 | `+1661: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| Goldens (render 46110158079 on af847b2, committed in b91f349) | 🟢 | 135 PNGs = manifest = committed, both ways, by sha256; the 24 pig PNGs that changed looked at; 0 PNG changes from b91f349 to 6bc7303 |
| Home's pig after a fresh install | 🟢 | the ears drawn |
| The splash at a cold start, light and dark | 🟢 | the eared pig, both ears whole, nothing clipped; 4 quick shots per theme, identical; the shadow shows in light only (by design) |
| The launcher icon in the app drawer | 🟢 | the rainbow and the eared pig inside the circle, nothing clipped |
| The reminder notification's small icon | 🟢 | the reminder set through Me for 5:49 AM and the Time row read back; posted by 05:50 UTC; the eared silhouette in the status bar and in the shade, nothing clipped |
| ⏳ the themed launcher icon | | not switched on on the emulator; UX accepted the icon generator's approved preview (UX waiver on the PR) |
History: the first run's reminder row ❌ was the test's own fault (the time picker's minute typed as 20 for 24, so the reminder was planned for the next day); flow 48 now selects each field and checks the Time row → 🟢, same head

### #42 Your privacy: the phone's backup only when it's encrypted — 47ffdf9 — ⚪ (copy only, UX waiver) — 2026-11-28 04:39 UTC
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46108187307, this head) | 🟢 | `+1637: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| Tester row | ⚪ | UX waiver naming 47ffdf9 (issuecomment-7234178657): one privacy line's copy and its regenerated goldens; no device behaviour change |

### #41 Seed leftovers: no /reset route, no translation-draft importer — 10752fd — ⚪ (cleanup, UX waiver) — 2026-11-28 06:07 UTC
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46114784824, this head) | 🟢 | `+1661: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| Tester row | ⚪ | UX waiver naming 10752fd (issuecomment-7235097006): an unused route constant and an unused tool script removed; no UI or device change |

### #39 The phone's own backup, encrypted only; the lock after a restore — 1575d09 — 🟢 (a real cloud backup ⏳) — 2026-11-28 04:22 UTC
Build: staging debug, built in each job from 1575d09; installed = built · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US · AOSP's local backup transport
Rows: `tool/device-rows/pr39b.sh` (emulator run 46105739991, flows `tests/pr-39` @ 7d2d860)
| Row / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46101795619) | 🟢 | `+1637: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| No real encryption (the transport's test flag only) | 🟢 as intended | the app's backup is refused with no file selected ("Error -1002", nothing measured); nothing comes back |
| Real client-side encryption reported | 🟢 | the backup measures and restores exactly `files/journal.db` and `shared_prefs/FlutterSharedPreferences.xml`; no secure storage (the PIN), no export, no cache |
| A device-to-device transfer | 🟢 | the same two files, no PIN, export or cache |
| The app after a restore (flow 46b, both rounds) | 🟢 | the goal and the spend back; no lock prompt; Me's App lock row reads "Off after a restore. Turn it on again." until opened, then "Off" |
| ⏳ a real cloud backup | | Google's transport on a real phone with a screen lock, and a restore on a new phone |
| ⏳ the reminder after a restore without the notification permission | | the relaunch granted it (the test tool's default); covered by unit tests only |
History: ce16ebb9 and 1575d09 runs 46101556335 / 46103938954 were not valid rows (the seed force-stopped the app; the encryption switch set only the transport's test flag), the test's own faults → 1575d09 🟢

### #38 Store screenshots: the STORE1 and STORE2 fixtures, and the shots' helpers — 4de5b0c — 🟢 (carried from cde6ea8; the Play shots ⏳) — 2026-11-28 05:03 UTC
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46094308831, cde6ea8) | 🟢 | `+1502: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| The merge f2e7323 | 🟢 | its tree equals the plain merge of 663e497 and master 76ae303; against master only this PR's 6 files differ |
| Out of store builds | 🟢 | the fixtures compile only in the staging flavour (`kLaunchFixtures = appFlavor == 'staging'`, used only inside `if (kLaunchFixtures)`) |
| The tests, read by name | 🟢 | `play_png` (RGBA in, RGB out; alpha, see-through pixels, the wrong size, extra chunks, 16-bit and a bad CRC refused), `play_shots` (every adb call names an emulator; the display put back even on failure), the store fixtures (STORE1, STORE2; only into a blank journal) |
| Carry to 4de5b0c (cde6ea8 merged with master 47ffdf9) | 🟢 | CI per test (run 46109939500): `+1653: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| ⏳ the six Play shots on a device | | `tool/device-rows/play.sh` on master after the system-bar PR lands; a dry run (46109693186) was looked at |
History: cde6ea8 🟢 → 4de5b0c 🟢 (carried, plain merge)

### #37 Summary: Spent and Saved stack rather than shrink below 1x — 76ae303 — 🟢 (on-device ⏳) — 2026-11-28 01:36 UTC
Build: no device for this row (CI logs + my own download of the golden render)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46093212933) | 🟢 | `+1486: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| The new check, read in the source | 🟢 | `expectTotalsWhole`: Spent and Saved are never shown below min(text scale, 1×) in any layout case; at 320 dp ×2 the largest week is stacked, Saved under Spent |
| Baselines = render | 🟢 | Goldens run 46092944946 (attempt 1, source 428a2df): 97 entries, each in the artifact and `test/goldens/` with the manifest's sha256, 8-bit RGBA; 0 extra either way; committed `manifest.json` = the run's |
| Against master dc062d9 | 🟢 | 92 identical, 5 changed (`summary_nine-at-max` and its `-end`), none new or removed |
| The 5, each looked at beside master's | 🟢 | "$89,999,999,999.91" whole at full size, Spent and Saved stacked full width; the rest unchanged; the `-end` pair differs only where the stacked card's edge shows |
| ⏳ on a device | | flow `31_summary_week_month` on the CI emulator |

### #36 A see-through status bar over pages with no app bar — 4d96c28 — 🟢 (carried from 8ad8c24; API 34 only, older Android ⏳ under a UX waiver) — 2026-11-28 06:19 UTC
Build: staging debug, built in the job from 8ad8c24; installed = built · Device: CI emulator, Android 14 (API 34), Pixel Launcher, 1080 × 2400, 420 dpi, UTC, en-US
Rows: `tool/device-rows/statusbar.sh` (emulator run 46114382401, flows `tests/pr-36` @ ead02d9): flows 50 and 51 with gesture navigation, then the 3-button bar, each in light and night mode; 8 of 8 rows, 32 shots
| Row / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46113865193, 8ad8c24) | 🟢 | `+1702: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| No black or grey strip behind the navigation bar | 🟢 | O1 Welcome, Home, the celebration, O1's currency list, the Add sheet, Me → What makes your pig happy, a goal's page: the page's own colour behind the handle and behind the 3 buttons, light and dark. Before this PR, Home had a black strip behind the handle |
| Nothing to read or tap under the navigation bar | 🟢 | the currency list's last row, the Add sheet's Add button, Me's Done and the tab bars end above the handle and the 3 buttons |
| The navigation bar's icons readable | 🟢 | dark on light pages, light on dark |
| The status bar (see-through; its icons follow the theme) | 🟢 | see-through with dark icons on light and light icons on dark; over the Add sheet, the sheet's dimmed barrier, the same as before this PR |
| Carry to 4d96c28 (8ad8c24 merged with master 10752fd) | 🟢 | the PR's own diff has the same patch-id (`e61f6619`); the merge's tree equals the plain merge; master's changes touch no styles, system-bar or layout code. CI per test (run 46115243914): `+1710: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines |
| ⏳ Android 9 and below; API 35/36 | | not run: the emulator workflow has one image (API 34). Android 7–9 are covered by a UX waiver (8–9 on the platform's reading, 7 on the unit tests) |
History: 8ad8c24 🟢 → 4d96c28 🟢 (carried, plain merge)

### #35 App lock: Forgot PIN uses the phone's own screen lock, or erases — 2e9c071, landed with #39 at 1575d09 — 🟢 on 1575d09 — 2026-11-28 04:04 UTC
Build: staging debug, built from 1575d09 (this PR's 2e9c071 plus #39) · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Rows: `tool/device-rows/pr35.sh` (emulator run 46102672427) and R6 with `pr35b.sh` (emulator run 46105004389), flows `tests/pr-35`
| Row / check | Result | Notes |
|---|---|---|
| Golden render (Goldens run 46098889268, source 3af7567), downloaded and checked | 🟢 | 133 entries; master's 123 byte-identical; 10 new lock PNGs, each looked at |
| R3 the PIN | 🟢 | set 1357 through Me → App lock; a cold start asks; a wrong PIN errs and the pad waits; the right one opens Home; Me's row reads "On" |
| R3b resume | 🟢 | the lock screen after Home and back |
| R4 recents | 🟢 | no FLAG_SECURE; the recents card blank while the lock is on |
| R5 Forgot PIN, no phone screen lock | 🟢 | erase only; the second confirm with the lock's own body and no "Export first"; Cancel keeps all; erase → O1 with the lock off |
| R6 Forgot PIN with the phone's own PIN | 🟢 | the phone's PIN in the system prompt, then a new Piggybow PIN; the old one refused, the new one opens |
History: 2e9c071 alone ❌ (Me's App lock row stayed "Off" after the lock was turned on; #39's Me listens, so the two landed together) → 1575d09: R6 ❌ in run 46102672427 (the flow waited for text in the system's PIN prompt, a secure window; fixed to wait for its number pad) → R6 🟢 in run 46105004389 → 1575d09 🟢

### #34 Polish: the offer's buttons stack full width, Reached under the button, a 3-line goal name — e3e86b9 — 🟢 (on-device ⏳) — 2026-11-28 00:23 UTC
Build: no device for this row (CI logs + my own download of the golden render)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46087158975, merge base 22b85c2 = master) | 🟢 | `+1425: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| Baselines = render | 🟢 | Goldens run 46086880847 (attempt 1, source 17e4c2e): 97 entries, each in the artifact and `test/goldens/` with the manifest's sha256, 8-bit RGBA; 0 extra either way; committed `manifest.json` = the run's |
| Against master 22b85c2 | 🟢 | 69 identical, 24 changed, 4 new, 0 removed |
| The 4 new PNGs, looked at | 🟢 | the reminder offer stacked at 320 dp ×2 (the yes full width on top, No thanks under it); "Reached: …" under "Start a goal" |
| The 24 changed PNGs, each looked at beside master's | 🟢 | the 40-character goal name on 3 lines; "Start my rainbow" and "Start a new goal" centred; the offer's stacked button on sleepy Home; Today's idea in the cards' body style, so Home's `-end` PNGs scroll differently, and the last row stays above the + |
| Covered by tests in the source | 🟢 | one line with No thanks first when there's room, else stacked full width, the yes on top, an 8 dp gap; the goal name 1–3 lines with Done, a typed line break kept as a space |
| ⏳ on a device | | the stacked offer and the 3-line goal name in the next CI-emulator runs with the reminder and goal flows |

### #33 Goldens: Home, the goal screens, the pig and the rainbow — 22b85c2 — 🟢 (carried from dfeec6e) — 2026-11-28 00:18 UTC
Build: no device for this row (CI logs + my own downloads of the golden renders)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46085946100 on dfeec6e) | 🟢 | `+1354: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| Render on dc8d494 (Goldens run 46085639996), downloaded and checked | 🟢 | 76 entries, each in the artifact and `test/goldens/` with the manifest's sha256, 8-bit RGBA; 0 extra either way; `manifest.json` byte-identical |
| Against what was already checked | 🟢 | 16 = master's PNGs; 46 = the PR 3 render I had checked on e0267cc; 14 dark PNGs differ (Home in six moods with each `-end`, the goal detail's end, the End goal dialog) |
| The 14, each looked at beside the older render | 🟢 | only the dark surface colour changed (cards, the dialog, the scrolled-under app bar), to the lighter surfaces from #31; text, wrapping, the pig and the layout identical |
| After #23: master merge f17d8e7 + baselines 22b85c2 | 🟢 | the only conflict was `test/goldens/manifest.json`; Goldens run 46086591464 (source f17d8e7): 93 entries, every PNG byte-identical to dfeec6e's set or to master's, 0 new or changed; committed = run |
| CI, read per test (run 46086844984 on 22b85c2) | 🟢 | `+1408: All tests passed!` (master's 1352 + 56), 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
History: dfeec6e 🟢 → 22b85c2 🟢 (carried: render byte-identical, CI green)

### #32 The daily reminder: Piggybow's words, a new one each day, skipped after an entry, and a tap opens Add — 826b63a — 🟢 (the app's rows; a posted reminder ⏳) — 2026-11-28 02:45 UTC
Build: staging debug, built from 826b63a · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Rows: `tool/device-rows/pr32.sh` (emulator run 46097533067) and R2 again with `pr32b.sh` (emulator run 46098720661), flows `tests/pr-32`
| Row / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46096905433) | 🟢 | `+1565: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| R0 No thanks | 🟢 | hides the offer for good, asks for no permission, leaves the reminder off |
| R1 Yes + Allow | 🟢 | the reminder on at 8:00 PM; not offered again |
| R1b the schedule, read from the device | 🟢 | 29 reminders (today dropped after today's entry), one a day at 20:00 from tomorrow; every title "Piggybow"; the body rotates by day, no two days alike, no digit |
| R2 Don't allow | 🟢 | "Notifications are off for Piggybow…"; Open settings opens the app's notification page; Back returns to Me |
| ⏳ a posted reminder in the shade, tapped | | the flow's setup was at fault twice; it runs again later |
History: 826b63a R2 ❌ on the flow's return step → 826b63a 🟢 (re-run). Merged on a UX waiver while the confirmation ran.

### #31 Polish: lighter dark surfaces, centred button labels, a 3-line note — 1298dfd — 🟢 (carried: same tree as 5352dc9) — 2026-11-27 23:49 UTC
Build: no device for this row (CI logs + my own download of the golden render)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46084314744, this head) | 🟢 | `+1112: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean. 1112 = master's 1100 + 12, incl. the note field and the dark surfaces (every raised surface lighter than the page, every text still 4.5:1 on it) |
| Same tree as the checked head | 🟢 | 1298dfd's tree `98c279b5…` equals 5352dc9's (three commits squashed into one); 0 raw U+2028 / U+2029 bytes in the diff |
| The note field | 🟢 | 1–3 lines, Done as the keyboard action, pasted line breaks become spaces |
| Wrapped button labels | 🟢 | every line centred |
| Golden render, downloaded and checked | 🟢 | Goldens run 46083284542, attempt 1, source 09993c1: 16 sha256 match the artifact and `test/goldens/`, 0 extra either way; `manifest.json` byte-identical |
| Changed baselines, each looked at | 🟢 | 13 of 16: the note on 3 lines, centred labels, dark sheets and dialogs a step lighter than the page, the last Timeline row clear of the + |
| ⏳ on a device | | the note's 3 lines and Done in the next journal run on the CI emulator |
History: 5352dc9 🟢 → 1298dfd 🟢 (same tree)

### #30 Emulator: run the flows on the store's build (prod, release, R8) — 862e160 — 🟢 (carried from 443cb5a) — 2026-11-28 00:28 UTC
Build: prod release, built in the job from 443cb5a; installed = built · Package: `com.burrowsoft.piggybow` · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `--include-tags smoke`, from 443cb5a · Emulator run 46086267678
| Flow / check | Result | Notes |
|---|---|---|
| `kind=prod-release` end to end | 🟢 | the store's flavour, release, R8, a throwaway key; the installed APK equals the built one (59.6 MB) |
| No network permission in the installed package | 🟢 | `dumpsys package`: no INTERNET, no ACCESS_NETWORK_STATE |
| `00_smoke_launch`, `10_journal_loop` | 🟢 | both pass in release mode |
| Carry to c203687, then 862e160 | 🟢 | each a conflict-free plain merge with master; the PR's own diff stays 3 files (the workflow, its test, `tool/emulator/run.sh`), no app code. CI per test: c203687 `+1353` (run 46086816532), 862e160 `+1426` (run 46087649406), 0 failed, 0 skipped, 0 `[E]` |
| ⏳ the integrated app as a store build | | the first prod-release run on master (run 46088333530) |
History: 443cb5a 🟢 → c203687 🟢 → 862e160 🟢 (carried, plain merges)

### #29 Me: your pig, money, reminders, privacy & security, appearance, about — a47fc5f — 🟢 — 2026-11-28 02:11 UTC
Build: staging debug, built in each job from the head named; installed = built every time · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `tests/pr-29` (bf1089b for the Me re-run) · Emulator runs 46095196738 (this head), 46090292844 and 46093235777 (9f9812f)
| Run / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46094297015, this head) | 🟢 | `+1560: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| From 9f9812f to this head | 🟢 carried | only master's Summary change came in: the same `git patch-id --stable` as that PR's own (`49be17f7eced`), and this PR's own diff against master unchanged (`e458b3c88138`) |
| `32_me_currency_lock` | 🟢 | the picker while nothing exists; "Currency is set" after the first entry; changeable again after Delete everything |
| `33_delete_everything` | 🟢 | Cancel keeps everything; Delete returns to O1 with no entries, goal, plan or picks |
| `34_remove_plan_unpicks` | 🟢 | Remove plan sets "Not set" and unpicks only the plan; as the only pick, the picker opens first: Back keeps the plan, Done with nothing picked shows "Pick at least one.", a new pick removes the plan |
| `35_privacy_screen` | 🟢 | lines 1, 2, 4 and 5; no crash-report line without a DSN; no Help row; "Version 0.1.0 (1)" |
| `36_me_appearance` | 🟢 | Same as device by default; Dark and Light apply at once and survive a relaunch |
| `15_export_share_sheet` | 🟢 | the system share sheet with `piggybow-2026-11-28.csv` |
| Onboarding, smoke and journal (run 46090292844) | 🟢 | onboarding into Home with the plan and Thai baht; every tab; the 4 journal flows |
| Goal, pig and rainbow (run 46093235777) | 🟢 | every pig mood and rainbow fixture, the celebration, the read-only reached goal, End goal, lowering the target; the reminder offer's stacked buttons |
| The launch | 🟢 | with the clear as its own step before the launch, 0 of 8 fresh launches needed the retry (5 of 12 before) |
| Screenshots looked at | 🟢 | 67 across the three runs |
History: 9f9812f ❌ (two Me flows and one goal flow failed on the flows' own assumptions; fixed) → a47fc5f 🟢

### #28 Release builds ask for no network; the store workflow takes pasted secrets — 658ce78 — 🟢 (on-device ⏳) — 2026-11-27 23:28 UTC
Build: no device for this row (CI logs + the merged release manifest printed in CI)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46082222335, this head) | 🟢 | `+1100: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean; all 7 tests in `test/release_no_network_test.dart` named in the log |
| The merged release manifest | 🟢 | stagingRelease asks for exactly POST_NOTIFICATIONS, RECEIVE_BOOT_COMPLETED, USE_BIOMETRIC, USE_FINGERPRINT, VIBRATE, com.android.vending.BILLING and the app's dynamic-receiver permission. No INTERNET, no ACCESS_NETWORK_STATE; identical to `android/expected-permissions.txt` |
| How it's removed | 🟢 | `src/release/AndroidManifest.xml`, `tools:node="remove"` for both |
| A release that would need the network stops | 🟢 | any Release task with `SENTRY_DSN` or `PLUS_ENABLED=true` fails, naming both files to change; tested |
| Debug and profile builds | 🟢 | keep both for the Flutter tool, listed in `android/debug-only-permissions.txt` |
| The secret masks | 🟢 | `release-aab.yaml` escapes `%` as `%25` in `::add-mask::`, pinned by a test |
| PR APK run 46082223883 | 🟢 | 0 artifacts uploaded |
| ⏳ on a device | | a release-build CI-emulator run: no network permission in the installed package, the app starts and the journal works offline; and the first store-build install |
History: fbed6eb 🟢 → 658ce78 🟢 (fresh row: one commit on fbed6eb)

### #27 Onboarding: Welcome, what makes the pig happy, the first goal; the currency picker — dc062d9 — 🟢 (carried from 3813bec; integrated on-device ⏳) — 2026-11-28 00:38 UTC
Build: staging debug, built in the job from 3813bec · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `--include-tags onboarding,smoke,journal`, from `tests/pr-27` at aa4475f · Emulator run 46084640911
| Flow / check | Result | Notes |
|---|---|---|
| All 6 flows | 🟢 | smoke, the 4 journal flows through onboarding, and `30_onboarding_paths` |
| O1 → the currency picker → Thai baht | 🟢 | the phone's currency first and checked, the rest by name with symbols |
| O2 with the plan pick, O3 empty and with both errors | 🟢 | "My weekly spending plan" with 2000; "Give your goal a name." / "Enter a goal amount." |
| Home after "Maybe later" | 🟢 | Spent ฿0.00 / Saved ฿0.00, Weekly plan ฿2,000.00; no permission prompt, no second onboarding |
| Carry to dc062d9 | 🟢 | the 5 commits' `git patch-id --stable` unchanged (whole range `1370e56b0fff`); the master merge's one conflict (the goal button's label) resolved as master's `ButtonLabel` with the onboarding label; one new commit (O3's "Maybe later" as a `ButtonLabel`), read. CI run 46088413577: `+1486`, 0 failed, 0 skipped, 0 `[E]`; goldens identical to master's |
| ⏳ on a device, integrated | | onboarding into the goal screens and Home from master: the staging run on the next head that contains it |
History: 3813bec ❌ (my flow's 4 s scroll to Thai baht) → 3813bec 🟢 (re-run) → dc062d9 🟢 (carried)

### #26 Maestro: the journal flows, and the onboarding branch's new ids — ae433ac — ⚪ (tests only; the flows ran on #9's head) — 2026-11-27 22:38 UTC
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46077155506, this head) | 🟢 | `+1093: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| The flows on a device | 🟢 | the four journal flows passed 4 of 4 on #9 @ 68e8f14 (emulator run 46073935616). The merged `.maestro/` differs from that run's flows only by 2 lines: the onboarding branch's new ids in `00_smoke_launch` and `to_timeline` |
| Master after the merge (f9c33e8), CI run 46077837737 | 🟢 | `+1093: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines |

### #25 Goldens: the add sheet, the delete dialog and Timeline — 5ee781c — 🟢 — 2026-11-27 22:36 UTC
Build: no device for this row (CI logs + my own download of the golden render)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46077278624) | 🟢 | `+1093: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean. The `golden` tag is not skipped, so the layout cases compared against these baselines |
| The render, downloaded and checked | 🟢 | Goldens run 46076896331, attempt 1, source 1d9fa3a, Flutter 3.47.5: 16 sha256 match the artifact and `test/goldens/`, 0 extra files either way; `manifest.json` byte-identical |
| PNG checks | 🟢 | all 16 valid, 960 × 2340, 8-bit RGBA |
| Stable renders | 🟢 | all 16 byte-identical to the earlier run 46076042739 |
| Looked at | 🟢 | all 16: whole words everywhere, the 40-character goal name wrapped, the Thai note rendered, the amount on its own line at ×2 |
| Test-only rendering | ⚪ | the + shows a solid ring: the tests' stand-in for an elevation shadow |

### #24 Launch fixtures for the on-device flows (staging builds only) — 353cbea — 🟢 — 2026-11-28 00:32 UTC
Build: staging debug, built in the job from 353cbea · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `--include-tags pig,rainbow`, from `tests/pr-18` at d49d602 · Emulator run 46087437379
| Flow / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46086253345) | 🟢 | `+1313: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| `25_home_moods` | 🟢 | C6 sleepy, C1/C2 calm, C3 happy, C4 delighted, C9 band 2 (its card agrees: $200.00 of $500.00, 40 %), C31 a goal reached then ended; no `fixture-error` |
| `26_rainbow_states` | 🟢 | R0 empty with no "Saves" header; R32 at $320.00 of $1,000.00; R100 on Home with the pig drawn |
| Screenshots looked at | 🟢 | all 10 |
| Landed | 🟢 | unchanged inside #27's dc062d9 (an ancestor); that tree's CI `+1486` |
History: d07b2e0 ❌ (R100 had no pig; C9's stamps disagreed with its card; R0 showed an empty "Saves" header; the rest were flow assumptions and one launch race) → 353cbea 🟢

### #23 Summary: the week or month at a glance — e133cb9 — 🟢 — 2026-11-28 00:10 UTC
Build: no device for this row (CI logs + my own download of the golden render)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46085814136, this head merged with master 19f3818) | 🟢 | `+1352: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| The code | 🟢 carried | `git diff 19f3818 2a8bac6 \| git patch-id --stable` = `4a8722ac45c3`, the same as at 44b272f over its first base; the later commits touch only `test/` |
| Fixture S1, my own arithmetic (at 44b272f) | 🟢 | this week $115.70 spent / $50.00 saved, home 86 · food 10 · transport 2 (floored), plan bar 11570 / 15000 = 77 %; December $15.70 / $50.00, food 79 · transport 20 |
| Baselines = render | 🟢 | `test/goldens/` (33 PNGs + `manifest.json`) byte-identical, 34 of 34, to Goldens run 46085547381 (attempt 1, source d447e0e) |
| The 17 Summary PNGs, each looked at | 🟢 | the numbers above; nine categories at the largest amount, 11 % each, no overflow; the empty week; dark cards a step lighter than the page. At 320 dp ×2 the largest Spent total shrinks below its 1× size (backlog) |
| ⏳ on a device | | flow `31_summary_week_month` on the CI emulator |
History: 44b272f 🟢 (device-free, on the goal branch) → e133cb9 🟢 (patch-id carried, plus its baselines)

### #21 Maestro: close another app's hung process instead of waiting on it — 9716e65 — 🟢 — 2026-11-27 22:01 UTC
Build: staging debug, built in the job from 9716e65 · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `--include-tags smoke`, from this head · Emulator run 46072653778
| Flow / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46071835717) | 🟢 | `+975: All tests passed!`, 0 failed, 0 skipped; analyze clean |
| Same patch as the reviewed head | 🟢 | `git patch-id --stable` `2787bd5a…` at 9c1401f and at 9716e65 |
| `00_smoke_launch` | 🟢 | 1 test, 0 failures; both dismiss rounds ran and found nothing; `start-error` not shown; the four tabs with whole labels; still on Home after 60 s |
| Logs only on a failure (#14) | 🟢 | first live proof: no `logs/` folder, since the flow passed |
| Evidence | 🟢 | 12 files; 0 installables |
| "Close app" on another app's ANR, live | 🟢 | first seen later, in emulator run 46084640911 (#27 @ 3813bec): "Pixel Launcher isn't responding" was up, the subflow left its `system-anr-closed` screenshot and closed it, and the flow passed |
History: the smoke on master 668df2b ❌ (the launcher's dialog came back after "Wait") → 9716e65 🟢

### #20 iOS privacy manifest: declare nothing collected while no build has a crash-report DSN — 3edf475 — 🟢 (merged privacy report ⏳) — 2026-11-27 21:25 UTC
Build: no device for this row (CI logs + a read of the tree at the head; no iOS build exists yet)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46069655370) | 🟢 | `+974: All tests passed!`, 0 failed, 0 skipped; analyze clean; 19 distinct `ios_flavors_test` names in the log |
| The manifest | 🟢 | tracking false; tracking domains, accessed API types and collected data types all empty |
| No DSN where iOS builds from | 🟢 | `SENTRY_DSN` empty in every env file; `codemagic.yaml` uses only the staging and prod env files, with no `--dart-define=` |
| Tied to the DSN | 🟢 | no DSN → nothing collected; a DSN → exactly crash data + other diagnostics, not linked, not tracking, app functionality only. A DSN without a manifest update fails CI |
| The app's own code | 🟢 | no required-reason API names in `ios/Runner` (the test) or anywhere in `ios/` outside Pods (my scan) |
| ⏳ merged privacy report | | Xcode's generated report on the first iOS build, which merges the plugins' own manifests |

### #19 Emulator: make evidence file names safe for the upload — d74f4a2 — 🟢 (live proof ⏳) — 2026-11-27 21:27 UTC
Build: no device for this row (CI logs + a read of the workflow step)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46069769358) | 🟢 | `+971: All tests passed!`, 0 failed, 0 skipped; analyze clean; the new naming test ran |
| The rename | 🟢 | in the guard step (also after a failed flow), before the installable check and the upload; deepest paths first; `" : < > \| * ?` → `_` |
| A clash fails closed | 🟢 | an existing target fails the step; `mv -n` never overwrites |
| ⏳ live proof | | the next run whose flow names need it (current names are already upload-safe) |

Merged as a merge commit onto 3edf475: the merged tree differs from master only by this PR's 2 files.

### #18 The goal and its rainbow, the pig, and Home — 9629c9d — ❌ flows only, UX waiver; merged as 19f3818; every goal flow 🟢 on master — 2026-11-28 02:20 UTC
Build: staging debug, built in the job from 9629c9d · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `--include-tags journal,goal`, from `tests/pr-18` at dccb6b5 · Emulator run 46080853711
| Flow / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46080515412) | 🟢 | `+1279: All tests passed!`, 0 failed, 0 skipped; analyze clean |
| The 4 journal flows | 🟢 | as on #9 |
| `22_goal_start_at_target` | 🟢 | one celebration at creation, Home after "Done", none after a relaunch |
| `24_goal_end` | 🟢 | "End this goal?" / "Your saves stay in your journal."; Cancel keeps it; End leaves the saves as "Saved for Bike" |
| The goal form | 🟢 | both errors on an empty Start |
| The celebration | 🟢 | "You did it!", the delighted pig, the full rainbow |
| The reached goal's detail | 🟢 | read-only: "$100.00 of $100.00", no "to go", no Add savings, no menu |
| `20_goal_first_band` | ❌ (flow) | step 35: the form stayed open after "back" (the real cause, found later: the keyboard's own Back in the navigation bar takes a back while the keyboard is up) |
| `21_goal_reached_once`, `23_goal_lower_target` | ❌ (flow) | "Done" returns to the goal's detail when the save was made there; the flows expected Home and now go back first |
| The merge commit 19f3818, CI read per test (run 46085227467) | 🟢 | `+1298: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean (the waiver's condition) |
| On master 862e160 as the store's build (prod, release, R8; emulator run 46088333530, flows `tests/pr-18` @ d49d602) | 🟢 | installed = built; no INTERNET or ACCESS_NETWORK_STATE in the installed package; smoke, the 4 journal flows and 4 goal flows pass (start at target, reached once with the celebration and the read-only goal, lower target, End goal); 23 screenshots looked at |
| On #29's head 9f9812f (master + Me; emulator run 46093235777) | 🟢 | the same goal flows pass again, with the pig's moods and the rainbow fixtures |
| `20_goal_first_band` on a47fc5f (master; emulator run 46096767989, flows `tests/pr-29` @ a97d168) | 🟢 | 141 of 141 commands: the form's errors; a $25.00 save fills band 1 ("Rainbow 25% filled", "$75.00 to go"); Home Delighted with "Band 1 of 5 colored in!" over the after-save reaction; the goal card at 25 %. Its earlier ❌s were the flow's own: a bare `tapOn "Back"` hit the keyboard's Back, then a tab was tapped on the goal's detail, which covers the tab bar |
History: 9629c9d ❌ flows only (waived) → merged as 19f3818 (CI 🟢) → master 862e160 store build: 4 of 5 goal flows 🟢 → a47fc5f: flow 20 🟢. The PR's earlier code was first exercised on a device in #24's run on d07b2e0 (see #24's row)

### #17 Maestro: dismiss another app's ANR dialog on the CI emulator — fe0ab6e — ⚪ (tests only, merged without a device row) — 2026-11-27 21:31 UTC
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46067631330) | 🟢 | `+935`, 0 failed, 0 skipped |
| Live use: the smoke on master 668df2b (emulator run 46069360939) | ❌ | the subflow fired as designed (the launcher's dialog, "Wait" tapped), but the launcher stayed hung and the dialog came back, covering a healthy Home for 60 s. Superseded by #21 ("Close app") |

### #16 Pin every workflow action to a commit sha, and bundletool to its sha256 — 668df2b — 🟢 — 2026-11-27 21:14 UTC
Build: no device for this row (CI logs + a scan of every workflow)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46068666393) | 🟢 | `+970: All tests passed!`, 0 failed, 0 skipped; analyze clean; the 5 pin tests named in the log |
| Every `uses:` pinned | 🟢 | my scan: 23 `uses:` lines, all a full 40-hex commit sha (at 714dc25) |
| Emulator concurrency on the job | 🟢 | a pull-request event whose job is skipped no longer displaces a waiting dispatch |

Patch identity: `git patch-id --stable` = `9bfda454…` at 714dc25 (over dfec61d), 260c277 (over bc0f3bc) and 668df2b (over 14426f3).
History: 714dc25 🟢 → 260c277 🟢 (rebase) → 668df2b 🟢 (rebase)

### #15 Golden baselines: render them on CI, and prove the committed ones match — 14426f3 — 🟢 (end to end ⏳) — 2026-11-27 21:13 UTC
Build: no device for this row (CI logs + a read of the workflow and tests)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46068664269) | 🟢 | `+965: All tests passed!`, 0 failed, 0 skipped; analyze clean; 965 = 935 + 30 golden tests |
| Rendered where compared | 🟢 | `ubuntu-latest`, the same Flutter version as the CI test job (pinned by a test) |
| Manual and contained | 🟢 | `workflow_dispatch` only; read-only permissions; only PNGs + `manifest.json` leave, kept 3 days |
| The manifest, both ways | 🟢 | no extra or missing file; a changed PNG or a pasted image of another kind refused; run id, source sha and Flutter version recorded |
| ⏳ end to end | | the first real baseline render (PR 2–4): its artifact checked against the committed manifest, each PNG looked at |

Patch identity: `git patch-id --stable` = `6c01249d…` at 1f66994 (over dfec61d), bc0f3bc (over d66e82a) and 14426f3 (over fe0ab6e).
History: 1f66994 🟢 (CI +964) → bc0f3bc 🟢 (rebase) → 14426f3 🟢 (rebase)

### #14 Emulator: Maestro's logs only when a flow fails — d66e82a — 🟢 (live proof ⏳) — 2026-11-27 20:56 UTC
Build: no device for this row (CI logs + a read of `tool/emulator/run.sh` at the head)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46066121985) | 🟢 | `+935: All tests passed!`, 0 failed, 0 skipped; `flutter analyze` clean; the new run.sh test ran |
| A failing flow keeps its logs | 🟢 | `set -euo pipefail`, and the `maestro … test` call is not inside an `if` or followed by an or-list, so a failure ends the script before the `logs/` removal |
| A pass drops them | 🟢 | `--test-output-dir` makes `$OUT/maestro` exist, so the removal can't fail; the rows path never reaches it |
| ⏳ live proof | | the first emulator dispatch from master after the merge: on a pass, no `logs/` folder in the evidence |

### #13 Add the reminder and lock rules — f3f0f4f — 🟢 — 2026-11-27 20:35 UTC
Build: no device for this row (pure Dart)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46064367481) | 🟢 | `+911: All tests passed!`, 0 failed, 0 skipped; analyze clean; no-guilt 62 messages, 0 hits |
| Reminder body rotation | 🟢 | `(dayOfYear − 1) mod 3` on the local date; leap and common years; only the date counts on a DST day; agrees with the pig's rotation over two years |
| After a restore | 🟢 | on in the settings but not scheduled → scheduled again |
| The lock | 🟢 | on only when a PIN exists; a restored phone is never locked out; Me's subtitle On / Off / off-after-restore |
| Forgot PIN | 🟢 | the screen-lock path first when there is one; the erase path erases before it clears the PIN; no path skips proving the owner |
| ⏳ screens | | the reminder wiring, the 20:00 default and the copy come with PR 5's screens and their CI-emulator rows |

Patch identity: `git patch-id --stable` of 338f2a2 over 04fa1fc = of f3f0f4f over c75653b = `e8263352…`.
History: 338f2a2 🟢 (CI +900) → f3f0f4f 🟢 (rebase)

### #12 Add the settings rules — c75653b — 🟢 — 2026-11-27 20:31 UTC
Build: no device for this row (pure Dart)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46063766407) | 🟢 | `+897: All tests passed!`, 0 failed, 0 skipped; analyze clean; all 11 settings-rules tests ran |
| Currency lock | 🟢 | changeable only while no entry and no goal exist; negative counts refused |
| Picks check | 🟢 | nothing picked → pick one; plan picked without an amount → plan needed; a plan without the pick is valid |
| Remove plan | 🟢 | with other picks it is unpicked at once; as the only pick the picker opens first; inputs never changed |
| Me subtitle | 🟢 | save, plan, worth, joined by " · " |
| ⏳ UI | | the picker flow on the Me screen (PR 4) |

### #11 Add today's idea: the 20 tips and their rotation — 04fa1fc — 🟢 — 2026-11-27 20:21 UTC
Build: no device for this row (pure Dart + copy)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46062622503) | 🟢 | `+886: All tests passed!`, 0 failed, 0 skipped; analyze clean; no-guilt 62 messages, 0 hits |
| The copy | 🟢 | the 20 tips equal the agreed table character for character (compared by script); an independent no-guilt scan finds 0 hits |
| Rotation | 🟢 | `tips[(dayOfYear − 1) mod 20]` on calendar dates (DST-proof); 2 Dec 2026 is tip 16; agrees with the pig's rotation over two years |
| "Another idea" | 🟢 | steps forward, wraps 20 → 1, visits every tip once in 20 steps |

### #10 Add the savings goal's maths — 3343315 — 🟢 — 2026-11-27 20:16 UTC
Build: no device for this row (pure Dart)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46062006129) | 🟢 | `+874: All tests passed!`, 0 failed, 0 skipped; analyze clean; 23 goal tests ran |
| Percent and bands (target 1000) | 🟢 | 0/199/200/399/400/999/1000/2500 → 0/19/20/39/40/99/100/100 %, bands 0/0/1/1/2/4/5/5; reached only at ≥ target |
| Edges | 🟢 | target 3 (33 %, 66 %); target 999999999999 never overflows |
| Sticky stamps | 🟢 | a deleted save redraws the band but keeps its stamp; raising the target never unsets a stamp; "already saved" ≥ target reaches it at creation |
| No floating point | 🟢 | 0 hits in `lib/goal/`; the no-float scan now covers it |

### #9 Journal core: the store, the add/edit sheet and Timeline — 68e8f14 — 🟢 — 2026-11-27 22:14 UTC
Build: staging debug, built in the job from 68e8f14 · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `--include-tags journal`, from `tests/pr-9` at dd48b2b · Emulator run 46073935616
| Flow / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46073240502) | 🟢 | `+1093: All tests passed!`, 0 failed, 0 skipped, 0 `[E]` lines; analyze clean |
| `14_timeline_filters` | 🟢 | after the first add, + opened the sheet 2.8 s later while "Added" still showed; All / Spent / Saved show the right rows, and the day total follows the filter |
| `10_journal_loop` | 🟢 | the tab bar hidden under both sheets; add, edit, delete with Cancel; still empty after a relaunch |
| `11_add_save_no_goal` | 🟢 | "No goal yet. It still counts as saved.", "= $20.00", the row "+$20.00" |
| `13_double_tap_add` | 🟢 | one entry from a double tap, still one after a relaunch |
| Screenshots looked at | 🟢 | 11, incl. the + fully above "Added" and the edit sheet at full height |
| Evidence | 🟢 | 21 files; 0 installables; no `logs/` folder |
Merged as a merge commit of this head (8e559cf).
History: 0325176 ❌ (14 layout failures at text ×2) → 32e7e70 ❌ (another app's ANR covered the app; no evidence) → 32e7e70 ❌ ("Added" covered the +) → 68e8f14 🟢

### #8 Add the launcher icons and the splash — e5dec36 — 🟢 (on-device ⏳) — 2026-11-27 20:07 UTC
Build: no device for this row (generated assets read at the head)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46060942164) | 🟢 | `+851: All tests passed!`, 0 failed, 0 skipped; analyze clean; all 10 icon tests ran |
| The art | 🟢 | the source SVGs are byte-identical to the approved design files (sha256) |
| iOS icons | 🟢 | all 15 PNGs 8-bit RGB, no alpha channel, no tRNS chunk; 1024 × 1024 included |
| Adaptive icon safe zone | 🟢 | background `#FBF6F1`, foreground and monochrome layers; the farthest point of the art is 30.28 dp from the centre, inside the 33 dp radius |
| Legacy mipmaps | 🟢 | 48 / 72 / 96 / 144 / 192 px |
| Splash | 🟢 | cream `#FBF6F1`, dark `#2B2438`, Android pre-12 and 12+ and the iOS colour set |
| Notification icon | 🟢 | white only, used by the reminder scheduler, kept from shrinking |
| Looked at by the tester | 🟢 | the icons, the themed and notification previews and the Android 12 splash |
| ⏳ real launcher and notification shade | | a CI-emulator screenshot later; the first store-build install |

Patch identity: `git patch-id --stable` of 4523752 over 69f0718 = of e5dec36 over e48c62d = `bb403481…`; the art bytes hash the same.
History: 4523752 🟢 → e5dec36 🟢 (rebase)

### #7 CI: an emulator job for Maestro flows and device rows — 7581bc0 — 🟢 — 2026-11-27 20:44 UTC
Build: staging debug, built in the job from 7581bc0 · Device: CI emulator, Android 14 (API 34), 1080 × 2400, 420 dpi, UTC, en-US
Flows: `maestro test -e APP_ID=com.burrowsoft.piggybow.staging --include-tags smoke .maestro`
| Flow / check | Result | Notes |
|---|---|---|
| CI, read per test (run 46063745604) | 🟢 | `+909: All tests passed!`, 0 failed, 0 skipped; analyze clean |
| Emulator run 46064007503 | 🟢 | every step green; head = flows = 7581bc0; the installed APK equals the built one |
| `00_smoke_launch` | 🟢 | JUnit 1 test, 0 failures; all commands completed except the onboarding branch (none in the seed) and the 60 s wait (by design) |
| The screen walk | 🟢 | the four tabs opened; 6 screenshots looked at |
| Alive after 60 s | 🟢 | still on Home; no crash or not-responding dialog |
| Evidence | 🟢 | 14 files; 0 installables |

History: 55c9e22 ❌ (the emulator never booted: no disk space for its data partition; no flow ran) → 7581bc0 🟢

### #6 Add the Summary's calculations — e48c62d — 🟢 — 2026-11-27 20:01 UTC
Build: no device for this row (pure Dart)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46060177966) | 🟢 | `+841: All tests passed!`, 0 failed, 0 skipped; analyze clean |
| Fixture S1 in all four views | 🟢 | this week 11570 (floored 86 % share), the week before 4500, December 1570, November 14500; the plan only in the current week |
| Period labels (en_US) | 🟢 | `Nov 30 – Dec 6`, `December 2026`, `Dec 28, 2026 – Jan 3, 2027` and others; Monday start; February 2028 |
| No floating point | 🟢 | 0 hits in `lib/summary/` |

Patch identity: `git patch-id --stable` of 3a936c7 over 60c3472 = of e48c62d over 24ebc0c = `6e1db0ca…`.
History: 3a936c7 🟢 (CI +823) → e48c62d 🟢 (rebase)

### #5 Add the pig's mood function and its shared contract — 24ebc0c — 🟢 — 2026-11-27 20:01 UTC
Build: no device for this row (pure Dart)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46060180417) | 🟢 | `+823: All tests passed!`, 0 failed, 0 skipped; analyze clean |
| The shared contract | 🟢 | `test/contracts/pig_mood_cases.json` sha256 `d23c4c68a6f9…`, 35 cases; an independent reference implementation gives all 35 expected results; CI shows all 35 case ids running |
| Pure function | 🟢 | no clock read in `lib/pig/pig_mood.dart`; "now" and "today" are inputs |
| Property test | 🟢 | 3,000 seeded inputs |

Patch identity: `git patch-id --stable` of 60c3472 over 6481d4a = of 24ebc0c over d0b0e8b = `74dc74b1…`.
History: 60c3472 🟢 (CI +805) → 24ebc0c 🟢 (rebase; an earlier run on it was cancelled by concurrency, not failed)

### #3 Add the money core and the spreadsheet export — d0b0e8b — 🟢 — 2026-11-27 20:01 UTC
Build: no device for this row (pure Dart)
| Check | Result | Notes |
|---|---|---|
| CI, read per test (run 46060178592) | 🟢 | `+773: All tests passed!`, 0 failed, 0 skipped; analyze clean |
| No floating point | 🟢 | 0 hits for `double`, `toDouble(`, `double.parse`, `num.parse`, `/ 100`, `.round(` in `lib/money/` and `lib/export/` |
| Digits table | 🟢 | 33 currencies, each against intl 0.20.3; 0-digit: CLP, COP, HUF, IDR, JPY, KRW, VND |
| Format oracle | 🟢 | 13 locales; Indian grouping, CHF, the narrow no-break space, the RTL mark; no plain space |
| Parsing | 🟢 | accepts `12`, `12.5`, `12,5`, `0.05`, 12 digits; refuses 13 digits, 3 decimals, two marks, `-5`, `1e3`, `$12.50`, Thai digits; JPY refuses decimals |
| Sums | 🟢 | 10,000 seeded amounts add exactly; category totals = the grand total |
| CSV | 🟢 | exact header, BOM, CRLF, RFC 4180 quoting, the formula-injection prefix, `piggybow-YYYY-MM-DD.csv` |

Patch identity: `git patch-id --stable` of 6481d4a over 8c62b73 = of d0b0e8b over 69f0718 = `ab3ce8ce…`.
History: 6481d4a 🟢 (CI +755) → d0b0e8b 🟢 (rebase)

### #1 Seed: Piggybow v0.1 from a trimmed copy of Moodbow — 8c62b73 — 🟢 (emulator smoke ⏳, UX waiver) — 2026-11-27 19:34 UTC
Build: no device for this row (CI logs + a read of the tree at the head) · head `8c62b73801d5c81c8e08be48621966537c1cdbb7`
| Check | Result | Notes |
|---|---|---|
| CI analyze + test + l10n, read per test | 🟢 | run 46055784879: `+200: All tests passed!`, 0 failed, 0 skipped. l10n parity, hard-coded text, untranslated messages and `flutter analyze` green |
| The two tests that failed at ffd093e | 🟢 | both ran and passed |
| No tracking dependencies | 🟢 | `verifyNoTrackingDeps` green (same run) |
| APK badging (staging debug, run 46056082373) | 🟢 | `com.burrowsoft.piggybow.staging`, versionCode 1, versionName 0.1.0, targetSdk 36, label "Piggybow Staging" |
| Merged permissions = `android/expected-permissions.txt` | 🟢 | the diff ran and was empty (9 entries: network state, internet, notifications, boot completed, biometric, fingerprint, vibrate, billing, the app's dynamic-receiver permission) |
| Phone backup off in the seed | 🟢 | `allowBackup=false`, `fullBackupContent=false`; the data-extraction rules exclude every domain for cloud backup and device-to-device transfer |
| No installable build in public artifacts | 🟢 | the APK run uploaded 0 artifacts |
| No server SDK, no network client | 🟢 | `supabase_flutter` not in `pubspec.lock`; no `package:http` or `HttpClient` in `lib/`; no runtime font fetching |
| Sentry options | 🟢 | `sendDefaultPii`, `attachScreenshot` and `attachViewHierarchy` off; the scrubber is on events and breadcrumbs |
| Rename and leftovers | 🟢 | package ids per flavor; app names per flavor (Android and iOS); no deep-link schemes; only `app_en.arb`; the source app's name only in the README credit and `tool/seed/`; none of its backend ids; no device serials; no internal documents |
| Removed features | 🟢 | the watch module and the health, sounds, widget and voice code are gone; the lock's Help link and the 12-month account notice are gone; 179 removed tests listed, none present; no `skip:` |
| Emulator smoke launch + screen walk | ⏳ | UX waiver on the PR naming 8c62b738: runs on master right after the Maestro workflow PR lands, and must pass before PR 2 merges |

Patch identity: the tree checks were read at ffd093e. GitHub's compare ffd093e → 8c62b73 = 2 test files only (+5 −4).
Follow-ups: the scrubber drops bare numbers before any DSN (PR 2); the sign-in-based lock paths go with the new Forgot PIN (PR 5).
History: ffd093e ❌ (2 of 200 tests: a text-field count floor and a Plus-store wiring assertion carried from the source app) → 8c62b73 🟢

Closed (2026-11-27 21:34 UTC): the emulator smoke ⏳ above is closed by the smoke that passed at 7581bc0 (see #7's row: start screen, all 4 tabs, alive after 60 s). The app code at 7581bc0 is this row's, except one regex in the Plus price formatter whose literal invisible spaces became `\u` escapes (the same characters). The smokes on master dfec61d and 668df2b failed only on the emulator launcher's "isn't responding" dialog, with the app healthy behind it, so they add no evidence about the seed. The master smoke stays as a regular check once #21 lands.
