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
- Review-process lesson, recorded on 2026-11-05 (from the chief of staff): lane B's second fix round
  regressed other phrasings (the cases above, fixed in tkhangaonkar/budget_analyzer@d4a43e1) because optional nits were bundled into a
  required-fix round ("fix if small"). Policy: fix rounds on rule-based code (parser, voice, categorizer) take only
  required findings; optional nits wait for a separate change backed by the corpus tests. Independent reviewers
  caught a data-loss bug in lane A (`.bak` overwritten after a corrupt load, fixed in
  tkhangaonkar/budget_analyzer@1771a79): keep a separate reviewer for every lane.
- Lesson recorded on 2026-11-06 (separator glyphs): a PDF can draw an ordinary character with a glyph whose
  ToUnicode entry is another code point. The owner's POP UPI export gave U+0000 for the date "/" and U+2236 for the
  time ":", and v1.0.5 found no rows. Fixed in tkhangaonkar/budget_analyzer@71f9f22. When an import finds
  nothing, dump the code points of the date-column words first; the debug screen shows such characters as "?".
  Accept odd separators narrowly (same character twice, four-digit year, never ":", ",", "+", "@" or "₹") so
  times such as `12:05:26`, amounts and VPAs still do not read as dates. The `dates` table in
  `test/parser_corpus_test.dart` holds the accepted and rejected forms.
- Related: [voice-input.md](voice-input.md), [sbi-statements.md](sbi-statements.md),
  [pop-upi-statements.md](pop-upi-statements.md).
