// Dashboard "Account balance" card (owner report, 2026-11-06: "my bank balance and the balance in the app are
// different" – the app showed only the month's Saved figure, no balance).
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/logic/analytics.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'support/layout.dart';

ParseResult parse(String f) => parseStatementWords(extractWords(File('test/fixtures/$f.pdf').readAsBytesSync()));

Txn _bank(String acct, DateTime d, double amount, bool debit, double bal, {String id = ''}) => Txn(
  id: '$acct|$d|$amount|$bal$id',
  date: d,
  amount: amount,
  isDebit: debit,
  balance: bal,
  narration: 'x',
  payee: 'x',
  payeeKey: 'x',
  upiId: null,
  note: null,
  account: acct,
  category: 'other',
  kind: debit ? TxnKind.expense : TxnKind.income,
);

/// Renders of the size/theme checks are written here when set (`BALANCE_SHOTS=/abs/dir flutter test
/// --update-goldens test/balance_card_test.dart`); otherwise nothing is written.
final _shotsDir = Platform.environment['BALANCE_SHOTS'];

/// The real Roboto and Material Icons fonts (as test/screenshots_test.dart), so text widths are a phone's.
Future<void> _loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter-sdk/flutter'}/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Light.ttf', 'Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    roboto.addFont(Future.value(ByteData.sublistView(File('$dir/$f').readAsBytesSync())));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons');
  icons.addFont(Future.value(ByteData.sublistView(File('$dir/MaterialIcons-Regular.otf').readAsBytesSync())));
  await icons.load();
}

Future<AppState> _state(WidgetTester tester, Future<void> Function(AppState) setup) async {
  final s = AppState();
  await tester.runAsync(() async {
    await s.load(file: File('${Directory.systemTemp.createTempSync('bal').path}/d.json'));
    await setup(s);
  });
  return s;
}

void main() {
  group('statement balances', () {
    for (final f in ['sbi_sample', 'sbi_classic']) {
      test('$f: every row balance is the closing balance after that row', () {
        final rows = parse(f).rows;
        expect(rows.where((r) => r.balance == null), isEmpty);
        for (var i = 1; i < rows.length; i++) {
          final r = rows[i];
          expect(rows[i - 1].balance! - r.debit + r.credit, closeTo(r.balance!, 0.005), reason: '$r');
        }
      });
    }
  });

  group('latestBalances', () {
    test('SBI statement: the balance of its last row, as of its last date', () async {
      final dir = Directory.systemTemp.createTempSync('bal');
      final s = AppState();
      await s.load(file: File('${dir.path}/d.json'));
      final r = parse('sbi_sample');
      await s.importParsed(r);
      await s.importParsed(parse('pop_upi')); // app rows merge in or stay app rows: no balance of their own
      final b = latestBalances(s.txns);
      expect(b, hasLength(1));
      expect(b.single.account, 'SBI ••6789');
      expect(b.single.balance, r.rows.last.balance);
      final d = r.rows.last.date;
      expect(b.single.asOf, DateTime(d.year, d.month, d.day));
    });

    test('UPI app and manual entries have no balance', () async {
      final dir = Directory.systemTemp.createTempSync('bal');
      final s = AppState();
      await s.load(file: File('${dir.path}/d.json'));
      await s.importParsed(parse('pop_upi'));
      await s.addManual(date: DateTime(2026, 11, 1), amount: 20, isDebit: true, payee: 'Tea', note: 'tea');
      expect(latestBalances(s.txns), isEmpty);
    });

    test('rows of the last day are ordered by the running balance, not by list order', () {
      final d = DateTime(2026, 11, 5);
      final rows = [
        _bank('SBI ••1', DateTime(2026, 11, 4), 100, true, 1000),
        _bank('SBI ••1', d, 50, true, 950), // 1000 -> 950
        _bank('SBI ••1', d, 500, false, 1450), // 950 -> 1450
        _bank('SBI ••1', d, 20, true, 1430), // 1450 -> 1430 (closing)
      ];
      for (final order in [
        rows,
        rows.reversed.toList(),
        [rows[3], rows[0], rows[1], rows[2]],
      ]) {
        final b = latestBalances(order);
        expect(b.single.balance, 1430);
        expect(b.single.asOf, d);
      }
    });

    // Review of 4d025a6 (2026-11-06): a bank row merged into an app row imported earlier keeps the app row's
    // list position, so list order is not statement order.
    test('a bank row merged into an earlier app row: statement position decides', () async {
      final file = File('${Directory.systemTemp.createTempSync('bal').path}/d.json');
      final s = AppState();
      await s.load(file: file);
      final d = DateTime(2026, 11, 5);
      await s.importParsed(
        ParseResult(
          [ParsedRow(d, 'received from RAVI', 0, 100, null, payee: 'RAVI', upiId: 'ravi@okicici')],
          bankName: 'POP UPI',
          kind: SourceKind.upiApp,
        ),
      );
      final sbi = await s.importParsed(
        ParseResult(
          [
            ParsedRow(DateTime(2026, 11, 4), 'UPI/DR/1/TEA/YESB/tea@ybl/UPI', 50, 0, 1000),
            ParsedRow(d, 'UPI/DR/2/SHOP/YESB/shop@ybl/UPI', 100, 0, 900),
            ParsedRow(d, 'UPI/CR/3/RAVI/ICIC/ravi@okicici/UPI', 0, 100, 1000),
          ],
          bankName: 'SBI',
          accountHint: '1111',
        ),
      );
      expect(sbi.merged, 1);
      final b = latestBalances(s.txns);
      expect(b.single.balance, 1000);
      expect(b.single.asOf, d);
      // statement positions survive a save/load round trip
      final again = AppState();
      await again.load(file: file);
      expect(again.txns.map((t) => t.seq).toList(), s.txns.map((t) => t.seq).toList());
      expect(again.txns.where((t) => t.source == TxnSource.bank).every((t) => t.seq != null), isTrue);
      expect(latestBalances(again.txns).single.balance, 1000);
    });

    test('Txn seq: JSON round trip, and files without it load as null', () {
      final t = _bank('SBI ••1', DateTime(2026, 11, 5), 10, true, 90)..seq = 42;
      expect(Txn.fromJson(t.toJson()).seq, 42);
      expect(Txn.fromJson(t.toJson()..remove('seq')).seq, isNull);
      expect(Txn.fromJson(t.toJson()..['seq'] = 'x').seq, isNull);
    });

    test('newest-first statement, all on one day: the chronologically last row', () async {
      final s = AppState();
      await s.load(file: File('${Directory.systemTemp.createTempSync('bal').path}/d.json'));
      final r = parseStatementWords(
        layout(
          const [40, 120, 330, 430],
          [
            ['05/10/2026', 'UPI lunch', '80.00', '1,100.00'],
            ['05/10/2026', 'UPI salary', '1,000.00', '1,180.00'],
            ['05/10/2026', 'UPI tea', '20.00', '180.00'],
          ],
        ),
      );
      await s.importParsed(ParseResult(r.rows, bankName: 'SBI', accountHint: '1111'));
      expect(latestBalances(s.txns).single.balance, 1100);
    });

    test('old data without statement positions: the running balance decides', () {
      final d = DateTime(2026, 11, 5);
      final rows = [
        _bank('SBI ••1', d, 20, true, 1430), // closing, listed first
        _bank('SBI ••1', d, 50, true, 950),
        _bank('SBI ••1', d, 500, false, 1450),
      ];
      expect(rows.every((t) => t.seq == null), isTrue);
      expect(latestBalances(rows).single.balance, 1430);
    });

    test('one entry per account, sorted, negative balances kept', () {
      final b = latestBalances([
        _bank('SBI ••1', DateTime(2026, 11, 5), 10, true, 90),
        _bank('HDFC ••2', DateTime(2026, 10, 30), 10, true, -40.5),
        _bank('SBI ••1', DateTime(2026, 11, 1), 10, true, 100),
      ]);
      expect(b.map((x) => (x.account, x.balance)).toList(), [('HDFC ••2', -40.5), ('SBI ••1', 90.0)]);
    });
  });

  group('Dashboard card', () {
    Future<void> pump(WidgetTester tester, AppState s, {Size size = const Size(412, 915), double scale = 1.0}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
            child: const BudgetApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> showCard(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.text('Account balance'), 120, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
    }

    testWidgets('SBI + POP: one account with its balance and date, no total; Saved names the month', (tester) async {
      final r = parse('sbi_sample');
      final s = await _state(tester, (s) async {
        await s.importParsed(r);
        await s.importParsed(parse('pop_upi'));
      });
      await pump(tester, s);
      expect(find.text('Saved'), findsNothing);
      expect(find.textContaining(RegExp(r'^(Saved|Overspent) in [A-Z][a-z]{2}$')), findsOneWidget);
      await showCard(tester);
      final last = r.rows.last;
      expect(find.text('SBI ••6789'), findsOneWidget);
      expect(find.text(paymentMoney(last.balance!)), findsOneWidget);
      expect(find.textContaining('as of '), findsOneWidget);
      expect(find.text('Total balance'), findsNothing);
    });

    testWidgets('UPI app only: no balance card', (tester) async {
      final s = await _state(tester, (s) async => s.importParsed(parse('pop_upi')));
      await pump(tester, s);
      expect(find.text('Account balance'), findsNothing);
    });

    testWidgets('two banks: both plus a total; the account filter shows one', (tester) async {
      final now = DateTime.now();
      final s = await _state(tester, (s) async {
        await s.importParsed(
          ParseResult([ParsedRow(now, 'UPI tea', 20, 0, 1000.5)], bankName: 'SBI', accountHint: '1111'),
        );
        await s.importParsed(
          ParseResult([ParsedRow(now, 'UPI lunch', 80, 0, 250)], bankName: 'HDFC', accountHint: '2222'),
        );
      });
      await pump(tester, s);
      await showCard(tester);
      expect(find.text('SBI ••1111'), findsOneWidget);
      expect(find.text('HDFC ••2222'), findsOneWidget);
      expect(find.text('Total balance'), findsOneWidget);
      expect(find.text('₹1,250.50'), findsOneWidget);
      s.selectAccount('HDFC ••2222');
      await tester.pumpAndSettle();
      await showCard(tester);
      expect(find.text('SBI ••1111'), findsNothing);
      expect(find.text('Total balance'), findsNothing);
      expect(find.text('₹250'), findsOneWidget);
    });

    // Phone sizes, both themes, large text: the card lays out without overflow.
    for (final dark in [true, false]) {
      for (final size in const [Size(360, 640), Size(412, 915)]) {
        testWidgets('fits ${size.width.toInt()}x${size.height.toInt()} text x1.5 dark=$dark', (tester) async {
          await tester.runAsync(_loadFonts);
          tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
          addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
          final now = DateTime.now();
          final s = await _state(tester, (s) async {
            await s.setThemeMode(dark ? ThemeMode.dark : ThemeMode.light);
            await s.importParsed(
              ParseResult(
                [ParsedRow(now, 'UPI tea', 20, 0, 1234567.89)],
                bankName: 'State Bank Savings Account',
                accountHint: '1111',
              ),
            );
            await s.importParsed(
              ParseResult([ParsedRow(now, 'UPI lunch', 80, 0, -250)], bankName: 'HDFC', accountHint: '2222'),
            );
          });
          await pump(tester, s, size: size, scale: 1.5);
          expect(tester.takeException(), isNull);
          final dir = _shotsDir;
          final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
          if (dir != null) {
            await expectLater(find.byType(BudgetApp), matchesGoldenFile(Uri.file('$dir/top_$name.png')));
          }
          await showCard(tester);
          expect(tester.takeException(), isNull);
          expect(find.text('Total balance'), findsOneWidget);
          if (dir != null) {
            await expectLater(find.byType(BudgetApp), matchesGoldenFile(Uri.file('$dir/balance_$name.png')));
          }
        });
      }
    }
  });
}
