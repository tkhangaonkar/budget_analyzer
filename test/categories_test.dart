// More → Categories (owner report, 2026-11-06): edit and delete custom categories, rename and hide built-in
// ones. SHOTS=1 flutter test --update-goldens test/categories_test.dart writes renders of the page and its
// sheets to test/shots/ (gitignored) at 412x915 (dark and light) and 360x640 with 1.5x text.
import 'dart:convert';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/ui/categories_screen.dart';
import 'package:budget_analyzer/ui/more_screen.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:budget_analyzer/ui/txn_sheet.dart';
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

File _tempFile() => File('${Directory.systemTemp.createTempSync('cats').path}/budget_data.json');

/// A state with a custom "Pets" category holding two payments (one set by hand), a remembered payee,
/// a note tag and a budget, plus one Fuel payment.
Future<(AppState, File, SpendCategory)> _setup() async {
  final f = _tempFile();
  final s = AppState();
  await s.load(file: f);
  await s.setOnboarded();
  final pets = await s.addCategory('Pets', 0xFF945ECF, 'pets');
  final vet = await s.addManual(date: DateTime(2026, 10, 2), amount: 800, isDebit: true, payee: 'Vet Clinic');
  await s.setCategory(vet, pets.id, applyToPayee: true);
  await s.addManual(date: DateTime(2026, 10, 3), amount: 300, isDebit: true, payee: 'Pet Shop', category: pets.id);
  await s.addManual(date: DateTime(2026, 10, 4), amount: 500, isDebit: true, payee: 'HP Petrol', category: 'fuel');
  await s.setTag('kibble', pets.id);
  await s.setBudget(pets.id, 1500);
  await s.setBudget('groceries', 4000);
  return (s, f, pets);
}

Future<AppState> _reload(File f) async {
  final s = AppState();
  await s.load(file: f);
  return s;
}

void _size(WidgetTester tester, Size logical, {double text = 1.0}) {
  tester.view.devicePixelRatio = 2.625;
  tester.view.physicalSize = logical * 2.625;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _openCategories(WidgetTester tester, AppState s, {ThemeMode mode = ThemeMode.dark}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: s,
      child: BudgetApp(themeMode: mode),
    ),
  );
  await tester.pumpAndSettle();
  tester.state<HomeShellState>(find.byType(HomeShell)).go(4);
  await tester.pumpAndSettle();
  final more = find.descendant(of: find.byType(MoreScreen), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(find.text('Categories'), 100, scrollable: more);
  await tester.pumpAndSettle();
  // Clear the floating nav bar.
  final y = tester.getCenter(find.text('Categories')).dy;
  final h = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  if (y > h - 140) {
    await tester.drag(more, Offset(0, h - 140 - y - 40));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Categories'));
  await tester.pumpAndSettle();
  expect(find.byType(CategoriesPage), findsOneWidget);
}

/// Lets real async work (file IO) finish, pumping frames, until [done] or a timeout.
Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

final _page = find.descendant(of: find.byType(CategoriesPage), matching: find.byType(Scrollable)).first;
Finder _onPage(String text) => find.descendant(of: find.byType(CategoriesPage), matching: find.text(text));

void main() {
  group('category overrides persistence', () {
    test('renames, hidden built-ins and custom edits round-trip through save and load', () async {
      final (s, f, pets) = await _setup();
      await s.updateCategory('food', name: 'Eating out');
      await s.setCategoryHidden('fuel', true);
      await s.updateCategory(pets.id, name: 'Dog', color: 0xFF13A4B4, icon: 'pets');
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect(j['catNames'], {'food': 'Eating out'});
      expect(j['hiddenCats'], ['fuel']);

      final s2 = await _reload(f);
      expect(s2.loadOutcome, LoadOutcome.ok);
      expect(s2.cat('food').name, 'Eating out');
      expect(s2.cat('food').color, SpendCategory.builtinColor);
      expect(s2.hiddenCategories, {'fuel'});
      expect(s2.cat(pets.id).name, 'Dog');
      expect(s2.cat(pets.id).color, 0xFF13A4B4);
      expect(s2.pickableCategories.map((c) => c.id), isNot(contains('fuel')));
      expect(s2.categories.map((c) => c.id), contains('fuel'));

      // The default name clears the override; showing it again clears the hidden flag.
      await s2.updateCategory('food', name: 'Food & Drinks');
      await s2.setCategoryHidden('fuel', false);
      final j2 = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect(j2['catNames'], isEmpty);
      expect(j2['hiddenCats'], isEmpty);
    });

    test('Other and Uncategorized cannot be hidden; Uncategorized cannot be renamed', () async {
      final (s, _, _) = await _setup();
      await s.setCategoryHidden('other', true);
      await s.setCategoryHidden(uncategorized, true);
      await s.updateCategory(uncategorized, name: 'Misc');
      expect(s.hiddenCategories, isEmpty);
      expect(s.cat(uncategorized).name, 'Uncategorized');
      await expectLater(s.deleteCategory('other'), throwsArgumentError);
      await expectLater(s.deleteCategory('food'), throwsArgumentError);
    });

    test('a file from an older build (no keys) or with bad values loads unchanged', () async {
      for (final extra in [
        <String, Object?>{},
        {'catNames': 3, 'hiddenCats': 'fuel'},
        {
          'catNames': {'food': 7, uncategorized: 'Misc', 'nope': 'X', 'rent': '  '},
          'hiddenCats': ['other', uncategorized, 'nope', 5],
        },
        {'catNames': null, 'hiddenCats': null},
      ]) {
        final f = _tempFile();
        f.writeAsStringSync(
          jsonEncode({
            'v': 1,
            'txns': <Object>[],
            'cats': [
              {'id': 'c_1', 'name': 'Pets', 'color': 0xFF945ECF, 'icon': 'pets'},
            ],
            ...extra,
          }),
        );
        final s = await _reload(f);
        expect(s.loadOutcome, LoadOutcome.ok, reason: '$extra');
        expect(s.builtinNames, isEmpty, reason: '$extra');
        expect(s.hiddenCategories, isEmpty, reason: '$extra');
        expect(s.categories.map((c) => c.name), [...defaultCategories.map((c) => c.name), 'Pets']);
      }
    });

    test('a backup carries the overrides; restore still rejects foreign files', () async {
      final (s, _, _) = await _setup();
      await s.updateCategory('food', name: 'Eating out');
      await s.setCategoryHidden('fuel', true);
      final backup = s.exportBackup();

      final other = await _reload(_tempFile());
      await other.restoreBackup(backup);
      expect(other.cat('food').name, 'Eating out');
      expect(other.hiddenCategories, {'fuel'});

      // An old backup without the keys clears them.
      await other.restoreBackup(jsonEncode({'v': 1, 'txns': <Object>[]}));
      expect(other.builtinNames, isEmpty);
      expect(other.hiddenCategories, isEmpty);

      await expectLater(s.restoreBackup('{"catNames":{"food":"X"},"hiddenCats":["fuel"]}'), throwsFormatException);
      expect(s.cat('food').name, 'Eating out');
      expect(s.txns, hasLength(3));
    });
  });

  group('deleting a custom category', () {
    test('moves payments, payee rules, tags and the budget to Other by default', () async {
      final (s, f, pets) = await _setup();
      final moved = await s.deleteCategory(pets.id);
      expect(moved, 2);
      final s2 = await _reload(f);
      expect(s2.customCategories, isEmpty);
      expect(s2.txns.where((t) => t.payee != 'HP Petrol').map((t) => t.category), everyElement('other'));
      expect(s2.payeeRules.values.map((r) => r.category), everyElement('other'));
      expect(s2.userTags['kibble'], 'other');
      expect(s2.budgets.containsKey(pets.id), isFalse);
      expect(s2.budgets['other'], 1500);
      expect(s2.txns.firstWhere((t) => t.payee == 'HP Petrol').category, 'fuel');
    });

    test('moves to the picked category and adds the budget to its own', () async {
      final (s, _, pets) = await _setup();
      await s.deleteCategory(pets.id, moveTo: 'groceries');
      expect(s.txns.where((t) => t.category == 'groceries'), hasLength(2));
      expect(s.budgets['groceries'], 5500);
      expect(s.categorizer.categoryForNote('kibble'), 'groceries');
      await expectLater(s.deleteCategory('c_missing'), throwsArgumentError);
    });

    test('to Uncategorized its payee rules and tags are dropped, so new payments use the keywords', () async {
      // Review fix (2026-11-06): before, the rule and tag were rewritten to Uncategorized and pinned there.
      final (s, f, pets) = await _setup();
      final z = await s.addManual(date: DateTime(2026, 10, 5), amount: 200, isDebit: true, payee: 'Zomato');
      await s.setCategory(z, pets.id, applyToPayee: true);
      await s.setTag('food', pets.id);
      await s.deleteCategory(pets.id, moveTo: uncategorized);
      expect(s.payeeRules.values.where((r) => r.category == uncategorized), isEmpty);
      expect(s.userTags.containsValue(uncategorized), isFalse);
      final s2 = await _reload(f);
      final next = await s2.addManual(date: DateTime(2026, 10, 6), amount: 150, isDebit: true, payee: 'Zomato');
      expect(next.category, 'food');
      final tagged = await s2.addManual(
        date: DateTime(2026, 10, 6),
        amount: 90,
        isDebit: true,
        payee: 'Corner stall',
        note: 'food',
      );
      expect(tagged.category, isNot(uncategorized));
    });

    test('to Uncategorized the budget is dropped', () async {
      final (s, _, pets) = await _setup();
      await s.deleteCategory(pets.id, moveTo: uncategorized);
      expect(s.budgets.containsKey(uncategorized), isFalse);
      expect(s.txns.where((t) => t.category == uncategorized), hasLength(2));
    });
  });

  testWidgets('hidden categories are not offered in pickers, but payments keep showing them', (tester) async {
    _size(tester, const Size(412, 915));
    late AppState s;
    await tester.runAsync(() async {
      (s, _, _) = await _setup();
      await s.setCategoryHidden('fuel', true);
    });
    String? picked;
    Future<void> open({String? selected, bool includeHidden = false}) async {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Builder(
              builder: (c) => TextButton(
                onPressed: () async => picked = await pickCategory(
                  c,
                  s,
                  selected: selected,
                  includeHidden: includeHidden,
                  exclude: const {'rent'},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('Fuel'), findsNothing);
    expect(find.text('Rent & Home'), findsNothing);
    expect(find.text('Groceries'), findsOneWidget);
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(picked, 'groceries');

    Future<void> close() async {
      Navigator.of(tester.element(find.text('Groceries'))).pop();
      await tester.pumpAndSettle();
    }

    await open(selected: 'fuel');
    expect(find.text('Fuel'), findsOneWidget);
    await close();
    await open(includeHidden: true);
    expect(find.text('Fuel'), findsOneWidget);
    await close();

    // The payment's own row and sheet still say Fuel.
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    tester.state<HomeShellState>(find.byType(HomeShell)).go(1);
    await tester.pumpAndSettle();
    expect(find.textContaining('Fuel'), findsWidgets);
  });

  testWidgets('Categories page: delete a custom category, moving its payments to a picked one', (tester) async {
    _size(tester, const Size(412, 915));
    late AppState s;
    late SpendCategory pets;
    await tester.runAsync(() async => (s, _, pets) = await _setup());
    await _openCategories(tester, s);
    expect(find.text('Pets'), findsOneWidget);
    expect(find.text('2 payments'), findsOneWidget);

    await tester.tap(find.text('Pets'));
    await tester.pumpAndSettle();
    expect(find.text('Edit category'), findsOneWidget);
    await tester.ensureVisible(find.text('Delete category'));
    await tester.tap(find.text('Delete category'));
    await tester.pumpAndSettle();
    expect(find.text('Delete "Pets"?'), findsOneWidget);
    expect(find.textContaining('2 payments, 1 remembered payee, 1 note tag, its budget'), findsOneWidget);
    expect(find.text('Other'), findsWidgets); // the default target

    await tester.tap(find.text('Tap to choose another category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete and move'));
    await _waitFor(tester, () => find.byType(CategoryEditor).evaluate().isEmpty);
    expect(find.byType(DeleteCategorySheet), findsNothing);
    expect(find.byType(CategoryEditor), findsNothing);
    expect(s.isCustomCategory(pets.id), isFalse);
    expect(s.paymentCount('groceries'), 2);
    expect(find.text('Pets'), findsNothing);
  });

  testWidgets('Categories page: edit a custom category and rename and hide a built-in one', (tester) async {
    _size(tester, const Size(412, 915));
    late AppState s;
    late SpendCategory pets;
    await tester.runAsync(() async => (s, _, pets) = await _setup());
    await _openCategories(tester, s);

    await tester.tap(find.text('Pets'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dog');
    await tester.tap(find.byTooltip('flight'));
    await tester.ensureVisible(find.bySemanticsLabel('Colour 7'));
    await tester.tap(find.bySemanticsLabel('Colour 7'));
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await _waitFor(tester, () => find.byType(CategoryEditor).evaluate().isEmpty);
    expect(s.cat(pets.id).name, 'Dog');
    expect(s.cat(pets.id).icon, 'flight');
    expect(s.cat(pets.id).color, 0xFF13A4B4);

    // Built-in: rename and hide; no colour, icon or delete.
    await tester.scrollUntilVisible(_onPage('Fuel'), 200, scrollable: _page);
    await tester.pumpAndSettle();
    await tester.tap(_onPage('Fuel'));
    await tester.pumpAndSettle();
    expect(find.text('Colour'), findsNothing);
    expect(find.text('Delete category'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Petrol');
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await _waitFor(tester, () => find.byType(CategoryEditor).evaluate().isEmpty);
    expect(s.cat('fuel').name, 'Petrol');
    expect(s.hiddenCategories, {'fuel'});
    expect(find.textContaining('hidden from pickers'), findsOneWidget);

    // Other can be renamed but not hidden; Uncategorized opens nothing.
    await tester.scrollUntilVisible(_onPage('Other'), 200, scrollable: _page);
    await tester.pumpAndSettle();
    await tester.tap(_onPage('Other'));
    await tester.pumpAndSettle();
    expect(find.text('Show in pickers'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(_onPage('Uncategorized'), 200, scrollable: _page);
    await tester.pumpAndSettle();
    await tester.tap(_onPage('Uncategorized'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryEditor), findsNothing);
  });

  testWidgets('a fast double tap on Add category adds one category', (tester) async {
    // Review fix (2026-11-06): Save had no busy guard.
    _size(tester, const Size(412, 915));
    late AppState s;
    await tester.runAsync(() async => (s, _, _) = await _setup());
    await _openCategories(tester, s);
    await tester.tap(find.byTooltip('Add category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Gym');
    await tester.ensureVisible(find.text('Add category').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add category').last);
    await tester.tap(find.text('Add category').last, warnIfMissed: false);
    await _waitFor(tester, () => find.byType(CategoryEditor).evaluate().isEmpty);
    expect(s.customCategories.map((c) => c.name), ['Pets', 'Gym']);
  });

  testWidgets('adding a category needs a name', (tester) async {
    _size(tester, const Size(412, 915));
    late AppState s;
    await tester.runAsync(() async => (s, _, _) = await _setup());
    await _openCategories(tester, s);
    await tester.tap(find.byTooltip('Add category'));
    await tester.pumpAndSettle();
    expect(find.text('New category'), findsOneWidget);
    await tester.ensureVisible(find.text('Add category').last);
    await tester.tap(find.text('Add category').last);
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Gym');
    await tester.tap(find.text('Add category').last);
    await _waitFor(tester, () => find.byType(CategoryEditor).evaluate().isEmpty);
    expect(s.customCategories.map((c) => c.name), ['Pets', 'Gym']);
  });

  // Renders of the page and its sheets at the owner's phone size in both themes, and at a small phone with
  // large text. Overflow errors fail these tests whether or not SHOTS is set.
  for (final (name, size, text, mode) in [
    ('412_dark', const Size(412, 915), 1.0, ThemeMode.dark),
    ('412_light', const Size(412, 915), 1.0, ThemeMode.light),
    ('360_x1.5', const Size(360, 640), 1.5, ThemeMode.dark),
  ]) {
    testWidgets('Categories page and sheets render ($name)', (tester) async {
      await tester.runAsync(_loadFonts);
      _size(tester, size, text: text);
      late AppState s;
      await tester.runAsync(() async {
        (s, _, _) = await _setup();
        await s.updateCategory('food', name: 'Eating out');
        await s.setCategoryHidden('fuel', true);
      });
      await _openCategories(tester, s, mode: mode);
      Future<void> shot(String what) async {
        if (_shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/categories_${what}_$name.png'));
      }

      await shot('page');
      await tester.tap(find.text('Pets'));
      await tester.pumpAndSettle();
      await shot('edit');
      await tester.ensureVisible(find.text('Delete category'));
      await tester.pumpAndSettle();
      await shot('edit_bottom');
      await tester.tap(find.text('Delete category'));
      await tester.pumpAndSettle();
      await shot('delete');
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(_onPage('Fuel'), 200, scrollable: _page);
      await tester.pumpAndSettle();
      await tester.tap(_onPage('Fuel'));
      await tester.pumpAndSettle();
      await shot('builtin');
    });
  }
}
