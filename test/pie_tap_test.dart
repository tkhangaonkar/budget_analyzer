import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('tapping the donut (centre and slices) never breaks the dashboard', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final s = AppState();
    await tester.runAsync(() async {
      await s.load(file: File('${Directory.systemTemp.createTempSync('p').path}/d.json'));
      await s.importParsed(parseStatementWords(extractWords(File('test/fixtures/sbi_sample.pdf').readAsBytesSync())));
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    final pie = find.byType(PieChart);
    final c = tester.getCenter(pie);
    for (final p in [
      c,
      c.translate(0, -50),
      c.translate(0, 50),
      c.translate(-50, -20),
      c.translate(0, -70),
      c.translate(70, 0),
    ]) {
      // press and hold (a frame is drawn while the finger is down, like on a phone), then drag away
      final g = await tester.startGesture(p);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'press at $p');
      expect(find.text('Where your money went'), findsOneWidget);
      await g.moveBy(const Offset(0, -200));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'tap at $p');
      expect(find.text('Where your money went'), findsOneWidget);
    }

    // What fl_chart sends while a finger is held in the hole / a gap: section index -1.
    void touch(int index) {
      final chart = tester.widget<PieChart>(find.byType(PieChart));
      final cb = chart.data.pieTouchData.touchCallback!;
      final section = index < 0 ? null : chart.data.sections[index];
      cb(
        FlTapDownEvent(TapDownDetails(localPosition: Offset.zero)),
        PieTouchResponse(touchLocation: Offset.zero, touchedSection: PieTouchedSection(section, index, 0, 0)),
      );
    }

    for (final i in [-1, 0, -1, 1]) {
      touch(i);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'touched section $i');
      expect(find.text('Where your money went'), findsOneWidget, reason: 'touched section $i');
    }
    touch(1);
    await tester.pump();
    expect(find.text('Total'), findsNothing); // a slice is selected -> its name is shown in the middle
  });
}
