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
- 2026-11-14: feature 2 (share a POP receipt) built on branch claude/brave-hawking-x28ik4 (commit a70753e;
  wiki note in the following commit). Flow: Android share sheet (`image/*`, `text/plain`) -> `MainActivity.kt` copies the picture to the
  app cache (or takes the text) -> Dart OCR -> `parseReceipt` -> existing `TxnEditScreen` prefilled (amount,
  payee, date, "UPI ref ..." in the note), never saved without the owner's Save. State machine
  `lib/logic/share_flow.dart` (idle, reading, confirming, failed; one `next`); controller
  `lib/data/receipt_share.dart`. The route goes onto the app Navigator, so `LockGate` covers it when locked; a
  share while the app is open arrives as a ping and Dart takes it. A second share replaces a running read (stale
  results are dropped by id). The cached picture is deleted after reading.
  - Reader: `lib/logic/receipt_parser.dart`. Amount only from a currency-marked or labelled figure ("Paid",
    "Amount", "Total"), so UPI ref, phone number and balance are never taken; balance, cashback, fee, limit lines
    are skipped. Result is `ReceiptRead`, `ReceiptAmountOnly` (no payee in the layout) or `ReceiptUnreadable`
    (noText, noAmount, paymentFailed, ocrFailed). A failed-payment receipt is not offered for adding.
  - **All receipt fixtures are synthetic** (`test/receipt_parser_test.dart`, names say so): invented names, VPAs
    and refs in commonly seen layouts. There is no real POP receipt in the repo. Add rows from redacted real ones
    from `/home/user/private_fixtures/` when the owner supplies them; the real POP layout may differ.
  - PDF shares are left out: `extractWords` returns positioned words, not lines, so reading a receipt PDF would
    need new line grouping; not nearly free.
  - OCR: `google_mlkit_text_recognition` 1.0.3 -> `com.google.mlkit:text-recognition:16.0.1`, the BUNDLED Latin
    model (not the `play-services-mlkit-*` artifact that downloads at run time). Its own and its
    `google_mlkit_commons` Android manifests (pub cache) are empty `<manifest/>`s: no permissions. The transitive
    AARs (ML Kit common, datatransport) could not be fetched here (Maven is blocked by the cloud proxy), so their
    merged permissions are UNVERIFIED; ML Kit common and datatransport are known to declare INTERNET and
    ACCESS_NETWORK_STATE. So `android/app/src/release/AndroidManifest.xml` removes INTERNET only with `tools:node="remove"`
    (release only; debug/profile keep INTERNET for the Flutter tool). ACCESS_NETWORK_STATE is kept: telemetry may
    read network state and could crash without it, and it grants no network access. Bundled recognition needs neither (model
    download and telemetry only).
  - CI guard: `.github/workflows/pr-check.yml` step "Release APK must not hold INTERNET" builds the release APK,
    runs `aapt2 dump permissions` and fails the PR if `android.permission.INTERNET` is listed (or if the dump
    could not be read). Debug/profile APKs are not checked. Read that job on the PR before trusting any of this.
  - `launchMode` changed `singleTop` -> `singleTask` so a share from another app opens in this app's task, not
    inside the sharer's. The nudge intent (NEW_TASK + SINGLE_TOP) is unaffected on paper.
  - Not verified on a device: share sheet entry, picture copy, ML Kit on a real POP screenshot (does it read the
    rupee sign? the parser also accepts a bare number under "Payment successful"), share while open and while
    locked, the `singleTask` launch. Kotlin compiles only in the PR's `flutter build apk --debug` job.
- 2026-11-14: review fixes for feature 2 (commit 0d0ad14): unique cache file per share (`shared_receipt_<nanoTime>`)
  and an older read never deletes a path the newer read owns; orphan copies swept on app start (Dart calls
  `sweep`, Kotlin keeps the pending one), partial copy deleted on failure, a replaced unread copy deleted;
  ACCESS_NETWORK_STATE kept in the release manifest (INTERNET still removed, CI guard unchanged). Backlog
  (optional review nits, deferred): drop when Navigator is null, no size cap on the shared URI, "Total incl. fee"
  line skipped by the parser, OCR may misread the rupee sign.
- 2026-11-14: CI release build failed in `:app:minifyReleaseWithR8` (Missing class ...mlkit.vision.text.{chinese,devanagari,japanese,korean}.*TextRecognizerOptions[$Builder], referenced by google_mlkit_text_recognition). Fix: narrow `-dontwarn` rules in `android/app/proguard-rules.pro`, wired via `proguardFiles` in the release buildType; minify untouched. Lesson: the debug build skips R8, so release-only failures show up only in the PR release step; read the missing class names from the CI log.
- 2026-11-14: the "Release APK must not hold INTERNET" step (run 43572737055) did not fail on R8 or on the guard: job logs stayed HTTP 404, but the job's check-run annotation shows the runner crashed with `System.IO.IOException: No space left on device` mid-release build (step 8 never completed). Fix: a "Free disk space" step in `pr-check.yml` removing unused dotnet/ghc/CodeQL/boost. Lesson: when job logs 404, read `gh api repos/.../check-runs/<job_id>/annotations`; a step with no `completed_at` means the runner died, not that the script failed. Guard logic itself is still unproven.
