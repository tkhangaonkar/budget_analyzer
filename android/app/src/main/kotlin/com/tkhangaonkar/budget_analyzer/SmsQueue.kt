package com.tkhangaonkar.budget_analyzer

import android.content.Context
import android.util.Base64
import java.io.File

/** The owner's switch for the SBI SMS flag. Off by default. */
class SmsPrefs(context: Context) {
    private val p = context.applicationContext.getSharedPreferences("sms", Context.MODE_PRIVATE)

    var enabled: Boolean
        get() = p.getBoolean("enabled", false)
        set(v) = p.edit().putBoolean("enabled", v).apply()
}

/**
 * Alerts from SBI senders wait here until the Dart side reads them. One line per message: arrival time in
 * milliseconds, a tab, the text in Base64 (so it has no line breaks). The file is in the no-backup directory, so
 * Android's cloud backup never copies it. [drain] returns everything and deletes the file: the text is kept only
 * until the app next runs.
 */
class SmsQueue(context: Context) {
    private val file = File(context.applicationContext.noBackupFilesDir, "sms_queue.txt")

    fun add(timeMs: Long, body: String) {
        synchronized(LOCK) {
            val line = "$timeMs\t" + Base64.encodeToString(body.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
            val lines = (if (file.exists()) file.readLines() else emptyList()).takeLast(MAX_ENTRIES - 1)
            file.writeText((lines + line).joinToString("\n") + "\n")
        }
    }

    /** Each entry is a pair of arrival time (ms) and text. The queue is empty afterwards. */
    fun drain(): List<Pair<Long, String>> {
        synchronized(LOCK) {
            if (!file.exists()) return emptyList()
            val out = ArrayList<Pair<Long, String>>()
            for (line in file.readLines()) {
                val tab = line.indexOf('\t')
                if (tab < 0) continue
                val ms = line.substring(0, tab).toLongOrNull() ?: continue
                val body = try {
                    String(Base64.decode(line.substring(tab + 1), Base64.NO_WRAP), Charsets.UTF_8)
                } catch (e: IllegalArgumentException) {
                    continue
                }
                out.add(Pair(ms, body))
            }
            file.delete()
            return out
        }
    }

    companion object {
        private val LOCK = Any()

        /** The oldest alerts are dropped beyond this many, so a phone that never opens the app keeps little. */
        const val MAX_ENTRIES = 50
    }
}
