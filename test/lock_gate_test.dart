// App lock (owner report, 2026-11-06): after a successful fingerprint the prompt ("Authentication required")
// sometimes came back and the app stayed locked. These tests drive LockGate with a fake authenticator and
// the lifecycle changes Android sends around a BiometricPrompt: inactive, sometimes paused, then resumed.
import 'dart:async';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

/// A fake system prompt. Each call opens a "prompt" that stays open until the test answers it.
class _FakePrompt {
  int calls = 0;
  Completer<bool>? _open;
  bool get isOpen => _open != null && !_open!.isCompleted;

  Future<bool> call() {
    calls++;
    final c = _open = Completer<bool>();
    return c.future;
  }

  void succeed() => _open!.complete(true);
  void cancel() => _open!.complete(false);
  void fail(Object e) => _open!.completeError(e);
}

class _Clock {
  DateTime t = DateTime(2026, 11, 6, 10);
  DateTime now() => t;
  void advance(Duration d) => t = t.add(d);
}

Future<AppState> _lockedState(WidgetTester tester) async {
  final s = AppState();
  await tester.runAsync(() async {
    await s.load(file: File('${Directory.systemTemp.createTempSync('lock').path}/d.json'));
    await s.setAppLock(true);
  });
  return s;
}

Future<void> _pumpGate(WidgetTester tester, AppState s, _FakePrompt prompt, _Clock clock) async {
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(
        home: LockGate(authenticate: prompt.call, now: clock.now, child: const Text('unlocked')),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _life(WidgetTester tester, List<AppLifecycleState> states) async {
  for (final st in states) {
    tester.binding.handleAppLifecycleStateChanged(st);
    await tester.pump();
  }
}

const _promptOpens = [AppLifecycleState.inactive];
const _promptOpensAndPauses = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
const _promptCloses = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

/// Goes to the background for [d] and comes back.
Future<void> _background(WidgetTester tester, _Clock clock, Duration d) async {
  await _life(tester, _promptOpensAndPauses);
  clock.advance(d);
  await _life(tester, _promptCloses);
  await _settle(tester);
}

void main() {
  late _Clock clock;
  setUp(() => clock = _Clock());
  tearDown(() => TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed));

  testWidgets('one fingerprint unlocks when the prompt pauses and resumes the app (success before resume)', (
    tester,
  ) async {
    final s = await _lockedState(tester);
    final prompt = _FakePrompt();
    await _pumpGate(tester, s, prompt, clock);
    expect(prompt.calls, 1);
    await _life(tester, _promptOpensAndPauses);
    clock.advance(const Duration(seconds: 3));
    prompt.succeed();
    await tester.pump();
    await _life(tester, _promptCloses);
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);
    expect(prompt.calls, 1);
  });

  testWidgets('one fingerprint unlocks when the success arrives after the resume (delayed result)', (tester) async {
    final s = await _lockedState(tester);
    final prompt = _FakePrompt();
    await _pumpGate(tester, s, prompt, clock);
    await _life(tester, _promptOpensAndPauses);
    clock.advance(const Duration(seconds: 3));
    await _life(tester, _promptCloses);
    await tester.pump(const Duration(milliseconds: 400));
    prompt.succeed();
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);
    expect(prompt.calls, 1);
  });

  testWidgets('after a re-lock, the prompt closing does not lock again or prompt twice', (tester) async {
    // Before the fix the pause time was never cleared: after one long background stay, the resume that
    // follows the prompt re-locked the app and opened a second prompt.
    final s = await _lockedState(tester);
    final prompt = _FakePrompt();
    await _pumpGate(tester, s, prompt, clock);
    prompt.succeed();
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);

    await _background(tester, clock, const Duration(minutes: 5));
    expect(find.text('unlocked'), findsNothing);
    expect(prompt.calls, 2);

    // This prompt only makes the app inactive (no pause), and the success comes before the resume.
    await _life(tester, _promptOpens);
    prompt.succeed();
    await tester.pump();
    await _life(tester, [AppLifecycleState.resumed]);
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);
    expect(prompt.calls, 2);
  });

  testWidgets('cancel keeps it locked with an Unlock button, and the prompt is not reopened by itself', (tester) async {
    final s = await _lockedState(tester);
    final prompt = _FakePrompt();
    await _pumpGate(tester, s, prompt, clock);
    await _life(tester, _promptOpensAndPauses);
    prompt.cancel();
    await _life(tester, _promptCloses);
    await _settle(tester);
    expect(find.text('unlocked'), findsNothing);
    expect(find.text('Unlock'), findsOneWidget);
    expect(prompt.calls, 1);

    await tester.tap(find.text('Unlock'));
    await _settle(tester);
    expect(prompt.calls, 2);
    // A second tap while the prompt is open does not open another one.
    await tester.tap(find.text('Unlock'));
    await _settle(tester);
    expect(prompt.calls, 2);
    prompt.succeed();
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);
  });

  testWidgets('an error from the prompt (such as auth in progress) keeps it locked, Unlock asks again', (tester) async {
    final s = await _lockedState(tester);
    final prompt = _FakePrompt();
    await _pumpGate(tester, s, prompt, clock);
    prompt.fail(const LocalAuthException(code: LocalAuthExceptionCode.authInProgress));
    await _settle(tester);
    expect(find.text('Unlock'), findsOneWidget);
    expect(prompt.calls, 1);
    await tester.tap(find.text('Unlock'));
    await _settle(tester);
    prompt.succeed();
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);
  });

  testWidgets('re-locks only after more than 2 minutes in the background', (tester) async {
    final s = await _lockedState(tester);
    final prompt = _FakePrompt();
    await _pumpGate(tester, s, prompt, clock);
    prompt.succeed();
    await _settle(tester);

    await _background(tester, clock, const Duration(minutes: 1, seconds: 50));
    expect(find.text('unlocked'), findsOneWidget);
    expect(prompt.calls, 1);

    // A short trip after a long time unlocked does not count the time in between.
    clock.advance(const Duration(minutes: 30));
    await _background(tester, clock, const Duration(seconds: 10));
    expect(find.text('unlocked'), findsOneWidget);

    await _background(tester, clock, const Duration(minutes: 2, seconds: 1));
    expect(find.text('unlocked'), findsNothing);
    expect(prompt.calls, 2);
    prompt.succeed();
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);
    expect(prompt.calls, 2);
  });

  testWidgets('a long wait on the lock screen with the prompt open does not reopen it', (tester) async {
    final s = await _lockedState(tester);
    final prompt = _FakePrompt();
    await _pumpGate(tester, s, prompt, clock);
    await _life(tester, _promptOpensAndPauses);
    clock.advance(const Duration(minutes: 4));
    await _life(tester, _promptCloses);
    await _settle(tester);
    expect(prompt.calls, 1);
    prompt.succeed();
    await _settle(tester);
    expect(find.text('unlocked'), findsOneWidget);
    expect(prompt.calls, 1);
  });

  // Review fix (2026-11-06): the gate wraps the Navigator, so a re-lock covers pushed pages, sheets and
  // dialogs, and they are still there after unlocking. Before, LockGate was the home route only.
  for (final (what, open) in <(String, void Function(BuildContext))>[
    (
      'pushed page',
      (c) => Navigator.of(c).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Center(child: Text('secret'))),
        ),
      ),
    ),
    ('bottom sheet', (c) => showGlassSheet<void>(context: c, builder: (_) => const Text('secret'))),
    (
      'dialog',
      (c) => showDialog<void>(
        context: c,
        builder: (_) => const AlertDialog(content: Text('secret')),
      ),
    ),
  ]) {
    testWidgets('a re-lock covers an open $what; cancel keeps it covered; unlock brings it back', (tester) async {
      final s = await _lockedState(tester);
      await tester.runAsync(s.setOnboarded);
      final prompt = _FakePrompt();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: BudgetApp(authenticate: prompt.call, now: clock.now),
        ),
      );
      await _settle(tester);
      expect(find.text('Budget Analyzer is locked'), findsOneWidget);
      prompt.succeed();
      await tester.pumpAndSettle();
      expect(find.byType(HomeShell), findsOneWidget);

      open(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      expect(find.text('secret'), findsOneWidget);

      await _background(tester, clock, const Duration(minutes: 3));
      expect(prompt.calls, 2);
      expect(find.text('Budget Analyzer is locked'), findsOneWidget);
      expect(find.text('secret'), findsNothing);
      expect(find.byType(HomeShell), findsNothing);

      prompt.cancel();
      await _settle(tester);
      expect(find.text('Unlock'), findsOneWidget);
      expect(find.text('secret'), findsNothing);
      // A tap where the page would be reaches only the lock screen.
      await tester.tapAt(tester.getCenter(find.byType(BudgetApp)));
      await _settle(tester);
      expect(find.text('secret'), findsNothing);

      await tester.tap(find.text('Unlock'));
      await _settle(tester);
      prompt.succeed();
      await tester.pumpAndSettle();
      expect(find.text('Budget Analyzer is locked'), findsNothing);
      expect(find.text('secret'), findsOneWidget);
      expect(prompt.calls, 3);
    });
  }
}
