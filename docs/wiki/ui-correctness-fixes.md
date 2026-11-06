# UI correctness fixes (WP5)

Source: [docs/PLAN.md](../PLAN.md) section A1 items 5, 6, 18 to 21 and work package 5; implementation in
tkhangaonkar/budget_analyzer@f54f475 on branch `wp-lane-c` (2026-11-05). Every fix has a test in
`test/ui_fixes_test.dart` that failed before the fix.

- A1-5 (lock screen prompt loop): as of tkhangaonkar/budget_analyzer@f54f475, `LockGate` opens the unlock prompt by
  itself once per lock. After a cancel, only the Unlock button asks again. Going back to the background for over
  2 minutes re-locks it and arms the automatic prompt again. `LockGate(authenticate:)` takes a fake in tests.
- A1-6 ("Categorize now" did nothing after Add → Import): the Add button passes `HomeShell`'s own context, and
  `findAncestorStateOfType` skips that element. `HomeShellState.maybeOf(context)` checks the element itself first.
  `pickStatementPdf` in `import_flow.dart` can be replaced in tests.
- A1-18 (voice Save double tap): a set of in-flight drafts ignores a second tap; Save and Undo check `mounted`
  after their `await`.
- A1-19 (6-month chart titles): `months[v.toInt()]` became `safeIndex(months, v.toInt())`.
- A1-20 ("Infinity×"): with no weekday spend the insight reads "All your spending was on weekends".
- A1-21 (search case): notes are lowercased before matching the lowercased query, in `transactions_screen.dart`.

## App lock asked twice after a fingerprint (2026-11-06)

On 2026-11-06 the owner reported from v1.0.5 on Android that, sometimes, after a fingerprint the prompt
"Authentication required" (local_auth's default Android title) came back and the app stayed locked. Fixed in
tkhangaonkar/budget_analyzer@47d0839 on branch `fix-lock-categories`. Two causes, as of v1.0.5
(tkhangaonkar/budget_analyzer@a8c00e8):

- `LockGate` called `authenticate(persistAcrossBackgrounding: true)`. In local_auth_android 2.3.0
  (`AuthenticationHelper.kt`), that option adds a lifecycle observer that starts a new `BiometricPrompt` on every
  activity resume: the replayed resume when the observer is added to a resumed activity, and the resume after the
  prompt itself pauses the activity. The second prompt cancels or outlives the first, and its success is dropped
  because the call has already returned (`authInProgress` is cleared). As of 47d0839 the option is false and
  `sensitiveTransaction` is false.
- `LockGate` set its pause time on every `paused` and never cleared it. After one stay of over 2 minutes in the
  background, every later `resumed` (including the one after the prompt closes) re-locked and opened the prompt
  again. As of 47d0839 the time is recorded only while unlocked and not prompting, and cleared on every resume.
- Also as of 47d0839: errors from the prompt keep the app locked with the Unlock button; a phone with no screen
  lock (`noCredentialsSet`) unlocks, as an unsupported device already did. `LockGate(now:)` takes a fake clock.
- Tests: `test/lock_gate_test.dart` drives a fake prompt with the inactive/hidden/paused/resumed changes Android
  sends around a BiometricPrompt, delayed successes, cancel, errors and the 2-minute rule. The re-lock test fails
  on the v1.0.5 logic.

## Review fixes to the lock and Categories (2026-11-06)

An independent review of `fix-lock-categories` (tkhangaonkar/budget_analyzer@c8746ae) asked for three fixes, made
in the commit that adds this note. Each has a test that failed before it:

- **Re-lock did not cover open pages (pre-existing since WP5).** `LockGate` was the `home` route, so after more
  than 2 minutes in the background a pushed page, bottom sheet or dialog stayed on top of the lock screen and
  stayed usable after Cancel. The gate now wraps the Navigator in `MaterialApp.builder`. When locked, the
  Navigator stays in the tree but is `Offstage`, excluded from focus and tickers, and the lock screen sits on top
  in its own `Overlay`; unlocking shows the same page, sheet or dialog again. `BudgetApp(authenticate:, now:)`
  passes a fake prompt and clock. Tests: `test/lock_gate_test.dart` (pushed page, sheet, dialog).
- **Deleting a category into Uncategorized** rewrote its payee rules and note tags to `uncat`, pinning future
  payments there. They are now dropped, like the budget. Test: `test/categories_test.dart`.
- **Double tap on Add category** added two categories. The editor's save has a busy guard, and the delete
  sheet's button comes back (with a snack bar) if deleting throws. Test: `test/categories_test.dart`.

Related: [grey-screen-in-release.md](grey-screen-in-release.md), [design-system.md](design-system.md),
[decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md).
