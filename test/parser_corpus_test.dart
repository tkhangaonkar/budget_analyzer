// Table-driven corpus for the statement parser. Every narration and synthetic row set any test or review
// has used lives here, so a fix for one layout cannot silently break another. Rule (CODING_STANDARDS.md):
// a parser change adds its cases to these tables and keeps every existing row passing.
import 'package:budget_analyzer/parser/narration.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/layout.dart';

/// A bank narration and the fields it must give. `null` means "must be null".
class N {
  final String text;
  final String payee;
  final String? bank, upiId, key, note;
  final bool isUpi;
  const N(this.text, this.payee, this.bank, this.upiId, this.key, this.note, {this.isUpi = true});
}

const _tail = ' 0097690162095 AT 15454 INDUSTRIAL ESTATE KAKATI';

const narrations = <N>[
  // real SBI narrations (owner screenshots, test/parser_test.dart)
  N(
    'WDL TFR UPI/DR/664447357452/SHUKRIYA /YESB/paytmqr60v/coff$_tail',
    'Shukriya',
    'YESB',
    'paytmqr60v',
    'upi:paytmqr60v',
    'coff',
  ),
  N(
    'WDL TFR UPI/DR/664326414011/SANTHOSH S/YESB/paytm.s21p/UP$_tail',
    'Santhosh S',
    'YESB',
    'paytm.s21p',
    'upi:paytm.s21p',
    null,
  ),
  N(
    'DEP TFR UPI/CR/820992265294/TEJAS S /HDFC/8073733616/Paym$_tail',
    'Tejas S',
    'HDFC',
    '8073733616',
    'upi:8073733616',
    null,
  ),
  N(
    'WDL TFR UPI/DR/664450884005/RAKESH/FDRL/bharatpe.0/Pay To$_tail',
    'Rakesh',
    'FDRL',
    'bharatpe.0',
    'upi:bharatpe.0',
    null,
  ),
  N(
    'WDL TFR UPI/DR/664322450794/TAJ CAFE/YESB/q984159551/UPI$_tail',
    'Taj Cafe',
    'YESB',
    'q984159551',
    'upi:q984159551',
    null,
  ),
  N(
    'ATM WDL ATM CASH 1234 SBI KAKATI',
    'ATM WDL ATM CASH 1234 SBI KAKATI',
    null,
    null,
    'name:atm wdl atm cash 1234 sbi kakati',
    null,
    isUpi: false,
  ),
  // A1-9: payees containing "/" (1f6924d)
  N(
    'WDL TFR UPI/DR/664447357452/M/S SHARMA STORES/YESB/paytmqr60v/groc$_tail',
    'M/S Sharma Stores',
    'YESB',
    'paytmqr60v',
    'upi:paytmqr60v',
    'groc',
  ),
  N(
    'DEP TFR UPI/CR/820992265294/A/B/C TRADERS/HDFC/abc.traders/UPI',
    'A/B/C Traders',
    'HDFC',
    'abc.traders',
    'upi:abc.trader',
    null,
  ),
  N('UPI/DR/123456789012/RAM/SITA/YESB/ramsita.12/groc', 'Ram/sita', 'YESB', 'ramsita.12', 'upi:ramsita.12', 'groc'),
  // extra segments after the note (review of 1f6924d)
  N('UPI/DR/123456789012/RAVI/SBIN/ravi.k/rent/extra/x', 'Ravi', 'SBIN', 'ravi.k', 'upi:ravi.k', 'rent'),
  N('UPI/DR/123/RAVI/SBIN/ravi.k/RENT/OCT1/x', 'Ravi', 'SBIN', 'ravi.k', 'upi:ravi.k', 'rent'),
  N('UPI/DR/123/RAVI/SBIN/ravi.k/FOOD/ICIC/x', 'Ravi', 'SBIN', 'ravi.k', 'upi:ravi.k', 'food'),
];

/// Synthetic statement rows (cells at x = 40, 120, 330, 430) read by the line strategy, the debit (and,
/// when given, credit) of every row the parser must return, and how many rows it must skip as failed.
class R {
  final String name;
  final List<List<String>> rows;
  final List<double> debits, credits;
  final int failed;
  const R(this.name, this.rows, {this.debits = const [], this.credits = const [], this.failed = 0});
}

const rowSets = <R>[
  // A1-16 (1f6924d, 4c1f71c and its review)
  R(
    'note containing "pending"/"failed" vs status cells',
    [
      ['01/10/2026', 'Paid to RAVI pending rent', '₹5,000.00', 'SUCCESS'],
      ['02/10/2026', 'Paid to SHOP', '₹20.00', 'FAILED'],
      ['03/10/2026', 'Paid to TAJ CAFE failed attempt retry', '₹60.00', 'SUCCESS'],
      ['04/10/2026', 'Paid to MESS', '₹90.00', 'Pending'],
    ],
    debits: [5000, 60],
    failed: 2,
  ),
  R(
    'wrapped note line holding only "pending"',
    [
      ['01/10/2026', 'Paid to RAVI rent', '₹5,000.00', 'SUCCESS'],
      ['', 'pending'],
      ['02/10/2026', 'Paid to SHOP', '₹20.00', 'SUCCESS'],
    ],
    debits: [5000, 20],
  ),
  R(
    'FAILED status cell wins over "completed" in the note',
    [
      ['01/10/2026', 'Paid to ABC course completed', '₹20.00', 'FAILED'],
      ['02/10/2026', 'Paid to SHOP', '₹30.00', 'SUCCESS'],
    ],
    debits: [30],
    failed: 1,
  ),
  // A1-11 (1f6924d)
  R(
    'opening/closing balance and a zero row',
    [
      ['01/10/2026', 'Opening Balance', '', '10,000.00'],
      ['02/10/2026', 'UPI coffee', '50.00', '9,950.00'],
      ['03/10/2026', 'Salary credit', '1,000.00', '10,950.00'],
      ['04/10/2026', 'Service charge', '0.00', '10,950.00'],
      ['05/10/2026', 'Closing Balance', '', '10,950.00'],
    ],
    debits: [50, 0],
    credits: [0, 1000],
  ),
  R(
    'B/F and carried forward',
    [
      ['01/10/2026', 'B/F', '', '500.00'],
      ['02/10/2026', 'UPI tea', '20.00', '480.00'],
      ['03/10/2026', 'UPI lunch', '80.00', '400.00'],
      ['04/10/2026', 'Balance carried forward', '', '400.00'],
    ],
    debits: [20, 80],
  ),
  // PLAN A3 (1f6924d)
  R(
    'newest-first, all on one date',
    [
      ['05/10/2026', 'UPI lunch', '80.00', '1,100.00'],
      ['05/10/2026', 'UPI salary', '1,000.00', '1,180.00'],
      ['05/10/2026', 'UPI tea', '20.00', '180.00'],
    ],
    debits: [20, 0, 80],
    credits: [0, 1000, 0],
  ),
  // 2026-11-06: POP UPI exports whose date "/" decodes to U+0000 and time ":" to U+2236
  R(
    'dates with a U+0000 separator and a U+2236 time colon',
    [
      ['05\u000011\u00002026', '18\u223634 Paid to CHAI POINT', '₹15.00', 'SUCCESS'],
      ['05\u000011\u00002026', '12\u223629 Paid to ASHA HOUSING room rent', '₹6,300.00', 'SUCCESS'],
      ['04\u000011\u00002026', '20\u223615 Paid to SUNRISE TIFFIN', '₹45.00', 'FAILED'],
    ],
    debits: [15, 6300],
    failed: 1,
  ),
];

/// Single date tokens and what [parseDate] must give (`null`: not a date).
const dates = <(String, String?)>[
  ('05/11/2026', '2026-11-05'),
  ('5-Oct-2026', '2026-10-05'),
  ('2026-11-05', '2026-11-05'),
  ('05 Oct 2026', '2026-10-05'),
  // 2026-11-06: the separator glyph decodes to some other code point
  ('05\u000011\u00002026', '2026-11-05'),
  ('05\u221511\u22152026', '2026-11-05'), // DIVISION SLASH
  ('05\u204411\u20442026', '2026-11-05'), // FRACTION SLASH
  ('05\uFFFD11\uFFFD2026', '2026-11-05'), // replacement character
  ('2026\u000011\u000005', '2026-11-05'),
  // must stay non-dates: times, amounts, VPAs, mixed odd separators
  ('12:05:26', null),
  ('12\u223605\u223626', null),
  ('15.00', null),
  ('1,312.00', null),
  ('₹05\u000011\u00002026', null),
  ('05\u000011\u22152026', null),
  ('05@11@2026', null),
  ('05+11+2026', null),
  ('05 11 2026', null),
  ('05\u000011\u000026', null),
];

void main() {
  group('dates', () {
    for (final (text, iso) in dates) {
      test(text.replaceAll('\u0000', r'\u0000'), () {
        final d = parseDate(text);
        expect(d?.toIso8601String().substring(0, 10), iso);
      });
    }
  });
  group('narrations', () {
    for (final n in narrations) {
      test(n.text, () {
        final r = parseNarration(n.text);
        expect(r.payee, n.payee);
        expect(r.bankCode, n.bank);
        expect(r.upiId, n.upiId);
        expect(r.payeeKey, n.key);
        expect(r.note, n.note);
        expect(r.isUpi, n.isUpi);
      });
    }
  });
  group('line-strategy rows', () {
    for (final s in rowSets) {
      test(s.name, () {
        final r = parseStatementWords(layout(const [40, 120, 330, 430], s.rows));
        expect(r.strategy, 'lines');
        expect(r.rows.map((x) => x.debit).toList(), s.debits, reason: '${r.rows}');
        if (s.credits.isNotEmpty) expect(r.rows.map((x) => x.credit).toList(), s.credits, reason: '${r.rows}');
        expect(r.rows.where((x) => x.debit == 0 && x.credit == 0), isEmpty);
        expect(r.skippedFailed, s.failed);
      });
    }
  });
}
