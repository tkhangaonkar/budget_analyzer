# Budget Analyzer

Flutter Android expense tracker for one owner (SBI + POP UPI, India). All data stays on the phone; the app has no internet permission.

- Project memory: `docs/wiki/index.md` (dated decisions, lessons, backlog). Read it before planning; add dated notes citing commits.
- Rules for code: `CODING_STANDARDS.md`. Run `tool/check.sh` (format + analyze + all tests) before every commit.
- Never push to `main`: every push to main publishes a release APK to the owner's phone. Work on a branch and open a pull request.
- Statement-reader and voice changes must add cases to the corpus tests (`test/parser_corpus_test.dart`, `test/voice_corpus_test.dart`).
- Never commit real statements: the owner's PDFs live outside the repo in `/home/user/private_fixtures/` when present.

## Credit budget (owner's request, 2026-11-13)

- At most 2 subagents run at once.
- One builder and one reviewer per feature. Reviews, re-checks, merges and research may use a cheaper model.
- Fix rounds take required findings only, and need no re-review when the fix's own failing-first test proves it.
- Use graphify (`query`/`path`/`explain`) before reading source; read only the lines you need.
- Render screenshots only of changed screens.
- Start a fresh session per feature: state lives in `docs/wiki`, not in chat.

## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

Rules:
- When graphify-out/graph.json exists, run `graphify query "<question>"` before your first grep, search or source-file read for a codebase question, and put this rule in every subagent prompt that explores code. Read raw files only for lines the graph or an earlier read already located. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).
- A committed graphify-out/graph.json is rewritten whole on every build, so a large diff to it in a pull request is expected. Do not flag it as churn or suggest skipping the graph rebuild or its hooks.
