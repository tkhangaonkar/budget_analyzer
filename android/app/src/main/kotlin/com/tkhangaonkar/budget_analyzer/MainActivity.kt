package com.tkhangaonkar.budget_analyzer

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// FlutterFragmentActivity is required for the fingerprint (local_auth) prompt.
class MainActivity : FlutterFragmentActivity() {
    companion object {
        /** Action on the intent behind the "Looks like you just paid" notification. */
        const val ACTION_QUICK_ADD = "com.tkhangaonkar.budget_analyzer.QUICK_ADD"
    }

    private var channel: MethodChannel? = null
    private var shareChannel: MethodChannel? = null

    /** A receipt shared into the app ("kind" image with "path", or text with "text"); Dart takes it once. */
    private var sharePending: Map<String, String>? = null

    /** Set when the nudge was tapped; Dart takes it once ("takeLaunchRequest") or gets it pushed. */
    private var quickAddPending = false

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        quickAddPending = NudgeWindow.shouldOpenOnCreate(savedInstanceState != null, intent?.action)
        // After recreation (rotation, process restore) the old share intent is delivered again: ignore it.
        if (savedInstanceState == null) sharePending = readShare(intent)
    }

    /** Copies a shared picture into the app's cache (Dart deletes it after reading) or takes the shared text. */
    private fun readShare(i: Intent?): Map<String, String>? {
        if (i == null || i.action != Intent.ACTION_SEND) return null
        if ((i.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return null
        val type = i.type ?: return null
        if (type.startsWith("image/")) {
            val uri = streamUri(i) ?: return null
            // A new name per share, so one share's copy is never overwritten or deleted by another's read.
            val out = File(cacheDir, "shared_receipt_${System.nanoTime()}")
            return try {
                val input = contentResolver.openInputStream(uri) ?: return null
                input.use { src -> out.outputStream().use { dst -> src.copyTo(dst) } }
                mapOf("kind" to "image", "path" to out.absolutePath)
            } catch (e: Exception) {
                out.delete() // no half-copied receipt stays on disk
                null
            }
        }
        if (type == "text/plain") {
            val text = i.getStringExtra(Intent.EXTRA_TEXT) ?: return null
            return mapOf("kind" to "text", "text" to text)
        }
        return null
    }

    /** Deletes the picture copy of the share still waiting to be taken, if any. */
    private fun discardPendingCopy() {
        sharePending?.get("path")?.let { File(it).delete() }
    }

    /** Deletes leftover `shared_receipt*` copies in the cache, except the one still waiting to be taken. */
    private fun sweepSharedCopies() {
        val keep = sharePending?.get("path")
        cacheDir.listFiles()?.forEach { f ->
            if (f.name.startsWith("shared_receipt") && f.absolutePath != keep) f.delete()
        }
    }

    @Suppress("DEPRECATION")
    private fun streamUri(i: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == ACTION_QUICK_ADD) {
            quickAddPending = true
            channel?.invokeMethod("quickAdd", null)
        }
        val share = readShare(intent)
        if (share != null) {
            discardPendingCopy() // a newer share replaces one Dart never took
            sharePending = share
            shareChannel?.invokeMethod("share", null)
        }
    }

    private fun accessGranted(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val me = ComponentName(this, NudgeListenerService::class.java)
        return flat.split(":").any { ComponentName.unflattenFromString(it) == me }
    }

    private fun postAllowed(): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val prefs = NudgePrefs(this)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budget_analyzer/nudge")
        channel = ch
        val sh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budget_analyzer/share")
        shareChannel = sh
        sh.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> {
                    val p = sharePending
                    sharePending = null
                    result.success(p)
                }
                "sweep" -> {
                    sweepSharedCopies()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "enabled" to prefs.enabled,
                        "accessGranted" to accessGranted(),
                        "postAllowed" to postAllowed(),
                        "package" to prefs.watchedPackage,
                        "defaultPackage" to NudgeWindow.POP_PACKAGE,
                    )
                )
                "setEnabled" -> {
                    prefs.enabled = call.argument<Boolean>("value") == true
                    if (prefs.enabled && !postAllowed()) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                    }
                    result.success(null)
                }
                "setPackage" -> {
                    prefs.packageOverride = call.argument<String>("value") ?: ""
                    result.success(null)
                }
                "openAccessSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(null)
                }
                "takeLaunchRequest" -> {
                    val p = quickAddPending
                    quickAddPending = false
                    result.success(p)
                }
                else -> result.notImplemented()
            }
        }
    }
}
