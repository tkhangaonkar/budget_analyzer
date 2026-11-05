# Recurring problem: parser fixes regress other phrasings

Source: WP4 reviews on branch `wp-lane-b`, 2026-11-05 (coordinator messages relaying two independent reviews).

- The statement parser (`lib/parser/`) and the voice parser (`lib/logic/voice_parser.dart`) are rule-based:
  regular expressions and heuristics. A rule added for one phrasing often changes how another is read.
- On 2026-11-05 this happened twice in WP4:
  - tkhangaonkar/budget_analyzer@1f6924d read UPI narrations from the right to fix `M/S` payees, which shifted
    fields for narrations with extra segments after an UPPER-case note (`RAVI/SBIN/ravi.k/RENT/OCT1/x`).
    tkhangaonkar/budget_analyzer@8e0ed43 narrowed "got" to a few income words and lost "i got paid 5000".
    Both were fixed in tkhangaonkar/budget_analyzer@4c1f71c.
  - tkhangaonkar/budget_analyzer@4c1f71c split "tea 20 coffee 30" into two payments, which also split "flat 302
    maintenance 2500"; its wider "got" rule reached across "and" ("got a haircut and paid 200" became income);
    and a "completed" word in a note overrode a FAILED status cell. All were fixed in
    tkhangaonkar/budget_analyzer@d4a43e1.
- The remedy, from tkhangaonkar/budget_analyzer@d4a43e1: table-driven corpora, `test/voice_corpus_test.dart`
  (54 sentences) and `test/parser_corpus_test.dart` (12 narrations, 6 synthetic row sets), holding every case
  any test or review has used. [CODING_STANDARDS.md](../../CODING_STANDARDS.md) requires every parser or voice
  change to add its cases there and keep all existing rows passing.
- Related: [voice-input.md](voice-input.md), [sbi-statements.md](sbi-statements.md),
  [pop-upi-statements.md](pop-upi-statements.md).
