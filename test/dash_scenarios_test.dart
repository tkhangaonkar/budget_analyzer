import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

ParseResult parse(String f) => parseStatementWords(extractWords(File('test/fixtures/$f.pdf').readAsBytesSync()));

void main() {
  final scenarios = <String, Future<void> Function(AppState)>{
    'pop only': (s) async => s.importParsed(parse('pop_upi')),
    'classic only': (s) async => s.importParsed(parse('sbi_classic')),
    'phonepe only': (s) async => s.importParsed(parse('phonepe_like')),
    'manual today only': (s) async {
      await s.addManual(date: DateTime.now(), amount: 20, isDebit: true, payee: 'Tea', note: 'tea');
    },
    'manual income today only': (s) async {
      await s.addManual(date: DateTime.now(), amount: 500, isDebit: false, payee: 'Tejas', note: null);
    },
    'sbi + pop + voice today': (s) async {
      await s.importParsed(parse('sbi_sample'));
      await s.importParsed(parse('pop_upi'));
      await s.addManual(date: DateTime.now(), amount: 20, isDebit: true, payee: 'Tea', note: 'tea');
      await s.addManual(
        date: DateTime.now().subtract(const Duration(days: 1)),
        amount: 60,
        isDebit: true,
        payee: 'Auto',
        note: 'auto',
      );
    },
    'with budgets': (s) async {
      await s.importParsed(parse('sbi_sample'));
      await s.addManual(date: DateTime.now(), amount: 20, isDebit: true, payee: 'Tea', note: 'tea');
      await s.setBudget('__total', 1000);
      await s.setBudget('food', 10);
    },
  };
  for (final e in scenarios.entries) {
    for (final dark in [false, true]) {
      testWidgets('${e.key} dark=$dark', (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
        addTearDown(tester.view.reset);
        final s = AppState();
        await tester.runAsync(() async {
          await s.load(file: File('${Directory.systemTemp.createTempSync('d').path}/d.json'));
          await e.value(s);
        });
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: s,
            child: BudgetApp(themeMode: dark ? ThemeMode.dark : ThemeMode.light),
          ),
        );
        await tester.pumpAndSettle();
        for (var i in [0, 1, 2, 3, 4, 0]) {
          tester.state<HomeShellState>(find.byType(HomeShell)).go(i);
          await tester.pumpAndSettle();
        }
        expect(find.text('Budget Analyzer'), findsWidgets);
      });
    }
  }
}
