# Release v1.0.7: hidden state-machine bugs fixed (2026-11-13)

On 2026-11-13 the owner asked to fix the bugs found by the
[state machine audit](state-machine-audit-2026-11-13.md) of v1.0.6 (tkhangaonkar/budget_analyzer@c994a8d)
before any new features. The fixes were made on two branches and combined on `fixes-v1.0.7`:

- `fix107-a` (data layer): tkhangaonkar/budget_analyzer@573e278, wiki 3a5aa54, review fixes b240f89.
- `fix107-b` (UI flows): tkhangaonkar/budget_analyzer@2a9b843, wiki 2b54e4a, review fixes 4f43441.

Both were merged with merge commits (no rebase) on 2026-11-13; the merged branch passed `tool/check.sh`.

## What was fixed

Data layer (fix107-a), see [persistence-and-backups.md](persistence-and-backups.md) and
[categorizer-and-merge.md](categorizer-and-merge.md):

- Account filter: derived from the accounts that still have payments, so it can no longer get stuck on an
  account with nothing in it (audit item 1).
- Load and save: an explicit `LoadOutcome`; a read-only start and failed writes show banners (`saveError`)
  on the Dashboard and in More instead of losing edits silently (item 2).
- `TxnPin`: what the owner set by hand (category and kind, or kind alone, e.g. a hand-typed own transfer)
  survives re-categorising (item 3).
- `deleteCategory` rolls back when the write fails (item 6).
- Statement rows with both a debit and a credit become two payments instead of dropping the credit.
- Onboarding: cancelling "Import statement" on the welcome screen no longer counts as Skip; only an import
  that adds payments finishes the welcome.

UI flows (fix107-b), see [ui-correctness-fixes.md](ui-correctness-fixes.md):

- `EditPhase` (edit screen: no double save), `DraftState` (voice drafts: no Discard/Edit while saving),
  `MicState` (voice mic), `AppLockState` and `LockBackGuard` (app lock, Back blocked while saving),
  `ImportPhase` (import progress), `MonthChoice` (follows the newest month after an import),
  `CategoryFilter` (Payments filters), the Dashboard donut selection reset on month/account change, and the
  category and budget editors.

Also on this branch: the graphify code map for Claude Code (tkhangaonkar/budget_analyzer@b16a7b5), see
[graphify.md](graphify.md).

## Review rounds and what they caught

Each branch had an independent review on 2026-11-13; the required fixes were made before merging:

- fix107-a: v1.0.6 data with hand-typed own transfers would have lost the transfer on upgrade (no pin yet);
  fixed by migrating them to a kind pin (b240f89), checked against a v1.0.6 data fixture both ways. Also an
  O(n·k) slowdown in the visible-payments list (account read once per call).
- fix107-b: voice words spoken just before Stop were dropped; Back during a save could blank the app; a
  large-text layout crash (all in 4f43441).
- After merging, review finding F3 was checked with a test: with a failing data file, saving a payment from
  the edit screen or from a voice draft adds exactly one payment, shows the save banner and treats the
  payment as saved (no Save left to add it twice). It passed with no code change.

## Backlog (deferred, 2026-11-13)

- **Top priority (privacy):** set FLAG_SECURE so the recent-apps thumbnail does not show balances and
  payments.
- The app lock's 2-minute rule uses the wall clock, so changing the phone's time can skip or force a lock.
- Back at the lock screen's root does nothing.
- `deleteCategory`'s snapshot rollback could undo another change made while its save is in flight.
- The credit half of a two-sided statement row (a reversal) gets an odd category.
- Voice Undo: a double tap is not guarded.
- Still open from [release-v1.0.6.md](release-v1.0.6.md): warn when app lock is on but the phone has no
  screen lock; duplicate category names; "Overspent in <Mon>" wraps at 360px; `_oddSep` accepts colon
  look-alikes; debug-only leftovers such as `ImportDebugScreen`.

## Backlog added with automatic backups (2026-11-13, branch `feat-auto-backup`)

- tkhangaonkar/budget_analyzer@4ce986f was only tested with a fake folder; try it on the owner's phone with a
  Drive-synced folder and with the grant revoked in Settings.
- A daily backup runs at start-up or resume only; there is no background job (WorkManager) while the app is
  closed.
- A Drive folder that is "available offline" only syncs when Drive does; the app cannot tell whether the copy
  reached the cloud.
- Delete all transactions followed by 7 days of use writes no backups (empty skip), which is intended, but More
  does not say "skipped" for automatic runs.
