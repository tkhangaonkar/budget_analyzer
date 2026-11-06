# Release builds and signing

Source: owner conversation, 2026-11-03, unless noted.

- As of tkhangaonkar/budget_analyzer@5e96b6b (2026-11-03), APKs are built only by GitHub Actions
  (`.github/workflows/build-apk.yml`) on push to `main`, and published as GitHub releases named `v1.0.N`.
  This is why agents must not push to `main` without the owner's OK; see [owner-preferences.md](owner-preferences.md).
- On 2026-11-03 the release signing key was stored in repo secrets `KEYSTORE_BASE64` and
  `KEYSTORE_PASSWORD`. The owner set them by hand, because the session proxy blocks the Actions secrets API.
  The owner keeps the key files privately.
- On 2026-11-03, [v1.0.2](https://github.com/tkhangaonkar/budget_analyzer/releases/tag/v1.0.2) (commit tkhangaonkar/budget_analyzer@5e96b6b) was the first build signed with this key.
  The earlier [v1.0.1](https://github.com/tkhangaonkar/budget_analyzer/releases/tag/v1.0.1) was debug-signed, so a one-time reinstall was needed when moving to v1.0.2.
- Later releases (as of 2026-11-05): [v1.0.3](https://github.com/tkhangaonkar/budget_analyzer/releases/tag/v1.0.3) from tkhangaonkar/budget_analyzer@08b6c4b, [v1.0.4](https://github.com/tkhangaonkar/budget_analyzer/releases/tag/v1.0.4) from tkhangaonkar/budget_analyzer@4013196.
- Containers have no Android SDK, so APKs cannot be built locally; see [cloud-environment.md](cloud-environment.md).
- On 2026-11-05, docs/PLAN.md (tkhangaonkar/budget_analyzer@8a3396a, section C) proposed a PR check workflow and `paths-ignore` for docs;
  see [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md).
