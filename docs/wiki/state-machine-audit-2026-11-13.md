# Implicit state machine audit (2026-11-13)

Read-only audit of release v1.0.6 (tkhangaonkar/budget_analyzer@c994a8d), requested by the owner on 2026-11-13. Line numbers refer to that commit. The owner decided on 2026-11-13: fix these bugs first (release v1.0.7), new features after. Fix status is recorded in [release-v1.0.7](release-v1.0.7.md).

## Fix status

On 2026-11-13, items 1, 2, 3 and 6, the parser two-sided row and the onboarding "Import statement" weakness were
fixed in tkhangaonkar/budget_analyzer@573e278 (branch `fix107-a`): explicit `LoadOutcome`, `TxnPin` and a derived account filter. See
[persistence-and-backups.md](persistence-and-backups.md) and [categorizer-and-merge.md](categorizer-and-merge.md).

## Real bugs
1. **Account filter can get stuck** (fixed in tkhangaonkar/budget_analyzer@573e278) — `selectedAccount` (app_state.dart:144, 172-173) is reset only in `deleteAccount` (696-700); `clearAll` (834-838), `deleteTxn` of an account's last payment (691-694), `restoreBackup` (393-402) and `updateTxn` moving a manual payment (624) leave it pointing at an account with no payments; the picker hides when only one account remains (common.dart:60), so every screen stays empty with no way out.
2. **Load outcome / silent read-only** (fixed in tkhangaonkar/budget_analyzer@573e278) — states Loading, Ok, Recovered, StartedEmpty, ReadOnly (`_file == null` after `_moveAside` fails, 249-260), OpenFailed are encoded in `loaded`, `loadError` string, `recoveredFromBackup`, `_file`, `onboarded`. `save()` returns quietly when `_file == null` (362-365); `dismissLoadError` (807-811) hides the only sign, so later edits are silently lost. Dismissing in StartedEmpty/ReadOnly flips the app to WelcomeScreen (main.dart:285, `onboarded` false). Possible: outer catch after `_file` assigned says "will not be saved" while saves happen; failed saves are not surfaced (callers don't await). Missing-main + .bak shows "damaged".
3. **Transaction flags** (fixed in tkhangaonkar/budget_analyzer@573e278) — `addManual` sets `manual: category != null` (594) even with explicit `kind` → a manual "own transfer" reverts to expense on the next `_reclassify` (642-651). `updateTxn` changes `account` (624) but not `seenIn`. `changedBasics` compares untrimmed payee (616) → spurious `edited`. `(isDebit, kind)` validity is only by convention.
4. *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* **TxnEditScreen._save** (txn_edit_screen.dart:71-101) has no saving state → double tap adds two manual payments; voice `_edit` (voice_screen.dart:182-185) then links the newest id.
5. *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* **Voice drafts** — Discard/Edit enabled while saving (voice_screen.dart:358): discard mid-save leaves an un-undoable saved payment; edit mid-save creates a second payment and overwrites `m.saved[d]`.
6. **deleteCategory** (fixed in tkhangaonkar/budget_analyzer@573e278) mutates memory before `await save()` (app_state.dart:797) → on write failure the sheet says "Could not delete" but the category is gone; retry throws.

## Weaknesses (lower risk)
- *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* App lock (main.dart 81-173): `_unlocked == false` means both "never authenticated" and "locked"; enabling App lock locks immediately, off→on later doesn't; restore with lock:true locks.
- *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* Voice mic (voice_screen.dart 42-114): no Initialising state (double init), no `mounted` checks after `await initialize`, stop may leave "listening" forever.
- *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* Import flow (import_flow.dart): progress dialog can stay forever if the context unmounts during parsing (237); concurrent imports; picker exception uncaught (30).
- (Fixed in tkhangaonkar/budget_analyzer@573e278) Onboarding: "Import statement" sets `onboarded` before the picker, so cancelling counts as Skip.
- *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* Month selection (common.dart 120-129): "follow latest" collapses into "picked" on first build → stays on old month after importing a newer statement.
- *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* Payments filters (transactions_screen.dart): category + "needs category" combine to an always-empty list; filter on a deleted category.
- *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* Category editor `_busy` not in setState; budget sheet encodes cancel/remove/value in one double; `'__total'` shares the budgets map.
- Parser: (fixed in tkhangaonkar/budget_analyzer@573e278) `ParsedRow` with debit>0 and credit>0 drops the credit silently (app_state.dart 466-467); `SourceKind` inferred from `!hasBalance`.
- *(Fixed in tkhangaonkar/budget_analyzer@2a9b843.)* Dashboard donut `_touchedPie` survives month/account changes → names the wrong category.

On 2026-11-13 the UI items (#4, #5 and the app lock, voice mic, import, month, Payments filter, category editor,
budget sheet and donut weaknesses) were fixed in tkhangaonkar/budget_analyzer@2a9b843; see [ui-correctness-fixes.md](ui-correctness-fixes.md).
The category editor fix covers `_busy` and the budget sheet result; `'__total'` sharing the budgets map is not
changed (data layer).
