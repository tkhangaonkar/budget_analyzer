package com.tkhangaonkar.budget_analyzer

// Kotlin copy of the two patterns in lib/logic/sms_parser.dart (the receiver runs without the Flutter engine).
// test/sms_parser_test.dart fails if these strings drift from the Dart ones. Everything else about an SMS is
// decided in Dart.
object SmsRules {
    const val SENDER_PATTERN = """^(?:[A-Za-z]{2}-)?[A-Za-z0-9]{0,8}[Ss][Bb][Ii][A-Za-z0-9]{0,8}(?:-[A-Za-z])?$"""
    const val MARKER_PATTERN = """debit|credit|withdr|deposit"""

    private val sender = Regex(SENDER_PATTERN)
    private val marker = Regex(MARKER_PATTERN, RegexOption.IGNORE_CASE)

    /** The only test that decides whether a message is looked at. */
    fun isSbiSender(address: String?): Boolean {
        val a = address?.trim()
        return a != null && a.isNotEmpty() && sender.matches(a)
    }

    fun looksLikeMoneyMessage(body: String): Boolean = marker.containsMatchIn(body)
}
