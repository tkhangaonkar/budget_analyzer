// WP6 analytics helpers (docs/PLAN.md B1): categoryTrend and monthToDateDelta.
import 'package:budget_analyzer/logic/analytics.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

Txn _t(DateTime d, double amount, {String cat = 'food', TxnKind kind = TxnKind.expense}) => Txn(
  id: '${d.toIso8601String()}|$amount|$cat|${kind.name}',
  date: d,
  amount: amount,
  isDebit: kind != TxnKind.refund,
  balance: null,
  narration: 'x',
  payee: 'P',
  payeeKey: 'p',
  upiId: null,
  note: null,
  account: 'Cash',
  category: cat,
  kind: kind,
);

void main() {
  group('categoryTrend', () {
    final txns = [
      _t(DateTime(2026, 11, 2), 100),
      _t(DateTime(2026, 11, 20), 50),
      _t(DateTime(2026, 11, 21), 30, kind: TxnKind.refund),
      _t(DateTime(2026, 9, 5), 200),
      _t(DateTime(2026, 5, 31), 999), // May: just outside the Jun-Nov window
      _t(DateTime(2026, 10, 5), 400, cat: 'groceries'),
      _t(DateTime(2026, 10, 6), 70, kind: TxnKind.income),
    ];

    test('oldest first, net of refunds, other categories and kinds ignored', () {
      expect(categoryTrend(txns, 'food', const Month(2026, 11)), [0, 0, 0, 200, 0, 120]);
    });

    test('n and the year boundary', () {
      final t = [_t(DateTime(2025, 12, 31), 10), _t(DateTime(2026, 1, 1), 20)];
      expect(categoryTrend(t, 'food', const Month(2026, 1), n: 3), [0, 10, 20]);
      expect(categoryTrend(const [], 'food', const Month(2026, 1)), List.filled(6, 0.0));
    });

    test('fromFirstData drops the months before the category first had spending', () {
      expect(categoryTrend(txns, 'food', const Month(2026, 11), fromFirstData: true), [200, 0, 120]);
      final one = [_t(DateTime(2026, 11, 2), 100)];
      expect(categoryTrend(one, 'food', const Month(2026, 11), fromFirstData: true), [100]);
      expect(categoryTrend(const [], 'food', const Month(2026, 11), fromFirstData: true), isEmpty);
    });
  });

  group('monthToDateDelta', () {
    MonthSummary sum(Month m, List<Txn> t) => MonthSummary.build(m, t);
    final prevTxns = [_t(DateTime(2026, 10, 3), 100), _t(DateTime(2026, 10, 25), 900)];
    final prev = sum(const Month(2026, 10), prevTxns);

    test('mid-month compares the same days of last month only', () {
      final cur = sum(const Month(2026, 11), [_t(DateTime(2026, 11, 4), 150)]);
      // Days 1-5: 150 now vs 100 then.
      expect(monthToDateDelta(cur, prev, DateTime(2026, 11, 5)), closeTo(0.5, 1e-9));
    });

    test('a past month compares whole months', () {
      final cur = sum(const Month(2026, 11), [_t(DateTime(2026, 11, 4), 500)]);
      expect(monthToDateDelta(cur, prev, DateTime(2026, 12, 10)), closeTo(-0.5, 1e-9));
    });

    test('day 31 against a 30-day month, and no spend last month', () {
      final dec = sum(const Month(2026, 12), [_t(DateTime(2026, 12, 31), 100)]);
      final nov = sum(const Month(2026, 11), [_t(DateTime(2026, 11, 30), 100)]);
      expect(monthToDateDelta(dec, nov, DateTime(2026, 12, 31)), closeTo(0, 1e-9));
      expect(monthToDateDelta(dec, sum(const Month(2026, 11), const []), DateTime(2026, 12, 31)), isNull);
    });
  });
}
