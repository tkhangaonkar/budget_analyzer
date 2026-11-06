# Grey screen in a release build

Source: owner conversation, 2026-11-05.

- Pattern (recorded 2026-11-05): in a Flutter release build, an uncaught build error shows as a grey screen
  instead of a red error. A grey screen means a widget threw during build.
- On 2026-11-05 the dashboard went grey because fl_chart reports `touchedSectionIndex` -1 for touches in the
  donut hole, and the code used it as a list index.
- Fixed in tkhangaonkar/budget_analyzer@4013196 (released as v1.0.4) with an index guard and a visible `ErrorWidget`, so errors
  show text instead of grey.
- Lessons (2026-11-05):
  - Guard every index that comes from a chart callback.
  - Widget tests cannot reproduce held touches; call the `touchCallback` directly instead
    (see `test/pie_tap_test.dart` as of tkhangaonkar/budget_analyzer@4013196).
- On 2026-11-05, docs/PLAN.md proposed a `safeIndex` lint check for chart callbacks; see
  [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md).
- On 2026-11-05 `safeIndex` landed in `lib/ui/theme.dart` and `test/standards_test.dart` began checking chart
  callbacks for direct indexing (tkhangaonkar/budget_analyzer@246a7cf); see [design-system.md](design-system.md).
- Related: [release-and-signing.md](release-and-signing.md).
