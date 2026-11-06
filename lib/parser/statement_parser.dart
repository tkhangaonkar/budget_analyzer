/// Template-independent statement parser.
///
/// Works on positioned words (as extracted from a PDF) instead of plain text,
/// because statement tables wrap cells over many lines and plain text
/// extraction scrambles which line belongs to which row.
///
/// Strategy 1 – table: find the header row (Date / Details / Debit / Credit /
///   Amount / Balance / Type / Status / Remarks / Payee …), derive the real
///   column extents from the vertical white-space channels of the data, and
///   group lines into rows anchored on the date column.
/// Strategy 2 – lines: no usable header; every line that starts with a date
///   and contains an amount is a transaction, following lines are its details.
///
/// Pure Dart (no Flutter) so it can run in a background isolate and in tests.
library;

import 'dart:math' as math;

class PdfWord {
  final int page;
  final double left, top, right, bottom;
  final String text;
  const PdfWord(this.page, this.left, this.top, this.right, this.bottom, this.text);
  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;
  double get height => bottom - top;
  double get width => right - left;
  PdfWord copyWith({double? left, double? right, String? text}) =>
      PdfWord(page, left ?? this.left, top, right ?? this.right, bottom, text ?? this.text);
}

class ParsedRow {
  final DateTime date;
  final String narration;
  final double debit;
  final double credit;
  final double? balance;
  // Structured fields when the statement has dedicated columns (UPI apps).
  final String? payee;
  final String? upiId;
  final String? note;
  final String? ref;
  ParsedRow(
    this.date,
    this.narration,
    this.debit,
    this.credit,
    this.balance, {
    this.payee,
    this.upiId,
    this.note,
    this.ref,
  });
  @override
  String toString() =>
      '${date.toIso8601String().substring(0, 16)} | $narration | -$debit +$credit = $balance'
      '${payee != null ? ' | payee=$payee' : ''}${upiId != null ? ' | vpa=$upiId' : ''}${note != null ? ' | note=$note' : ''}';
}

enum SourceKind { bank, upiApp }

class ParseResult {
  final List<ParsedRow> rows;
  final String? accountHint; // e.g. last 4 digits of the account number
  final String? bankName; // bank or app name
  final SourceKind kind;
  final int balanceMismatches;
  final int skippedFailed;
  final List<String> warnings;
  final String strategy;
  final List<String> debugLines; // what was read, for troubleshooting
  ParseResult(
    this.rows, {
    this.accountHint,
    this.bankName,
    this.kind = SourceKind.bank,
    this.balanceMismatches = 0,
    this.skippedFailed = 0,
    this.warnings = const [],
    this.strategy = '',
    this.debugLines = const [],
  });

  String get accountLabel => kind == SourceKind.upiApp
      ? (bankName ?? 'UPI app')
      : '${bankName ?? 'Bank'}${accountHint != null ? ' ••$accountHint' : ''}';
}

// ---------------------------------------------------------------- tokens

final _dateRe = RegExp(r'^(\d{1,2})[\/\-\.](\d{1,2}|[A-Za-z]{3,9})[\/\-\.,]?(\d{2,4})$');
final _isoDateRe = RegExp(r'^(\d{4})[\/\-\.](\d{1,2})[\/\-\.](\d{1,2})$');
final _dmyWordsRe = RegExp(r'^(\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]{3,9})[,\s]+(\d{2,4})$');
final _mdyWordsRe = RegExp(r'^([A-Za-z]{3,9})\s+(\d{1,2})(?:st|nd|rd|th)?[,\s]+(\d{4})$');

/// A date separator drawn with a glyph that decodes to some other code point: POP UPI exports (2026-11) give
/// U+0000 for "/". Any single character that is not a letter, digit or space and cannot belong to a time
/// (":", U+2236 RATIO), an amount ("," "+" "₹") or a VPA ("@"). Both separators must be the same character
/// and the year must have four digits, so nothing else reads as such a date.
const _oddSep = r'[^\p{L}\p{N}\s:\u2236,+@₹]';
final _oddDmyRe = RegExp('^(\\d{1,2})($_oddSep)(\\d{1,2})\\2(\\d{4})\$', unicode: true);
final _oddIsoRe = RegExp('^(\\d{4})($_oddSep)(\\d{1,2})\\2(\\d{1,2})\$', unicode: true);
const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

int? _month(String s) => int.tryParse(s) ?? (s.length >= 3 ? _months[s.substring(0, 3).toLowerCase()] : null);

DateTime? _mk(int y, int? m, int d) {
  if (m == null || m < 1 || m > 12 || d < 1 || d > 31) return null;
  if (y < 100) y += 2000;
  if (y < 1990 || y > 2100) return null;
  return DateTime(y, m, d);
}

/// Parses a date written as one string (may contain spaces, e.g. "05 Oct 2026").
DateTime? parseDate(String s) {
  s = s.trim().replaceAll(RegExp(r'\s+'), ' ');
  var m = _dateRe.firstMatch(s);
  if (m != null) return _mk(int.parse(m.group(3)!), _month(m.group(2)!), int.parse(m.group(1)!));
  m = _isoDateRe.firstMatch(s);
  if (m != null) return _mk(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  m = _dmyWordsRe.firstMatch(s);
  if (m != null) return _mk(int.parse(m.group(3)!), _month(m.group(2)!), int.parse(m.group(1)!));
  m = _mdyWordsRe.firstMatch(s);
  if (m != null) return _mk(int.parse(m.group(3)!), _month(m.group(1)!), int.parse(m.group(2)!));
  m = _oddDmyRe.firstMatch(s);
  if (m != null) return _mk(int.parse(m.group(4)!), int.parse(m.group(3)!), int.parse(m.group(1)!));
  m = _oddIsoRe.firstMatch(s);
  if (m != null) return _mk(int.parse(m.group(1)!), int.parse(m.group(3)!), int.parse(m.group(4)!));
  return null;
}

// ":" or U+2236 RATIO (POP UPI exports, 2026-11)
final _timeRe = RegExp(r'^(\d{1,2})[:\u2236](\d{2})(?:[:\u2236]\d{2})?(\s*[ap]\.?m\.?)?$', caseSensitive: false);

final _amountRe = RegExp(
  r'^([+\-]?)\s*(?:₹|rs\.?|inr)?\s*([+\-]?)\s*(\d{1,3}(?:,\d{2,3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)\s*(\(?(?:cr|dr)\)?\.?)?$',
  caseSensitive: false,
);

class Amount {
  final double value; // always >= 0
  final bool? isDebit; // from sign / Dr / Cr marker
  Amount(this.value, this.isDebit);
}

/// Parses "1,312.00", "₹50.00", "Rs. 1,312", "-45.00", "150.00 Dr", "+₹15".
/// Plain integers without a decimal part or currency sign are rejected,
/// so reference numbers and branch codes are not mistaken for amounts.
/// With [relaxed] (inside a known amount column) plain integers are accepted too.
Amount? parseAmountToken(String s, {bool relaxed = false}) {
  var t = s.trim();
  // ₹ drawn with a font that lacks the glyph often comes out as "`" or "n"
  final glyph = RegExp(r'^[`n¹](?=[\d+\-])').firstMatch(t);
  if (glyph != null) {
    if (!t.contains('.') && !relaxed) return null;
    t = '₹${t.substring(1)}';
  }
  final m = _amountRe.firstMatch(t);
  if (m == null) return null;
  final num = m.group(3)!;
  final hasCurrency = RegExp(r'₹|rs|inr', caseSensitive: false).hasMatch(t);
  final hasDecimal = num.contains('.');
  final hasComma = num.contains(',');
  if (!relaxed && !hasDecimal && !hasCurrency && !hasComma && m.group(4) == null) return null;
  final v = double.tryParse(num.replaceAll(',', ''));
  if (v == null) return null;
  final sign = '${m.group(1)}${m.group(2)}';
  final suf = (m.group(4) ?? '').toLowerCase();
  bool? debit;
  if (sign.contains('-') || suf.contains('dr')) debit = true;
  if (sign.contains('+') || suf.contains('cr')) debit = false;
  return Amount(v, debit);
}

double? parseAmount(String s) => parseAmountToken(s)?.value;

// ---------------------------------------------------------------- words → lines

typedef _Line = List<PdfWord>;

/// Fixes word segmentation from PDF extractors: merges glyph fragments that
/// touch, splits "words" that contain spaces, and joins a lone ₹ with its number.
List<PdfWord> normalizeWords(List<PdfWord> words) {
  final out = <PdfWord>[];
  for (final line in _groupLines(words.where((w) => w.text.trim().isNotEmpty).toList())) {
    // 1. split tokens containing whitespace (proportionally by characters)
    final split = <PdfWord>[];
    for (final w in line) {
      final t = w.text.trim();
      if (!t.contains(RegExp(r'\s'))) {
        split.add(w.copyWith(text: t));
        continue;
      }
      final n = w.text.length;
      final cw = w.width / math.max(1, n);
      for (final m in RegExp(r'\S+').allMatches(w.text)) {
        split.add(w.copyWith(left: w.left + m.start * cw, right: w.left + m.end * cw, text: m.group(0)));
      }
    }
    // 2. merge touching fragments (per-glyph extraction)
    final merged = <PdfWord>[];
    for (final w in split) {
      if (merged.isNotEmpty) {
        final p = merged.last;
        final gap = w.left - p.right;
        final h = math.max(1.0, math.min(p.height, w.height));
        if (gap < h * 0.12 && gap > -h * 0.5) {
          merged[merged.length - 1] = p.copyWith(right: math.max(p.right, w.right), text: p.text + w.text);
          continue;
        }
      }
      merged.add(w);
    }
    // 3. lone currency symbol + number
    for (var i = 0; i < merged.length; i++) {
      final w = merged[i];
      if (i + 1 < merged.length &&
          RegExp(r'^(₹|rs\.?|inr)$', caseSensitive: false).hasMatch(w.text) &&
          RegExp(r'^[\d,]+(\.\d+)?$').hasMatch(merged[i + 1].text)) {
        out.add(w.copyWith(right: merged[i + 1].right, text: '${w.text}${merged[i + 1].text}'));
        i++;
        continue;
      }
      out.add(w);
    }
  }
  return out;
}

/// Groups words into visual lines (same page, overlapping vertical span).
List<_Line> _groupLines(List<PdfWord> words) {
  final sorted = [...words]
    ..sort((a, b) {
      final c = a.page.compareTo(b.page);
      if (c != 0) return c;
      final d = a.cy.compareTo(b.cy);
      return d != 0 ? d : a.left.compareTo(b.left);
    });
  final out = <_Line>[];
  for (final w in sorted) {
    if (out.isNotEmpty) {
      final last = out.last;
      final ref = last.first;
      if (ref.page == w.page && (w.cy - ref.cy).abs() < math.max(2.0, ref.height * 0.4)) {
        last.add(w);
        continue;
      }
    }
    out.add([w]);
  }
  for (final l in out) {
    l.sort((a, b) => a.left.compareTo(b.left));
  }
  return out;
}

String _lineText(_Line l) => l.map((w) => w.text).join(' ');

final _footerRe = RegExp(
  r'^(page\s*(no\.?)?\s*:?\s*\d+|\d+\s*(of|/)\s*\d+$|generated on|this is a (computer|system)|\*+\s*end of|please do not)',
  caseSensitive: false,
);

/// Finds a date at the start of [ws] (single token or up to 3 tokens).
(DateTime, int)? _dateAt(List<PdfWord> ws, int i) {
  for (var n = 1; n <= 3 && i + n <= ws.length; n++) {
    final d = parseDate(ws.sublist(i, i + n).map((w) => w.text).join(' '));
    if (d != null) return (d, n);
  }
  return null;
}

final _partialDmy = RegExp(r'^(\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]{3,9})$');
final _partialMdy = RegExp(r'^([A-Za-z]{3,9})\s+(\d{1,2}),?$');
final _partialNum = RegExp(r'^(\d{1,2})[\/\-\.](\d{1,2})[\/\-\.]?$');

/// A date wrapped over two lines: "1 Oct" + "2026", "01/10/" + "2026".
DateTime? _splitDate(List<PdfWord> ws, List<PdfWord> next) {
  if (next.isEmpty) return null;
  final y = RegExp(r'^(\d{4})$').firstMatch(next.first.text);
  if (y == null) return null;
  final year = int.parse(y.group(1)!);
  for (var i = 0; i < math.min(3, ws.length); i++) {
    for (var n = 1; n <= 2 && i + n <= ws.length; n++) {
      final t = ws.sublist(i, i + n).map((w) => w.text).join(' ');
      var m = _partialDmy.firstMatch(t);
      if (m != null) return _mk(year, _month(m.group(2)!), int.parse(m.group(1)!));
      m = _partialMdy.firstMatch(t);
      if (m != null) return _mk(year, _month(m.group(1)!), int.parse(m.group(2)!));
      m = _partialNum.firstMatch(t);
      if (m != null) return _mk(year, int.parse(m.group(2)!), int.parse(m.group(1)!));
    }
  }
  return null;
}

// ---------------------------------------------------------------- roles

enum Role {
  date,
  time,
  details,
  ref,
  debit,
  credit,
  amount,
  balance,
  type,
  status,
  payee,
  payer,
  payeeVpa,
  payerVpa,
  remarks,
  other,
}

Role roleOf(String label) {
  final l = ' ${label.toLowerCase().replaceAll(RegExp(r'[^a-z/ ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()} ';
  bool has(String p) => RegExp(p).hasMatch(l);
  if (has(r'balance')) return Role.balance;
  if (has(r'remark|\bnote|message|comment|purpose|description of payment')) return Role.remarks;
  if (has(r'status')) return Role.status;
  if (has(r'payer.*(vpa|upi)|(from|sender).*(vpa|upi)')) return Role.payerVpa;
  if (has(r'(payee|to|receiver|beneficiary).*(vpa|upi)|\bvpa\b|upi id')) return Role.payeeVpa;
  if (has(r'dr\s*/\s*cr|cr\s*/\s*dr|\btype\b|debit\s*/\s*credit|credit\s*/\s*debit')) return Role.type;
  if (has(r'withdrawal|\bdebit|\bdr\b|paid out|money out')) return Role.debit;
  if (has(r'deposit|\bcredit|\bcr\b|paid in|money in')) return Role.credit;
  if (has(r'payer|\bfrom\b|sender')) return Role.payer;
  if (has(r'payee|beneficiary|merchant|paid to|\bname\b|\bto\b|counterparty')) return Role.payee;
  if (has(r'details|narration|description|particulars|transaction')) return Role.details;
  if (has(r'\bref|cheque|\bchq|\butr\b|txn id|transaction id|reference')) return Role.ref;
  if (has(r'date|\bdt\b')) return Role.date;
  if (has(r'\btime\b')) return Role.time;
  if (has(r'amount|\bamt\b')) return Role.amount;
  return Role.other;
}

const _headerWords = [
  'date',
  'details',
  'narration',
  'description',
  'particulars',
  'debit',
  'credit',
  'withdrawal',
  'deposit',
  'balance',
  'amount',
  'remarks',
  'status',
  'type',
  'payee',
  'payer',
  'vpa',
  'ref',
  'cheque',
  'transaction',
];

class _Col {
  final Role role;
  final double left, right;
  final String label;
  _Col(this.role, this.left, this.right, this.label);
  double get cx => (left + right) / 2;
}

class _Header {
  final List<_Col> cols;
  final double top, bottom;
  _Header(this.cols, this.top, this.bottom);
}

/// Looks for a table header on one page.
_Header? _findHeader(List<_Line> lines) {
  for (final line in lines) {
    final h = line.map((w) => w.height).reduce(math.max);
    // neighbouring lines of a multi-line header – never data lines (dates / amounts)
    final band = <PdfWord>[
      ...line,
      for (final l in lines)
        if (!identical(l, line) &&
            (l.first.cy - line.first.cy).abs() <= math.max(22, h * 2.4) &&
            !l.any((w) => parseAmountToken(w.text) != null || parseDate(w.text) != null))
          ...l,
    ];
    final text = band.map((w) => w.text.toLowerCase()).join(' ');
    final hits = _headerWords.where((k) => text.contains(k)).length;
    final hasDate = text.contains('date') || RegExp(r'\bdt\b').hasMatch(text);
    final hasMoney = RegExp(r'debit|credit|withdrawal|deposit|amount|balance').hasMatch(text);
    // the header line itself must contain header words (not data)
    final own = _lineText(line).toLowerCase();
    if (!(hasDate && hasMoney && hits >= 3)) continue;
    if (!_headerWords.any(own.contains)) continue;
    if (line.any((w) => parseAmountToken(w.text) != null)) continue;

    // Cluster header words that overlap horizontally (multi-line headers).
    final ws = band.where((w) => RegExp(r'[A-Za-z]{2,}').hasMatch(w.text)).toList()
      ..sort((a, b) => a.left.compareTo(b.left));
    final clusters = <List<PdfWord>>[];
    for (final w in ws) {
      List<PdfWord>? hit;
      for (final c in clusters) {
        final l = c.map((e) => e.left).reduce(math.min);
        final r = c.map((e) => e.right).reduce(math.max);
        final sameLine = c.any((e) => (e.cy - w.cy).abs() < w.height * 0.5);
        // same line: words of one label are close; other line: horizontal overlap
        final close = sameLine ? w.left - r < w.height * 0.6 : (w.left < r + 2 && w.right > l - 2);
        if (close) {
          hit = c;
          break;
        }
      }
      if (hit == null) {
        clusters.add([w]);
      } else {
        hit.add(w);
      }
    }
    final cols = <_Col>[];
    for (final c in clusters) {
      c.sort((a, b) => (a.cy - b.cy).abs() > 2 ? a.cy.compareTo(b.cy) : a.left.compareTo(b.left));
      final label = c.map((e) => e.text).join(' ');
      cols.add(
        _Col(roleOf(label), c.map((e) => e.left).reduce(math.min), c.map((e) => e.right).reduce(math.max), label),
      );
    }
    cols.sort((a, b) => a.cx.compareTo(b.cx));
    final roles = cols.map((c) => c.role).toSet();
    final moneyCols = roles.intersection({Role.debit, Role.credit, Role.amount, Role.balance});
    if (!roles.contains(Role.date) || moneyCols.isEmpty) continue;
    return _Header(cols, band.map((w) => w.top).reduce(math.min), band.map((w) => w.bottom).reduce(math.max));
  }
  return null;
}

/// Column extents from vertical white-space channels in the data.
List<(double, double)> _segments(List<_Line> body) {
  if (body.isEmpty) return const [];
  final maxX = body.expand((l) => l).map((w) => w.right).reduce(math.max).ceil() + 2;
  final cover = List<int>.filled(maxX + 1, 0);
  for (final l in body) {
    final seen = List<bool>.filled(maxX + 1, false);
    for (final w in l) {
      for (var x = w.left.floor(); x <= w.right.ceil() && x <= maxX; x++) {
        if (x >= 0) seen[x] = true;
      }
    }
    for (var x = 0; x <= maxX; x++) {
      if (seen[x]) cover[x]++;
    }
  }
  final thr = (body.length * 0.03).floor();
  final segs = <(double, double)>[];
  int? start;
  for (var x = 0; x <= maxX; x++) {
    final on = cover[x] > thr;
    if (on && start == null) start = x;
    if (!on && start != null) {
      segs.add((start.toDouble(), x.toDouble()));
      start = null;
    }
  }
  if (start != null) segs.add((start.toDouble(), maxX.toDouble()));
  return segs;
}

// ---------------------------------------------------------------- main entry

ParseResult parseStatementWords(List<PdfWord> rawWords) {
  final words = normalizeWords(rawWords);
  final lines = _groupLines(words);
  final debug = <String>[
    for (final l in lines.take(400))
      'p${l.first.page + 1} ${l.first.left.round()},${l.first.cy.round()}: ${_lineText(l)}',
  ];
  final allText = lines.map(_lineText).join('\n');
  final meta = _meta(allText);

  final table = _tableStrategy(lines);
  final lineRes = _lineStrategy(lines);
  _Result best;
  if (table == null || table.rows.isEmpty) {
    best = lineRes;
  } else if (lineRes.rows.length > table.rows.length * 1.3 && lineRes.mismatches <= table.mismatches) {
    best = lineRes;
  } else {
    best = table;
  }

  // No running balance => not a bank account statement (UPI app / wallet export),
  // whose payments also appear in the bank statement.
  final kind = best.upiColumns || !best.hasBalance ? SourceKind.upiApp : SourceKind.bank;
  final warnings = <String>[];
  if (best.rows.isEmpty) {
    warnings.add(
      words.isEmpty ? 'No text found in this PDF – it may be a scanned image.' : 'No transactions found in this PDF.',
    );
  }
  if (best.mismatches > 0) {
    warnings.add('${best.mismatches} row(s) did not match the running balance – please review them.');
  }
  if (best.failed > 0) warnings.add('${best.failed} failed/pending payment(s) were skipped.');
  warnings.addAll(best.warnings);
  return ParseResult(
    best.rows,
    accountHint: meta.account,
    bankName: kind == SourceKind.upiApp ? (meta.app ?? 'UPI app') : meta.bank,
    kind: kind,
    balanceMismatches: best.mismatches,
    skippedFailed: best.failed,
    warnings: warnings,
    strategy: best.name,
    debugLines: [
      'strategy: ${best.name} · rows: ${best.rows.length} (table ${table?.rows.length ?? '-'}, lines ${lineRes.rows.length})',
      if (table != null) 'columns: ${table.columns}',
      'words: ${words.length} · lines: ${lines.length}',
      ...debug,
    ],
  );
}

class _Meta {
  final String? account, bank, app;
  _Meta(this.account, this.bank, this.app);
}

_Meta _meta(String allText) {
  String? account;
  final acc = RegExp(
    r'(?:account|a/c|ac)\s*(?:no|number|num)?\.?\s*:?\s*([X\*\d][X\*\d\s-]{5,})',
    caseSensitive: false,
  ).firstMatch(allText);
  if (acc != null) {
    final digits = acc.group(1)!.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.length >= 4) account = digits.substring(digits.length - 4);
  }
  final lower = allText.toLowerCase();
  String? bank;
  const banks = {
    'state bank of india': 'SBI',
    'hdfc bank': 'HDFC',
    'icici bank': 'ICICI',
    'axis bank': 'Axis',
    'kotak mahindra': 'Kotak',
    'bank of baroda': 'BoB',
    'canara bank': 'Canara',
    'punjab national': 'PNB',
    'union bank': 'Union',
    'yes bank': 'Yes',
    'idfc first': 'IDFC',
    'indusind': 'IndusInd',
    'federal bank': 'Federal',
    'bank of india': 'BOI',
    'indian bank': 'Indian Bank',
    'au small finance': 'AU',
  };
  for (final e in banks.entries) {
    if (lower.contains(e.key)) {
      bank = e.value;
      break;
    }
  }
  if (bank == null && RegExp(r'\bsbi\b|sbin0').hasMatch(lower)) bank = 'SBI';
  String? app;
  const apps = {
    'pop upi': 'POP UPI',
    'phonepe': 'PhonePe',
    'google pay': 'Google Pay',
    'gpay': 'Google Pay',
    'paytm': 'Paytm',
    'bhim': 'BHIM',
    'cred': 'CRED',
    'amazon pay': 'Amazon Pay',
    'mobikwik': 'MobiKwik',
    'navi': 'Navi',
    'super.money': 'super.money',
  };
  final head = lower.length > 600 ? lower.substring(0, 600) : lower; // app name is in the title
  for (final e in apps.entries) {
    if (RegExp('\\b${RegExp.escape(e.key)}\\b').hasMatch(head)) {
      app = e.value;
      break;
    }
  }
  return _Meta(account, bank, app);
}

class _Result {
  final String name;
  final List<ParsedRow> rows;
  final int mismatches, failed;
  final bool hasBalance, upiColumns;
  final String columns;
  final List<String> warnings;
  _Result(
    this.name,
    this.rows,
    this.mismatches,
    this.failed, {
    this.hasBalance = false,
    this.upiColumns = false,
    this.columns = '',
    this.warnings = const [],
  });
}

// ---------------------------------------------------------------- row partitioning

final _prefixRe = RegExp(
  r'^(WDL|DEP|TO |BY |ATM|CSH|CASH|NEFT|IMPS|RTGS|INB|DEBIT|CREDIT|REV|INT|UPI|POS|ACH|NACH|ECS|CHQ|CLG|SBI|BULK|PAID|RECEIVED|SENT)',
  caseSensitive: false,
);

class _Anchor {
  final int page;
  final int lineIdx; // index into page lines
  final DateTime date;
  final lines = <_Line>[];
  _Anchor(this.page, this.lineIdx, this.date);
}

/// Splits the lines of each page among the date anchors on that page.
/// Lines between two anchors are split at the biggest vertical gap.
void _partition(Map<int, List<_Line>> pageLines, List<_Anchor> anchors, String Function(_Line) prefixText) {
  final gaps = <double>[];
  for (final ls in pageLines.values) {
    for (var i = 1; i < ls.length; i++) {
      gaps.add(ls[i].first.cy - ls[i - 1].first.cy);
    }
  }
  gaps.sort();
  final median = gaps.isEmpty ? 10.0 : gaps[gaps.length ~/ 2];
  final pages = pageLines.keys.toList()..sort();
  for (final p in pages) {
    final dl = pageLines[p]!;
    final pa = anchors.where((a) => a.page == p).toList()..sort((a, b) => a.lineIdx.compareTo(b.lineIdx));
    if (dl.isEmpty) continue;
    final prevAnchors = anchors.where((a) => a.page < p).toList();
    if (pa.isEmpty) {
      // whole page of continuation lines: attach up to the first big gap
      if (prevAnchors.isNotEmpty) {
        var end = 1;
        while (end < dl.length && dl[end].first.cy - dl[end - 1].first.cy < median * 2.5) {
          end++;
        }
        prevAnchors.last.lines.addAll(dl.sublist(0, end));
      }
      continue;
    }
    double score(int s) {
      final gap = dl[s].first.cy - dl[s - 1].first.cy;
      return gap + (_prefixRe.hasMatch(prefixText(dl[s])) ? median * 0.6 : 0);
    }

    var start = 0;
    if (pa[0].lineIdx > 0) {
      if (prevAnchors.isNotEmpty) {
        var bestS = 0;
        var bestScore = median * 1.25;
        for (var s = 1; s <= pa[0].lineIdx; s++) {
          final sc = score(s);
          if (sc > bestScore) {
            bestScore = sc;
            bestS = s;
          }
        }
        if (_prefixRe.hasMatch(prefixText(dl[0]))) bestS = 0;
        prevAnchors.last.lines.addAll(dl.sublist(0, bestS));
        start = bestS;
      }
      // lines above the first anchor that are far away are not part of it
      while (start < pa[0].lineIdx && dl[pa[0].lineIdx].first.cy - dl[start].first.cy > median * 4) {
        start++;
      }
    }
    for (var i = 0; i < pa.length; i++) {
      int end;
      if (i + 1 < pa.length) {
        final lo = pa[i].lineIdx + 1, hi = pa[i + 1].lineIdx;
        if (hi < lo) {
          end = lo;
        } else {
          var bestS = hi;
          var bestScore = -1.0;
          for (var s = lo; s <= hi; s++) {
            final sc = score(s);
            if (sc > bestScore) {
              bestScore = sc;
              bestS = s;
            }
          }
          end = bestS;
        }
      } else {
        end = pa[i].lineIdx + 1;
        while (end < dl.length && dl[end].first.cy - dl[end - 1].first.cy < median * 2.5) {
          end++;
        }
      }
      if (end > start) pa[i].lines.addAll(dl.sublist(start, math.min(end, dl.length)));
      start = math.max(start, end);
    }
  }
}

/// Joins wrapped cell lines: no space where a line was hard-wrapped mid-word.
String _joinWrapped(List<List<PdfWord>> lines, double maxRight) {
  final buf = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final text = l.map((w) => w.text).join(' ');
    if (i > 0) {
      final prev = lines[i - 1];
      final pt = prev.map((w) => w.text).join(' ');
      final pr = prev.last.right;
      final charW = pt.isEmpty ? 4.0 : (pr - prev.first.left) / pt.length;
      // centred cell text (lines start at different x) wraps at spaces only
      final leftAligned = (l.first.left - prev.first.left).abs() < charW;
      // "BAKERY" + "Transaction": a new capitalised word, not a split one
      final newWord = RegExp(r'[A-Z]$').hasMatch(pt) && RegExp(r'^[A-Z][a-z]').hasMatch(text);
      final hardWrap = leftAligned && !newWord && maxRight - pr < charW * 2.5 && !pt.endsWith(' ');
      if (!hardWrap) buf.write(' ');
    }
    buf.write(text);
  }
  return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _clean(String? s) {
  if (s == null) return null;
  final t = s.replaceAll(RegExp(r'(\.{2,}|…|···|⋯|·{2,})\s*$'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.isEmpty || t == '-' || t.toLowerCase() == 'na' ? null : t;
}

final _failedRe = RegExp(
  r'fail|declin|reject|pending|cancel|expired|revers|unsuccess|timed? ?out',
  caseSensitive: false,
);
final _debitWordRe = RegExp(
  r'\b(send|sent|paid|pay|debit(ed)?|dr|withdraw\w*|purchase|out|transfer to|to)\b',
  caseSensitive: false,
);
final _creditWordRe = RegExp(
  r'\b(receiv\w*|credit(ed)?|cr|deposit\w*|refund\w*|cashback|collect\w*|in|from|added)\b',
  caseSensitive: false,
);

bool? _directionFromText(String t) {
  final s = t.toLowerCase();
  if (RegExp(r'received from|money received|credited|\bcr\b|refund|cashback|deposit|\bdep\b|upi/cr/').hasMatch(s)) {
    return false;
  }
  if (RegExp(r'paid to|sent to|money sent|debited|\bdr\b|withdraw|purchase|\bwdl\b|upi/dr/').hasMatch(s)) return true;
  return null;
}

int _countMismatches(List<ParsedRow> rows) {
  var mism = 0;
  double? prev;
  for (final r in rows) {
    if (prev != null && r.balance != null && (prev - r.debit + r.credit - r.balance!).abs() > 0.05) mism++;
    if (r.balance != null) prev = r.balance;
  }
  return mism;
}

/// Rows whose amount does not explain the change from the previous balance, in either direction.
int _chainBreaks(List<ParsedRow> rows) {
  var breaks = 0;
  double? prev;
  for (final r in rows) {
    final b = r.balance;
    if (prev != null && b != null && ((prev - b).abs() - (r.debit + r.credit)).abs() > 0.05) breaks++;
    if (b != null) prev = b;
  }
  return breaks;
}

/// Statements listed newest-first: running balance only checks out in reverse.
/// When every row has the same date, the balance chain decides the order.
List<ParsedRow> _chronological(List<ParsedRow> rows) {
  if (rows.length < 2) return rows;
  final first = rows.first.date, last = rows.last.date;
  if (first.isAfter(last)) return rows.reversed.toList();
  if (first == last) {
    final reversed = rows.reversed.toList();
    if (_chainBreaks(reversed) < _chainBreaks(rows)) return reversed;
  }
  return rows;
}

// ---------------------------------------------------------------- strategy 1: table

_Result? _tableStrategy(List<_Line> lines) {
  final byPage = <int, List<_Line>>{};
  for (final l in lines) {
    byPage.putIfAbsent(l.first.page, () => []).add(l);
  }
  final pages = byPage.keys.toList()..sort();
  _Header? header;
  final bodyByPage = <int, List<_Line>>{};
  final anchors = <_Anchor>[];
  final roleOfWord = <PdfWord, Role>{};
  final roleMaxRight = <Role, double>{};
  String columns = '';

  for (final p in pages) {
    final pl = byPage[p]!;
    final h = _findHeader(pl);
    if (h != null) header = h;
    if (header == null) continue;
    final cols = header.cols;
    if (h != null) columns = cols.map((c) => '${c.label}=${c.role.name}').join(', ');
    final body = pl
        .where((l) => h == null || l.first.top > h.bottom - 1)
        .where((l) => !_footerRe.hasMatch(_lineText(l).trim()))
        .where((l) {
          // repeated header on pages where detection failed
          final t = _lineText(l).toLowerCase();
          return _headerWords.where(t.contains).length < 3 || l.any((w) => parseAmountToken(w.text) != null);
        })
        .toList();
    if (body.isEmpty) continue;
    final segs = _segments(body);
    Role roleFor(PdfWord w) {
      (double, double)? seg;
      for (final s in segs) {
        if (w.cx >= s.$1 - 0.5 && w.cx <= s.$2 + 0.5) {
          seg = s;
          break;
        }
      }
      var cands = cols;
      final sg = seg;
      if (sg != null) {
        final inSeg = cols.where((c) => c.cx >= sg.$1 - 8 && c.cx <= sg.$2 + 8).toList();
        if (inSeg.isNotEmpty) cands = inSeg;
      }
      var best = cands.first;
      for (final c in cands) {
        if ((c.cx - w.cx).abs() < (best.cx - w.cx).abs()) best = c;
      }
      // a column whose segment holds no header: use the nearest header to the segment
      if (sg != null && !cols.any((c) => c.cx >= sg.$1 - 8 && c.cx <= sg.$2 + 8)) {
        final sc = (sg.$1 + sg.$2) / 2;
        for (final c in cols) {
          if ((c.cx - sc).abs() < (best.cx - sc).abs()) best = c;
        }
      }
      return best.role;
    }

    for (final l in body) {
      for (final w in l) {
        final r = roleFor(w);
        roleOfWord[w] = r;
        roleMaxRight[r] = math.max(roleMaxRight[r] ?? 0, w.right);
      }
    }
    bodyByPage[p] = body;
    // anchors: date in the first date column
    // first date column only (value/post date columns repeat the date)
    final dateCols = cols.where((c) => c.role == Role.date).toList();
    final firstDate = dateCols.isEmpty ? null : dateCols.first;
    List<PdfWord> dateWords(_Line l) {
      final ws = l.where((w) => roleOfWord[w] == Role.date).toList();
      if (dateCols.length < 2 || firstDate == null) return ws;
      // keep words closer to the first date column than to the others
      return ws.where((w) {
        var best = dateCols.first;
        for (final c in dateCols) {
          if ((c.cx - w.cx).abs() < (best.cx - w.cx).abs()) best = c;
        }
        return identical(best, firstDate);
      }).toList();
    }

    for (var i = 0; i < body.length; i++) {
      final ws = dateWords(body[i]);
      DateTime? d;
      for (var j = 0; j < ws.length && d == null; j++) {
        d = _dateAt(ws, j)?.$1;
      }
      if (d == null && i + 1 < body.length) d = _splitDate(ws, dateWords(body[i + 1]));
      if (d != null) anchors.add(_Anchor(p, i, d));
    }
  }
  if (header == null) return null;
  _partition(bodyByPage, anchors, (l) => l.where((w) => roleOfWord[w] == Role.details).map((w) => w.text).join(' '));
  anchors.sort((a, b) => a.page != b.page ? a.page.compareTo(b.page) : a.lineIdx.compareTo(b.lineIdx));

  final roles = header.cols.map((c) => c.role).toSet();
  final upiColumns = roles.contains(Role.payeeVpa) || roles.contains(Role.payerVpa);
  final rows = <ParsedRow>[];
  var failed = 0;
  var unknownDirection = 0;
  const moneyRoles = {Role.date, Role.time, Role.debit, Role.credit, Role.amount, Role.balance};
  for (final a in anchors) {
    String? text(Role r) {
      final ls = <List<PdfWord>>[];
      for (final l in a.lines) {
        final ws = l.where((w) => roleOfWord[w] == r).toList();
        if (ws.isNotEmpty) ls.add(ws);
      }
      if (ls.isEmpty) return null;
      return _clean(_joinWrapped(ls, roleMaxRight[r] ?? 0));
    }

    List<Amount> amounts(Role r) => [
      for (final l in a.lines)
        for (final w in l)
          if (roleOfWord[w] == r) ?parseAmountToken(w.text, relaxed: true),
    ];

    final status = text(Role.status);
    if (status != null && _failedRe.hasMatch(status)) {
      failed++;
      continue;
    }
    final dr = amounts(Role.debit), cr = amounts(Role.credit), am = amounts(Role.amount), bal = amounts(Role.balance);
    var debit = dr.isEmpty ? 0.0 : dr.first.value;
    var credit = cr.isEmpty ? 0.0 : cr.first.value;
    final type = text(Role.type);
    final details = text(Role.details);
    if (am.isNotEmpty && debit == 0 && credit == 0) {
      bool? isDr = am.first.isDebit;
      if (isDr == null && type != null) {
        if (_creditWordRe.hasMatch(type)) isDr = false;
        if (_debitWordRe.hasMatch(type)) isDr = true;
      }
      isDr ??= _directionFromText('${details ?? ''} ${text(Role.remarks) ?? ''}');
      // any other column of the row ("Mode: UPI CR", a payer name column, ...)
      isDr ??= _directionFromText(
        [
          for (final l in a.lines)
            for (final w in l)
              if (!moneyRoles.contains(roleOfWord[w])) w.text,
        ].join(' '),
      );
      if (isDr == null && !roles.contains(Role.balance) && am.first.value > 0) unknownDirection++;
      if (isDr == false) {
        credit = am.first.value;
      } else {
        debit = am.first.value; // resolved by balance below when unknown
      }
    }
    if (debit == 0 && credit == 0) continue; // opening balance line etc.
    final isCredit = credit > 0 && debit == 0;
    final payee = _clean(text(isCredit && roles.contains(Role.payer) ? Role.payer : Role.payee));
    final vpa = _clean(text(isCredit && roles.contains(Role.payerVpa) ? Role.payerVpa : Role.payeeVpa));
    final remarks = text(Role.remarks);
    final narration = details ?? [payee, vpa, remarks].whereType<String>().join(' · ');
    rows.add(
      ParsedRow(
        a.date,
        narration,
        _r2(debit),
        _r2(credit),
        bal.isEmpty ? null : (bal.first.isDebit == true ? -bal.first.value : bal.first.value),
        payee: payee,
        upiId: vpa?.replaceAll(' ', ''),
        note: remarks,
        ref: _clean(text(Role.ref)),
      ),
    );
  }
  var ordered = _chronological(rows);
  // single amount column with unknown direction: fix with the running balance
  ordered = _fixDirectionsWithBalance(ordered).map((r) => r.payee == null ? _enrichFreeText(r) : r).toList();
  return _Result(
    'table',
    ordered,
    _countMismatches(ordered),
    failed,
    hasBalance: roles.contains(Role.balance),
    upiColumns: upiColumns,
    columns: columns,
    warnings: [
      if (unknownDirection > 0)
        '$unknownDirection payment(s) had no money-in/money-out direction and were counted as spent – please review them.',
    ],
  );
}

List<ParsedRow> _fixDirectionsWithBalance(List<ParsedRow> rows) {
  final out = <ParsedRow>[];
  double? prev;
  for (final r in rows) {
    var row = r;
    if (prev != null && r.balance != null) {
      final amt = r.debit > 0 ? r.debit : r.credit;
      if ((prev - r.debit + r.credit - r.balance!).abs() > 0.05) {
        if ((prev + amt - r.balance!).abs() <= 0.05) {
          row = ParsedRow(
            r.date,
            r.narration,
            0,
            amt,
            r.balance,
            payee: r.payee,
            upiId: r.upiId,
            note: r.note,
            ref: r.ref,
          );
        } else if ((prev - amt - r.balance!).abs() <= 0.05) {
          row = ParsedRow(
            r.date,
            r.narration,
            amt,
            0,
            r.balance,
            payee: r.payee,
            upiId: r.upiId,
            note: r.note,
            ref: r.ref,
          );
        }
      }
    }
    if (r.balance != null) prev = r.balance;
    out.add(row);
  }
  return out;
}

// ---------------------------------------------------------------- strategy 2: lines

_Result _lineStrategy(List<_Line> lines) {
  final byPage = <int, List<_Line>>{};
  for (final l in lines) {
    if (_footerRe.hasMatch(_lineText(l).trim())) continue;
    byPage.putIfAbsent(l.first.page, () => []).add(l);
  }
  final anchors = <_Anchor>[];
  for (final p in byPage.keys) {
    final ls = byPage[p]!;
    for (var i = 0; i < ls.length; i++) {
      final l = ls[i];
      // date within the first few tokens, amount somewhere on the line (or the next line)
      DateTime? d;
      for (var j = 0; j < math.min(3, l.length) && d == null; j++) {
        d = _dateAt(l, j)?.$1;
      }
      if (d == null && i + 1 < ls.length) d = _splitDate(l, ls[i + 1]);
      if (d == null) continue;
      final hasAmt =
          l.any((w) => parseAmountToken(w.text) != null) ||
          (i + 1 < ls.length &&
              parseDate(ls[i + 1].first.text) == null &&
              ls[i + 1].any((w) => parseAmountToken(w.text) != null));
      if (!hasAmt) continue;
      anchors.add(_Anchor(p, i, d));
    }
  }
  _partition(byPage, anchors, _lineText);
  anchors.sort((a, b) => a.page != b.page ? a.page.compareTo(b.page) : a.lineIdx.compareTo(b.lineIdx));

  // Build raw rows: amounts in reading order + remaining text.
  final raws = <(DateTime, List<Amount>, String)>[];
  var failed = 0;
  for (final a in anchors) {
    final amts = <Amount>[];
    final txt = <String>[];
    var skippedDate = false;
    var isSuccess = false;
    double? amountLeft;
    final statusWords = <(PdfWord, bool)>[]; // (word, alone on its line)
    for (final l in a.lines) {
      for (var i = 0; i < l.length; i++) {
        final w = l[i];
        if (_isStatusCell(l, i)) statusWords.add((w, l.length == 1));
        if (_successRe.hasMatch(w.text)) isSuccess = true;
        if (!skippedDate) {
          final d = _dateAt(l, i);
          if (d != null) {
            i += d.$2 - 1;
            skippedDate = true;
            continue;
          }
        }
        final am = parseAmountToken(w.text);
        if (am != null) {
          amts.add(am);
          amountLeft = math.min(amountLeft ?? w.left, w.left);
        } else if (!_timeRe.hasMatch(w.text) && w.text != '-' && parseDate(w.text) == null) {
          txt.add(w.text);
        }
      }
    }
    if (amts.isEmpty) continue;
    final text = txt.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    // A status word right of the amount is a status column and always wins ("course completed ₹20 FAILED").
    // Elsewhere it counts only when the row has no success word, and a line holding nothing but "pending"
    // is a wrapped note, never a status.
    final inStatusColumn = statusWords.any((s) => amountLeft != null && s.$1.left > amountLeft);
    final isFailed = inStatusColumn || (!isSuccess && statusWords.any((s) => !s.$2));
    if (isFailed) {
      failed++;
      continue;
    }
    raws.add((a.date, amts, text));
  }
  // "Opening Balance 12,345.00", "B/F", "Closing balance": a balance, not a payment.
  final good = raws.where((r) => !_balanceLineRe.hasMatch(r.$3)).toList();

  // Interpretation A: last amount = balance, the one before = transaction amount.
  List<ParsedRow> withBalance(List<(DateTime, List<Amount>, String)> rs) {
    final out = <ParsedRow>[];
    double? prev;
    for (final r in rs) {
      if (r.$2.length < 2) {
        final a = r.$2.first;
        if (a.value <= 0) continue;
        final dr = a.isDebit ?? _directionFromText(r.$3) ?? true;
        out.add(ParsedRow(r.$1, r.$3, dr ? a.value : 0, dr ? 0 : a.value, null));
        continue;
      }
      final bal = r.$2.last.value;
      // SBI-like "debit credit balance": the non-zero one before balance
      final cands = r.$2.sublist(0, r.$2.length - 1).where((a) => a.value > 0).toList();
      if (cands.isEmpty) {
        prev = bal; // no non-zero amount before the balance: nothing was paid
        continue;
      }
      final amt = cands.last.value;
      bool? dr = cands.last.isDebit;
      if (prev != null) {
        if ((prev - amt - bal).abs() <= 0.05) dr = true;
        if ((prev + amt - bal).abs() <= 0.05) dr = false;
      }
      dr ??= _directionFromText(r.$3) ?? true;
      out.add(ParsedRow(r.$1, r.$3, dr ? amt : 0, dr ? 0 : amt, bal));
      prev = bal;
    }
    return out;
  }

  // Interpretation B: first amount is the transaction, no balance.
  List<ParsedRow> noBalance(List<(DateTime, List<Amount>, String)> rs) => [
    for (final r in rs)
      if (r.$2.first.value > 0)
        () {
          final a = r.$2.first;
          final dr = a.isDebit ?? _directionFromText(r.$3) ?? true;
          return ParsedRow(r.$1, r.$3, dr ? a.value : 0, dr ? 0 : a.value, null);
        }(),
  ];

  var chrono = good.length >= 2 && good.first.$1.isAfter(good.last.$1) ? good.reversed.toList() : good;
  var a = withBalance(chrono);
  if (good.length >= 2 && good.first.$1 == good.last.$1) {
    // all on one date: keep the order whose running balance checks out
    final rev = good.reversed.toList();
    final b = withBalance(rev);
    if (_countMismatches(b) < _countMismatches(a)) {
      chrono = rev;
      a = b;
    }
  }
  final consistent = a.length < 2 ? 0 : a.length - 1 - _countMismatches(a);
  final multi = chrono.where((r) => r.$2.length >= 2).length;
  final useA = multi >= chrono.length * 0.6 && consistent >= (a.length - 1) * 0.6;
  final rows = (useA ? a : noBalance(chrono)).map(_enrichFreeText).toList();
  return _Result('lines', rows, useA ? _countMismatches(rows) : 0, failed, hasBalance: useA);
}

final _balanceLineRe = RegExp(
  r'^(?:opening|closing)\s+bal|\b(?:b/f|c/f|brought\s+forward|carried\s+forward|balance\s+forward)\b',
  caseSensitive: false,
);
final _statusWordRe = RegExp(
  r'^(failed|failure|declined|rejected|pending|cancell?ed|expired|reversed|unsuccessful|timed\s?out)\.?$',
  caseSensitive: false,
);

final _successRe = RegExp(r'^(success|successful|completed)\.?$', caseSensitive: false);

/// Whether word [i] of line [l] is a failed/pending status rather than part of a note such as
/// "pending rent": the status word sits alone in its cell (a column gap on both sides) or follows
/// a "Status" label.
bool _isStatusCell(_Line l, int i) {
  final w = l[i];
  if (!_statusWordRe.hasMatch(w.text)) return false;
  if (i > 0 && RegExp(r'^status:?$', caseSensitive: false).hasMatch(l[i - 1].text)) return true;
  final gap = math.max(4.0, w.height * 0.8);
  final aloneLeft = i == 0 || w.left - l[i - 1].right > gap;
  final aloneRight = i == l.length - 1 || l[i + 1].left - w.right > gap;
  return aloneLeft && aloneRight;
}

/// Pulls payee / VPA out of free text ("Paid to SHUKRIYA BAKERY", "x@ybl").
ParsedRow _enrichFreeText(ParsedRow r) {
  if (r.narration.toUpperCase().contains('UPI/')) return r; // bank UPI narration – parsed later
  final vpa = RegExp(r'[\w.\-]+@[\w.\-]+').firstMatch(r.narration)?.group(0);
  String? payee;
  final m = RegExp(
    r'(?:paid to|sent to|received from|transfer to|transfer from|payment to|payment from)\s+(.+?)(?:\s+(?:transaction|txn|utr|ref|upi)\b|$)',
    caseSensitive: false,
  ).firstMatch(r.narration);
  if (m != null) payee = _clean(m.group(1));
  return ParsedRow(
    r.date,
    r.narration,
    r.debit,
    r.credit,
    r.balance,
    payee: payee ?? r.payee,
    upiId: vpa ?? r.upiId,
    note: r.note,
    ref: r.ref,
  );
}

double _r2(double v) => (v * 100).roundToDouble() / 100;
