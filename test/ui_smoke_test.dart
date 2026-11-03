import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Future<void> _loadFonts() async {
  final dir = '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter-sdk/flutter'}/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    roboto.addFont(Future.value(ByteData.sublistView(File('$dir/$f').readAsBytesSync())));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons');
  icons.addFont(Future.value(ByteData.sublistView(File('$dir/MaterialIcons-Regular.otf').readAsBytesSync())));
  await icons.load();
}

void main() {
  testWidgets('all tabs render with data at phone size', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final s = AppState();
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('ui');
      await s.load(file: File('${dir.path}/d.json'));
      final r = parseStatementWords(extractWords(File('test/fixtures/sbi_sample.pdf').readAsBytesSync()));
      await s.importParsed(r);
      await s.setBudget('__total', 60000);
      await s.setBudget('food', 400);
    });

    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    final shots = Platform.environment['SHOTS'] == '1';
    for (final (i, name) in ['dashboard', 'payments', 'budgets', 'insights', 'more'].indexed) {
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
  });
}
