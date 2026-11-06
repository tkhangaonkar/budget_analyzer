# Decision: reliability pass and dark redesign

Source: owner conversation, 2026-11-05; plan in [docs/PLAN.md](../PLAN.md) at tkhangaonkar/budget_analyzer@8a3396a.

- On 2026-11-05 the owner asked for a reliability pass and a minimal dark "fintech" UI redesign, coordinated
  by a chief-of-staff session with subagents.
- The plan was written to docs/PLAN.md in tkhangaonkar/budget_analyzer@8a3396a (based on `main` at 4013196). Read it there for scope
  and "done when" criteria; this page only records the order.
- Work package order (each one PR):
  1. WP1 tooling gate: lints, `tool/check.sh`, PR check workflow. Merges first.
  2. WP2 to WP5 reliability: persistence, categorizer and merge, parser and voice, UI correctness.
  3. WP6 to WP11 UI: theme layer, then dashboard and screens, then docs refresh last.
- Status as of 2026-11-05: plan awaiting owner approval.
- On 2026-11-05 the owner approved the plan; WP1 landed in tkhangaonkar/budget_analyzer@9fb1e34 (branch `ui-redesign`). See [tooling-gate.md](tooling-gate.md).
- On 2026-11-05 lane C landed WP5 (tkhangaonkar/budget_analyzer@f54f475) and WP6 (tkhangaonkar/budget_analyzer@246a7cf)
  on branch `wp-lane-c`. See [ui-correctness-fixes.md](ui-correctness-fixes.md) and [design-system.md](design-system.md).
  The Dark/Light/System setting moved to WP10 because it needs `app_state.dart`.
- On 2026-11-05 WP4 (reviewed in 2 rounds) and WP5+WP6 (reviewed) merged into ui-redesign at tkhangaonkar/budget_analyzer@3d7a5a9.
- On 2026-11-05 WP2 (tkhangaonkar/budget_analyzer@1f6196b) and WP3 (tkhangaonkar/budget_analyzer@59ab6b7) were
  committed on branch `wp-lane-a` (lane A). See [persistence-and-backups.md](persistence-and-backups.md) and
  [categorizer-and-merge.md](categorizer-and-merge.md).
- On 2026-11-05 WP2+WP3 merged into ui-redesign at tkhangaonkar/budget_analyzer@60604ad; the follow-up
  tkhangaonkar/budget_analyzer@da99705 stopped bare "ola" from matching names such as "Olakkal Stores".
- On 2026-11-06 WP8 and WP9 (each independently reviewed, review fixes tkhangaonkar/budget_analyzer@e5530cd /
  tkhangaonkar/budget_analyzer@a0ae303) merged into ui-redesign at tkhangaonkar/budget_analyzer@01bdaae (WP8)
  and tkhangaonkar/budget_analyzer@bbaaa07 (WP9).
- On 2026-11-06 WP10 (independently reviewed, review fixes tkhangaonkar/budget_analyzer@f3cd273) landed on
  ui-redesign; as of tkhangaonkar/budget_analyzer@e107b9a WP8, WP9 and WP10 are all merged into ui-redesign.
- On 2026-11-06 WP11 (README and screenshots) started on branch `wp11` from tkhangaonkar/budget_analyzer@e107b9a;
  in progress. The screenshot set is rendered by `test/screenshots_test.dart` (`SHOTS=1`).
- On 2026-11-06 the final whole-PR review of WP11 asked for one polish round, done in
  tkhangaonkar/budget_analyzer@c4a9b48; see [design-system.md](design-system.md).
- On 2026-11-06 the owner reported 4 issues on v1.0.5; fixed on fix-import-balance and fix-lock-categories,
  each independently reviewed, and combined on fixes-v1.0.6. See [release-v1.0.6.md](release-v1.0.6.md).
- How lanes are run and reviewed: [agent-operations.md](agent-operations.md).
- Related: [grey-screen-in-release.md](grey-screen-in-release.md), [release-and-signing.md](release-and-signing.md),
  [sbi-statements.md](sbi-statements.md), [owner-preferences.md](owner-preferences.md).
