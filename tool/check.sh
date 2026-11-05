#!/usr/bin/env bash
# The single quality gate (docs/PLAN.md section C2). Agents run it before committing; CI runs it on every PR.
# Steps: format check, analyzer with infos treated as failures, then all tests.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== dart format =="
dart format --set-exit-if-changed lib test tool

echo "== flutter analyze =="
flutter analyze --fatal-infos

echo "== flutter test =="
flutter test

echo "check.sh: all checks passed"
