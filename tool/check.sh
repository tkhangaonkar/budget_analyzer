#!/usr/bin/env bash
# The single quality gate (docs/PLAN.md section C2). Agents run it before committing; CI runs it on every PR.
# Steps: format check, analyzer with infos treated as failures, then all tests.
set -euo pipefail
cd "$(dirname "$0")/.."

# A fresh checkout/worktree has no .dart_tool yet: without it `dart format` ignores the 120-column
# page width in analysis_options.yaml and rewraps the whole codebase at 80 columns.
if [ ! -f .dart_tool/package_config.json ]; then
  echo "== flutter pub get (first run in this checkout) =="
  flutter pub get
fi

echo "== dart format =="
dart format --set-exit-if-changed lib test tool

echo "== flutter analyze =="
flutter analyze --fatal-infos

echo "== flutter test =="
flutter test

echo "check.sh: all checks passed"
