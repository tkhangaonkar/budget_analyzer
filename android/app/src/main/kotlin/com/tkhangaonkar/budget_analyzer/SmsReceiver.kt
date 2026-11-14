package com.tkhangaonkar.budget_analyzer

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

/**
 * Receives new SMS (RECEIVE_SMS only: no inbox history is readable). Does nothing when the owner's switch is off.
 * Looks at the sender first; a message from any other sender is dropped without its text being read. The text
 * of an SBI money alert goes to [SmsQueue], is never logged, and Dart parses and discards it.
 */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!SmsPrefs(context).enabled) return
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        val first = parts.firstOrNull() ?: return
        if (!SmsRules.isSbiSender(first.originatingAddress)) return
        val body = parts.joinToString("") { it.messageBody ?: "" }
        if (!SmsRules.looksLikeMoneyMessage(body)) return
        SmsQueue(context).add(first.timestampMillis, body)
        MainActivity.pingSms()
    }
}
