package com.tkhangaonkar.budget_analyzer

// Kotlin copy of lib/logic/nudge.dart (the service runs without the Flutter engine). test/nudge_test.dart
// fails if these constants drift from the Dart ones.
object NudgeWindow {
    const val POP_PACKAGE = "com.popclub.android"
    const val WINDOW_MS = 120_000L
    const val STALE_AFTER_MS = 900_000L

    /** [lastMs] is 0 when no nudge was posted yet. Same rule as NudgeState.next. */
    fun shouldPost(lastMs: Long, nowMs: Long): Boolean =
        lastMs == 0L || nowMs < lastMs || nowMs - lastMs >= WINDOW_MS

    /** A re-delivered intent after recreation (rotation, process restore) must not reopen the quick add. */
    fun shouldOpenOnCreate(hasSavedState: Boolean, action: String?): Boolean =
        !hasSavedState && action == MainActivity.ACTION_QUICK_ADD
}
