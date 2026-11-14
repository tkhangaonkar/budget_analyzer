package com.tkhangaonkar.budget_analyzer

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Posts "Looks like you just paid" when POP posts a notification. It looks at the package name and nothing
 * else: the notification's text and extras are never read, stored or logged. The decision is NudgeWindow.
 */
class NudgeListenerService : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val pkg = sbn?.packageName ?: return
        val prefs = NudgePrefs(this)
        if (!prefs.enabled || pkg != prefs.watchedPackage) return
        val now = System.currentTimeMillis()
        if (!NudgeWindow.shouldPost(prefs.lastNudgeMs, now)) return
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        prefs.lastNudgeMs = now
        post()
    }

    private fun post() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Payment reminders", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val open = Intent(this, MainActivity::class.java)
            .setAction(MainActivity.ACTION_QUICK_ADD)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        b.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Looks like you just paid")
            .setContentText("Tap to add it")
            .setContentIntent(tap)
            .setAutoCancel(true)
        // Clears itself when stale (API 26+; older phones keep it until tapped or swiped).
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(NudgeWindow.STALE_AFTER_MS)
        nm.notify(NOTIFICATION_ID, b.build())
    }

    companion object {
        const val CHANNEL = "nudge"
        const val NOTIFICATION_ID = 4101
    }
}
