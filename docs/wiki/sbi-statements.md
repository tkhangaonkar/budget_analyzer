# SBI (YONO) statements

Source: owner conversation, 2026-11-03, unless noted.

- On 2026-11-03 it was established that SBI statements keep only the first 4 characters of the UPI note
  (e.g. "coff", "juic", "lunc") and truncate the payee VPA to about 10 characters.
- On 2026-11-03 the owner's YONO PDF failed with "No transactions found" on v1.0.2. Agents never saw the real
  PDF, only screenshots.
- In response, the parser was rewritten to be template-independent in tkhangaonkar/budget_analyzer@08b6c4b (released as v1.0.3).
- As of tkhangaonkar/budget_analyzer@08b6c4b, the fixtures in `test/fixtures` are synthetic, not real statements.
- The short SBI notes are why bank rows are merged with UPI app rows; see [pop-upi-statements.md](pop-upi-statements.md).
- Related: [owner-preferences.md](owner-preferences.md), [release-and-signing.md](release-and-signing.md).
