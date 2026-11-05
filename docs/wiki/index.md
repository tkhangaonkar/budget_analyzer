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

## User preferences

- [owner-preferences.md](owner-preferences.md): who the owner is, which apps they use, privacy rules, branch/PR rule and how to report.

## Subsystems

- [sbi-statements.md](sbi-statements.md): SBI (YONO) statement quirks and the 2026-11-03 template-independent parser rewrite.
- [pop-upi-statements.md](pop-upi-statements.md): POP UPI statement format and merging app notes with bank payments.
- [persistence-and-backups.md](persistence-and-backups.md): data file and backup format; 2026-11-05 WP2 decisions (all-or-nothing restore, corrupt file kept aside, serialised saves, `.bak`).
- [categorizer-and-merge.md](categorizer-and-merge.md): 2026-11-05 WP3 categorizer rules (rule kind vs direction, whole-word keywords, charges, note prefixes) and bank/app merge scoring.

## Recurring problems

- [grey-screen-in-release.md](grey-screen-in-release.md): a grey screen in a release build means a build error; the 2026-11-05 donut-hole case and the lesson.

## Operations

- [release-and-signing.md](release-and-signing.md): how release APKs are built, versioned and signed.
- [cloud-environment.md](cloud-environment.md): the "budget_analyzer" cloud environment and why APKs only come from CI.
- [weekly-check-up.md](weekly-check-up.md): the Monday scheduled check-up task and what it does.
- [tooling-gate.md](tooling-gate.md): 2026-11-05 WP1 tooling gate: `tool/check.sh`, lints, PR check workflow, `build-apk.yml` paths-ignore.
