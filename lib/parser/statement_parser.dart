/// Layout-aware bank statement table parser.
///
/// Works on positioned words (as extracted from a PDF) instead of plain text,
/// because statement tables wrap the "Details" column over many lines and
/// plain text extraction scrambles which line belongs to which row.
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
}

class ParsedRow {
  final DateTime date;
  final String narration;
  final double debit;
  final double credit;
  final double? balance;
  ParsedRow(this.date, this.narration, this.debit, this.credit, this.balance);
  @override
  String toString() => '$date | $narration | -$debit +$credit = $balance';
}

class ParseResult {
  final List<ParsedRow> rows;
  final String? accountHint; // e.g. last 4 digits of the account number
  final String? bankName;
  final int balanceMismatches;
  final List<String> warnings;
  ParseResult(this.rows, {this.accountHint, this.bankName, this.balanceMismatches = 0, this.warnings = const []});
}

enum _Role { date, details, ref, debit, credit, amount, balance, other }

class _Col {
  final _Role role;
  final double left, right;
  _Col(this.role, this.left, this.right);
  double get cx => (left + right) / 2;
}

final _dateRe = RegExp(r'^(\d{1,2})[\/\-\.](\d{1,2}|[A-Za-z]{3})[\/\-\.](\d{2,4})$');
final _dateSpacedRe = RegExp(r'^(\d{1,2})\s+([A-Za-z]{3})\s+(\d{2,4})$');
final _amountRe = RegExp(r'^-?[\d,]+\.\d{1,2}(\s*\(?(Cr|Dr|CR|DR)\)?)?$');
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

DateTime? parseDate(String s) {
  s = s.trim();
  final m = _dateRe.firstMatch(s) ?? _dateSpacedRe.firstMatch(s);
  if (m == null) return null;
  final d = int.parse(m.group(1)!);
  final mo = int.tryParse(m.group(2)!) ?? _months[m.group(2)!.toLowerCase()];
  var y = int.parse(m.group(3)!);
  if (mo == null || mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  if (y < 100) y += 2000;
  return DateTime(y, mo, d);
}

double? parseAmount(String s) {
  final t = s.trim();
  if (!_amountRe.hasMatch(t)) return null;
  return double.tryParse(t.replaceAll(RegExp(r'[^\d.\-]'), ''));
}

_Role _roleOf(String label) {
  final l = label.toLowerCase();
  if (l.contains('balance')) return _Role.balance;
  if (l.contains('debit') || l.contains('withdrawal') || RegExp(r'\bdr\b').hasMatch(l)) return _Role.debit;
  if (l.contains('credit') || l.contains('deposit') || RegExp(r'\bcr\b').hasMatch(l)) return _Role.credit;
  if (l.contains('details') ||
      l.contains('narration') ||
      l.contains('description') ||
      l.contains('particulars') ||
      l.contains('remarks') ||
      l.contains('transaction')) {
    return _Role.details;
  }
  if (l.contains('ref') || l.contains('cheque') || l.contains('chq')) return _Role.ref;
  if (l.contains('date') || l.contains('dt')) return _Role.date;
  if (l.contains('amount')) return _Role.amount;
  return _Role.other;
}

/// Groups words into visual lines (same page, overlapping vertical span).
List<List<PdfWord>> _lines(List<PdfWord> words) {
  final sorted = [...words]
    ..sort((a, b) {
      final c = a.page.compareTo(b.page);
      if (c != 0) return c;
      final d = a.cy.compareTo(b.cy);
      return d != 0 ? d : a.left.compareTo(b.left);
    });
  final out = <List<PdfWord>>[];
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

/// Finds the table header on a page and derives column positions.
List<_Col>? _findHeader(List<PdfWord> pageWords) {
  final bal = pageWords.where((w) => w.text.toLowerCase().contains('balance')).toList();
  for (final b in bal) {
    final band = pageWords.where((w) => (w.cy - b.cy).abs() < 22).toList();
    final labels = band.map((w) => w.text.toLowerCase()).join(' ');
    final hasDebit = RegExp(r'debit|withdrawal').hasMatch(labels);
    final hasCredit = RegExp(r'credit|deposit').hasMatch(labels);
    final hasDate = labels.contains('date') || labels.contains(' dt');
    if (!(hasDate && (hasDebit || hasCredit || labels.contains('amount')))) continue;
    // Skip header-band words that are just currency glyphs / blanks.
    final ws = band.where((w) => w.text.trim().length > 1 || RegExp(r'\w').hasMatch(w.text)).toList()
      ..sort((a, b) => a.left.compareTo(b.left));
    // Cluster header words that overlap horizontally (multi-line headers).
    final clusters = <List<PdfWord>>[];
    for (final w in ws) {
      final hit = clusters.where((c) {
        final l = c.map((e) => e.left).reduce(math.min);
        final r = c.map((e) => e.right).reduce(math.max);
        return w.left < r + 3 && w.right > l - 3;
      }).toList();
      if (hit.isEmpty) {
        clusters.add([w]);
      } else {
        hit.first.add(w);
      }
    }
    final cols = <_Col>[];
    for (final c in clusters) {
      c.sort((a, b) => a.cy != b.cy ? a.cy.compareTo(b.cy) : a.left.compareTo(b.left));
      final label = c.map((e) => e.text).join(' ');
      cols.add(_Col(_roleOf(label), c.map((e) => e.left).reduce(math.min), c.map((e) => e.right).reduce(math.max)));
    }
    cols.sort((a, b) => a.cx.compareTo(b.cx));
    // Merge neighbouring clusters with the same non-date role (e.g. "₹" + "Debit").
    final merged = <_Col>[];
    for (final c in cols) {
      if (merged.isNotEmpty && merged.last.role == c.role && c.role != _Role.date) {
        final p = merged.removeLast();
        merged.add(_Col(c.role, math.min(p.left, c.left), math.max(p.right, c.right)));
      } else if (c.role == _Role.other && c.right - c.left < 12) {
        continue; // stray glyph
      } else {
        merged.add(c);
      }
    }
    if (merged.any((c) => c.role == _Role.balance)) {
      return merged;
    }
  }
  return null;
}

class _HeaderInfo {
  final List<_Col> cols;
  final double bottom; // y below which data starts
  _HeaderInfo(this.cols, this.bottom);
}

ParseResult parseStatementWords(List<PdfWord> words) {
  final warnings = <String>[];
  final pages = <int, List<PdfWord>>{};
  for (final w in words) {
    if (w.text.trim().isEmpty) continue;
    pages.putIfAbsent(w.page, () => []).add(w);
  }
  final pageIdx = pages.keys.toList()..sort();

  // ---- Statement meta (account / bank) from all text.
  final allText = _lines(words).map((l) => l.map((w) => w.text).join(' ')).join('\n');
  String? accountHint;
  final acc = RegExp(
    r'(?:account|a/c|ac)\s*(?:no|number|num)?\.?\s*:?\s*([X\*\d][X\*\d\s-]{5,})',
    caseSensitive: false,
  ).firstMatch(allText);
  if (acc != null) {
    final digits = acc.group(1)!.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.length >= 4) accountHint = digits.substring(digits.length - 4);
  }
  String? bankName;
  final lower = allText.toLowerCase();
  const banks = {
    'state bank of india': 'SBI',
    'hdfc bank': 'HDFC',
    'icici bank': 'ICICI',
    'axis bank': 'Axis',
    'kotak': 'Kotak',
    'bank of baroda': 'BoB',
    'canara bank': 'Canara',
    'punjab national': 'PNB',
    'union bank': 'Union',
    'yes bank': 'Yes',
    'idfc': 'IDFC',
    'indusind': 'IndusInd',
    'federal bank': 'Federal',
  };
  for (final e in banks.entries) {
    if (lower.contains(e.key)) {
      bankName = e.value;
      break;
    }
  }
  if (bankName == null && RegExp(r'\bsbi\b|sbin0').hasMatch(lower)) bankName = 'SBI';

  // ---- Per page: anchors (transaction dates), amounts, detail lines.
  _HeaderInfo? header;
  final anchors = <_Anchor>[];
  final detailLinesByPage = <int, List<_DLine>>{};
  final pendingAmounts = <_Amt>[];

  for (final p in pageIdx) {
    final pw = pages[p]!;
    final cols = _findHeader(pw);
    double top = -1;
    if (cols != null) {
      final balWord = pw.firstWhere(
        (w) =>
            w.text.toLowerCase().contains('balance') && w.left <= cols.last.right + 1 && w.right >= cols.first.left - 1,
      );
      final headerBand = pw.where((w) => (w.cy - balWord.cy).abs() < 22);
      top = headerBand.map((w) => w.bottom).reduce(math.max);
      header = _HeaderInfo(cols, top);
    } else if (header == null) {
      continue; // no table yet (cover page etc.)
    }
    final cols2 = header.cols;
    final detailsCol = cols2.firstWhere(
      (c) => c.role == _Role.details,
      orElse: () => cols2.firstWhere((c) => c.role == _Role.other, orElse: () => cols2[cols2.length ~/ 2]),
    );
    final di = cols2.indexOf(detailsCol);
    // Details region: from right edge of the date columns before it, up to the
    // midpoint between its centre and the next column's centre.
    final detailsRightBound = di + 1 < cols2.length ? (detailsCol.cx + cols2[di + 1].cx) / 2 : double.infinity;
    final dateCols = cols2.sublist(0, di).where((c) => c.role == _Role.date).toList();
    final dateRightBound = dateCols.isEmpty ? detailsCol.left - 4 : dateCols.last.right;

    final body = pw.where((w) => w.top > top).toList();
    final lines = _lines(body);
    final dlines = <_DLine>[];
    for (final line in lines) {
      final text = line.map((w) => w.text).join(' ').trim();
      if (RegExp(r'^page\s*(no\.?)?\s*:?\s*\d+', caseSensitive: false).hasMatch(text)) continue;

      // Dates on the far left = transaction anchors.
      DateTime? date;
      final used = <PdfWord>{};
      for (var i = 0; i < line.length && date == null; i++) {
        final w = line[i];
        if (w.cx >= detailsCol.left) break;
        date = parseDate(w.text);
        if (date != null) {
          used.add(w);
        } else if (i + 2 < line.length) {
          date = parseDate(line.sublist(i, i + 3).map((x) => x.text).join(' '));
          if (date != null) used.addAll(line.sublist(i, i + 3));
        }
      }
      // Other date words left of details (value/post date) are not details.
      for (final w in line) {
        if (w.cx < detailsCol.left && parseDate(w.text) != null) used.add(w);
      }

      final dWords = line
          .where((w) => !used.contains(w) && w.cx >= dateRightBound && w.left < detailsRightBound)
          .toList();
      final aWords = line.where((w) => w.left >= detailsRightBound).toList();

      if (date != null) {
        anchors.add(_Anchor(p, line.first.cy, date, line.first.height));
      }
      if (dWords.isNotEmpty) {
        dlines.add(
          _DLine(
            p,
            dWords.first.cy,
            dWords.first.height,
            dWords.map((w) => w.left).reduce(math.min),
            dWords.map((w) => w.right).reduce(math.max),
            dWords.map((w) => w.text).join(' '),
          ),
        );
      }
      for (final w in aWords) {
        final amt = parseAmount(w.text);
        if (amt == null) continue;
        // nearest amount-ish column by centre
        _Col? best;
        for (final c in cols2) {
          if (c.role == _Role.details || c.role == _Role.date || c.role == _Role.other) continue;
          if (best == null || (c.cx - w.cx).abs() < (best.cx - w.cx).abs()) best = c;
        }
        if (best == null) continue;
        final isDrSuffix = RegExp(r'dr\)?$', caseSensitive: false).hasMatch(w.text.trim());
        pendingAmounts.add(_Amt(p, w.cy, best.role, amt, isDrSuffix));
      }
    }
    detailLinesByPage[p] = dlines;
  }

  // ---- Attach amounts to nearest anchor on the same page.
  for (final a in pendingAmounts) {
    _Anchor? best;
    for (final an in anchors) {
      if (an.page != a.page) continue;
      if (best == null || (an.cy - a.cy).abs() < (best.cy - a.cy).abs()) best = an;
    }
    if (best == null || (best.cy - a.cy).abs() > best.h * 3) continue;
    switch (a.role) {
      case _Role.debit:
        best.debit ??= a.value.abs();
      case _Role.credit:
        best.credit ??= a.value.abs();
      case _Role.balance:
        best.balance ??= a.drSuffix ? -a.value : a.value;
      case _Role.amount:
        best.amount ??= a.value;
        best.amountDr = a.drSuffix || a.value < 0;
      default:
        break;
    }
  }

  // ---- Assign detail lines to anchors.
  final allDLines = <double>[];
  for (final l in detailLinesByPage.values) {
    for (var i = 1; i < l.length; i++) {
      allDLines.add(l[i].cy - l[i - 1].cy);
    }
  }
  allDLines.sort();
  final medianGap = allDLines.isEmpty ? 10.0 : allDLines[allDLines.length ~/ 2];

  final prefixRe = RegExp(
    r'^(WDL|DEP|TO |BY |ATM|CSH|CASH|NEFT|IMPS|RTGS|INB|DEBIT|CREDIT|REV|INT|UPI|POS|ACH|NACH|ECS|CHQ|CLG|SBI|BULK)',
    caseSensitive: false,
  );

  for (final p in detailLinesByPage.keys) {
    final dl = detailLinesByPage[p]!;
    final pa = anchors.where((a) => a.page == p).toList()..sort((a, b) => a.cy.compareTo(b.cy));
    if (dl.isEmpty) continue;
    if (pa.isEmpty) {
      // whole page of continuation (rare) -> previous anchor
      final prev = anchors.where((a) => a.page < p).toList();
      if (prev.isNotEmpty) prev.last.lines.addAll(dl);
      continue;
    }
    int nearest(double y) {
      var bi = 0;
      for (var i = 1; i < dl.length; i++) {
        if ((dl[i].cy - y).abs() < (dl[bi].cy - y).abs()) bi = i;
      }
      return bi;
    }

    final idx = pa.map((a) => nearest(a.cy)).toList();
    double score(int s) {
      // s = index of the first line of the next group
      final gap = dl[s].cy - dl[s - 1].cy;
      return gap + (prefixRe.hasMatch(dl[s].text) ? medianGap * 0.6 : 0);
    }

    // Lines before the first anchor's line: maybe continuation of the previous page's last row.
    var start = 0;
    if (idx[0] > 0) {
      final prevAnchors = anchors.where((a) => a.page < p).toList();
      if (prevAnchors.isNotEmpty) {
        var bestS = 0;
        var bestScore = medianGap * 1.25; // only split if there's a clear row break
        for (var s = 1; s <= idx[0]; s++) {
          final sc = score(s);
          if (sc > bestScore) {
            bestScore = sc;
            bestS = s;
          }
        }
        // If the very first line looks like a fresh transaction, nothing continues.
        if (prefixRe.hasMatch(dl[0].text)) bestS = 0;
        prevAnchors.last.lines.addAll(dl.sublist(0, bestS));
        start = bestS;
      }
    }
    for (var i = 0; i < pa.length; i++) {
      int end;
      if (i + 1 < pa.length) {
        var lo = idx[i] + 1, hi = idx[i + 1];
        if (hi < lo) {
          end = lo; // two anchors share a line; give it to the first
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
        // last anchor on the page: take following lines until a big gap (footer)
        end = idx[i] + 1;
        while (end < dl.length && dl[end].cy - dl[end - 1].cy < medianGap * 2.5) {
          end++;
        }
      }
      if (end > start) pa[i].lines.addAll(dl.sublist(start, math.min(end, dl.length)));
      start = math.max(start, end);
    }
  }

  // ---- Build rows.
  anchors.sort((a, b) => a.page != b.page ? a.page.compareTo(b.page) : a.cy.compareTo(b.cy));
  final rows = <ParsedRow>[];
  double? prevBal;
  var mismatches = 0;
  for (final a in anchors) {
    var debit = a.debit ?? 0, credit = a.credit ?? 0;
    if (a.amount != null) {
      if (a.amountDr) {
        debit = a.amount!.abs();
      } else {
        credit = a.amount!.abs();
      }
    }
    final narr = _joinLines(a.lines);
    if (debit == 0 && credit == 0) {
      // derive from balance movement if possible
      if (prevBal != null && a.balance != null) {
        final d = a.balance! - prevBal;
        if (d < 0) {
          debit = -d;
        } else {
          credit = d;
        }
      }
      if (debit == 0 && credit == 0) {
        // Not a transaction row (e.g. opening balance / "B/F" line).
        if (a.balance != null) prevBal = a.balance;
        continue;
      }
    }
    if (a.amount != null && !a.amountDr && prevBal != null && a.balance != null) {
      // single "amount" column without Dr/Cr marker: use balance direction
      if ((prevBal - a.amount! - a.balance!).abs() < 0.01) {
        debit = a.amount!.abs();
        credit = 0;
      }
    }
    if (prevBal != null && a.balance != null) {
      if ((prevBal - debit + credit - a.balance!).abs() > 0.05) mismatches++;
    }
    if (a.balance != null) prevBal = a.balance;
    rows.add(ParsedRow(a.date, narr, _r2(debit), _r2(credit), a.balance));
  }
  if (rows.isEmpty) warnings.add('No transactions found. Is this a bank statement PDF?');
  if (mismatches > 0) {
    warnings.add('$mismatches row(s) did not match the running balance – please review them.');
  }
  return ParseResult(
    rows,
    accountHint: accountHint,
    bankName: bankName,
    balanceMismatches: mismatches,
    warnings: warnings,
  );
}

double _r2(double v) => (v * 100).roundToDouble() / 100;

String _joinLines(List<_DLine> lines) {
  if (lines.isEmpty) return '';
  final maxRight = lines.map((l) => l.right).reduce(math.max);
  final buf = StringBuffer(lines.first.text);
  for (var i = 1; i < lines.length; i++) {
    final prev = lines[i - 1];
    final charW = prev.text.isEmpty ? 4.0 : (prev.right - prev.left) / prev.text.length;
    // A line that reaches (almost) the column edge was hard-wrapped mid-word.
    final hardWrap = maxRight - prev.right < charW * 2.5 && !prev.text.endsWith(' ');
    buf.write(hardWrap ? '' : ' ');
    buf.write(lines[i].text);
  }
  return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

class _Anchor {
  final int page;
  final double cy;
  final DateTime date;
  final double h;
  double? debit, credit, balance, amount;
  bool amountDr = false;
  final lines = <_DLine>[];
  _Anchor(this.page, this.cy, this.date, this.h);
}

class _DLine {
  final int page;
  final double cy, h, left, right;
  final String text;
  _DLine(this.page, this.cy, this.h, this.left, this.right, this.text);
}

class _Amt {
  final int page;
  final double cy;
  final _Role role;
  final double value;
  final bool drSuffix;
  _Amt(this.page, this.cy, this.role, this.value, this.drSuffix);
}
