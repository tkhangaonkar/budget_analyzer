import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

List<PdfWord> words(String f) => extractWords(File('test/fixtures/$f.pdf').readAsBytesSync());

void main() {
  test('POP UPI statement: remarks become notes, failed payments skipped', () {
    final r = parseStatementWords(words('pop_upi'));
    expect(r.kind, SourceKind.upiApp);
    expect(r.accountLabel, 'POP UPI');
    expect(r.rows.length, 22);
    expect(r.skippedFailed, 2);
    final coffee = r.rows.firstWhere((x) => x.note == 'coffee');
    expect(coffee.payee, 'SHUKRIYA BAKERY');
    expect(coffee.upiId, 'paytmqr60vb6k@ptys');
    expect(coffee.debit, 15);
    final received = r.rows.firstWhere((x) => x.credit > 0);
    expect(received.credit, 200);
    expect(r.rows.first.date.isBefore(r.rows.last.date), isTrue, reason: 'sorted oldest first');
  });

  test('classic SBI: cover page, summary box, dates wrapped over two lines', () {
    final r = parseStatementWords(words('sbi_classic'));
    expect(r.kind, SourceKind.bank);
    expect(r.accountLabel, 'SBI ••1234');
    expect(r.rows.length, 18);
    expect(r.balanceMismatches, 0);
    expect(r.rows.last.balance, 117025.0);
    expect(r.rows[4].narration, startsWith('ATM WDL'));
    expect(r.rows[4].debit, 200);
  });

  test('PhonePe-like list with type column and ₹ amounts without paise', () {
    final r = parseStatementWords(words('phonepe_like'));
    expect(r.rows.length, 4);
    expect(r.kind, SourceKind.upiApp);
    expect(r.rows.map((x) => x.payee), ['BIGBASKET', 'Punjabi mess', 'TEJAS S', 'SHUKRIYA BAKERY']);
    expect(r.rows[2].credit, 200);
    expect(r.rows[0].debit, 1250.5);
  });

  group('PDF word segmentation quirks', () {
    final base = words('sbi_sample');
    test('one word per character', () {
      final glyphs = <PdfWord>[
        for (final w in base)
          for (var i = 0; i < w.text.length; i++)
            PdfWord(
              w.page,
              w.left + i * w.width / w.text.length,
              w.top,
              w.left + (i + 1) * w.width / w.text.length,
              w.bottom,
              w.text[i],
            ),
      ];
      final r = parseStatementWords(glyphs);
      expect(r.rows.length, 60);
      expect(r.balanceMismatches, 0);
    });
    test('whole line returned as one word', () {
      final byLine = <String, List<PdfWord>>{};
      for (final w in base) {
        byLine.putIfAbsent('${w.page}|${w.top.round()}', () => []).add(w);
      }
      // merge only words of the same column cell (gap < 6pt) into one "word" with spaces
      final merged = <PdfWord>[];
      for (final ws in byLine.values) {
        ws.sort((a, b) => a.left.compareTo(b.left));
        var cur = ws.first;
        for (final w in ws.skip(1)) {
          if (w.left - cur.right < 6) {
            cur = PdfWord(cur.page, cur.left, cur.top, w.right, cur.bottom, '${cur.text} ${w.text}');
          } else {
            merged.add(cur);
            cur = w;
          }
        }
        merged.add(cur);
      }
      final r = parseStatementWords(merged);
      expect(r.rows.length, 60);
      expect(r.balanceMismatches, 0);
    });
  });

  test('importing SBI then POP merges the same payments and keeps POP notes', () async {
    final dir = Directory.systemTemp.createTempSync('merge');
    final s = AppState();
    await s.load(file: File('${dir.path}/d.json'));
    await s.importParsed(parseStatementWords(words('sbi_sample')));
    expect(s.txns.length, 60);
    final pop = await s.importParsed(parseStatementWords(words('pop_upi')));
    expect(pop.isUpiApp, isTrue);
    expect(pop.merged, 12);
    expect(pop.added, 10);
    expect(s.txns.length, 70);
    final shukriya = s.txns.where((t) => t.note == 'coffee').toList();
    expect(shukriya.length, 2);
    expect(shukriya.first.account, 'SBI ••6789');
    expect(shukriya.first.seenIn, ['SBI ••6789', 'POP UPI']);
    expect(shukriya.first.category, 'food');
    // re-importing either statement adds nothing
    expect((await s.importParsed(parseStatementWords(words('pop_upi')))).added, 0);
    expect((await s.importParsed(parseStatementWords(words('sbi_sample')))).added, 0);
    expect(s.txns.length, 70);
  });

  test('importing POP first, then SBI, converts app rows into bank rows', () async {
    final dir = Directory.systemTemp.createTempSync('merge2');
    final s = AppState();
    await s.load(file: File('${dir.path}/d.json'));
    await s.importParsed(parseStatementWords(words('pop_upi')));
    expect(s.txns.length, 22);
    final sbi = await s.importParsed(parseStatementWords(words('sbi_sample')));
    expect(sbi.merged, 12);
    expect(s.txns.length, 70);
    final lunch = s.txns.firstWhere((t) => t.note == 'lunch');
    expect(lunch.source, TxnSource.bank);
    expect(lunch.balance, isNotNull);
    expect(lunch.payee, 'Punjabi Mess');
  });

  test('manual add and edit', () async {
    final dir = Directory.systemTemp.createTempSync('manual');
    final s = AppState();
    await s.load(file: File('${dir.path}/d.json'));
    final t = await s.addManual(
      date: DateTime(2026, 11, 2),
      amount: 250,
      isDebit: true,
      payee: 'DMart',
      note: 'groceries',
    );
    expect(t.category, 'groceries');
    expect(t.source, TxnSource.manual);
    await s.updateTxn(
      t,
      date: DateTime(2026, 11, 1),
      amount: 300,
      isDebit: true,
      payee: 'DMart',
      note: 'groceries',
      category: 'groceries',
      kind: TxnKind.expense,
    );
    expect(s.txns.single.amount, 300);
    expect(s.txns.single.edited, isTrue);
  });
}
