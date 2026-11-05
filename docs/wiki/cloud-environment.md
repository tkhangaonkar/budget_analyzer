# Cloud environment

Source: owner conversation, 2026-11-05.

- On 2026-11-05 a personal cloud environment named "budget_analyzer" was created. Its setup script installs
  Flutter 3.47.9 to `/opt/flutter-sdk` and runs `flutter pub get`.
- The Flutter SDK download host is `storage.googleapis.com`.
- As of 2026-11-05 there is no Android SDK in the containers (`dl.google.com` is blocked), so APKs are built
  only by CI; see [release-and-signing.md](release-and-signing.md).
- Related: [weekly-check-up.md](weekly-check-up.md).
