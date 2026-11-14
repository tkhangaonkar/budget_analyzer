// Reads SBI bank alert SMS (docs/wiki/capture-without-pdf.md, feature 3). Pure Dart.
//
// Privacy: only the parsed fields leave this file ([SmsRead]); nothing here stores or logs the text. The Kotlin
// receiver (android/.../SmsRules.kt) runs without the Flutter engine and carries copies of the two patterns
// below; test/sms_parser_test.dart fails if they drift.

/// Sender ids that look like SBI: alphanumeric ids (never a phone number) containing "SBI", with the optional
/// two-letter operator prefix and one-letter suffix, e.g. `VM-SBIUPI`, `AX-SBIINB-S`, `ATMSBI`, `SBIPSG`.
/// Same text as `SmsRules.SENDER_PATTERN` in Kotlin. Group companies (SBILIFE, SBICARD) match too; the parser
/// then finds no bank balance in their texts and the message is dropped.
const sbiSenderPattern = r'^(?:[A-Za-z]{2}-)?[A-Za-z0-9]{0,8}[Ss][Bb][Ii][A-Za-z0-9]{0,8}(?:-[A-Za-z])?$';

/// A message that mentions money moving at all. Cheap first filter in Kotlin so an OTP or a promotion from an
/// SBI sender is never kept. Same text as `SmsRules.MARKER_PATTERN` in Kotlin; matched ignoring case.
const smsMarkerPattern = r'debit|credit|withdr|deposit';

final _senderRe = RegExp(sbiSenderPattern);
final _markerRe = RegExp(smsMarkerPattern, caseSensitive: false);

/// True when the sender id of an SMS looks like SBI. The only test that decides whether a message is looked at.
bool isSbiSender(String? address) {
  final a = address?.trim();
  return a != null && a.isNotEmpty && _senderRe.hasMatch(a);
}

/// True when the text mentions a debit, credit, withdrawal or deposit.
bool looksLikeMoneyMessage(String body) => _markerRe.hasMatch(body);

sealed class SmsParse {
  const SmsParse();
}

/// A debit or credit alert that prints the account balance afterwards. The only kind that can raise a flag.
class SmsRead extends SmsParse {
  final bool isDebit;
  final double amount;
  final double balance;

  /// The 9 to 14 digit reference (UPI RRN) when the text has one.
  final String? ref;

  /// Last 4 digits of the masked account number ("X1234"), when the text names the account.
  final String? accountTail;
  const SmsRead({required this.isDebit, required this.amount, required this.balance, this.ref, this.accountTail});
}

/// A debit or credit alert with no balance in it (many UPI alerts). Nothing is stored or flagged.
class SmsNoBalance extends SmsParse {
  final bool isDebit;
  final double amount;
  const SmsNoBalance({required this.isDebit, required this.amount});
}

enum SmsIgnoredReason {
  /// No debit or credit wording (OTP, promotion, login alert).
  noDirection,

  /// Both debit and credit wording; which way the money went is unclear.
  ambiguousDirection,

  /// A debit or credit word but no amount.
  noAmount,

  /// "will be debited" (a mandate reminder): nothing has moved yet.
  upcoming,

  /// "failed", "declined", "reversed": the money did not move, or moved back.
  notCompleted,
}

class SmsIgnored extends SmsParse {
  final SmsIgnoredReason reason;
  const SmsIgnored(this.reason);
}

final _upcoming = RegExp(r'will\s+be\s+(?:debited|credited)', caseSensitive: false);
final _notCompleted = RegExp(
  r'\b(?:fail(?:ed|ure)?|declined|unsuccessful|reversed|reversal|insufficient)\b',
  caseSensitive: false,
);
final _debitWord = RegExp(r'debit|withdr|\bwdl\b', caseSensitive: false);
final _creditWord = RegExp(r'credit|deposit', caseSensitive: false);

// "Avl Bal Rs 12,345.67", "Avl Bal:INR 5,000.00", "Bal Rs.1,23,456.00", "Available Balance is Rs 10". The balance
// figure may carry a minus sign (an overdrawn account).
final _balanceRe = RegExp(
  r'(?:avl\.?\s*bal(?:ance)?|available\s+bal(?:ance)?|\bbal(?:ance)?)\s*(?:is|:|-)?\s*(?:rs\.?|inr|₹)?\s*(-?\s*\d[\d,]*(?:\.\d+)?)',
  caseSensitive: false,
);
final _currencyAmountRe = RegExp(r'(?:rs\.?|inr|₹)\s*(\d[\d,]*(?:\.\d+)?)', caseSensitive: false);
// UPI alerts print the amount right after the verb with no currency sign: "debited by 250.00".
final _afterVerbRe = RegExp(
  r'(?:debited|credited|debit|credit|withdrawn|deposited)\s*(?:by|for|with|of)?\s*(?:transfer\s+of\s*)?(\d[\d,]*(?:\.\d+)?)',
  caseSensitive: false,
);
final _refRe = RegExp(
  r'(?:ref(?:erence)?\.?\s*(?:no\.?|number|#)?|rrn|utr)\s*[:\-]?\s*(\d{9,14})(?!\d)',
  caseSensitive: false,
);
final _accountRe = RegExp(r'a/?c(?:count)?\.?\s*(?:no\.?)?\s*[:\-]?\s*[x*]*(\d{4,12})(?!\d)', caseSensitive: false);

double? _number(String s) {
  final v = double.tryParse(s.replaceAll(RegExp(r'[,\s]'), ''));
  return v != null && v.isFinite ? v : null;
}

/// Reads one SBI alert. [body] is the message text; it is not kept.
SmsParse parseSbiSms(String body) {
  final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (_upcoming.hasMatch(text)) return const SmsIgnored(SmsIgnoredReason.upcoming);
  if (_notCompleted.hasMatch(text)) return const SmsIgnored(SmsIgnoredReason.notCompleted);
  final debit = _debitWord.hasMatch(text), credit = _creditWord.hasMatch(text);
  if (!debit && !credit) return const SmsIgnored(SmsIgnoredReason.noDirection);
  if (debit && credit) return const SmsIgnored(SmsIgnoredReason.ambiguousDirection);

  // The balance first, then the amount from what is left, so "Avl Bal Rs 900" is never read as the amount.
  final bal = _balanceRe.firstMatch(text);
  final balance = bal == null ? null : _number(bal.group(1)!);
  final rest = bal == null ? text : text.replaceRange(bal.start, bal.end, ' ');
  final amountText = _currencyAmountRe.firstMatch(rest)?.group(1) ?? _afterVerbRe.firstMatch(rest)?.group(1);
  final amount = amountText == null ? null : _number(amountText);
  if (amount == null || amount <= 0) return const SmsIgnored(SmsIgnoredReason.noAmount);
  if (balance == null) return SmsNoBalance(isDebit: debit, amount: amount);

  final ref = _refRe.firstMatch(rest)?.group(1);
  final digits = _accountRe.firstMatch(rest)?.group(1);
  return SmsRead(
    isDebit: debit,
    amount: amount,
    balance: balance,
    ref: ref,
    accountTail: digits?.substring(digits.length - 4),
  );
}
