# POP UPI statements

Source: owner conversation, 2026-11-04, unless noted.

- On 2026-11-04 it was established that POP UPI statements carry full remarks (e.g. "coffee"), payer and payee
  VPA columns, and a Status column that includes failed rows.
- As of tkhangaonkar/budget_analyzer@08b6c4b, payments seen in both the bank statement and the UPI app statement are merged: amounts come
  from the bank, the note comes from the app. This works around SBI's 4-character notes; see
  [sbi-statements.md](sbi-statements.md).
- On 2026-11-05 WP4 ([docs/PLAN.md](../PLAN.md) A1-10, A1-16) changed how app-style exports are read in
  tkhangaonkar/budget_analyzer@1f6924d on branch `wp-lane-b` (not yet merged). As of that commit:
  - With a single Amount column and no sign, type or balance column, the direction comes from any other text in
    the row (e.g. a "Mode" column with "UPI CR"). Rows still without a direction count as spent and the import
    shows a warning. Before it, money received was silently counted as spending.
  - Without a table header, a row counts as failed only when "failed"/"pending"/… stands alone in its cell or
    follows "Status". Before it, a note such as "pending rent" dropped the payment. POP's own Status column is
    read by the table strategy and was not affected.
  - As of tkhangaonkar/budget_analyzer@4c1f71c (after a 2026-11-05 review), a line holding only "pending" (a
    wrapped note) counts as a status only when it sits right of the amount, and a row that also says SUCCESS is
    never failed.
  - As of tkhangaonkar/budget_analyzer@d4a43e1 (after a second 2026-11-05 review), a FAILED/PENDING cell right of
    the amount always wins over "completed"/"success" elsewhere in the row ("Paid to ABC course completed ₹20.00
    FAILED" is skipped). These rows are in `test/parser_corpus_test.dart`; see
    [parser-regressions.md](parser-regressions.md).
- On 2026-11-05, tkhangaonkar/budget_analyzer@59ab6b7 stopped generic shop words ("store", "pvt", ...) from
  counting as a shared payee name in the merge score; see [categorizer-and-merge.md](categorizer-and-merge.md).
- On 2026-11-06 the owner reported that importing a real POP UPI statement in v1.0.5 said "No transactions found".
  That export (Skia/PDF) maps the "/" glyph of its dates to U+0000 in the font's ToUnicode CMap, and the ":" of
  times to U+2236 (RATIO), so dates read as `05?11?2026` and no row had a date. Its rows are single lines (date,
  time, payer VPA, payee VPA, name, ₹ amount, type, status, remarks) with names and VPAs cut with "…".
  As of tkhangaonkar/budget_analyzer@71f9f22 (branch `fix-import-balance`), `parseDate` accepts one odd
  separator character (not a letter, digit, space, ":", U+2236, ",", "+", "@" or "₹"; both separators the same;
  four-digit year), times accept U+2236, and the owner's statement imports all its rows. The "Date Range" line
  sits above the table header and is not read as a row. Synthetic fixture: `test/fixtures/pop_upi_nul_sep.pdf`
  from `tool/fixtures/make_pop_odd_separator.py` (fake names and VPAs); tests in
  `test/pop_odd_separator_test.dart`, including a local-only test against the owner's file that is skipped
  where the file is absent. The owner's PDF is never committed. See [parser-regressions.md](parser-regressions.md).
- Related: [owner-preferences.md](owner-preferences.md) (POP is the owner's default UPI app).
- On 2026-11-14 a receipt reader for POP's share-a-receipt screen was added (`lib/logic/receipt_parser.dart`).
  Its layouts (amount under "Payment successful", "Paid to" then name then VPA, "UPI Ref No" with 12 digits) are
  commonly seen UPI receipt layouts, NOT a confirmed POP format: no real receipt has been seen. See
  [capture-without-pdf.md](capture-without-pdf.md).
