import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

// WP9: Budgets and Insights. SHOTS=1 flutter test --update-goldens test/budgets_insights_test.dart writes
// test/shots/budgets_*.png and insights_*.png for docs/screenshots/.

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

/// [r] moved one month earlier, without every third row, so trends and repeating payments have history.
ParseResult _monthEarlier(ParseResult r) {
  DateTime back(DateTime d) {
    final days = DateTime(d.year, d.month, 0).day; // length of the previous month
    return DateTime(d.year, d.month - 1, d.day > days ? days : d.day, d.hour, d.minute);
  }

  return ParseResult(
    [
      for (final (i, row) in r.rows.indexed)
        if (i % 3 != 2)
          ParsedRow(
            back(row.date),
            row.narration,
            row.debit,
            row.credit,
            row.balance,
            payee: row.payee,
            upiId: row.upiId,
            note: row.note,
            ref: row.ref == null ? null : '${row.ref}-prev',
          ),
    ],
    accountHint: r.accountHint,
    bankName: r.bankName,
    kind: r.kind,
  );
}

Future<AppState> _state(WidgetTester tester, {bool data = true, bool twoMonths = true, bool budgets = true}) async {
  final s = AppState();
  await tester.runAsync(() async {
    final dir = Directory.systemTemp.createTempSync('wp9');
    await s.load(file: File('${dir.path}/d.json'));
    if (!data) return;
    for (final f in ['sbi_sample.pdf', 'pop_upi.pdf']) {
      final r = parseStatementWords(extractWords(File('test/fixtures/$f').readAsBytesSync()));
      if (twoMonths) await s.importParsed(_monthEarlier(r));
      await s.importParsed(r);
    }
    if (budgets) {
      await s.setBudget('__total', 90000);
      await s.setBudget('food', 400);
      await s.setBudget('groceries', 6000);
    }
  });
  return s;
}

Future<void> _open(WidgetTester tester, AppState s, int tab, {bool dark = true}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: s,
      child: BudgetApp(themeMode: dark ? ThemeMode.dark : ThemeMode.light),
    ),
  );
  await tester.pumpAndSettle();
  tester.state<HomeShellState>(find.byType(HomeShell)).go(tab);
  await tester.pumpAndSettle();
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

/// Lets the AppState save (real I/O) finish, then settles.
Future<void> _settleSave(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Scrolls the screen's list to its end and checks the last card ends above the floating nav bar.
Future<void> _expectLastCardClearsNav(WidgetTester tester) async {
  final list = find.byType(Scrollable).hitTestable().first;
  for (var i = 0; i < 6; i++) {
    await tester.drag(list, const Offset(0, -2000));
    await tester.pumpAndSettle();
  }
  final navTop = tester.getTopLeft(find.byType(PillNavBar)).dy;
  expect(tester.getBottomLeft(find.byType(GlassCard).last).dy, lessThanOrEqualTo(navTop));
}

void main() {
  final shots = Platform.environment['SHOTS'] == '1';

  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';
    testWidgets('budgets and insights render with two months ($theme)', (tester) async {
      await tester.runAsync(_loadFonts);
      _phone(tester);
      final s = await _state(tester);
      expect(s.months.length, greaterThanOrEqualTo(2));

      await _open(tester, s, 2, dark: dark);
      expect(find.textContaining('Left to spend in'), findsOneWidget);
      expect(find.text('Category budgets'), findsOneWidget);
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/budgets_$theme.png'));

      await _open(tester, s, 3, dark: dark);
      expect(find.text('What stands out'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Category trend'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.byType(Sparkline), findsWidgets);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 5000));
      await tester.pumpAndSettle();
      if (shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/insights_$theme.png'));
      if (shots) {
        tester.view.physicalSize = const Size(1080, 7200);
        await tester.pumpAndSettle();
        await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/insights_${theme}_full.png'));
        await _open(tester, s, 2, dark: dark);
        await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/budgets_${theme}_full.png'));
      }
    });
  }

  testWidgets('insights list repeating payments with NEW and the monthly total, above the nav', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await _open(tester, s, 3);
    await _expectLastCardClearsNav(tester);
    expect(find.text('Total committed every month'), findsOneWidget);
    expect(find.text('Repeating payments'), findsOneWidget);
    expect(find.text('NEW'), findsWidgets);
    expect(find.text('a month'), findsWidgets);
    expect(find.text('Total'), findsOneWidget); // the trend's total row
  });

  testWidgets('insights empty state without data', (tester) async {
    _phone(tester);
    final s = await _state(tester, data: false);
    // Skip the welcome screen.
    await tester.runAsync(s.setOnboarded);
    await _open(tester, s, 3);
    expect(find.text('Import a statement to get insights.'), findsOneWidget);
  });

  testWidgets('one month: no trend card, repeating payments explain why', (tester) async {
    _phone(tester);
    final s = await _state(tester, twoMonths: false);
    await _open(tester, s, 3);
    expect(find.text('Category trend'), findsNothing);
    await tester.scrollUntilVisible(find.textContaining('None found yet'), 300);
    expect(find.textContaining('None found yet'), findsOneWidget);
  });

  testWidgets('set, suggest, edit and remove budgets from the sheet', (tester) async {
    _phone(tester);
    final s = await _state(tester, budgets: false);
    await _open(tester, s, 2);

    // No total yet: a card with a gradient CTA.
    expect(find.text('Set a monthly budget'), findsOneWidget);
    await tester.tap(find.text('Set total budget'));
    await tester.pumpAndSettle();
    expect(find.text('Budget for the whole month'), findsOneWidget);
    // The suggestion pill fills the field with 10% below the average of earlier months.
    final suggestion = find.textContaining('Suggested');
    expect(suggestion, findsOneWidget);
    await tester.tap(suggestion);
    await tester.pump();
    final filled = tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(double.tryParse(filled), greaterThan(0));
    await tester.enterText(find.byType(TextField), '50000');
    await tester.tap(find.text('Save'));
    await _settleSave(tester);
    expect(s.budgets['__total'], 50000);
    expect(find.text('Set a monthly budget'), findsNothing);
    expect(find.byType(HeroAmount), findsOneWidget);

    // Garbage input does not close the sheet or change anything.
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Budget for the whole month'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(s.budgets['__total'], 50000);

    // A category limit moves it into the "Category budgets" card with a progress bar.
    final groceries = find.text('Groceries');
    await tester.scrollUntilVisible(groceries, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(groceries);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3000');
    await tester.tap(find.text('Save'));
    await _settleSave(tester);
    expect(s.budgets['groceries'], 3000);
    expect(find.text('Category budgets'), findsOneWidget);
    expect(find.text('No limit yet'), findsOneWidget);

    // Remove it again.
    await tester.ensureVisible(groceries);
    await tester.pumpAndSettle();
    await tester.tap(groceries);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await _settleSave(tester);
    expect(s.budgets.containsKey('groceries'), isFalse);
    expect(find.text('No limit yet'), findsNothing);
  });

  testWidgets('over budget shows the overspend in the hero', (tester) async {
    _phone(tester);
    final s = await _state(tester, budgets: false);
    await tester.runAsync(() => s.setBudget('__total', 100));
    await _open(tester, s, 2);
    expect(find.textContaining('Over budget in'), findsOneWidget);
    expect(find.textContaining('Over by'), findsWidgets);
  });

  testWidgets('budgets list clears the floating nav', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await _open(tester, s, 2);
    await _expectLastCardClearsNav(tester);
  });

  testWidgets('refunds larger than spending count as nothing spent in the hero', (tester) async {
    _phone(tester);
    final s = await _state(tester, data: false);
    await tester.runAsync(() async {
      await s.setOnboarded();
      final now = DateTime.now();
      await s.addManual(
        date: now,
        amount: 900,
        isDebit: false,
        payee: 'Shop',
        category: 'shopping',
        kind: TxnKind.refund,
      );
      await s.setBudget('__total', 1000);
    });
    await _open(tester, s, 2);
    expect(find.textContaining('Left to spend in'), findsOneWidget);
    expect(tester.widget<HeroAmount>(find.byType(HeroAmount)).value, 1000);
    expect(find.textContaining('₹0 of ₹1,000 · 0%'), findsOneWidget);
  });

  testWidgets('a 7-digit hero stays on one line at 1.5x text, and the % line keeps its numbers', (tester) async {
    tester.view.physicalSize = const Size(1236, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = await _state(tester, budgets: false);
    await tester.runAsync(() => s.setBudget('__total', 9999999));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const MediaQuery(
          data: MediaQueryData(size: Size(412, 800), textScaler: TextScaler.linear(1.5)),
          child: BudgetApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.state<HomeShellState>(find.byType(HomeShell)).go(2);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final hero = find.descendant(of: find.byType(HeroAmount), matching: find.byType(RichText)).at(1);
    final p = tester.renderObject<RenderParagraph>(hero);
    expect(p.didExceedMaxLines, isFalse);
    expect(p.size.height, lessThan(110)); // one line of 66px text (two would be ~150)
    final pctLine = find.textContaining('of ₹99,99,999 · ');
    expect(pctLine, findsOneWidget);
    expect(tester.renderObject<RenderParagraph>(pctLine).didExceedMaxLines, isFalse);
  });

  testWidgets('the sheet rejects 0 with a hint instead of removing the limit', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await _open(tester, s, 2);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Use Remove to clear the limit'), findsOneWidget);
    expect(find.text('Budget for the whole month'), findsOneWidget);
    expect(s.budgets['__total'], 90000);
  });
}
