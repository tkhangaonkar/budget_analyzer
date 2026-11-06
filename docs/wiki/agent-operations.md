# Agent operations

Source: owner conversation and chief-of-staff session, 2026-11-05 to 2026-11-06.

How the chief-of-staff session runs subagents for the work packages in [docs/PLAN.md](../PLAN.md).

## Concurrency limit

- On 2026-11-06 running 4 subagents in parallel hit the owner's 5-hour usage limit; work paused about 6 hours
  and then resumed.
- Policy from 2026-11-06: at most 2 concurrent subagents.

## Review process

- Every lane (work package branch) is reviewed by an independent reviewer subagent before it merges into
  `ui-redesign`; examples are the WP8/WP9 review fixes tkhangaonkar/budget_analyzer@e5530cd and
  tkhangaonkar/budget_analyzer@a0ae303, and the WP10 review fixes tkhangaonkar/budget_analyzer@f3cd273.
- A fix round takes only the findings the reviewer marks as required; optional nits wait for a separate change.
  The reason (on 2026-11-05 a fix round that bundled optional nits regressed voice phrasings, fixed in
  tkhangaonkar/budget_analyzer@d4a43e1) and the data-loss bug an independent reviewer caught in lane A are in
  [parser-regressions.md](parser-regressions.md).

## Worktrees

- Since 2026-11-05 each subagent works in its own git worktree under `/home/user/wt/<name>`, created by hand;
  see [cloud-environment.md](cloud-environment.md).

Related: [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md),
[tooling-gate.md](tooling-gate.md).
