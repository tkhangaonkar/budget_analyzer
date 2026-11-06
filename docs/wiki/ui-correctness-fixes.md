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

Related: [grey-screen-in-release.md](grey-screen-in-release.md), [design-system.md](design-system.md),
[decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md).
