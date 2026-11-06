import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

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

Future<AppState> _fixtureState(WidgetTester tester, {bool data = true}) async {
  final s = AppState();
  await tester.runAsync(() async {
    final dir = Directory.systemTemp.createTempSync('ui');
    await s.load(file: File('${dir.path}/d.json'));
    if (!data) return;
    await s.importParsed(parseStatementWords(extractWords(File('test/fixtures/sbi_sample.pdf').readAsBytesSync())));
    await s.importParsed(parseStatementWords(extractWords(File('test/fixtures/pop_upi.pdf').readAsBytesSync())));
    await s.setBudget('__total', 60000);
    await s.setBudget('food', 400);
  });
  return s;
}

void main() {
  // SHOTS=1 renders to test/shots/ (gitignored) for review; the README set comes from test/screenshots_test.dart.
  // WP7 renders: the Dashboard in both themes (phone size, plus a tall render to
  // check every section), the welcome screen and the empty Dashboard.
  final shots = Platform.environment['SHOTS'] == '1';
  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';
    testWidgets('dashboard renders at phone size ($theme)', (tester) async {
      await tester.runAsync(_loadFonts);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final s = await _fixtureState(tester);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: BudgetApp(themeMode: dark ? ThemeMode.dark : ThemeMode.light),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Where your money went'), findsOneWidget);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/dashboard_$theme.png'));
      tester.view.physicalSize = const Size(1080, 8400);
      await tester.pumpAndSettle();
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/dashboard_${theme}_full.png'));
    });
  }

  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';
    testWidgets('welcome and empty Dashboard render ($theme)', (tester) async {
      await tester.runAsync(_loadFonts);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final s = await _fixtureState(tester, data: false);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: BudgetApp(themeMode: dark ? ThemeMode.dark : ThemeMode.light),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Import statement'), findsOneWidget);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/welcome_$theme.png'));
      await tester.tap(find.text('Skip'));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('No payments yet'), findsOneWidget);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/empty_$theme.png'));
    });
  }

  // WP8 screenshots: Payments in both themes, the payment sheet and the edit screen.
  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';
    testWidgets('payments, sheet and edit render at phone size ($theme)', (tester) async {
      await tester.runAsync(_loadFonts);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final s = await _fixtureState(tester);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: BudgetApp(themeMode: dark ? ThemeMode.dark : ThemeMode.light),
        ),
      );
      await tester.pumpAndSettle();
      tester.state<HomeShellState>(find.byType(HomeShell)).go(1);
      await tester.pumpAndSettle();
      expect(find.text('Needs category'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/payments_$theme.png'));
      await tester.tap(find.text('Netflix').first);
      await tester.pumpAndSettle();
      expect(find.text('Remember for Netflix'), findsOneWidget);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/sheet_$theme.png'));
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit transaction'), findsOneWidget);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/edit_$theme.png'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a category'), findsOneWidget);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/picker_$theme.png'));
    });
  }

  testWidgets('all tabs render with data at phone size', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final s = await _fixtureState(tester);

    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    for (final (i, name) in ['tab_dashboard', 'payments', 'budgets', 'insights', 'more'].indexed) {
      tester.state<HomeShellState>(find.byType(HomeShell)).go(i);
      await tester.pumpAndSettle();
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/$name.png'));
    }
    // open a transaction sheet
    tester.state<HomeShellState>(find.byType(HomeShell)).go(1);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Netflix').first);
    await tester.pumpAndSettle();
    if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/sheet.png'));
    expect(find.text('Remember for Netflix'), findsOneWidget);
    // edit screen from the sheet
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit transaction'), findsOneWidget);
    if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/edit.png'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(HomeShell))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();

    // add menu -> voice
    tester.state<HomeShellState>(find.byType(HomeShell)).go(0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/add_menu.png'));
    await tester.tap(find.text('Add by voice'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'tea 20 and auto 60 yesterday');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text('I found 2 transactions:'), findsOneWidget);
    if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/voice_before.png'));
    await tester.tap(find.text('Save').first);
    for (var i = 0; i < 10 && find.text('Saved').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/voice.png'));
    expect(s.txns.where((t) => t.source == TxnSource.manual).length, 1);
  });
}
