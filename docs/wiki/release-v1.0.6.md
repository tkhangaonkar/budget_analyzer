# Release v1.0.6 (owner-reported fixes)

- On 2026-11-06 the owner reported 4 issues on v1.0.5 (POP import fails, fingerprint double prompt, no category
  edit/delete, balance differs from bank); fixed on fix-import-balance and fix-lock-categories, each
  independently reviewed; combined on fixes-v1.0.6.
- Details: POP date separator in [pop-upi-statements.md](pop-upi-statements.md); app lock double prompt in
  [ui-correctness-fixes.md](ui-correctness-fixes.md); Account balance card and Categories page in
  [design-system.md](design-system.md); `catNames`/`hiddenCats` in
  [persistence-and-backups.md](persistence-and-backups.md).

## Backlog: deferred review nits (2026-11-06)

Raised in the 2026-11-06 reviews of fix-import-balance and fix-lock-categories and not fixed for v1.0.6:

- Warn when the owner turns on app lock on a phone with no screen lock set.
- Prevent duplicate category names.
- "Overspent in <Mon>" wraps to two lines at 360px width.
- `_oddSep` (POP date separator check) also accepts colon look-alikes.
- `ImportDebugScreen` and similar debug-only leftovers to tidy up.

Related: [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md),
[release-and-signing.md](release-and-signing.md).
