# SBI (YONO) statements

Source: owner conversation, 2026-11-03, unless noted.

- On 2026-11-03 it was established that SBI statements keep only the first 4 characters of the UPI note
  (e.g. "coff", "juic", "lunc") and truncate the payee VPA to about 10 characters.
- On 2026-11-03 the owner's YONO PDF failed with "No transactions found" on v1.0.2. Agents never saw the real
  PDF, only screenshots.
- In response, the parser was rewritten to be template-independent in tkhangaonkar/budget_analyzer@08b6c4b (released as v1.0.3).
- As of tkhangaonkar/budget_analyzer@08b6c4b, the fixtures in `test/fixtures` are synthetic, not real statements.
- The short SBI notes are why bank rows are merged with UPI app rows; see [pop-upi-statements.md](pop-upi-statements.md).
- On 2026-11-05 WP4 ([docs/PLAN.md](../PLAN.md) A1-9, A1-11) changed the parser in
  tkhangaonkar/budget_analyzer@1f6924d on branch `wp-lane-b` (not yet merged). As of that commit:
  - UPI narrations are read from the right (`/<bank>/<vpa>/<note>`), so a payee containing "/"
    (`M/S SHARMA STORES`) keeps its bank code, VPA and note. Before it, the bank code (`YESB`) became the UPI id,
    so `payeeKey` was shared by every payee of that bank and "Remember" recategorised unrelated payees.
  - A review on 2026-11-05 found that the right-anchored reading shifted fields when extra segments follow an
    UPPER-case note (`RAVI/SBIN/ravi.k/RENT/OCT1/x`). As of tkhangaonkar/budget_analyzer@4c1f71c the bank code is
    the first bank-code-looking segment after the payee, moved right only while the next segment is also a bank
    code (`RAM/SITA/YESB`); `M/S SHARMA STORES` still reads correctly.
  - As of tkhangaonkar/budget_analyzer@d4a43e1 every narration used by the tests and reviews (the real SHUKRIYA,
    SANTHOSH, TEJAS, RAKESH and TAJ CAFE rows, M/S and extra-segment cases) is in `test/parser_corpus_test.dart`;
    see [parser-regressions.md](parser-regressions.md).
  - Statements read without a table header (the "lines" strategy) skip opening/closing balance, B/F and
    carried-forward lines and rows with no non-zero amount. Before it, an opening balance became a debit.
  - Newest-first statements whose rows all share one date are ordered by the running balance.
  - Tests: `test/parser_edge_test.dart`, built from synthetic positioned words, not PDFs.
- Related: [owner-preferences.md](owner-preferences.md), [release-and-signing.md](release-and-signing.md).

## SBI alert SMS (2026-11-14, synthetic, unverified)

Feature 3 of [capture-without-pdf.md](capture-without-pdf.md) reads SBI alert SMS. The formats below are from
commonly seen layouts, written from memory as synthetic test samples; no real SMS was seen by the agents.
- Sender ids look like `XX-SBIUPI`, `VM-SBIINB`, `AX-SBIINB-S`, `ATMSBI`, `SBIPSG` (optional two-letter operator
  prefix, optional one-letter suffix). Group companies (`SBICRD`, `SBILIFE`) match the rule too; their texts have
  no bank balance, so nothing is stored.
- Debit/credit alerts say "debited by" / "credited by" / "debit by TRANSFER of", an amount with `Rs`, `Rs.`, `INR`
  or none (UPI alerts), the masked account `A/c X1234` or `XXXXXX1234`, and often "Avl Bal Rs 12,345.67". Many UPI
  alerts have no balance. A 12-digit reference (UPI RRN) follows "Ref No"/"Refno".
- Redacted real samples (from `/home/user/private_fixtures/`, never committed) should replace or extend the synthetic
  rows in `test/sms_parser_test.dart` once the owner supplies them.
