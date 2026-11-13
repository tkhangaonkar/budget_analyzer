# Categorizer and bank/app merge rules

Source: [docs/PLAN.md](../PLAN.md) A1 items 3, 7, 8, 15, 17 and work package 3 (tkhangaonkar/budget_analyzer@8a3396a);
implementation in tkhangaonkar/budget_analyzer@59ab6b7 on branch `wp-lane-a` (2026-11-05).

## Decisions (2026-11-05, WP3)

- **A remembered payee kind must fit the direction.** As of tkhangaonkar/budget_analyzer@59ab6b7, a payee rule's
  kind applies only if it fits: debits are expense or transfer, credits are income, refund or transfer. A rule
  learnt as "refund" (a friend paying back) no longer turns later payments to that friend into refunds
  (PLAN A1-3). See `_kindFor` in `lib/logic/categorizer.dart`.
- **Short merchant keywords are whole words.** As of tkhangaonkar/budget_analyzer@59ab6b7, keywords of 4 letters
  or fewer (`vi`, `lic`, `tea`, `kfc`, `jio`, ...) must not touch other letters or digits; longer ones may still
  sit inside a VPA (e.g. `paytm-swiggyinstamart@paytm`). This stops "Ravi" going to Bills, "Public" to
  Investments and "Steam" to Food (PLAN A1-8).
- **Brand exceptions (review fix, 2026-11-05).** Whole-word matching in tkhangaonkar/budget_analyzer@59ab6b7 left
  `myjio@sbi`, `uberindia@axis`, "Chaipoint" and "PVRINOX" uncategorised. As of
  tkhangaonkar/budget_analyzer@c9c3e9c, `jio`, `pvr` and `inox` match anywhere, `uber` and `ola` match at the
  start of a word (not inside "tubers" or "Kolar"), and `chaipoint`/`chaayos` are keywords (`chai` stays a whole
  word so "Chaitanya" is not Food).
- **Bank charge words.** As of tkhangaonkar/budget_analyzer@59ab6b7 the charges pattern is
  `(?<!RE)CHARGE|CHRG|\bFEES?\b|GST|SMS ALERT|\bAMC\b|PENAL`, so "AIRTEL RECHARGE" and "CAFE COFFEE DAY" are not
  Bank Charges (PLAN A1-7).
- **Note prefix fallback needs 4+ letters.** As of tkhangaonkar/budget_analyzer@59ab6b7, the "tag is a prefix of
  the note, or the note of the tag" fallback needs 4+ letters on the matching side. Three-letter tags (`pet`,
  `sal`, `veg`) still match exactly. "pet food" and "sales" no longer go to Fuel and Salary (PLAN A1-15).
- **Merge ignores generic name words.** As of tkhangaonkar/budget_analyzer@59ab6b7, the bank/app merge score
  (`_findMatch` in `lib/data/app_state.dart`) ignores words such as store, pvt, ltd, general, traders, mart,
  kirana, shri/sri when looking for a shared payee name, so two same-amount, same-day payments to different
  shops stay separate (PLAN A1-17). The existing fixture merges (12 POP/SBI pairs in `test/templates_test.dart`)
  are unchanged.
- Tests: `test/categorizer_test.dart` at tkhangaonkar/budget_analyzer@59ab6b7.

## 2026-11-13: what a payment pins, and one (direction, kind) rule (v1.0.7, branch `fix107-a`)

- As of tkhangaonkar/budget_analyzer@573e278, `Txn.manual` is replaced by `TxnPin` (none, kind, categoryAndKind). `_autoClassify` is the one place
  automatic categorisation writes to a payment: categoryAndKind is left alone, kind keeps its kind and takes the
  rule's category. `addManual` with only a kind (e.g. own transfer) pins the kind, so it survives `_reclassify`;
  `setKind` pins only the kind; "Auto-categorize" (`resetTxn`) clears the pin.
- `kindFits`/`fitKind` in `lib/models/models.dart` hold the rule: debits are expense or transfer, credits income,
  refund or transfer. The `Txn.isDebit` and `Txn.kind` setters and the constructor apply it, and the categorizer's
  `_kindFor` uses it, so no path can store a debit refund.
- `updateTxn` compares the trimmed payee and note (no spurious `edited`) and keeps `seenIn` equal to the account
  when a typed payment moves account.
- A statement row with both a debit and a credit is imported as two payments (ids differ by D/C) and the import
  summary says so; before, the credit was dropped silently.
- Review fix, 2026-11-13: v1.0.6 saved a hand-typed own transfer as `src: manual, kind: transfer, manual: false`
  (the old bug). Such a payment now loads as `TxnPin.kind`, so a later tag or rule change does not turn it into an
  expense. Other kinds are not migrated (a hand-picked kind cannot be told from a rule's without the rules).
  `visibleTxns` reads the derived account filter once instead of once per payment (5000 payments, 50 calls: about
  5 s before, well under 0.5 s after; guard test in `test/state_machines_test.dart`).

Related: [pop-upi-statements.md](pop-upi-statements.md), [sbi-statements.md](sbi-statements.md),
[persistence-and-backups.md](persistence-and-backups.md).
