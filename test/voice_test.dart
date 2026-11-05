import 'package:budget_analyzer/logic/categorizer.dart';
import 'package:budget_analyzer/logic/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 4, 15); // a Wednesday
  final c = Categorizer(tags: defaultTags, payeeRules: {});
  List<VoiceDraft> p(String s) => parseSpoken(s, now: now, categorizer: c);

  test('spent 250 on groceries at DMart yesterday', () {
    final d = p('Spent 250 on groceries at DMart yesterday').single;
    expect(d.amount, 250);
    expect(d.isDebit, isTrue);
    expect(d.payee, 'Dmart');
    expect(d.note, 'groceries');
    expect(d.category, 'groceries');
    expect(d.date, DateTime(2026, 11, 3));
  });

  test('two items in one sentence', () {
    final ds = p('paid 40 rupees for tea and 100 for snacks');
    expect(ds.length, 2);
    expect(ds[0].amount, 40);
    expect(ds[0].note, 'tea');
    expect(ds[0].category, 'food');
    expect(ds[1].amount, 100);
    expect(ds[1].note, 'snacks');
    expect(ds[1].category, 'food');
  });

  test('income', () {
    final d = p('received 5000 salary today').single;
    expect(d.isDebit, isFalse);
    expect(d.amount, 5000);
    expect(d.category, 'salary');
    final f = p('got 200 from Tejas').single;
    expect(f.isDebit, isFalse);
    expect(f.payee, 'Tejas');
  });

  test('short forms and number words', () {
    expect(p('petrol 500').single.category, 'fuel');
    expect(p('petrol 500').single.amount, 500);
    expect(p('two hundred fifty for lunch').single.amount, 250);
    expect(p('rent 12k').single.amount, 12000);
    expect(p('₹1,250.50 at bigbasket').single.amount, 1250.5);
    expect(p('₹1,250.50 at bigbasket').single.category, 'groceries');
  });

  test('dates', () {
    expect(p('auto 60 day before yesterday').single.date, DateTime(2026, 11, 2));
    expect(p('auto 60 on 2nd').single.date, DateTime(2026, 11, 2));
    expect(p('movie 300 on 28th october').single.date, DateTime(2026, 10, 28));
    expect(p('movie 300 last friday').single.date, DateTime(2026, 10, 30));
    expect(p('coffee 40').single.date, DateTime(2026, 11, 4));
  });

  group('A1-12: the amount, not a count', () {
    test('bought 2 shirts for 1500', () {
      final d = p('bought 2 shirts for 1500').single;
      expect(d.amount, 1500);
      expect(d.note, 'shirts');
    });
    test('count after the amount', () {
      expect(p('1500 for 2 shirts').single.amount, 1500);
      expect(p('paid 500 rupees for 3 movie tickets').single.amount, 500);
      expect(p('3 coffees ₹120').single.amount, 120);
    });
    test('counts joined with "and" stay one payment', () {
      expect(p('bought 2 shirts and 3 socks for 500').single.amount, 500);
      expect(p('paid 40 for tea and 100 for snacks').map((d) => d.amount), [40, 100]);
    });
    test('one fifty is 150', () {
      expect(p('one fifty for chai').single.amount, 150);
      expect(p('twelve fifty at dmart').single.amount, 1250);
      expect(p('one fifty five for juice').single.amount, 155);
      expect(p('twenty five for tea').single.amount, 25);
      expect(p('two hundred fifty for lunch').single.amount, 250);
    });
  });

  group('A1-13: got / get', () {
    test('got vegetables 200 is spending', () {
      final d = p('got vegetables 200').single;
      expect(d.isDebit, isTrue);
      expect(d.amount, 200);
      expect(d.note, 'vegetables');
    });
    test('get a haircut 150 is spending', () {
      expect(p('get a haircut 150').single.isDebit, isTrue);
    });
    test('got money back is income', () {
      expect(p('got 200 from Tejas').single.isDebit, isFalse);
      expect(p('got 500 back from Ravi').single.isDebit, isFalse);
      expect(p('got salary 30000').single.isDebit, isFalse);
      expect(p('got refund 300').single.isDebit, isFalse);
    });
    test('other ways of saying money came in', () {
      for (final t in [
        'i got paid 5000',
        'got paid 5000 by client',
        'got bonus 5000',
        'got 500 interest',
        'got reimbursed 300',
        'got cashback 50',
      ]) {
        expect(p(t).single.isDebit, isFalse, reason: t);
      }
      expect(p('got vegetables 200').single.isDebit, isTrue);
    });
  });

  group('A1-14: dates', () {
    test('"on 3 movie tickets" is not a date', () {
      final d = p('spent 300 on 3 movie tickets').single;
      expect(d.date, DateTime(2026, 11, 4));
      expect(d.amount, 300);
    });
    test('"on 30th" early in March is 30 January, not 2 March', () {
      final march = DateTime(2026, 3, 3);
      expect(parseSpoken('auto 60 on 30th', now: march).single.date, DateTime(2026, 1, 30));
      expect(parseSpoken('auto 60 on 31st', now: DateTime(2026, 5, 2)).single.date, DateTime(2026, 3, 31));
      expect(parseSpoken('auto 60 on 2nd', now: DateTime(2026, 1, 1)).single.date, DateTime(2025, 12, 2));
    });
    test('an impossible day with a month is not a date', () {
      final d = parseSpoken('cake 500 on 30th feb', now: DateTime(2026, 3, 10)).single;
      expect(d.date, DateTime(2026, 3, 10));
      expect(d.amount, 500);
      final e = parseSpoken('cake 500 feb 30', now: DateTime(2026, 3, 10)).single;
      expect(e.date, DateTime(2026, 3, 10));
    });
  });

  test('two items without "and"', () {
    final ds = p('tea 20 coffee 30');
    expect(ds.map((d) => d.amount), [20, 30]);
    expect(ds.map((d) => d.note), ['tea', 'coffee']);
    expect(p('petrol 500 tea 40').map((d) => d.amount), [500, 40]);
    expect(p('market 200 tea 30').map((d) => d.amount), [200, 30]);
    expect(p('bought 2 shirts for 1500').single.amount, 1500);
    expect(p('rent 12000 for 2 months').single.amount, 12000);
  });

  test('nothing to add', () {
    expect(p('hello there'), isEmpty);
  });
}
