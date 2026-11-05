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
- On 2026-11-05 WP2 (tkhangaonkar/budget_analyzer@1f6196b) and WP3 (tkhangaonkar/budget_analyzer@59ab6b7) were
  committed on branch `wp-lane-a` (lane A). See [persistence-and-backups.md](persistence-and-backups.md) and
  [categorizer-and-merge.md](categorizer-and-merge.md).
- Related: [grey-screen-in-release.md](grey-screen-in-release.md), [release-and-signing.md](release-and-signing.md),
  [sbi-statements.md](sbi-statements.md), [owner-preferences.md](owner-preferences.md).
