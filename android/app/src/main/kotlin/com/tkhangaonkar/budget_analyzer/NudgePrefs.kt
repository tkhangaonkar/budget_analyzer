package com.tkhangaonkar.budget_analyzer

import android.content.Context

/** The nudge's settings and the time of the last nudge. Never any notification text. */
class NudgePrefs(context: Context) {
    private val p = context.applicationContext.getSharedPreferences("nudge", Context.MODE_PRIVATE)

    var enabled: Boolean
        get() = p.getBoolean("enabled", false)
        set(v) = p.edit().putBoolean("enabled", v).apply()

    /** Empty means the default, [NudgeWindow.POP_PACKAGE]. */
    var packageOverride: String
        get() = p.getString("package", "") ?: ""
        set(v) = p.edit().putString("package", v.trim()).apply()

    val watchedPackage: String
        get() = packageOverride.ifEmpty { NudgeWindow.POP_PACKAGE }

    var lastNudgeMs: Long
        get() = p.getLong("last_nudge_ms", 0L)
        set(v) = p.edit().putLong("last_nudge_ms", v).apply()
}
