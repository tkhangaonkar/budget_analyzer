import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/logic/analytics.dart';
import 'package:budget_analyzer/logic/categorizer.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('categorizer: 4-letter SBI notes, merchants, rules', () {
    final c = Categorizer(tags: defaultTags, payeeRules: {});
    expect(c.categoryForNote('groc'), 'groceries');
    expect(c.categoryForNote('lunc'), 'food');
    expect(c.categoryForNote('juic'), 'food');
    expect(c.categoryForNote('coff'), 'food');
    expect(c.categoryForNote('grocery'), 'groceries');
    expect(c.categoryForNote('xyzq'), isNull);
    expect(c.categoryForMerchant('Netflix netflix@hd'), 'entertainment');
  });

  test('full pipeline: import, dedupe, learn payee, insights', () async {
    final dir = Directory.systemTemp.createTempSync('ba');
    final s = AppState();
    await s.load(file: File('${dir.path}/d.json'));
    final r = parseStatementWords(extractWords(File('test/fixtures/sbi_sample.pdf').readAsBytesSync()));
    final sum = await s.importParsed(r);
    expect(sum.added, 60);
    expect(sum.account, 'SBI ••6789');
    final again = await s.importParsed(r);
    expect(again.added, 0);
    expect(again.duplicates, 60);

    final shukriya = s.txns.firstWhere((t) => t.payee == 'Shukriya');
    expect(shukriya.category, 'food');
    final bb = s.txns.firstWhere((t) => t.payee == 'Bigbasket');
    expect(bb.category, 'groceries');
    final salary = s.txns.firstWhere((t) => t.note == 'sala');
    expect(salary.kind, TxnKind.income);
    expect(salary.category, 'salary');

    // Teach: Taj Cafe -> food for all
    final taj = s.txns.firstWhere((t) => t.payee == 'Taj Cafe');
    expect(taj.category, 'food'); // merchant keyword "cafe"
    final renuka = s.txns.firstWhere((t) => t.payee.startsWith('Renuka'));
    expect(renuka.category, uncategorized);
    await s.setCategory(renuka, 'rent', applyToPayee: true);
    expect(s.txns.where((t) => t.payeeKey == renuka.payeeKey).every((t) => t.category == 'rent'), isTrue);

    // persisted & reloaded
    final s2 = AppState();
    await s2.load(file: File('${dir.path}/d.json'));
    expect(s2.txns.length, 60);
    expect(s2.payeeRules[renuka.payeeKey]!.category, 'rent');

    final m = s2.months.single;
    final ms = s2.summary(m);
    expect(ms.income, closeTo(4 * 45200, 0.01));
    final names = {for (final c in s2.categories) c.id: c.name};
    final ins = buildInsights(
      cur: ms,
      prev: null,
      budgets: {'__total': 50000, 'food': 100},
      categoryNames: names,
      recurring: detectRecurring(s2.txns),
      today: DateTime(2026, 11, 3),
    );
    for (final i in ins) {
      // ignore: avoid_print
      print('${i.level.name}: ${i.title} — ${i.detail}');
    }
    expect(ins.first.level, InsightLevel.bad);
    expect(s2.toCsv().split('\n').length, 62);
  });
}
