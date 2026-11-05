// WP6: the token layer and shared widgets in lib/ui/theme.dart render in both brightnesses.
// SHOTS=1 flutter test --update-goldens test/theme_widgets_test.dart writes a gallery to test/shots/ (gitignored).
import 'dart:io';

import 'package:budget_analyzer/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

Widget _app(Brightness b, Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: buildTheme(Brightness.light),
  darkTheme: buildTheme(Brightness.dark),
  themeMode: b == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
  builder: (c, w) => GlowBackground(child: w!),
  home: Scaffold(body: child),
);

const _navItems = [
  PillNavItem(Icons.dashboard_outlined, 'Dashboard'),
  PillNavItem(Icons.receipt_long_outlined, 'Payments'),
  PillNavItem(Icons.savings_outlined, 'Budgets'),
  PillNavItem(Icons.lightbulb_outline, 'Insights'),
  PillNavItem(Icons.more_horiz, 'More'),
];

/// A screen-like arrangement of every widget, to compare against the style reference.
class _Gallery extends StatelessWidget {
  const _Gallery();
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    Widget row(IconData icon, int color, String name, String sub, double amount, List<double> trend) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          IconBadge(icon: icon, color: t.categoryColor(color)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: t.title),
                Text(sub, style: t.caption),
              ],
            ),
          ),
          Sparkline(trend),
          const SizedBox(width: 12),
          MoneyText(amount),
        ],
      ),
    );
    return Scaffold(
      extendBody: true,
      bottomNavigationBar: PillNavBar(items: _navItems, selectedIndex: 0, onSelected: (_) {}),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 120),
          children: [
            const HeroAmount(label: 'Spent this month', value: 98230.02, delta: -0.12, deltaLabel: 'vs Sep'),
            const SizedBox(height: 20),
            const Row(
              children: [
                Expanded(
                  child: PillButton(icon: Icons.picture_as_pdf_outlined, label: 'Import'),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: PillButton(icon: Icons.mic_none, label: 'Voice'),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: PillButton(icon: Icons.add, label: 'Add'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GlassCard(
              title: 'Where your money went',
              trailing: Text('See all', style: t.caption),
              child: Column(
                children: [
                  row(Icons.restaurant, 0xFFE8743B, 'Food & Drinks', '12 payments · 18%', 4520, [3, 5, 4, 7, 6, 9]),
                  row(Icons.local_grocery_store, 0xFF19A979, 'Groceries', '8 payments · 11%', 2810, [6, 4, 5, 3, 4, 2]),
                  row(Icons.home, 0xFF13A4B4, 'Rent & Home', '1 payment · 40%', 15000, [5, 5, 5, 5, 5, 5]),
                ],
              ),
            ),
            const SizedBox(height: 16),
            GlassCard(
              child: Row(
                children: [
                  Expanded(child: Text('Received', style: t.caption)),
                  const MoneyText(45000, credit: true),
                ],
              ),
            ),
            const SizedBox(height: 24),
            GradientButton(label: 'Import statement', icon: Icons.upload_file, onPressed: () {}),
            const SizedBox(height: 12),
            const GradientButton(label: 'Disabled'),
          ],
        ),
      ),
    );
  }
}

void main() {
  for (final b in Brightness.values) {
    group('${b.name}:', () {
      testWidgets('theme carries tokens and transparent scaffold', (tester) async {
        await tester.pumpWidget(_app(b, const SizedBox()));
        final ctx = tester.element(find.byType(SizedBox).last);
        final theme = Theme.of(ctx);
        expect(theme.brightness, b);
        expect(theme.extension<AppTokens>(), b == Brightness.dark ? AppTokens.dark : AppTokens.light);
        expect(theme.scaffoldBackgroundColor.a, 0);
        expect(find.byType(GlowBackground), findsOneWidget);
      });

      testWidgets('GlassCard shows title, trailing and child, and taps', (tester) async {
        var taps = 0;
        await tester.pumpWidget(
          _app(b, GlassCard(title: 'Title', trailing: const Text('T'), onTap: () => taps++, child: const Text('Body'))),
        );
        expect(find.text('Title'), findsOneWidget);
        expect(find.text('T'), findsOneWidget);
        await tester.tap(find.text('Body'));
        expect(taps, 1);
      });

      testWidgets('GradientButton fires and disables', (tester) async {
        var taps = 0;
        await tester.pumpWidget(
          _app(
            b,
            Column(
              children: [
                GradientButton(label: 'Go', icon: Icons.check, onPressed: () => taps++),
                const GradientButton(label: 'Off'),
              ],
            ),
          ),
        );
        await tester.tap(find.text('Go'));
        await tester.tap(find.text('Off'));
        expect(taps, 1);
        expect(
          tester.widget<Opacity>(find.ancestor(of: find.text('Off'), matching: find.byType(Opacity))).opacity,
          0.45,
        );
      });

      testWidgets('PillButton shows icon and label and taps', (tester) async {
        var taps = 0;
        await tester.pumpWidget(_app(b, PillButton(icon: Icons.mic, label: 'Voice', onPressed: () => taps++)));
        expect(find.byIcon(Icons.mic), findsOneWidget);
        await tester.tap(find.text('Voice'));
        expect(taps, 1);
      });

      testWidgets('PillNavBar is icon-only with tooltips and semantics', (tester) async {
        final handle = tester.ensureSemantics();
        var selected = 0;
        await tester.pumpWidget(
          _app(
            b,
            StatefulBuilder(
              builder: (c, set) => Align(
                alignment: Alignment.bottomCenter,
                child: PillNavBar(
                  items: _navItems,
                  selectedIndex: selected,
                  onSelected: (i) => set(() => selected = i),
                ),
              ),
            ),
          ),
        );
        expect(find.text('Payments'), findsNothing); // icon-only
        expect(find.byTooltip('Payments'), findsOneWidget);
        expect(find.bySemanticsLabel('Budgets'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.savings_outlined));
        await tester.pumpAndSettle();
        expect(selected, 2);
        expect(tester.getSemantics(find.bySemanticsLabel('Budgets')), isSemantics(isSelected: true, isButton: true));
        handle.dispose();
      });

      testWidgets('HeroAmount dims the paise and shows the change chip', (tester) async {
        await tester.pumpWidget(_app(b, const HeroAmount(value: 1234.5, delta: -0.12, deltaLabel: 'vs Sep')));
        final rich = tester.widget<RichText>(find.byType(RichText).first).text as TextSpan;
        final spans = rich.children!.first as TextSpan;
        final parts = (spans.children!).cast<TextSpan>();
        expect(parts[0].text, '₹1,234');
        expect(parts[1].text, '.50');
        expect(parts[1].style!.color!.a, closeTo(parts[0].style!.color!.a * 0.4, 0.01));
        expect(find.text('12% vs Sep'), findsOneWidget);
        expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget);
        final t = b == Brightness.dark ? AppTokens.dark : AppTokens.light;
        expect(tester.widget<Text>(find.text('12% vs Sep')).style!.color, t.success); // less spending is good
      });

      testWidgets('HeroAmount: a rise in spending is red, no delta hides the chip', (tester) async {
        await tester.pumpWidget(
          _app(
            b,
            const Column(
              children: [
                HeroAmount(value: 10, delta: 0.3, deltaLabel: 'vs Aug'),
                HeroAmount(value: -5, delta: double.infinity),
              ],
            ),
          ),
        );
        final t = b == Brightness.dark ? AppTokens.dark : AppTokens.light;
        expect(tester.widget<Text>(find.text('30% vs Aug')).style!.color, t.danger);
        expect(find.byIcon(Icons.arrow_drop_up), findsOneWidget);
        expect(find.textContaining('%'), findsOneWidget);
      });

      testWidgets('ErrorPanel shows the error text in the danger colour', (tester) async {
        await tester.pumpWidget(_app(b, const ErrorPanel(message: 'RangeError: boom')));
        final t = b == Brightness.dark ? AppTokens.dark : AppTokens.light;
        expect(find.text('RangeError: boom'), findsOneWidget);
        expect(tester.widget<Icon>(find.byIcon(Icons.error_outline)).color, t.danger);
      });

      testWidgets('HeroAmount fits 360 wide at 1.5x text with a long change label', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          _app(
            b,
            const Padding(
              padding: EdgeInsets.all(16),
              child: HeroAmount(
                label: 'Spent this month',
                value: 1234567.89,
                delta: -0.123,
                deltaLabel: 'vs the same days of September last year',
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('Sparkline paints any list, including empty and flat', (tester) async {
        await tester.pumpWidget(
          _app(
            b,
            const Column(
              children: [
                Sparkline([]),
                Sparkline([5]),
                Sparkline([2, 2, 2]),
                Sparkline([1, 5, double.nan, 3]),
              ],
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(Sparkline), findsNWidgets(4));
      });

      testWidgets('IconBadge and MoneyText', (tester) async {
        await tester.pumpWidget(
          _app(
            b,
            const Column(
              children: [
                IconBadge(icon: Icons.restaurant, color: Color(0xFFE8743B)),
                MoneyText(250),
                MoneyText(45000, credit: true),
              ],
            ),
          ),
        );
        final t = b == Brightness.dark ? AppTokens.dark : AppTokens.light;
        expect(find.byIcon(Icons.restaurant), findsOneWidget);
        expect(tester.widget<Text>(find.text('-₹250')).style!.color, t.textHi);
        expect(tester.widget<Text>(find.text('+₹45,000')).style!.color, t.success);
      });

      testWidgets('gallery renders', (tester) async {
        await tester.runAsync(_loadFonts);
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(b, const _Gallery()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (Platform.environment['SHOTS'] == '1') {
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/gallery_${b.name}.png'));
        }
      });
    });
  }

  test('safeIndex guards both ends', () {
    expect(safeIndex([1, 2, 3], 0), 1);
    expect(safeIndex([1, 2, 3], 2), 3);
    expect(safeIndex([1, 2, 3], 3), isNull);
    expect(safeIndex([1, 2, 3], -1), isNull);
    expect(safeIndex(<int>[], 0), isNull);
  });

  test('categoryColor keeps contrast on the dark background', () {
    for (final c in [0xFF2F6497, 0xFF7F7F7F, 0xFFF0AB00, 0xFF8C564B]) {
      final hsl = HSLColor.fromColor(AppTokens.dark.categoryColor(c));
      expect(hsl.lightness, greaterThanOrEqualTo(0.58));
      expect(HSLColor.fromColor(AppTokens.light.categoryColor(c)).lightness, lessThanOrEqualTo(0.5));
    }
  });

  test('tokens lerp between brightnesses', () {
    final mid = AppTokens.dark.lerp(AppTokens.light, 0.5);
    expect(mid.bg, Color.lerp(AppTokens.dark.bg, AppTokens.light.bg, 0.5));
    expect(AppTokens.dark.lerp(null, 0.5), AppTokens.dark);
    expect(AppTokens.dark.copyWith().primary, AppTokens.dark.primary);
  });
}
