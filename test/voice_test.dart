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

  test('nothing to add', () {
    expect(p('hello there'), isEmpty);
  });
}
