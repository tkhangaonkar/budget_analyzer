# Tooling gate (WP1)

Source: [docs/PLAN.md](../PLAN.md) section C and work package 1 (tkhangaonkar/budget_analyzer@8a3396a);
implementation in tkhangaonkar/budget_analyzer@9fb1e34 on branch `ui-redesign` (2026-11-05).

- On 2026-11-05 WP1 landed in tkhangaonkar/budget_analyzer@9fb1e34. As of that commit:
  - `tool/check.sh` is the single gate. It runs `dart format --set-exit-if-changed lib test tool`,
    `flutter analyze --fatal-infos`, then `flutter test`, and stops at the first failure. Agents run it before
    committing; both workflows run it.
  - `analysis_options.yaml` sets the formatter page width to 120, turns on `strict-casts`, `strict-inference`
    and `strict-raw-types`, and enables `unawaited_futures`, `avoid_dynamic_calls`, `cancel_subscriptions`,
    `close_sinks`, `prefer_final_locals`, `always_declare_return_types`, `avoid_print`,
    `use_build_context_synchronously` (as an error) and `prefer_const_constructors`.
  - `unnecessary_await_in_return`, listed in PLAN.md C1, was left out: the analyzer in Dart 3.13.7
    (Flutter 3.47.9) reports it as deprecated.
  - `.github/workflows/pr-check.yml` runs on `pull_request` and `workflow_dispatch` with read-only permissions,
    cancel-in-progress concurrency and the same Java 17 / Flutter 3.47.9 pins as `build-apk.yml`. It runs
    `tool/check.sh`, builds a debug APK and uploads it plus any `test/failures/` goldens as artifacts. It uses
    no secrets and publishes no release.
  - `.github/workflows/build-apk.yml` still publishes a release on push to `main`, but ignores pushes that only
    touch `docs/**` or `**.md`, and runs `tool/check.sh` in place of separate analyze and test steps.
  - [CODING_STANDARDS.md](../../CODING_STANDARDS.md) lists the rules (tokens only, guarded indices,
    `context.mounted`, tests for persistence/parser/categorizer changes, one feature per PR, never `main`).
- The standards test (`test/standards_test.dart`, PLAN.md C3) is not part of WP1; PLAN.md schedules it in WP6,
  starting with an allow-list of existing files. As of tkhangaonkar/budget_analyzer@9fb1e34 it does not exist.
- Related: [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md),
  [release-and-signing.md](release-and-signing.md), [owner-preferences.md](owner-preferences.md).
