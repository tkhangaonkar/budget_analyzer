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

## Explicit state machines for the UI flows (2026-11-13)

On 2026-11-13 the UI items of the [state machine audit](state-machine-audit-2026-11-13.md) were fixed on branch
`fix107-b` in tkhangaonkar/budget_analyzer@2a9b843. Each implicit state machine became an explicit type with one transition point; every item has
a test in `test/state_machines_test.dart` that failed before the fix (compile errors count for the ones that need
the new types).

- **#4 Add/edit save** (`txn_edit_screen.dart`): `EditPhase` editing → saving → done, changed only in `_go`. Save
  is disabled and reads "Saving…" while saving; a failed save goes back to editing with a snack bar. The screen
  pops the saved `Txn`, so the voice Edit links the payment it created instead of the newest manual id.
- **#5 Voice drafts** (`voice_screen.dart`): one identity map of sealed `DraftState` (pending, saving,
  saved(Txn), discarded), changed only in `_setDraft`. Discard/Edit/Save are disabled while saving (the edit
  screen being open counts as saving); Undo deletes exactly the linked payment.
- **#6 Voice mic**: `MicState` (uninitialised, initialising, unavailable, ready, listening, stopping) changed only
  in `_setMic`; taps while initialising/stopping are ignored, `mounted` is checked after every await, and a Stop
  without a "done" status returns to ready after `VoiceScreen.stopTimeout` (3 s). A `SpeechInput` seam lets tests
  pass a fake recogniser.
- **#7 App lock** (`main.dart`): sealed `AppLockState` (loading, off, locked(due|open|idle), unlocked,
  background(since)) with a pure `next(LockEvent)`. Turning App lock on while using the app, by the switch or by
  restoring a backup with `lock: true`, keeps the session unlocked; it locks on the next start or after more than
  2 minutes in the background. (Named `AppLockState` because Flutter already has a `LockState`.) `LockBackGuard`,
  created by `BudgetApp` before `MaterialApp` so the binding asks it first, ignores system Back and the predictive
  back gesture while locked (backlog: Back closed the page under the lock screen). All `lock_gate_test.dart`
  tests still pass.
- **#8 Import** (`import_flow.dart`): `ImportPhase`; a second Import tap while one runs is ignored; picker
  exceptions show "Could not open the file"; every dialog and sheet uses the root navigator captured at the start,
  the "Reading statement…" route is removed by reference, and a successful parse is always imported and
  summarised even if the starting screen went away. `readStatementPdf` is a test seam.
- **#10 Month** (`common.dart`): `MonthChoice` = `FollowLatest` | `PickedMonth`; picking the newest month means
  follow again. A picked month without data shows the nearest month (the newer on a tie) and the pick is kept.
- **#11 Payments filters** (`transactions_screen.dart`): sealed `CategoryFilter` (all, needs category, one
  category), so the two can no longer combine; a filter on a deleted category, or a hidden one with no payments,
  falls back to All.
- **Small**: the Dashboard donut selection is keyed to month and account (#14); the category editor's busy flag is
  in `setState` (Save visibly disabled) and errors are shown; the budget sheet pops a sealed `BudgetSheetResult`
  (cancelled/removed/set) instead of -1.

Correction (2026-11-13, review): that commit's note said the screens were rendered at 360x640 and 412x915, text
scale 1.5, dark and light. The render did not scroll the add/edit screen, so it missed that its detail rows threw
"Trailing widget consumes the entire tile width" at 1.5x, and that the voice draft row overflowed by 18 px at
360 / 1.5x. Both were older than the branch.

### Review fixes (2026-11-13)

An independent review of `fix107-b` asked for three changes, made in the commit that adds this section; each has a
test in `test/state_machines_test.dart` that failed before it:

- **Voice: spoken words dropped after Stop.** The Android plugin sends `notListening`/`done` before the final
  result, so the mic was already ready and the result was ignored. Each listen now has a session number; its
  final words are handled once whatever the mic state, and results of an older session are ignored. Tests cover
  Stop → notListening → done → final and final → notListening.
- **Add/edit: Back during a save** let the save's pop close the screen below (the shell, or the voice screen).
  Back is blocked (`PopScope`) while saving, and the save pops only if its route is still current. Tests from the
  shell and from Voice → Edit.
- **Large text.** The edit screen's detail rows are a badge plus a `Wrap` of title and value (the value moves
  below the title when it does not fit), and its dropdowns are as wide as their longest item but never wider than
  the row, with an ellipsis. The voice draft card shrinks the amount to fit and moves Save to its own line when
  needed; the Save width grows with the text scale. Tests at 360x640 and 412x915 with text scale 1.0, 1.5 and 2.0
  scroll the whole edit screen and save a voice draft. Rendered afterwards (edit screen scrolled to the end with
  "Saving…", voice cards) at both sizes, 1.5x and 2.0x, dark and light, and looked at.

Related: [grey-screen-in-release.md](grey-screen-in-release.md), [design-system.md](design-system.md),
[decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md).
