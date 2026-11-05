// WP10: More (Appearance setting), voice drafts, the import summary sheet and the add menu.
// SHOTS=1 flutter test --update-goldens test/more_voice_import_test.dart writes phone-size renders to
// test/shots/ (gitignored) in both themes; the finals are copied to docs/screenshots/.
import 'dart:async';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:budget_analyzer/ui/import_flow.dart';
import 'package:budget_analyzer/ui/theme.dart';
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

Future<(AppState, File)> _state(WidgetTester tester, {bool data = false}) async {
  final s = AppState();
  final f = File('${Directory.systemTemp.createTempSync('wp10').path}/d.json');
  await tester.runAsync(() async {
    await s.load(file: f);
    await s.setOnboarded();
    if (!data) return;
    await s.importParsed(parseStatementWords(extractWords(File('test/fixtures/sbi_sample.pdf').readAsBytesSync())));
    await s.importParsed(parseStatementWords(extractWords(File('test/fixtures/pop_upi.pdf').readAsBytesSync())));
  });
  return (s, f);
}

/// Lets real async work (file IO) finish, pumping frames, until [done] or a timeout.
Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

Future<void> _openVoice(WidgetTester tester) async {
  await tester.tap(find.text('Add'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Add by voice'));
  await tester.pumpAndSettle();
}

Future<void> _say(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.testTextInput.receiveAction(TextInputAction.send);
  await tester.pumpAndSettle();
}

Brightness _brightness(WidgetTester tester) => Theme.of(tester.element(find.byType(HomeShell))).brightness;

void main() {
  testWidgets('More: Appearance switches the theme and saves it', (tester) async {
    _phone(tester);
    final (s, f) = await _state(tester);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    expect(_brightness(tester), Brightness.dark);
    tester.state<HomeShellState>(find.byType(HomeShell)).go(4);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Light'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Light'));
    await _waitFor(tester, () => f.existsSync() && f.readAsStringSync().contains('"theme":"light"'));
    await tester.pumpAndSettle();
    expect(s.themeMode, ThemeMode.light);
    expect(_brightness(tester), Brightness.light);

    await tester.tap(find.text('System'));
    await _waitFor(tester, () => f.readAsStringSync().contains('"theme":"system"'));
    expect(s.themeMode, ThemeMode.system);

    final restored = AppState();
    await tester.runAsync(() => restored.load(file: f));
    expect(restored.themeMode, ThemeMode.system);
  });

  testWidgets('BudgetApp follows the saved setting unless a test overrides it', (tester) async {
    final (s, _) = await _state(tester);
    await tester.runAsync(() => s.setThemeMode(ThemeMode.light));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    expect(_brightness(tester), Brightness.light);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const BudgetApp(themeMode: ThemeMode.dark),
      ),
    );
    await tester.pumpAndSettle();
    expect(_brightness(tester), Brightness.dark);
  });

  testWidgets('voice: discard hides a draft; undo removes a saved one', (tester) async {
    _phone(tester);
    final (s, _) = await _state(tester);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    await _openVoice(tester);
    await _say(tester, 'tea 20 and auto 60');
    expect(find.text('I found 2 transactions:'), findsOneWidget);
    expect(find.text('Save'), findsNWidgets(2));

    await tester.tap(find.text('Discard').first);
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(s.txns.where((t) => t.source == TxnSource.manual), hasLength(1));

    await tester.tap(find.text('Undo'));
    await _waitFor(tester, () => find.text('Save').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(s.txns.where((t) => t.source == TxnSource.manual), isEmpty);
    expect(find.byTooltip('Speak'), findsOneWidget);
  });

  testWidgets('import summary sheet: Done closes it; nothing to categorize shows Done only', (tester) async {
    _phone(tester);
    final (s, _) = await _state(tester);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(HomeShell));
    bool? result = true;
    final summary = ImportSummary(12, 0, DateTime(2026, 10, 1), DateTime(2026, 10, 31), 0, const [], 'SBI ••6789');
    unawaited(
      showGlassSheet<bool>(
        context: ctx,
        builder: (_) => ImportSummarySheet(summary: summary),
      ).then((v) => result = v),
    );
    await tester.pumpAndSettle();
    expect(find.text('12 payments imported'), findsOneWidget);
    expect(find.text('Categorize now'), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(find.byType(ImportSummarySheet), findsNothing);
  });

  // Phone-size renders for the visual check (docs/screenshots/voice_dark.png, more_dark.png, more_light.png).
  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';
    testWidgets('voice, More, import summary and add menu render ($theme)', (tester) async {
      await tester.runAsync(_loadFonts);
      _phone(tester);
      final (s, _) = await _state(tester, data: true);
      // Through the saved setting, so More's Appearance row matches the render.
      await tester.runAsync(() => s.setThemeMode(dark ? ThemeMode.dark : ThemeMode.light));
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
      await tester.pumpAndSettle();

      // More
      tester.state<HomeShellState>(find.byType(HomeShell)).go(4);
      await tester.pumpAndSettle();
      expect(find.text('Appearance'.toUpperCase()), findsOneWidget);
      if (_shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/more_$theme.png'));
      tester.view.physicalSize = const Size(1080, 5600);
      await tester.pumpAndSettle();
      if (_shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/more_${theme}_full.png'));
      tester.view.physicalSize = const Size(1080, 2400);
      await tester.pumpAndSettle();

      // Import summary sheet
      final ctx = tester.element(find.byType(HomeShell));
      final summary = ImportSummary(
        42,
        3,
        DateTime(2026, 10, 1),
        DateTime(2026, 10, 31),
        7,
        const ['Closing balance does not match the payments read'],
        'SBI ••6789',
        merged: 5,
      );
      unawaited(
        showGlassSheet<bool>(
          context: ctx,
          builder: (_) => ImportSummarySheet(summary: summary),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Categorize now'), findsOneWidget);
      if (_shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/import_summary_$theme.png'));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Add menu, then voice with two drafts (one saved)
      tester.state<HomeShellState>(find.byType(HomeShell)).go(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      if (_shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/add_menu_$theme.png'));
      await tester.tap(find.text('Add by voice'));
      await tester.pumpAndSettle();
      await _say(tester, 'tea 20 and auto 60 yesterday');
      await _say(tester, 'got 5000 salary');
      await tester.tap(find.text('Save').first);
      await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      if (_shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/voice_$theme.png'));
    });
  }
}
