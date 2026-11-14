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

/**
 * Shows and removes our own "Possible missing payment" notification. Dart words it (title and text); this only
 * posts it on the same channel as the POP reminder, and the tap opens [MainActivity] with the flag's key.
 * One notification per key: posting the same key again replaces it.
 */
object SmsNotifier {
    private fun idFor(key: String): Int = 4200 + (key.hashCode() and 0x7fffffff) % 1000

    fun post(context: Context, key: String, title: String, text: String) {
        if (key.isEmpty()) return
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(NudgeListenerService.CHANNEL, "Payment reminders", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val open = Intent(context, MainActivity::class.java)
            .setAction(MainActivity.ACTION_MISSING_MONEY)
            .putExtra(MainActivity.EXTRA_FLAG_KEY, key)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(
            context,
            idFor(key),
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val b = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, NudgeListenerService.CHANNEL)
        } else {
            Notification.Builder(context)
        }
        b.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(tap)
            .setAutoCancel(true)
        nm.notify(idFor(key), b.build())
    }

    fun cancel(context: Context, key: String) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(idFor(key))
    }
}
