# Persistence and backups

Source: [docs/PLAN.md](../PLAN.md) A1 items 1, 2, 4, 22, 23 and work package 2 (tkhangaonkar/budget_analyzer@8a3396a);
implementation in tkhangaonkar/budget_analyzer@1f6196b on branch `wp-lane-a` (2026-11-05).

## Data file and backup format

- As of tkhangaonkar/budget_analyzer@1f6196b, all data lives in one JSON file, `budget_data.json`, in the app
  documents directory. A backup ("Back up data" in More) is the same JSON, indented. Top-level keys: `v` (int,
  version 1), `txns` (list), `cats`, `tags`, `rules`, `budgets`, `lock`. See `AppState.toJson` in
  `lib/data/app_state.dart` at that commit.
- On 2026-11-05 (tkhangaonkar/budget_analyzer@1f6196b) the rule became: a file or backup is only accepted if it is
  a JSON object with an int `v` and a list `txns`. Everything else is rejected with a `FormatException`.

## Decisions (2026-11-05, WP2)

- **Restore is all-or-nothing.** As of tkhangaonkar/budget_analyzer@1f6196b, `restoreBackup` parses the whole file
  into a snapshot first and swaps it in only on success. Before this, `{}` or another app's export wiped all
  data and reported "Backup restored", and a malformed backup left half-replaced state (PLAN A1-1). The More
  screen (unchanged, `lib/ui/more_screen.dart`) already shows "Not a valid backup: ..." for the exception.
- **A bad data file is kept, not overwritten.** As of tkhangaonkar/budget_analyzer@1f6196b, if `load()` cannot
  read the file it renames it to `budget_data.corrupt-<timestamp>.json`, starts empty and sets
  `AppState.loadError`. If the rename fails, saving is switched off for the session. `load()` never throws,
  including when there is no documents directory (PLAN A1-2, A1-23).
- **Unknown enum names load.** As of tkhangaonkar/budget_analyzer@1f6196b, an unknown transaction `kind` (from a
  newer build) loads as `expense`, and an unknown payee-rule kind as "no kind" (`lib/models/models.dart`).
- **Falls back to the last good copy (review fix, 2026-11-05).** A review of tkhangaonkar/budget_analyzer@1f6196b
  reproduced data loss: with a corrupt main file, `load()` moved it aside but never tried `.bak`, the app started
  empty, and the second save copied that empty file over the good `.bak`. As of
  tkhangaonkar/budget_analyzer@1771a79, `load()` loads a valid `budget_data.json.bak` instead (also when the main
  file is missing) and sets `AppState.recoveredFromBackup` and `loadError` ("Restored from the last good copy").
  An unreadable `.bak` is moved aside to `budget_data.bak-corrupt-<timestamp>.json`, so a later save can never
  overwrite either original. If a move aside fails, saving is switched off for the session.
- **Saves are serialised and keep one backup.** As of tkhangaonkar/budget_analyzer@1f6196b, `save()` encodes the
  JSON when called, queues the write behind the previous one, writes `budget_data.json.tmp`, copies the old file
  to `budget_data.json.bak`, then renames. The queue resets to idle after each write; a queue that starts from a
  pre-made `Future` hung widget tests (a future created in the fake-async zone never completes in `runAsync`).
- **Budgets must be finite.** As of tkhangaonkar/budget_analyzer@1f6196b, `setBudget` drops NaN and Infinity,
  which made `jsonEncode` throw inside `save()` (PLAN A1-22).
- Tests: `test/persistence_test.dart` at tkhangaonkar/budget_analyzer@1f6196b.

## Not done in WP2 (as of 2026-11-05)

- No banner shows `loadError` yet, and `main.dart` still does not await `state.load()`: both are UI files owned by
  other lanes at the time (PLAN WP6/WP10). `load()` no longer throws, so the spinner cannot hang on a load error.
- As of tkhangaonkar/budget_analyzer@1f6196b the `.bak` was not used on a failed load; tkhangaonkar/budget_analyzer@1771a79 fixed that (above).

## Load banner and awaited load (WP7, 2026-11-05)

- As of tkhangaonkar/budget_analyzer@0b13083, the Dashboard shows `LoadProblemBanner`, a dismissible glass
  card, whenever `AppState.loadError` is set: "Your data file was damaged — restored from the last good copy"
  when `recoveredFromBackup`, else "Your saved data could not be read", with the `loadError` text (which names
  the kept-aside file) below. Dismiss calls `AppState.dismissLoadError()` (not saved). It also shows on the
  empty Dashboard, and a load error suppresses the first-run welcome screen.
- At that commit `main()` awaits `state.load()` after `runApp`, closing the WP2 gap above.
- The data file gained `onboarded` (bool). A file without it loads as `true`, so existing users never see
  the welcome screen. Round-trip tests in `test/persistence_test.dart`; banner tests in `test/dashboard_test.dart`.

## Appearance setting (WP10, 2026-11-05)

- As of tkhangaonkar/budget_analyzer@5e1109b the data file and backups gained `theme`: `"dark"`, `"light"`
  or `"system"` (`AppState.themeMode`, set from More → Appearance). A file without the key, or with any
  other value or type, loads as dark (the default) and is not rejected, so files and backups from older
  builds load unchanged. A restored backup applies its theme; an old backup restores as dark.
- The acceptance rule is unchanged: a foreign file with a `theme` key but no int `v` and list `txns` is still
  rejected and leaves data and theme intact. `main.dart`'s `BudgetApp` follows `AppState.themeMode` unless a
  test passes `themeMode`. Tests: the `theme` group in `test/persistence_test.dart` and
  `test/more_voice_import_test.dart`.

## Category overrides (2026-11-06)

- On 2026-11-06 the owner reported they could not edit or delete a category. As of
  tkhangaonkar/budget_analyzer@898b470 (branch `fix-lock-categories`) the data file and backups gained
  `catNames` (built-in category id -> the owner's name) and `hiddenCats` (built-in ids hidden from pickers).
  Built-in categories themselves are still never saved. A file without the keys, or with values of the wrong
  type, unknown ids, Other/Uncategorized in `hiddenCats` or Uncategorized in `catNames`, loads without error and
  skips those entries. The acceptance rule (int `v`, list `txns`) is unchanged; a foreign file with these keys
  is still rejected.
- Deleting a custom category (`AppState.deleteCategory`) moves its payments, payee rules, user tags and budget
  to the chosen category (Other by default). A budget is added to the target's; with Uncategorized as the
  target it is dropped. Tests: `test/categories_test.dart`. After a review the same day, a move to Uncategorized
  also drops the payee rules and note tags instead of pointing them at Uncategorized (see
  [ui-correctness-fixes.md](ui-correctness-fixes.md), review fixes). The UI is described in
  [design-system.md](design-system.md).

## 2026-11-13: explicit load outcome and save failures (v1.0.7, branch `fix107-a`)

- As of tkhangaonkar/budget_analyzer@573e278, `AppState.load` ends in one `LoadOutcome` (ok, recoveredMissing, recoveredDamaged, startedEmpty,
  readOnly), set only by `_finishLoad`; `loadError`/`recoveredFromBackup` are gone. Dismissing the start-up
  notice is a separate flag and changes nothing else. A missing data file with a valid `.bak` now says
  "missing", not "damaged".
- readOnly (a bad file that cannot be moved aside, or the outer catch) really saves nothing, and says so with a
  non-dismissible "Changes are not being saved" banner on the Dashboard and in More (`lib/ui/data_banners.dart`).
  `restoreBackup` then throws `SaveFailure` (More shows it instead of "Not a valid backup") and imports add a
  warning to the summary.
- A failed write is kept in `AppState.saveError` and shown as a banner until a later write works; `save()` itself
  no longer rejects. Steps that must know (restore, import, `deleteCategory`) use `_persist`, which throws
  `SaveFailure`. `deleteCategory` undoes its change in memory when the save fails, so a retry works.
- The welcome screen shows only for a healthy start (`showWelcome`); startedEmpty marks the owner onboarded. An
  import that adds payments marks onboarding done, so cancelling "Import statement" keeps the welcome screen.
- Data file: each payment gains `pin` (none, kind, categoryAndKind) and still writes `manual` for v1.0.6 and older;
  a file without `pin` reads `manual: true` as categoryAndKind. `test/fixtures/v106_data.json` was written by
  origin/main (c994a8d) and round-trips unchanged except for the added `pin`. Tests: `test/state_machines_test.dart`,
  `test/dashboard_test.dart`.
- The account filter (`selectedAccount`) is not saved; it is derived so it always names an account that still has
  payments, and a stale one is dropped at the next save.

Related: [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md),
[categorizer-and-merge.md](categorizer-and-merge.md), [tooling-gate.md](tooling-gate.md).
