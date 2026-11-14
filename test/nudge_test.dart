// POP nudge (docs/wiki/capture-without-pdf.md, feature 1): the window decision, the setup phase, and a check
// that the Kotlin copy of the window constants has not drifted from the Dart ones.
import 'dart:io';

import 'package:budget_analyzer/data/nudge_host.dart';
import 'package:budget_analyzer/logic/nudge.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/ui/nudge_section.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:budget_analyzer/ui/voice_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:budget_analyzer/data/app_state.dart';

void main() {
  final t0 = DateTime(2026, 11, 14, 10);

  group('NudgeState.next', () {
    test('the first POP notification posts a nudge', () {
      final r = const NudgeIdle().next(PopNotificationSeen(t0));
      expect(r.action, NudgeAction.post);
      expect(r.state, isA<NudgePosted>());
      expect((r.state as NudgePosted).at, t0);
    });

    test('more POP notifications inside the window post nothing and do not extend it', () {
      var s = const NudgeIdle().next(PopNotificationSeen(t0)).state;
      for (final secs in [1, 20, 60, nudgeWindow.inSeconds - 1]) {
        final r = s.next(PopNotificationSeen(t0.add(Duration(seconds: secs))));
        expect(r.action, NudgeAction.ignore, reason: '$secs s');
        expect((r.state as NudgePosted).at, t0);
        s = r.state;
      }
    });

    test('a notification at or after the window posts again', () {
      final s = NudgePosted(t0);
      final r = s.next(PopNotificationSeen(t0.add(nudgeWindow)));
      expect(r.action, NudgeAction.post);
      expect((r.state as NudgePosted).at, t0.add(nudgeWindow));
    });

    test('a clock that moved back counts as a new payment', () {
      final r = NudgePosted(t0).next(PopNotificationSeen(t0.subtract(const Duration(minutes: 5))));
      expect(r.action, NudgeAction.post);
    });
  });

  test('a nudge is stale after nudgeStaleAfter', () {
    expect(isNudgeStale(t0, t0.add(nudgeStaleAfter - const Duration(seconds: 1))), isFalse);
    expect(isNudgeStale(t0, t0.add(nudgeStaleAfter)), isTrue);
    expect(nudgeStaleAfter, greaterThan(nudgeWindow));
  });

  test('setup phase from the switch and the system access', () {
    expect(nudgePhase(enabled: false, accessGranted: false), NudgePhase.off);
    expect(nudgePhase(enabled: false, accessGranted: true), NudgePhase.off);
    expect(nudgePhase(enabled: true, accessGranted: false), NudgePhase.needsAccess);
    expect(nudgePhase(enabled: true, accessGranted: true), NudgePhase.active);
  });

  test('the Kotlin window constants match the Dart ones', () {
    final kt = File('android/app/src/main/kotlin/com/tkhangaonkar/budget_analyzer/NudgeWindow.kt').readAsStringSync();
    int ms(String name) =>
        int.parse(RegExp('const val $name = ([0-9_]+)L').firstMatch(kt)!.group(1)!.replaceAll('_', ''));
    expect(ms('WINDOW_MS'), nudgeWindow.inMilliseconds);
    expect(ms('STALE_AFTER_MS'), nudgeStaleAfter.inMilliseconds);
    expect(RegExp('const val POP_PACKAGE = "$popPackage"').hasMatch(kt), isTrue);
  });

  test('MainActivity opens the quick add only for a fresh launch, not a recreation', () {
    const dir = 'android/app/src/main/kotlin/com/tkhangaonkar/budget_analyzer';
    final win = File('$dir/NudgeWindow.kt').readAsStringSync();
    final main = File('$dir/MainActivity.kt').readAsStringSync();
    expect(win, contains('fun shouldOpenOnCreate(hasSavedState: Boolean, action: String?): Boolean'));
    expect(RegExp(r'!hasSavedState\s*&&\s*action == ').hasMatch(win), isTrue);
    expect(main, contains('NudgeWindow.shouldOpenOnCreate(savedInstanceState != null, intent?.action)'));
    expect(main, isNot(contains('quickAddPending = intent?.action')));
  });

  group('phone side', () {
    late _FakeHost host;
    setUp(() {
      host = _FakeHost();
      nudgeHost = host;
    });
    tearDown(() => nudgeHost = ChannelNudgeHost());

    Widget app(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: child),
    );

    testWidgets('off by default; switching on without access opens the system screen', (tester) async {
      await tester.pumpWidget(app(const NudgeSection(gap: SizedBox(height: 8))));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('Notification access: not allowed'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(host.enabled, isTrue);
      expect(host.openedSettings, 1);
      expect(find.textContaining('switch on Budget Analyzer'), findsOneWidget);
      host.granted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Notification access: allowed'), findsOneWidget);
      expect(find.text('Working.'), findsOneWidget);
    });

    testWidgets('the section is hidden when there is no phone side', (tester) async {
      host.unavailable = true;
      await tester.pumpWidget(app(const NudgeSection(gap: SizedBox(height: 8))));
      await tester.pumpAndSettle();
      expect(find.text('Payment reminder'), findsNothing);
    });

    testWidgets('a tapped nudge opens Add by voice, on a cold start and while running', (tester) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppState(),
          child: MaterialApp(navigatorKey: key, theme: buildTheme(Brightness.light), home: const SizedBox()),
        ),
      );
      host.launchPending = true;
      await QuickAddOnNudge(host, key).start();
      await tester.pumpAndSettle();
      expect(find.byType(VoiceScreen), findsOneWidget);
      key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.byType(VoiceScreen), findsNothing);
      host.onQuickAdd!();
      await tester.pumpAndSettle();
      expect(find.byType(VoiceScreen), findsOneWidget);
      expect(host.launchPending, isFalse);
    });
  });
}

class _FakeHost implements NudgeHost {
  bool enabled = false, granted = false, unavailable = false, launchPending = false;
  int openedSettings = 0;
  String pkg = '';
  void Function()? onQuickAdd0;
  @override
  set onQuickAdd(void Function()? f) => onQuickAdd0 = f;
  void Function()? get onQuickAdd => onQuickAdd0;
  @override
  Future<NudgeStatus?> status() async => unavailable
      ? null
      : NudgeStatus(
          enabled: enabled,
          accessGranted: granted,
          postAllowed: true,
          package: pkg.isEmpty ? popPackage : pkg,
          defaultPackage: popPackage,
        );
  @override
  Future<void> setEnabled(bool v) async => enabled = v;
  @override
  Future<void> setPackage(String v) async => pkg = v;
  @override
  Future<void> openAccessSettings() async => openedSettings++;
  @override
  Future<bool> takeLaunchRequest() async {
    final p = launchPending;
    launchPending = false;
    return p;
  }
}
