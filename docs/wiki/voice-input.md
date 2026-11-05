# Voice input

Source: [docs/PLAN.md](../PLAN.md) A1-12 to A1-14 and A3, unless noted.

- As of tkhangaonkar/budget_analyzer@08b6c4b, `lib/logic/voice_parser.dart` (`parseSpoken`) turns a sentence
  such as "spent 250 on groceries at DMart yesterday" into one or more drafts (amount, direction, payee, note,
  date, category). The voice screen shows the drafts before saving.
- PLAN.md (tkhangaonkar/budget_analyzer@8a3396a) recorded three verified bugs: the first number was taken as the
  amount ("bought 2 shirts for 1500" gave ₹2), "got"/"get" always meant income ("got vegetables 200" was +₹200),
  and "on 3 movie tickets" was read as the 3rd, while "on 30th" in early March became 2 March.
- On 2026-11-05 WP4 fixed them in tkhangaonkar/budget_analyzer@8e0ed43 on branch `wp-lane-b` (not yet merged).
  As of that commit:
  - The amount is a number with a currency word (₹, rs, rupees, bucks), else one after "for"/"paid"/"spent"/…,
    else the last number. A number followed by a noun ("2 shirts") is a count and is used only when nothing else
    is left. A piece holding only a count is not split off as its own payment.
  - "one fifty" reads as 150 and "twelve fifty" as 1250.
  - "got"/"get" mean income only when followed within a few words by from, salary, back or refund.
  - "on N" is a date only with an ordinal ("on 3rd") or a month word. The day is checked against the month: "on
    30th" in early March is 30 January, and "30th feb" is not a date.
  - Tests: `test/voice_test.dart`, groups A1-12, A1-13 and A1-14.
- A review on 2026-11-05 found that the "got"/"get" rule above was too narrow ("i got paid 5000" and "got 500
  interest" became spending). As of tkhangaonkar/budget_analyzer@4c1f71c, "got"/"get" also mean income before
  paid, bonus, interest, reimbursed, cashback, dividend, credited, returned, stipend or pension. The same commit
  split "tea 20 coffee 30" (no "and") into one entry per pair.
- A second review on 2026-11-05 found that the pair splitting broke numbered names ("flat 302 maintenance 2500"
  became two payments) and that the got/get rule reached across clauses ("got a haircut and paid 200" became
  income). In tkhangaonkar/budget_analyzer@d4a43e1 the pair splitting was removed ("tea 20 coffee 30" is one
  entry again), the got/get rule stops at "and"/"then"/"also"/"plus" and at a comma outside a number, and a
  month word after a number no longer makes it a count.
- As of tkhangaonkar/budget_analyzer@d4a43e1, every sentence used by the tests and the reviews is in
  `test/voice_corpus_test.dart` (54 rows); see [parser-regressions.md](parser-regressions.md).
- The double-tap Save bug on the voice screen (PLAN.md A1-18) is UI work in WP5, not part of the parser.
- Related: [sbi-statements.md](sbi-statements.md), [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md).
