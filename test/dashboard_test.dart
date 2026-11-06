// WP7 (docs/PLAN.md B2): app shell, first-run welcome, Dashboard load-problem banner and tap-through.
import 'dart:convert';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/ui/dashboard_screen.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:budget_analyzer/ui/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

Future<AppState> _load(WidgetTester tester, Directory dir, [Future<void> Function(AppState)? setup]) async {
  final s = AppState();
  await tester.runAsync(() async {
    await s.load(file: File('${dir.path}/budget_data.json'));
    if (setup != null) await setup(s);
  });
  return s;
}

Future<void> _pump(WidgetTester tester, AppState s) async {
  await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
  await tester.pumpAndSettle();
}

/// Lets real file IO finish while pumping frames.
Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

final _validData = jsonEncode({
  'v': 1,
  'txns': [
    {
      'id': 'a',
      'date': DateTime.now().toIso8601String(),
      'amount': 120,
      'debit': true,
      'bal': null,
      'narr': 'x',
      'payee': 'Shukriya',
      'pk': 'shukriya',
      'upi': null,
      'note': 'food',
      'acct': 'Cash',
      'cat': 'food',
      'kind': 'expense',
    },
  ],
});

void main() {
  testWidgets('first run shows the welcome screen; Skip leads to the empty Dashboard', (tester) async {
    _phone(tester);
    final s = await _load(tester, Directory.systemTemp.createTempSync('wp7'));
    await _pump(tester, s);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text('Import statement'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await _settleIo(tester);
    expect(s.onboarded, isTrue);
    expect(find.byType(WelcomeScreen), findsNothing);
    expect(find.text('No payments yet'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget); // quick actions on the empty Dashboard
  });

  testWidgets('a damaged file restored from .bak shows a dismissible banner', (tester) async {
    _phone(tester);
    final dir = Directory.systemTemp.createTempSync('wp7');
    File('${dir.path}/budget_data.json').writeAsStringSync('{"v":1,"txns":[{"id":');
    File('${dir.path}/budget_data.json.bak').writeAsStringSync(_validData);
    final s = await _load(tester, dir);
    expect(s.recoveredFromBackup, isTrue);
    await _pump(tester, s);
    expect(find.text(LoadProblemBanner.recoveredTitle), findsOneWidget);
    expect(find.textContaining('budget_data.corrupt-'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text(LoadProblemBanner.recoveredTitle), findsNothing);
    expect(s.loadError, isNull);
  });

  testWidgets('an unreadable file with no .bak: no welcome, the empty Dashboard shows the banner', (tester) async {
    _phone(tester);
    final dir = Directory.systemTemp.createTempSync('wp7');
    File('${dir.path}/budget_data.json').writeAsStringSync('not json');
    final s = await _load(tester, dir);
    await _pump(tester, s);
    expect(find.byType(WelcomeScreen), findsNothing);
    expect(find.text(LoadProblemBanner.failedTitle), findsOneWidget);
    expect(find.textContaining('budget_data.corrupt-'), findsOneWidget);
  });

  testWidgets('pill nav switches tabs; Payments has the Add button; a category row opens Payments', (tester) async {
    _phone(tester);
    final s = await _load(
      tester,
      Directory.systemTemp.createTempSync('wp7'),
      (s) => s.addManual(date: DateTime.now(), amount: 80, isDebit: true, payee: 'Cafe', note: 'food'),
    );
    await _pump(tester, s);
    expect(find.byType(PillNavBar), findsOneWidget);
    expect(find.byTooltip('Add'), findsNothing); // the Dashboard uses its quick actions instead
    await tester.tap(find.bySemanticsLabel('Payments'));
    await tester.pumpAndSettle();
    final shell = tester.state<HomeShellState>(find.byType(HomeShell));
    expect(shell.index, 1);
    expect(find.byTooltip('Add'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Dashboard'));
    await tester.pumpAndSettle();
    final cat = s.cat(s.txns.single.category).name;
    await tester.tap(find.text(cat).last);
    await tester.pumpAndSettle();
    expect(shell.index, 1);
  });

  testWidgets('category sparklines start at the first month with data; none with one point', (tester) async {
    _phone(tester);
    final now = DateTime.now();
    final s = await _load(
      tester,
      Directory.systemTemp.createTempSync('wp7'),
      (s) => s.addManual(date: now, amount: 80, isDebit: true, payee: 'Cafe', note: 'food'),
    );
    await _pump(tester, s);
    expect(find.byType(Sparkline), findsNothing); // a single month: no flat-then-jump line

    await tester.runAsync(
      () => s.addManual(
        date: DateTime(now.year, now.month - 1, 10),
        amount: 50,
        isDebit: true,
        payee: 'Cafe',
        note: 'food',
      ),
    );
    await tester.pumpAndSettle();
    final line = tester.widget<Sparkline>(find.byType(Sparkline));
    expect(line.values, hasLength(2));
  });

  for (final (size, scale) in [(const Size(360, 640), 2.0), (const Size(320, 568), 1.5)]) {
    testWidgets('welcome screen fits ${size.width.toInt()}x${size.height.toInt()} at text scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
            child: WelcomeScreen(onImport: () {}, onSkip: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Skip'), 100, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Skip'));
    });
  }
}
