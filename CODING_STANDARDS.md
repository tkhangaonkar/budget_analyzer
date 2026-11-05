# Coding standards

These rules apply to every change, by people or agents. Background: [docs/PLAN.md](docs/PLAN.md), section C.

- **Colours and sizes come only from theme tokens.** New shared widgets go in `lib/ui/theme.dart`, which is the
  only file allowed raw colours (`Color(0x…)`, `Colors.*`) or font weights.
- **Guard every index** that comes from a chart, a list or `firstWhere`: use `safeIndex` or `firstOrNull`.
- **Never use `!` on maps decoded from JSON.** Check for missing or wrongly typed values.
- **Persistence changes need a load/save round-trip test.**
- **After every async gap, `await` and check `context.mounted`** before using a `BuildContext`.
  `use_build_context_synchronously` is an error in `analysis_options.yaml`.
- **Parser and categorizer changes need a fixture or table test.**
- **Run `tool/check.sh` before committing.** It runs `dart format --set-exit-if-changed`, `flutter analyze --fatal-infos`
  and `flutter test`. CI (`.github/workflows/pr-check.yml`) runs the same script on every pull request.
- **One feature per PR, and never commit to `main`.** Every push to `main` publishes a release APK.
