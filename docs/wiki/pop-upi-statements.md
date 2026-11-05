# POP UPI statements

Source: owner conversation, 2026-11-04, unless noted.

- On 2026-11-04 it was established that POP UPI statements carry full remarks (e.g. "coffee"), payer and payee
  VPA columns, and a Status column that includes failed rows.
- As of tkhangaonkar/budget_analyzer@08b6c4b, payments seen in both the bank statement and the UPI app statement are merged: amounts come
  from the bank, the note comes from the app. This works around SBI's 4-character notes; see
  [sbi-statements.md](sbi-statements.md).
- On 2026-11-05, tkhangaonkar/budget_analyzer@59ab6b7 stopped generic shop words ("store", "pvt", ...) from
  counting as a shared payee name in the merge score; see [categorizer-and-merge.md](categorizer-and-merge.md).
- Related: [owner-preferences.md](owner-preferences.md) (POP is the owner's default UPI app).
