// WP8 (docs/PLAN.md B2): behaviour of the restyled Payments list, payment sheet and add/edit screen.
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:budget_analyzer/ui/transactions_screen.dart';
import 'package:budget_analyzer/ui/txn_sheet.dart';
import 'package:budget_analyzer/ui/txn_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Future<AppState> _state(WidgetTester tester, [Future<void> Function(AppState)? setup]) async {
  final s = AppState();
  await tester.runAsync(() async {
    await s.load(file: File('${Directory.systemTemp.createTempSync('wp8').path}/d.json'));
    if (setup != null) await setup(s);
  });
  return s;
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

/// Lets real async work (file IO) finish, pumping frames, until [done] or a timeout.
Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _openPayments(WidgetTester tester, AppState s) async {
  await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
  await tester.pumpAndSettle();
  tester.state<HomeShellState>(find.byType(HomeShell)).go(1);
  await tester.pumpAndSettle();
}

Future<void> _twoPayments(AppState s) async {
  final now = DateTime.now();
  await s.addManual(date: now, amount: 80, isDebit: true, payee: 'Corner Shop');
  await s.addManual(date: DateTime(now.year, now.month, now.day - 1), amount: 30, isDebit: true, payee: 'Tea Stall');
  await s.setCategory(s.txns.firstWhere((t) => t.payee == 'Tea Stall'), 'food');
}

void main() {
  testWidgets('day headers say Today and Yesterday, rows show badge and signed amount', (tester) async {
    _phone(tester);
    final s = await _state(tester, _twoPayments);
    await _openPayments(tester, s);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('-₹80'), findsOneWidget);
    expect(find.byType(IconBadge), findsNWidgets(2));
  });

  testWidgets('filter pills filter, and an empty result offers Clear filters', (tester) async {
    _phone(tester);
    final s = await _state(tester, _twoPayments);
    await _openPayments(tester, s);
    await tester.tap(find.text('Needs category'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilterPill>(find.widgetWithText(FilterPill, 'Needs category')).selected, isTrue);
    expect(find.text('Corner Shop'), findsOneWidget);
    expect(find.text('Tea Stall'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches these filters'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Corner Shop'), findsOneWidget);
    expect(find.text('Tea Stall'), findsOneWidget);
    expect(tester.widget<FilterPill>(find.widgetWithText(FilterPill, 'Needs category')).selected, isFalse);
  });

  testWidgets('category pill opens the badge grid; picking filters and All categories clears', (tester) async {
    _phone(tester);
    final s = await _state(tester, _twoPayments);
    await _openPayments(tester, s);
    await tester.ensureVisible(find.text('Category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a category'), findsOneWidget);
    await tester.tap(find.text('Food & Drinks').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilterPill, 'Food & Drinks'), findsOneWidget);
    expect(find.text('Tea Stall'), findsOneWidget);
    expect(find.text('Corner Shop'), findsNothing);

    await tester.ensureVisible(find.widgetWithText(FilterPill, 'Food & Drinks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterPill, 'Food & Drinks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All categories'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilterPill, 'Category'), findsOneWidget);
    expect(find.text('Corner Shop'), findsOneWidget);
  });

  testWidgets('sheet: Change category with Remember on updates every payment to the payee', (tester) async {
    _phone(tester);
    final s = await _state(tester, (s) async {
      final now = DateTime.now();
      await s.addManual(date: now, amount: 80, isDebit: true, payee: 'Corner Shop');
      await s.addManual(date: now, amount: 40, isDebit: true, payee: 'Corner Shop');
    });
    await _openPayments(tester, s);
    await tester.tap(find.text('Corner Shop').first);
    await tester.pumpAndSettle();
    expect(find.text('Remember for Corner Shop'), findsOneWidget);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await _waitFor(tester, () => s.txns.every((t) => t.category == 'groceries'));
    expect(s.txns.where((t) => t.category == 'groceries').length, 2);
  });

  testWidgets('sheet: Delete asks first, then removes the payment', (tester) async {
    _phone(tester);
    final s = await _state(tester, _twoPayments);
    await _openPayments(tester, s);
    await tester.tap(find.text('Corner Shop'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this payment?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await _waitFor(tester, () => find.text('Corner Shop').evaluate().isEmpty);
    expect(s.txns.single.payee, 'Tea Stall');
    expect(find.text('Corner Shop'), findsNothing);
  });

  testWidgets('add screen: Save needs an amount, then adds the payment', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(theme: buildTheme(Brightness.dark), home: const TxnEditScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add transaction'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an amount'), findsOneWidget);
    expect(s.txns, isEmpty);

    await tester.enterText(find.byType(TextField).first, '120.50');
    await tester.pumpAndSettle();
    expect(find.text('Enter an amount'), findsNothing, reason: 'the error clears as soon as the amount is valid');
    await tester.enterText(find.byType(TextField).at(1), 'Auto');
    await tester.tap(find.text('Money received'));
    await tester.pumpAndSettle();
    expect(find.text('Received from'), findsOneWidget);
    await tester.tap(find.text('Money spent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await _waitFor(tester, () => s.txns.isNotEmpty);
    final t = s.txns.single;
    expect(t.amount, 120.5);
    expect(t.payee, 'Auto');
    expect(t.isDebit, isTrue);
    expect(t.source, TxnSource.manual);
  });

  // Review of wp8 (2026-11-06): two-line names overflowed the fixed-ratio grid cells at larger text sizes.
  for (final size in const [Size(360, 640), Size(412, 915)]) {
    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets('category grid does not overflow at ${size.width.toInt()}x${size.height.toInt()}, text x$scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final s = await _state(tester);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: s,
            child: MaterialApp(
              theme: buildTheme(Brightness.dark),
              builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Builder(
                builder: (c) => Scaffold(
                  body: Center(
                    child: TextButton(onPressed: () => pickCategory(c, s, allowClear: true), child: const Text('open')),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Scroll through the whole grid so every cell is laid out.
        for (var i = 0; i < 12; i++) {
          await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        expect(find.text('Savings & Investments'), findsOneWidget);
      });
    }
  }

  testWidgets('edit screen: the date picker opens for a payment dated before 2015', (tester) async {
    _phone(tester);
    late Txn old;
    final s = await _state(tester, (s) async {
      old = await s.addManual(date: DateTime(2012, 3, 4), amount: 50, isDebit: true, payee: 'Old Shop');
    });
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: TxnEditScreen(txn: old),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  // WP11: the floating Add button must not sit on a row's amount while the list scrolls.
  testWidgets('the Add button hides while scrolling down and comes back on scroll up and at the end', (tester) async {
    _phone(tester);
    final s = await _state(tester, (s) async {
      final now = DateTime.now();
      for (var i = 0; i < 30; i++) {
        await s.addManual(
          date: DateTime(now.year, now.month, 1 + i % 20),
          amount: 10.0 + i,
          isDebit: true,
          payee: 'Shop $i',
        );
      }
    });
    await _openPayments(tester, s);
    bool visible() => tester.state<HomeShellState>(find.byType(HomeShell)).fabVisible;
    double scale() => tester
        .widget<AnimatedScale>(find.ancestor(of: find.byTooltip('Add'), matching: find.byType(AnimatedScale)))
        .scale;
    expect(visible(), isTrue);
    expect(scale(), 1);

    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -300)); // scroll down
    await tester.pumpAndSettle();
    expect(visible(), isFalse);
    expect(scale(), 0);
    expect(
      tester
          .widget<IgnorePointer>(find.ancestor(of: find.byTooltip('Add'), matching: find.byType(IgnorePointer)).first)
          .ignoring,
      isTrue,
    );

    await tester.drag(list, const Offset(0, 100)); // scroll up
    await tester.pumpAndSettle();
    expect(visible(), isTrue);

    // Down to the end: hidden on the way, shown again once the list rests at its end.
    final pos = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable))).position;
    for (var i = 0; i < 20 && pos.extentAfter > 0; i++) {
      await tester.drag(list, const Offset(0, -500));
      await tester.pumpAndSettle();
      if (pos.extentAfter > 0) expect(visible(), isFalse);
    }
    expect(pos.extentAfter, 0);
    expect(visible(), isTrue);
    expect(scale(), 1);
    final lastRow = tester.getRect(find.byType(TxnTile).last);
    expect(lastRow.bottom, lessThanOrEqualTo(tester.getRect(find.byTooltip('Add')).top));
  });
}
