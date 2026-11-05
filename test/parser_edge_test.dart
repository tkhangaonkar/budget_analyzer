// Edge cases of the statement parser, built from synthetic positioned words (no PDF needed).
// docs/PLAN.md A1 items 9, 10, 11 and 16, plus the A3 "newest-first, all on one date" case.
import 'package:budget_analyzer/parser/narration.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _charW = 5.0, _space = 2.5, _h = 10.0, _lineGap = 14.0;

/// Lays out [rows] as a table: each row is a list of cells, cell i starts at x = [xs][i].
/// A cell's words are separated by one normal space; an empty cell draws nothing.
List<PdfWord> layout(List<double> xs, List<List<String>> rows, {double top = 60}) {
  final out = <PdfWord>[];
  for (var r = 0; r < rows.length; r++) {
    final y = top + r * _lineGap;
    for (var c = 0; c < rows[r].length; c++) {
      var x = xs[c];
      for (final w in rows[r][c].split(' ').where((w) => w.isNotEmpty)) {
        final right = x + w.length * _charW;
        out.add(PdfWord(0, x, y, right, y + _h, w));
        x = right + _space;
      }
    }
  }
  return out;
}

void main() {
  group('A1-9: payee names containing "/"', () {
    const ms =
        'WDL TFR UPI/DR/664447357452/M/S SHARMA STORES/YESB/paytmqr60v/groc 0097690162095 AT 15454 INDUSTRIAL ESTATE';
    test('M/S payee keeps bank code, VPA and note in place', () {
      final n = parseNarration(ms);
      expect(n.bankCode, 'YESB');
      expect(n.upiId, 'paytmqr60v');
      expect(n.note, 'groc');
      expect(n.payee, 'M/S Sharma Stores');
      expect(n.payeeKey, 'upi:paytmqr60v');
    });
    test('payee with several slashes and a missing note', () {
      final n = parseNarration('DEP TFR UPI/CR/820992265294/A/B/C TRADERS/HDFC/abc.traders/UPI');
      expect(n.payee, 'A/B/C Traders');
      expect(n.bankCode, 'HDFC');
      expect(n.upiId, 'abc.traders');
      expect(n.note, isNull);
    });
    test('extra segments after an UPPER-case note keep the first bank code', () {
      for (final t in [
        'UPI/DR/123456789012/RAVI/SBIN/ravi.k/RENT/OCT1/x',
        'UPI/DR/123456789012/RAVI/SBIN/ravi.k/FOOD/ICIC/x',
      ]) {
        final n = parseNarration(t);
        expect(n.payee, 'Ravi', reason: t);
        expect(n.bankCode, 'SBIN', reason: t);
        expect(n.upiId, 'ravi.k', reason: t);
        expect(n.payeeKey, 'upi:ravi.k', reason: t);
      }
    });
    test('a payee part that looks like a bank code is still part of the payee', () {
      final n = parseNarration('UPI/DR/123456789012/RAM/SITA/YESB/ramsita.12/groc');
      expect(n.payee, 'Ram/sita');
      expect(n.bankCode, 'YESB');
      expect(n.upiId, 'ramsita.12');
      expect(n.note, 'groc');
    });
    test('extra segments after the note still read the first one as the note', () {
      final n = parseNarration('UPI/DR/123456789012/RAVI/SBIN/ravi.k/rent/extra/x');
      expect(n.payee, 'Ravi');
      expect(n.bankCode, 'SBIN');
      expect(n.upiId, 'ravi.k');
      expect(n.note, 'rent');
    });
  });

  group('A1-10: single Amount column, no Type, no sign, no Balance', () {
    const xs = [40.0, 120.0, 330.0, 430.0];
    List<PdfWord> statement() => layout(xs, [
      ['Date', 'Description', 'Mode', 'Amount'],
      ['01/10/2026', 'TEJAS S', 'UPI CR', '200.00'],
      ['02/10/2026', 'SHUKRIYA BAKERY', 'UPI DR', '15.00'],
      ['03/10/2026', 'RAKESH', 'UPI', '40.00'],
    ]);
    test('direction comes from any text in the row (here the Mode column)', () {
      final r = parseStatementWords(statement());
      expect(r.strategy, 'table');
      expect(r.rows.length, 3);
      expect(r.rows[0].credit, 200, reason: 'UPI CR is money received');
      expect(r.rows[0].debit, 0);
      expect(r.rows[1].debit, 15);
    });
    test('rows whose direction stays unknown are flagged in a warning', () {
      final r = parseStatementWords(statement());
      expect(r.rows[2].debit, 40);
      expect(r.warnings.where((w) => w.contains('1 payment(s)') && w.contains('direction')), hasLength(1));
    });
  });

  group('A1-11: line strategy with balance lines and zero amounts', () {
    const xs = [40.0, 120.0, 330.0, 430.0];
    List<PdfWord> statement() => layout(xs, [
      ['01/10/2026', 'Opening Balance', '', '10,000.00'],
      ['02/10/2026', 'UPI coffee', '50.00', '9,950.00'],
      ['03/10/2026', 'Salary credit', '1,000.00', '10,950.00'],
      ['04/10/2026', 'Service charge', '0.00', '10,950.00'],
      ['05/10/2026', 'Closing Balance', '', '10,950.00'],
    ]);
    test('opening/closing balance lines are not transactions', () {
      final r = parseStatementWords(statement());
      expect(r.strategy, 'lines');
      expect(r.rows.any((x) => x.narration.toLowerCase().contains('balance')), isFalse, reason: '${r.rows}');
      expect(r.rows.any((x) => x.debit == 10000 || x.debit == 10950), isFalse);
    });
    test('a row with no non-zero amount is dropped instead of becoming a 0/0 row', () {
      final r = parseStatementWords(statement());
      expect(r.rows.where((x) => x.debit == 0 && x.credit == 0), isEmpty, reason: '${r.rows}');
      expect(r.rows.length, 2);
      expect(r.rows[0].debit, 50);
      expect(r.rows[1].credit, 1000);
      expect(r.balanceMismatches, 0);
    });
    test('B/F and brought-forward lines are skipped too', () {
      final r = parseStatementWords(
        layout(xs, [
          ['01/10/2026', 'B/F', '', '500.00'],
          ['02/10/2026', 'UPI tea', '20.00', '480.00'],
          ['03/10/2026', 'UPI lunch', '80.00', '400.00'],
          ['04/10/2026', 'Balance carried forward', '', '400.00'],
        ]),
      );
      expect(r.rows.map((x) => x.debit), [20, 80]);
    });
  });

  group('A1-16: line strategy and "pending"/"failed" words', () {
    const xs = [40.0, 120.0, 330.0, 430.0];
    test('a note that merely contains "pending" is kept; a status cell is skipped', () {
      final r = parseStatementWords(
        layout(xs, [
          ['01/10/2026', 'Paid to RAVI pending rent', '₹5,000.00', 'SUCCESS'],
          ['02/10/2026', 'Paid to SHOP', '₹20.00', 'FAILED'],
          ['03/10/2026', 'Paid to TAJ CAFE failed attempt retry', '₹60.00', 'SUCCESS'],
          ['04/10/2026', 'Paid to MESS', '₹90.00', 'Pending'],
        ]),
      );
      expect(r.strategy, 'lines');
      expect(r.rows.map((x) => x.debit), [5000, 60]);
      expect(r.skippedFailed, 2);
    });
    test('a wrapped note line holding only "pending" fails neither its row nor the next one', () {
      final r = parseStatementWords(
        layout(xs, [
          ['01/10/2026', 'Paid to RAVI rent', '₹5,000.00', 'SUCCESS'],
          ['', 'pending'],
          ['02/10/2026', 'Paid to SHOP', '₹20.00', 'SUCCESS'],
        ]),
      );
      expect(r.strategy, 'lines');
      expect(r.rows.map((x) => x.debit), [5000, 20]);
      expect(r.skippedFailed, 0);
    });
  });

  test('A3: newest-first statement with every row on one date keeps the balance chain', () {
    final r = parseStatementWords(
      layout(
        [40.0, 120.0, 300.0, 370.0, 440.0],
        [
          ['Date', 'Details', 'Debit', 'Credit', 'Balance'],
          ['05/10/2026', 'UPI lunch', '80.00', '', '1,100.00'],
          ['05/10/2026', 'UPI salary', '', '1,000.00', '1,180.00'],
          ['05/10/2026', 'UPI tea', '20.00', '', '180.00'],
        ],
      ),
    );
    expect(r.rows.length, 3);
    expect(r.balanceMismatches, 0);
    expect(r.rows.first.narration, 'UPI tea');
    expect(r.rows.last.balance, 1100);
  });

  test('A3: the same newest-first, one-date statement without a header (line strategy)', () {
    final r = parseStatementWords(
      layout(
        [40.0, 120.0, 330.0, 430.0],
        [
          ['05/10/2026', 'UPI lunch', '80.00', '1,100.00'],
          ['05/10/2026', 'UPI salary', '1,000.00', '1,180.00'],
          ['05/10/2026', 'UPI tea', '20.00', '180.00'],
        ],
      ),
    );
    expect(r.strategy, 'lines');
    expect(r.rows.map((x) => x.narration), ['UPI tea', 'UPI salary', 'UPI lunch']);
    expect(r.rows.map((x) => x.credit), [0, 1000, 0]);
    expect(r.rows.last.balance, 1100);
    expect(r.balanceMismatches, 0);
  });
}
