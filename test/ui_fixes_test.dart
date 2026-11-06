// WP5 (docs/PLAN.md A1 items 5, 6, 18, 19, 20, 21): one regression test per UI correctness fix.
import 'dart:io';
import 'dart:typed_data';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/logic/analytics.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/ui/import_flow.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Future<AppState> _state(WidgetTester tester, [Future<void> Function(AppState)? setup]) async {
  final s = AppState();
  await tester.runAsync(() async {
    await s.load(file: File('${Directory.systemTemp.createTempSync('wp5').path}/d.json'));
    if (setup != null) await setup(s);
  });
  return s;
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

/// Lets real async work (isolates, file IO) finish, pumping frames, until [done] or a timeout.
Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
}

Txn _txn(DateTime d, double amount) => Txn(
  id: 'id${d.millisecondsSinceEpoch}$amount',
  date: d,
  amount: amount,
  isDebit: true,
  balance: null,
  narration: 'x',
  payee: 'Shop',
  payeeKey: 'shop',
  upiId: null,
  note: null,
  account: 'Cash',
  category: 'food',
  kind: TxnKind.expense,
);

void main() {
  // A1-5
  testWidgets('lock gate: a cancelled prompt is not shown again by itself', (tester) async {
    final s = await _state(tester, (s) => s.setAppLock(true));
    var calls = 0;
    Future<bool> cancel() async {
      calls++;
      return false;
    }

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          home: LockGate(authenticate: cancel, child: const Text('unlocked')),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(calls, 1);
    expect(find.text('unlocked'), findsNothing);
    await tester.tap(find.text('Unlock'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(calls, 2);
  });

  // A1-6
  testWidgets('Add -> Import -> Categorize now opens filtered Payments', (tester) async {
    _phone(tester);
    final s = await _state(tester, (s) => s.addManual(date: DateTime.now(), amount: 20, isDebit: true, payee: 'Tea'));
    final bytes = File('test/fixtures/sbi_sample.pdf').readAsBytesSync();
    final old = pickStatementPdf;
    pickStatementPdf = () async => Uint8List.fromList(bytes);
    addTearDown(() => pickStatementPdf = old);

    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import statement PDF'));
    await _waitFor(tester, () => find.text('Categorize now').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorize now'));
    await tester.pumpAndSettle();
    expect(tester.state<HomeShellState>(find.byType(HomeShell)).index, 1);
    final chip = tester.widget<FilterPill>(find.widgetWithText(FilterPill, 'Needs category'));
    expect(chip.selected, isTrue);
  });

  // A1-18
  testWidgets('voice: a double tap on Save adds one transaction', (tester) async {
    _phone(tester);
    // Past the first-run welcome screen, so the empty Dashboard (with its Add pill) shows.
    final s = await _state(tester, (s) => s.setOnboarded());
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add by voice'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'tea 20');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(s.txns.where((t) => t.source == TxnSource.manual).length, 1);
  });

  // A1-19
  testWidgets('6-month chart titles ignore out-of-range indices', (tester) async {
    _phone(tester);
    final s = await _state(tester, (s) => s.addManual(date: DateTime.now(), amount: 20, isDebit: true, payee: 'Tea'));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Top payees'), 300);
    await tester.pumpAndSettle();
    final chart = tester.widget<BarChart>(find.byWidgetPredicate((w) => w is BarChart && w.data.barGroups.length == 6));
    final titles = chart.data.titlesData.bottomTitles.sideTitles;
    TitleMeta meta(double v) => TitleMeta(
      min: 0,
      max: 5,
      parentAxisSize: 300,
      axisPosition: 0,
      appliedInterval: 1,
      sideTitles: titles,
      formattedValue: '$v',
      axisSide: AxisSide.bottom,
      rotationQuarterTurns: 0,
    );
    for (final v in [-1.0, 6.0, 99.0]) {
      expect(() => titles.getTitlesWidget(v, meta(v)), returnsNormally, reason: 'index $v');
    }
  });

  // A1-20
  test('weekend insight never says Infinity when weekdays have no spend', () {
    // Nov 2026: 1st is a Sunday, 7th a Saturday. Only weekend spend.
    final txns = [_txn(DateTime(2026, 11, 1), 900), _txn(DateTime(2026, 11, 7), 900)];
    final cur = MonthSummary.build(const Month(2026, 11), txns);
    final ins = buildInsights(
      cur: cur,
      prev: null,
      budgets: const {},
      categoryNames: const {},
      recurring: const [],
      today: DateTime(2026, 11, 8),
    );
    final text = ins.map((i) => '${i.title} ${i.detail}').join('\n');
    expect(text, isNot(contains('Infinity')));
    expect(text, isNot(contains('NaN')));
    expect(ins.any((i) => i.title.toLowerCase().contains('weekend')), isTrue);
  });

  // A1-21
  testWidgets('payments search matches notes whatever their case', (tester) async {
    _phone(tester);
    final s = await _state(
      tester,
      (s) => s.addManual(date: DateTime.now(), amount: 80, isDebit: true, payee: 'Corner Shop', note: 'Coffee'),
    );
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    tester.state<HomeShellState>(find.byType(HomeShell)).go(1);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'coffee');
    await tester.pumpAndSettle();
    expect(find.text('Corner Shop'), findsOneWidget);
  });
}
