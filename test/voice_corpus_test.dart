// Table-driven corpus for the voice parser. Every sentence any test or review has used lives here, so a fix
// for one phrasing cannot silently break another. Rule (CODING_STANDARDS.md): a voice parser change adds its
// sentences to this table and keeps every existing row passing.
// ignore_for_file: prefer_const_constructors (rows with dates call d() and cannot be const; keep one style)
import 'package:budget_analyzer/logic/categorizer.dart';
import 'package:budget_analyzer/logic/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// One sentence and what it must give. [amounts] has one entry per expected draft; an empty list means
/// "no draft". Optional fields are checked on every draft when given.
class V {
  final String say;
  final List<double> amounts;
  final bool? debit;
  final DateTime? date;
  final List<String?>? notes;
  final String? category;
  final String? payee;
  final DateTime? now;
  const V(this.say, this.amounts, {this.debit, this.date, this.notes, this.category, this.payee, this.now});
}

final _wed = DateTime(2026, 11, 4, 15); // a Wednesday; the default "now"
DateTime d(int m, int day, [int y = 2026]) => DateTime(y, m, day);

final corpus = <V>[
  // basics (test/voice_test.dart, 08b6c4b)
  V(
    'Spent 250 on groceries at DMart yesterday',
    [250],
    debit: true,
    payee: 'Dmart',
    notes: ['groceries'],
    category: 'groceries',
    date: d(11, 3),
  ),
  V('paid 40 rupees for tea and 100 for snacks', [40, 100], debit: true, notes: ['tea', 'snacks'], category: 'food'),
  V('paid 40 for tea and 100 for snacks', [40, 100], debit: true),
  V('received 5000 salary today', [5000], debit: false, category: 'salary'),
  V('got 200 from Tejas', [200], debit: false, payee: 'Tejas'),
  V('petrol 500', [500], debit: true, category: 'fuel'),
  V('two hundred fifty for lunch', [250], debit: true),
  V('rent 12k', [12000]),
  V('₹1,250.50 at bigbasket', [1250.5], category: 'groceries'),
  V('auto 60 day before yesterday', [60], date: d(11, 2)),
  V('auto 60 on 2nd', [60], date: d(11, 2)),
  V('movie 300 on 28th october', [300], date: d(10, 28)),
  V('movie 300 last friday', [300], date: d(10, 30)),
  V('coffee 40', [40], date: d(11, 4)),
  V('hello there', []),
  // A1-12: amount, not a count (8e0ed43)
  V('bought 2 shirts for 1500', [1500], debit: true, notes: ['shirts']),
  V('1500 for 2 shirts', [1500]),
  V('paid 500 rupees for 3 movie tickets', [500]),
  V('3 coffees ₹120', [120]),
  V('bought 2 shirts and 3 socks for 500', [500]),
  V('paid 1,500 for 2 shirts on 3rd', [1500], debit: true, date: d(11, 3)),
  V('rent 12000 for 2 months', [12000]),
  V('one fifty for chai', [150]),
  V('spent one fifty at the cafe', [150], debit: true),
  V('twelve fifty at dmart', [1250]),
  V('one fifty five for juice', [155]),
  V('twenty five for tea', [25]),
  // numbered names are one payment of the money-looking amount (review of 4c1f71c)
  V('flat 302 maintenance 2500', [2500], debit: true),
  V('iphone 15 case 500', [500], debit: true),
  V('room 101 rent 5000', [5000], debit: true),
  V('gate 2 parking 50', [50], debit: true),
  V('tea 20 coffee 30', [30]),
  V('tea 20 and auto 60 yesterday', [20, 60], debit: true, date: d(11, 3)),
  // A1-13: got / get (8e0ed43, 4c1f71c)
  V('got vegetables 200', [200], debit: true, notes: ['vegetables']),
  V('get a haircut 150', [150], debit: true),
  V('got a haircut and paid 200', [200], debit: true),
  V('got a haircut, paid 200', [200], debit: true),
  V('got 500 back from Ravi', [500], debit: false),
  V('got 200 back from Ravi', [200], debit: false, payee: 'Ravi'),
  V('got salary 30000', [30000], debit: false),
  V('got refund 300', [300], debit: false),
  V('i got paid 5000', [5000], debit: false),
  V('got paid 5000 by client', [5000], debit: false),
  V('got bonus 5000', [5000], debit: false),
  V('got 500 interest', [500], debit: false),
  V('got reimbursed 300', [300], debit: false),
  V('got cashback 50', [50], debit: false),
  // A1-14: dates (8e0ed43)
  V('spent 300 on 3 movie tickets', [300], debit: true, date: d(11, 4)),
  V('300 on 5th of feb', [300], date: d(2, 5)),
  V('auto 60 on 30th', [60], date: d(1, 30), now: d(3, 3)),
  V('auto 60 on 31st', [60], date: d(3, 31), now: d(5, 2)),
  V('auto 60 on 2nd', [60], date: d(12, 2, 2025), now: d(1, 1)),
  V('cake 500 on 30th feb', [500], date: d(3, 10), now: d(3, 10)),
  V('cake 500 feb 30', [500], date: d(3, 10), now: d(3, 10)),
];

void main() {
  final c = Categorizer(tags: defaultTags, payeeRules: {});
  for (final v in corpus) {
    test(v.say, () {
      final ds = parseSpoken(v.say, now: v.now ?? _wed, categorizer: c);
      expect(ds.map((x) => x.amount).toList(), v.amounts, reason: '$ds');
      for (var i = 0; i < ds.length; i++) {
        final x = ds[i];
        if (v.debit != null) expect(x.isDebit, v.debit, reason: 'direction of $x');
        if (v.date != null) expect(x.date, v.date, reason: 'date of $x');
        if (v.notes != null) expect(x.note, v.notes![i], reason: 'note of $x');
        if (v.category != null) expect(x.category, v.category, reason: 'category of $x');
        if (v.payee != null) expect(x.payee, v.payee, reason: 'payee of $x');
      }
    });
  }
}
