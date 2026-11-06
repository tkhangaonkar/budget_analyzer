// WP11: the README screenshot set. Skipped unless SHOTS=1. Regenerate all of docs/screenshots/ with
//   SHOTS=1 flutter test --update-goldens test/screenshots_test.dart
// Phone size 1080x2400 at dpr 2.625 with the real Roboto and Material Icons fonts. The data is the SBI and
// POP UPI fixtures (each repeated page kept once), plus the same rows shifted one month earlier so trends,
// repeating payments and insights have history, two budgets, and a few payees categorized through the app's
// own "Remember for" path.
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final _shots = Platform.environment['SHOTS'] == '1';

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

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

Future<void> _shot(String name) async {
  await expectLater(find.byType(BudgetApp), matchesGoldenFile('../docs/screenshots/$name.png'));
}

/// The fixtures repeat their statement page; keep each row once so the lists read like one real month.
ParseResult _once(ParseResult r) {
  final seen = <String>{};
  return ParseResult(
    [
      for (final row in r.rows)
        if (seen.add('${row.date}|${row.debit}|${row.credit}|${row.narration}')) row,
    ],
    accountHint: r.accountHint,
    bankName: r.bankName,
    kind: r.kind,
  );
}

/// [r] moved one month earlier, without every third row and with higher small payments (September cost a little more).
ParseResult _monthEarlier(ParseResult r) {
  DateTime back(DateTime d) {
    final days = DateTime(d.year, d.month, 0).day;
    return DateTime(d.year, d.month - 1, d.day > days ? days : d.day, d.hour, d.minute);
  }

  double vary(double v, int i) => v == 0 || v >= 5000 ? v : (v * (i.isEven ? 2.0 : 1.6)).roundToDouble();

  return ParseResult(
    [
      for (final (i, row) in r.rows.indexed)
        if (i % 3 != 2)
          ParsedRow(
            back(row.date),
            row.narration,
            vary(row.debit, i),
            row.credit,
            null,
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

Future<AppState> _state(WidgetTester tester, {required bool dark, bool data = true}) async {
  // A fixed clock, so voice drafts read "yesterday" as 7 Oct on every run.
  final s = AppState()..clock = () => DateTime(2026, 10, 8, 10);
  await tester.runAsync(() async {
    await s.load(file: File('${Directory.systemTemp.createTempSync('shots').path}/d.json'));
    await s.setThemeMode(dark ? ThemeMode.dark : ThemeMode.light);
    if (!data) return;
    await s.setOnboarded();
    for (final f in ['sbi_sample.pdf', 'pop_upi.pdf']) {
      final r = _once(parseStatementWords(extractWords(File('test/fixtures/$f').readAsBytesSync())));
      await s.importParsed(_monthEarlier(r));
      await s.importParsed(r);
    }
    // What a user does from the payment sheet: pick a category and "Remember for <payee>".
    for (final (payee, category) in [('Renuka', 'rent'), ('Mrunal T', 'family'), ('Zonexpo', 'shopping')]) {
      final t = s.txns.firstWhere((t) => t.payee == payee);
      await s.setCategory(t, category, applyToPayee: true);
    }
    await s.setBudget('__total', 30000);
    await s.setBudget('food', 300);
    await s.setBudget('groceries', 1000);
  });
  return s;
}

Future<void> _open(WidgetTester tester, AppState s) async {
  await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, int i) async {
  tester.state<HomeShellState>(find.byType(HomeShell)).go(i);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('welcome (dark)', skip: !_shots, (tester) async {
    await tester.runAsync(_loadFonts);
    _phone(tester);
    final s = await _state(tester, dark: true, data: false);
    await _open(tester, s);
    expect(find.text('Import statement'), findsOneWidget);
    await _shot('welcome_dark');
  });

  testWidgets('dark set', skip: !_shots, (tester) async {
    await tester.runAsync(_loadFonts);
    _phone(tester);
    final s = await _state(tester, dark: true);
    await _open(tester, s);
    expect(find.text('Where your money went'), findsOneWidget);
    await _shot('dashboard_dark');

    await _tab(tester, 1);
    await _shot('payments_dark');
    await tester.tap(find.text('Netflix').first);
    await tester.pumpAndSettle();
    expect(find.text('Remember for Netflix'), findsOneWidget);
    await _shot('sheet_dark');
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit transaction'), findsOneWidget);
    await _shot('edit_dark');
    await tester.pageBack();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(HomeShell))).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();

    await _tab(tester, 2);
    await _shot('budgets_dark');
    await _tab(tester, 3);
    expect(find.text('What stands out'), findsOneWidget);
    await _shot('insights_dark');
    await _tab(tester, 4);
    await _shot('more_dark');

    await _tab(tester, 0);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await _shot('add_menu_dark');
    await tester.tap(find.text('Add by voice'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'tea 20 and auto 60 yesterday');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text('I found 2 transactions:'), findsOneWidget);
    await _shot('voice_dark');
  });

  testWidgets('light set', skip: !_shots, (tester) async {
    await tester.runAsync(_loadFonts);
    _phone(tester);
    final s = await _state(tester, dark: false);
    await _open(tester, s);
    await _shot('dashboard_light');
    await _tab(tester, 1);
    await _shot('payments_light');
    await _tab(tester, 4);
    await _shot('more_light');
  });
}
