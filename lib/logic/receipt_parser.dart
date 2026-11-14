// Reads the text of a UPI payment receipt (docs/wiki/capture-without-pdf.md, feature 2). Pure Dart: the phone's
// OCR turns the shared screenshot into text, this turns the text into an amount and a payee. Layouts are the
// commonly seen ones, not a confirmed POP format (no real receipt is in the repo yet); every layout is a row in
// test/receipt_parser_test.dart.

sealed class ReceiptResult {
  const ReceiptResult();
}

/// Amount and payee were both found.
class ReceiptRead extends ReceiptResult {
  final double amount;
  final String payee;
  final DateTime? date;
  final String? upiRef;
  const ReceiptRead({required this.amount, required this.payee, this.date, this.upiRef});
}

/// The amount was found but the layout showed no payee; the owner types it when confirming.
class ReceiptAmountOnly extends ReceiptResult {
  final double amount;
  final DateTime? date;
  final String? upiRef;
  const ReceiptAmountOnly({required this.amount, this.date, this.upiRef});
}

class ReceiptUnreadable extends ReceiptResult {
  final ReceiptProblem problem;
  const ReceiptUnreadable(this.problem);
}

enum ReceiptProblem { noText, noAmount, paymentFailed, ocrFailed }

const _num = r'(\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)';
final _currency = RegExp('(?<![A-Za-z])(?:₹|rs\\.?|inr)\\s*$_num', caseSensitive: false);
final _labelledBare = RegExp(
  '^(?:total\\s+amount|amount\\s+paid|amount|total|paid)\\s*[:\\-]?\\s*$_num\\s*\$',
  caseSensitive: false,
);
final _bareNumber = RegExp('^$_num\$');
final _label = RegExp(r'amount|paid|total|sent|debited|transferred|payment of', caseSensitive: false);
final _label2 = RegExp(r'^(?:total\s+amount|amount\s+paid|amount|total|paid)\s*:?\s*$', caseSensitive: false);
final _notTheAmount = RegExp(
  r'balance|cashback|reward|fee|charge|limit|offer|coins|scratch|earned|saved|discount',
  caseSensitive: false,
);
final _success = RegExp(r'success|paid successfully|completed', caseSensitive: false);
final _failure = RegExp(r'\b(?:failed|declined|unsuccessful|reversed)\b', caseSensitive: false);

ReceiptResult parseReceipt(String text, {DateTime? now}) {
  final lines = text.split(RegExp(r'[\r\n]+')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.isEmpty) return const ReceiptUnreadable(ReceiptProblem.noText);
  if (_failure.hasMatch(text) && !_success.hasMatch(text)) return const ReceiptUnreadable(ReceiptProblem.paymentFailed);
  final amount = _amount(lines);
  if (amount == null) return const ReceiptUnreadable(ReceiptProblem.noAmount);
  final payee = _payee(lines);
  final date = _date(text, now ?? DateTime.now());
  final ref = _upiRef(text);
  if (payee == null) return ReceiptAmountOnly(amount: amount, date: date, upiRef: ref);
  return ReceiptRead(amount: amount, payee: payee, date: date, upiRef: ref);
}

double? _parseNum(String s) {
  final v = double.tryParse(s.replaceAll(',', ''));
  return v != null && v > 0 ? v : null;
}

/// The amount comes from a currency-marked or labelled figure, never from a bare number elsewhere (UPI ref,
/// phone number, balance). Lines about balance, cashback, fees and limits are skipped.
double? _amount(List<String> lines) {
  double? firstMarked;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_notTheAmount.hasMatch(line)) continue;
    final prev = i > 0 ? lines[i - 1] : '';
    final labelled = _label.hasMatch(line) || (_label.hasMatch(prev) && !_notTheAmount.hasMatch(prev));
    for (final m in _currency.allMatches(line)) {
      final v = _parseNum(m.group(1) ?? '');
      if (v == null) continue;
      if (labelled) return v;
      firstMarked ??= v;
    }
    final lb = _labelledBare.firstMatch(line);
    final lbv = lb == null ? null : _parseNum(lb.group(1) ?? '');
    if (lbv != null) return lbv;
    if (_label2.hasMatch(prev) && i > 0) {
      final b = _bareNumber.firstMatch(line);
      final bv = b == null ? null : _parseNum(b.group(1) ?? '');
      if (bv != null && line.replaceAll(RegExp(r'\D'), '').length <= 9) return bv;
    }
  }
  if (firstMarked != null) return firstMarked;
  // The currency sign can be lost by OCR: accept a lone number right under the success header.
  for (var i = 1; i < lines.length && i < 4; i++) {
    if (!_success.hasMatch(lines[i - 1])) continue;
    final b = _bareNumber.firstMatch(lines[i]);
    final bv = b == null ? null : _parseNum(b.group(1) ?? '');
    if (bv != null && lines[i].replaceAll(RegExp(r'\D'), '').length <= 9) return bv;
  }
  return null;
}

final _vpa = RegExp(r'[\w.\-]+@[A-Za-z][\w.\-]*');
final _payeeLead = RegExp(
  r'^(?:paid\s+to|payment\s+to|sent\s+to|transferred\s+to|paying|to)\s*:?\s*(.*)$',
  caseSensitive: false,
);
final _inline = RegExp('\\b(?:paid|sent)\\s+(?:₹|rs\\.?|inr)\\s*$_num\\s+to\\s+(.+)\$', caseSensitive: false);
final _tail = RegExp(r'\s+(?:via|on|using|from|at|through|with)\s.*$', caseSensitive: false);

String? _payee(List<String> lines) {
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final inline = _inline.firstMatch(line);
    if (inline != null) {
      final p = _clean(inline.group(2) ?? '');
      if (p != null) return p;
    }
    final m = _payeeLead.firstMatch(line);
    if (m == null) continue;
    final lead = line.toLowerCase();
    // A bare "to" opens a payee only with a colon, or under a "Paid ₹250" line ("to Demo Chai Wala").
    if (lead.startsWith('to') && !lead.startsWith('to:')) {
      final prev = i > 0 ? lines[i - 1].toLowerCase() : '';
      if (!(prev.startsWith('paid') || prev.startsWith('sent') || prev.startsWith('money sent'))) continue;
    }
    final rest = (m.group(1) ?? '').trim();
    if (rest.isNotEmpty) {
      final p = _clean(rest);
      if (p != null) return p;
      continue;
    }
    // "Paid to" alone: the name is the next line, or only a VPA.
    for (var j = i + 1; j < lines.length && j <= i + 2; j++) {
      final p = _clean(lines[j]);
      if (p != null) return p;
    }
  }
  return null;
}

/// A name without its VPA or trailing "via ..."; the VPA itself when that is all there is; null for a phone
/// number, an amount or an empty line.
String? _clean(String raw) {
  var s = raw.replaceAll(_tail, '').trim();
  final vpa = _vpa.firstMatch(s)?.group(0);
  s = s.replaceAll(_vpa, '').replaceAll(RegExp(r'[()]'), ' ').replaceAll(RegExp(r'\s+'), ' ');
  s = s.replaceAll(RegExp(r'^[\s:\-•]+|[\s:\-•,.]+$'), '');
  if (s.isEmpty) return vpa;
  if (RegExp(r'^[\d\s+\-]+$').hasMatch(s) || _currency.hasMatch(s)) return null;
  return s;
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
final _dmy = RegExp(r'\b(\d{1,2})\s*[/\-.]\s*(\d{1,2})\s*[/\-.]\s*(\d{4})\b');
final _dMonY = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?[ \-]([A-Za-z]{3,9})\.?,?[ \-](\d{4})\b');
final _monDY = RegExp(r'\b([A-Za-z]{3,9})\.? (\d{1,2})(?:st|nd|rd|th)?,? (\d{4})\b');

DateTime? _make(int y, int m, int d, DateTime now) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final t = DateTime(y, m, d);
  if (t.month != m || t.day != d) return null;
  // A date well after today is a misread, not a payment.
  if (t.isAfter(now.add(const Duration(days: 1)))) return null;
  return t;
}

int? _month(String name) {
  final i = _months.indexOf(name.toLowerCase().substring(0, 3));
  return i < 0 ? null : i + 1;
}

DateTime? _date(String text, DateTime now) {
  for (final m in _dMonY.allMatches(text)) {
    final mo = _month(m.group(2) ?? '');
    final t = mo == null ? null : _make(int.parse(m.group(3) ?? '0'), mo, int.parse(m.group(1) ?? '0'), now);
    if (t != null) return t;
  }
  for (final m in _monDY.allMatches(text)) {
    final mo = _month(m.group(1) ?? '');
    final t = mo == null ? null : _make(int.parse(m.group(3) ?? '0'), mo, int.parse(m.group(2) ?? '0'), now);
    if (t != null) return t;
  }
  for (final m in _dmy.allMatches(text)) {
    final t = _make(int.parse(m.group(3) ?? '0'), int.parse(m.group(2) ?? '0'), int.parse(m.group(1) ?? '0'), now);
    if (t != null) return t;
  }
  return null;
}

final _refLabel = RegExp(
  r'(?:upi\s+(?:ref(?:erence)?|transaction|txn)(?:\s*(?:no|number|id))?|utr(?:\s*(?:no|number))?|'
  r'ref(?:erence)?\s*(?:no|number|id)|transaction\s*id|txn\s*id)[\s:#.\-]*(\d{12})\b',
  caseSensitive: false,
);

String? _upiRef(String text) => _refLabel.firstMatch(text)?.group(1);
