# Capture payments without the monthly PDF

Source: owner request in the chief-of-staff session, 2026-11-14. Credit rules: [agent-operations.md](agent-operations.md).

## Decision (2026-11-14)

On 2026-11-14 the owner asked for three ways to capture payments between statement imports. All three stay on
the phone; the app keeps no internet permission (see [owner-preferences.md](owner-preferences.md)).

1. **POP nudge.** Read POP UPI's notification (it carries no amount or payee; it only says a payment or scan
   happened) and post our own "Looks like you just paid — tap to add" notification that opens quick add / voice.
   Needs a `NotificationListenerService`; the owner grants it once in system settings. Our code reads only
   notifications from POP's package and must not store their text.
2. **Share a POP receipt.** An Android share target (image and text) reads amount and payee on the phone. Any OCR
   must be a bundled, offline model; a model fetched through Google Play services at run time is not acceptable.
3. **SBI SMS.** Read SBI alert SMS as they arrive (`RECEIVE_SMS`, no `READ_SMS` history unless needed) and flag
   "missing money" when the balance in the SMS differs from the balance the app expects.

## Order and why

- Build 1, then 2, then 3, one builder plus one reviewer each, one feature per session (CLAUDE.md credit rules).
  They share `AndroidManifest.xml`, so they run one after another, not in parallel.
- 1 first: smallest, needs no sample data. 3 last: the biggest privacy step (SMS permission) and the most
  parser risk.

## Open inputs

- No real POP receipt or SBI SMS sample is in the repo. Until the owner supplies redacted ones (kept in
  `/home/user/private_fixtures/`, never committed), builders write synthetic fixtures from the commonly seen
  formats and the corpus tests say so. Parser cases go in the corpus tests per CLAUDE.md.

## Progress log

- 2026-11-14: plan written; feature 1 dispatched.
- 2026-11-14: feature 1 (POP nudge) built in 6d86099. `NudgeListenerService` (Kotlin) reads only the package name,
  never notification text; window 2 min, nudge self-clears after 15 min (`lib/logic/nudge.dart`, mirrored in
  `NudgeWindow.kt`, constants kept in step by `test/nudge_test.dart`). Tap opens the existing `VoiceScreen`
  through the app Navigator, which the lock screen covers. Settings: More > Payment reminder (off by default).
  POP package `com.popclub.android` comes from third-party store listings, not a device: unverified, so More
  has an override field. Not verified on a device: listener binding, tap on cold start, Android 13 permission.
  Lesson: a listener service runs without the Flutter engine, so its decision rule exists twice; guard the copy
  with a constants test.
- 2026-11-14: review fix: `onCreate` ignores the re-delivered launch intent after recreation (rotation, process restore) via `NudgeWindow.shouldOpenOnCreate`; source-level guard in `test/nudge_test.dart` (failed first). Commit 64705dd.
- 2026-11-14: after review fix 64705dd, the chief of staff found `MainActivity.ACTION_QUICK_ADD` used in three
  Kotlin files but defined nowhere; the builder and `tool/check.sh` never compile Kotlin (no Android SDK in the
  cloud environment). Defined it in a companion object. Lesson: Kotlin changes are unverified until the PR's
  `flutter build apk --debug` job (`.github/workflows/pr-check.yml`) runs; open the PR for feature 1 and read
  that job before trusting the Kotlin.
- 2026-11-14: PR https://github.com/tkhangaonkar/budget_analyzer/pull/5 (head 2457075) passed the `check` job,
  which includes `flutter build apk --debug`; the Kotlin compiled for the first time there. Still not tried on a
  device. Feature 2 waits for the owner to merge PR 5 so it starts from the new `main`, one PR per feature.
