# Budget Analyzer wiki

## Rules for agents editing this wiki

- This file lists every page, with a relative link and a one-line summary, grouped by category.
- One topic per page. Link related pages to each other.
- The wiki is a historical record. Date every claim ("On 2026-11-05, the owner decided ...").
- Claims about code cite a commit with its repo, e.g. "As of tkhangaonkar/budget_analyzer@4013196, ...". Never write
  "currently", "now" or "is" about code without a date or commit.
- Do not copy sources in. Cite them: commit hashes, [docs/PLAN.md](../PLAN.md), [README.md](../../README.md),
  PR and release URLs.
- On 2026-11-05 the owner approved `docs/wiki/` as the wiki location (owner conversation, 2026-11-05).
  Wiki changes go through a branch and PR like any other change; see [owner-preferences.md](owner-preferences.md).

## Decisions

- [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md): 2026-11-05 decision to run a reliability pass and a dark "fintech" redesign; work package order from docs/PLAN.md.
- [release-v1.0.6.md](release-v1.0.6.md): 2026-11-06 the owner's 4 reported v1.0.5 issues, the two fix branches combined on fixes-v1.0.6, and a backlog of deferred review nits.
- [release-v1.0.7.md](release-v1.0.7.md): 2026-11-13 the owner asked to fix the audit bugs before new features; what v1.0.7 fixed, what the reviews caught, and the deferred backlog (FLAG_SECURE first); automatic-backup backlog.

## User preferences

- [owner-preferences.md](owner-preferences.md): who the owner is, which apps they use, privacy rules, branch/PR rule and how to report.

## Subsystems

- [design-system.md](design-system.md): 2026-11-05 WP6 theme tokens (`AppTokens`), shared glass widgets, standards rules and allow-list; 2026-11-05 WP7 shell, pill nav, Dashboard and welcome screen; 2026-11-05 WP8 Payments, sheet and add/edit; WP9 Budgets and Insights; 2026-11-05 WP10 voice, More, import flow, add menu; 2026-11-06 Account balance card; 2026-11-06 Categories page.
- [ui-correctness-fixes.md](ui-correctness-fixes.md): 2026-11-05 WP5 fixes (lock prompt loop, Add → Import → Categorize, voice double save, chart index, weekend insight, search case); 2026-11-06 app lock prompt shown twice; 2026-11-13 explicit state machines for save, voice, mic, lock, import, month and filters.
- [sbi-statements.md](sbi-statements.md): SBI (YONO) statement quirks, the 2026-11-03 template-independent parser rewrite and 2026-11-05 WP4 parser fixes.
- [pop-upi-statements.md](pop-upi-statements.md): POP UPI statement format and merging app notes with bank payments; 2026-11-06 U+0000 date separator fix.
- [voice-input.md](voice-input.md): how spoken/typed entries become transactions; 2026-11-05 WP4 fixes (amount vs count, "got", dates).
- [persistence-and-backups.md](persistence-and-backups.md): data file and backup format; 2026-11-05 WP2 decisions (all-or-nothing restore, corrupt file kept aside, serialised saves, `.bak`); 2026-11-05 WP10 `theme` setting; 2026-11-06 category overrides (`catNames`, `hiddenCats`).; 2026-11-13 explicit `LoadOutcome`, save-failure banner, `pin` field; 2026-11-13 automatic backups to a SAF folder (`BackupState`, saf_util/saf_stream).
- [categorizer-and-merge.md](categorizer-and-merge.md): 2026-11-05 WP3 categorizer rules (rule kind vs direction, whole-word keywords, charges, note prefixes) and bank/app merge scoring.; 2026-11-13 `TxnPin` and the one (direction, kind) rule.

## Recurring problems

- [parser-regressions.md](parser-regressions.md): fixes to the rule-based statement and voice parsers regress other phrasings; 2026-11-05 WP4 cases, the corpus tests that catch them, and the review-process policy (required fixes only per round, one reviewer per lane); 2026-11-06 separator-glyph lesson.
- [grey-screen-in-release.md](grey-screen-in-release.md): a grey screen in a release build means a build error; the 2026-11-05 donut-hole case and the lesson.

## Operations

- [release-and-signing.md](release-and-signing.md): how release APKs are built, versioned and signed.
- [cloud-environment.md](cloud-environment.md): the "budget_analyzer" cloud environment, why APKs only come from CI, and the 2026-11-05 manual worktrees.
- [agent-operations.md](agent-operations.md): 2026-11-06 usage-limit pause and the at-most-2-subagents policy; 2026-11-13 credit budget; how every lane is reviewed and what a fix round takes; manual worktrees.
- [weekly-check-up.md](weekly-check-up.md): the Monday scheduled check-up task and what it does.
- [tooling-gate.md](tooling-gate.md): 2026-11-05 WP1 tooling gate: `tool/check.sh`, lints, PR check workflow, `build-apk.yml` paths-ignore.
- [graphify](graphify.md) — graphify code map: what was installed, why it is safe, how to use it (2026-11-13)
- [state-machine-audit-2026-11-13](state-machine-audit-2026-11-13.md) — implicit state machines in v1.0.6: real bugs and weaknesses, with file:line (2026-11-13)
- [capture-without-pdf.md](capture-without-pdf.md): 2026-11-14 owner request for POP notification nudge, POP receipt share, SBI SMS missing-money; order, privacy rules, progress log.
