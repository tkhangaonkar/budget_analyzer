package com.tkhangaonkar.budget_analyzer

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required for the fingerprint (local_auth) prompt.
class MainActivity : FlutterFragmentActivity() {
    companion object {
        /** Action on the intent behind the "Looks like you just paid" notification. */
        const val ACTION_QUICK_ADD = "com.tkhangaonkar.budget_analyzer.QUICK_ADD"
    }

    private var channel: MethodChannel? = null

    /** Set when the nudge was tapped; Dart takes it once ("takeLaunchRequest") or gets it pushed. */
    private var quickAddPending = false

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        quickAddPending = NudgeWindow.shouldOpenOnCreate(savedInstanceState != null, intent?.action)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == ACTION_QUICK_ADD) {
            quickAddPending = true
            channel?.invokeMethod("quickAdd", null)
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
