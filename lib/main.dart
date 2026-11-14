import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import 'data/app_state.dart';
import 'data/backup.dart';
import 'data/nudge_host.dart';
import 'data/receipt_share.dart';
import 'data/sms_capture.dart';
import 'data/sms_host.dart';
import 'ui/budgets_screen.dart';
import 'ui/add_menu.dart';
import 'ui/dashboard_screen.dart';
import 'ui/import_flow.dart';
import 'ui/insights_screen.dart';
import 'ui/more_screen.dart';
import 'ui/theme.dart';
import 'ui/voice_screen.dart';
import 'ui/transactions_screen.dart';
import 'ui/welcome_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Release builds show a plain grey box when a screen fails to draw.
  // Show what went wrong instead, so it can be reported and fixed.
  ErrorWidget.builder = (details) => ErrorPanel(message: details.exceptionAsString());
  final state = AppState();
  runApp(ChangeNotifierProvider.value(value: state, child: const BudgetApp()));
  // LockGate shows a spinner on the glow until this finishes. load() never throws (PLAN.md A1-23); a
  // damaged file is reported through AppState.loadOutcome, shown as a banner on the Dashboard and in More.
  await state.load();
  // Automatic backups: once now if the last one is over a day old, and again whenever the app comes back to
  // the front. Neither waits for the backup; AutoBackup never runs two at once.
  unawaited(state.autoBackup.run(BackupTrigger.daily));
  BackupOnResume(state.autoBackup);
  unawaited(QuickAddOnNudge(nudgeHost, appNavigatorKey).start());
  unawaited(ReceiptShareController(shareHost, receiptTextReader, appNavigatorKey).start());
  // Alerts queued by the SMS receiver (docs/wiki/capture-without-pdf.md, feature 3).
  final sms = SmsCaptureController(smsHost, state, appNavigatorKey);
  smsCapture = sms;
  unawaited(sms.start());
}

final appNavigatorKey = GlobalKey<NavigatorState>();

/// Opens Add by voice when the owner taps the "Looks like you just paid" nudge, on a cold start (asked once
/// for) or while the app runs (pushed). The route goes onto the app's Navigator; [LockGate] covers the
/// Navigator while the app is locked, so the screen only shows after unlock.
class QuickAddOnNudge {
  final NudgeHost host;
  final GlobalKey<NavigatorState> navigator;
  QuickAddOnNudge(this.host, this.navigator);

  Future<void> start() async {
    host.onQuickAdd = open;
    if (await host.takeLaunchRequest()) open();
  }

  void open() {
    final nav = navigator.currentState;
    if (nav == null) {
      // The first frame has not built the Navigator yet.
      WidgetsBinding.instance.addPostFrameCallback((_) => navigator.currentState?.push(_route()));
      return;
    }
    nav.push(_route());
  }

  static Route<void> _route() => MaterialPageRoute<void>(builder: (_) => const VoiceScreen());
}

/// Asks for a daily backup each time the app comes back to the front.
class BackupOnResume with WidgetsBindingObserver {
  final AutoBackup backup;
  BackupOnResume(this.backup) {
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(backup.run(BackupTrigger.daily));
  }
}

class BudgetApp extends StatefulWidget {
  /// Overrides the saved Appearance setting ([AppState.themeMode], dark by default, docs/PLAN.md B1).
  /// Tests pass a mode to render a given theme; the app passes none.
  final ThemeMode? themeMode;

  /// Passed to [LockGate]; tests pass a fake prompt and clock.
  final Future<bool> Function()? authenticate;
  final DateTime Function() now;
  const BudgetApp({super.key, this.themeMode, this.authenticate, this.now = DateTime.now});

  @override
  State<BudgetApp> createState() => _BudgetAppState();
}

class _BudgetAppState extends State<BudgetApp> {
  // Created before MaterialApp, so its Back handler is asked before the one that pops the Navigator.
  final _backGuard = LockBackGuard();

  @override
  void dispose() {
    _backGuard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final saved = context.select<AppState, ThemeMode>((s) => s.themeMode);
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'Budget Analyzer',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: widget.themeMode ?? saved,
      // The gate wraps the Navigator, so when locked it covers every route, sheet and dialog, and the
      // Navigator (with whatever was open) stays in the tree to come back on unlock.
      builder: (context, child) => GlowBackground(
        child: LockGate(
          authenticate: widget.authenticate,
          now: widget.now,
          backGuard: _backGuard,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

/// Ignores system Back (and the predictive back gesture) while the lock screen shows. Before 2026-11-13 Back
/// went to the app's Navigator under the lock screen and closed the page there (backlog).
///
/// The binding asks its observers in the order they were added, and MaterialApp's own observer pops the
/// Navigator, so this one must be created before MaterialApp is built ([BudgetApp] does).
class LockBackGuard with WidgetsBindingObserver {
  /// Set by [LockGate] on every build.
  bool locked = false;

  LockBackGuard() {
    WidgetsBinding.instance.addObserver(this);
  }

  void dispose() => WidgetsBinding.instance.removeObserver(this);

  @override
  Future<bool> didPopRoute() async => locked;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => locked;
}

/// Whether the lock screen's system prompt is due to open by itself, open, or closed (cancelled or failed).
enum LockPrompt { due, open, idle }

/// The app lock (state machine audit #7, 2026-11-13). [LockGate] holds exactly one, and changes it only
/// through [AppLockState.next].
sealed class AppLockState {
  const AppLockState();

  /// The data is still loading: nothing is shown yet.
  static const AppLockState loading = LockLoading();

  /// The one transition function. Pure, so the rules read in one place:
  /// - On start the setting decides: on → locked (the prompt opens by itself once), off → off.
  /// - Turning App lock on while using the app (in More, or by restoring a backup with `lock: true`) keeps
  ///   this session unlocked; it locks on the next start or after more than [LockGate.lockAfter] in the
  ///   background. Turning it off unlocks.
  /// - Only time spent unlocked in the background counts; the lifecycle changes a prompt causes do not.
  /// - A prompt result only counts while that prompt is open.
  AppLockState next(LockEvent e) => switch ((this, e)) {
    (LockLoading(), LockLoaded(:final lockOn)) => lockOn ? const LockLocked(LockPrompt.due) : const LockOff(),
    (LockLoading(), _) => this,
    (_, LockLoaded()) => this,
    (LockOff(), LockSettingChanged(lockOn: true)) => const LockUnlocked(),
    (_, LockSettingChanged(lockOn: false)) => const LockOff(),
    (_, LockSettingChanged()) => this,
    (LockUnlocked(), LockWentToBackground(:final at)) => LockBackground(at),
    (LockBackground(:final since), LockCameBack(:final at)) =>
      at.difference(since) > LockGate.lockAfter ? const LockLocked(LockPrompt.due) : const LockUnlocked(),
    (LockLocked(prompt: LockPrompt.due || LockPrompt.idle), LockPromptOpened()) => const LockLocked(LockPrompt.open),
    (LockLocked(prompt: LockPrompt.open), LockPromptClosed(:final unlocked)) =>
      unlocked ? const LockUnlocked() : const LockLocked(LockPrompt.idle),
    _ => this,
  };

  /// Whether the app is covered by the lock screen.
  bool get covers => this is LockLocked || this is LockLoading;
}

class LockLoading extends AppLockState {
  const LockLoading();
}

/// App lock is off.
class LockOff extends AppLockState {
  const LockOff();
}

/// App lock is on and the app is covered. [prompt] says whether the system prompt is due, open or closed.
class LockLocked extends AppLockState {
  final LockPrompt prompt;
  const LockLocked(this.prompt);
}

/// App lock is on and this session is unlocked.
class LockUnlocked extends AppLockState {
  const LockUnlocked();
}

/// Unlocked, and in the background [since] then.
class LockBackground extends AppLockState {
  final DateTime since;
  const LockBackground(this.since);
}

/// What [AppLockState.next] reacts to.
sealed class LockEvent {
  const LockEvent();
}

/// The data finished loading with App lock [lockOn].
class LockLoaded extends LockEvent {
  final bool lockOn;
  const LockLoaded(this.lockOn);
}

/// The App lock setting changed after loading (More, or a restored backup).
class LockSettingChanged extends LockEvent {
  final bool lockOn;
  const LockSettingChanged(this.lockOn);
}

class LockWentToBackground extends LockEvent {
  final DateTime at;
  const LockWentToBackground(this.at);
}

class LockCameBack extends LockEvent {
  final DateTime at;
  const LockCameBack(this.at);
}

class LockPromptOpened extends LockEvent {
  const LockPromptOpened();
}

class LockPromptClosed extends LockEvent {
  final bool unlocked;
  const LockPromptClosed({required this.unlocked});
}

/// Asks for fingerprint / screen lock when app lock is on. The rules are in [AppLockState.next].
///
/// The system prompt opens by itself once per lock; after a cancel only the Unlock button asks again
/// (PLAN.md A1-5). The lifecycle changes the prompt itself causes on Android (inactive, sometimes paused,
/// then resumed) are not time in the background. While locked, system Back does nothing, so it cannot close
/// a page under the lock screen.
class LockGate extends StatefulWidget {
  final Widget child;

  /// Shows the system unlock prompt; returns true when unlocked. A thrown error counts as "not unlocked".
  /// Tests pass a fake.
  final Future<bool> Function()? authenticate;

  /// The time, for the background timer. Tests pass a fake clock.
  final DateTime Function() now;

  /// Told whether the lock screen shows, so system Back can be ignored then. [BudgetApp] passes one.
  final LockBackGuard? backGuard;

  static const lockAfter = Duration(minutes: 2);
  const LockGate({super.key, required this.child, this.authenticate, this.now = DateTime.now, this.backGuard});
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  AppLockState _state = AppLockState.loading;

  /// The App lock setting last seen, to tell a change of the setting from a rebuild.
  bool? _lockSetting;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.backGuard?.locked = false;
    super.dispose();
  }

  /// The one place [_state] changes. Opens the prompt (after this frame) when a lock makes it due.
  void _send(LockEvent e, {bool rebuild = true}) {
    final next = _state.next(e);
    if (identical(next, _state)) return; // [AppLockState.next] returns `this` for "no change"
    if (rebuild && mounted) {
      setState(() => _state = next);
    } else {
      _state = next;
    }
    if (next case LockLocked(prompt: LockPrompt.due)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _auth());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _send(LockWentToBackground(widget.now()));
      case AppLifecycleState.resumed:
        _send(LockCameBack(widget.now()));
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _auth() async {
    if (!mounted || _state is! LockLocked || (_state as LockLocked).prompt == LockPrompt.open) return;
    _send(const LockPromptOpened());
    var ok = false;
    try {
      ok = await (widget.authenticate ?? _systemAuth)();
    } catch (e) {
      debugPrint('Unlock failed: $e');
    }
    if (mounted) _send(LockPromptClosed(unlocked: ok));
  }

  static Future<bool> _systemAuth() async {
    final auth = LocalAuthentication();
    if (!await auth.isDeviceSupported()) return true;
    try {
      // persistAcrossBackgrounding must stay false. With it, local_auth_android 2.3.0 registers a lifecycle
      // observer that starts a new BiometricPrompt on every resume of the activity, including the replayed
      // resume when the observer is added and the one after the prompt itself closes. The second prompt
      // ("Authentication required") cancels or outlives the first, and its success is dropped because the
      // call has already returned, so the app stayed locked (owner report, 2026-11-06).
      return await auth.authenticate(
        localizedReason: 'Unlock Budget Analyzer',
        persistAcrossBackgrounding: false,
        sensitiveTransaction: false,
      );
    } on LocalAuthException catch (e) {
      // The phone has no screen lock any more: there is nothing to check against (as when unsupported).
      if (e.code == LocalAuthExceptionCode.noCredentialsSet) return true;
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // The setting is read here, where the gate learns of every change; the transition runs without a
    // second setState because this build already shows its result.
    if (s.loaded && _lockSetting == null) {
      _send(LockLoaded(s.appLock), rebuild: false);
    } else if (s.loaded && _lockSetting != s.appLock) {
      _send(LockSettingChanged(s.appLock), rebuild: false);
    }
    if (s.loaded) _lockSetting = s.appLock;
    if (_state is LockLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(semanticsLabel: 'Loading your data')),
      );
    }
    final locked = _state.covers;
    widget.backGuard?.locked = locked;
    // The child (the app's Navigator) stays in the same place in the tree whether locked or not, so open
    // pages, sheets and dialogs survive a lock. While locked it is not painted, focused, animated or
    // announced, and cannot be touched.
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: locked,
          child: ExcludeFocus(
            excluding: locked,
            child: TickerMode(enabled: !locked, child: widget.child),
          ),
        ),
        if (locked)
          // Its own Overlay: the gate sits above the app's Navigator, and tooltips and ink need one.
          Overlay(initialEntries: [OverlayEntry(builder: _lockScreen)]),
      ],
    );
  }

  Widget _lockScreen(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s6),
          child: Column(
            children: [
              const Spacer(),
              IconBadge(icon: Icons.lock_outline, color: t.primary, size: 88),
              const SizedBox(height: AppTokens.s6),
              Text('Budget Analyzer is locked', style: t.title.copyWith(fontSize: 20)),
              const SizedBox(height: AppTokens.s2),
              Text('Unlock with your fingerprint or screen lock.', textAlign: TextAlign.center, style: t.body),
              const Spacer(),
              GradientButton(label: 'Unlock', icon: Icons.fingerprint, onPressed: _auth),
              const SizedBox(height: AppTokens.s4),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => HomeShellState();
}

class HomeShellState extends State<HomeShell> {
  /// The shell's state from [context], which may be the shell's own context (as the Add button passes)
  /// or one below it. `findAncestorStateOfType` alone skips the shell's own element (PLAN.md A1-6).
  static HomeShellState? maybeOf(BuildContext context) {
    if (context is StatefulElement && context.state is HomeShellState) return context.state as HomeShellState;
    return context.findAncestorStateOfType<HomeShellState>();
  }

  int index = 0;
  final txKey = GlobalKey<TransactionsScreenState>();

  /// Whether the Payments Add button shows. It hides while the list scrolls down, so it never sits on top
  /// of a row's amount, and comes back on scroll up or when the list rests at its end (above the padding).
  bool fabVisible = true;

  bool _onScroll(UserScrollNotification n) {
    if (index != 1 || n.metrics.axis != Axis.vertical) return false;
    final show = switch (n.direction) {
      ScrollDirection.reverse => false,
      ScrollDirection.forward => true,
      ScrollDirection.idle => fabVisible || n.metrics.extentAfter == 0,
    };
    if (show != fabVisible) setState(() => fabVisible = show);
    return false;
  }

  void openTransactions({String? category, bool uncategorizedOnly = false}) {
    setState(() {
      index = 1;
      fabVisible = true;
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => txKey.currentState?.applyFilter(category: category, uncategorizedOnly: uncategorizedOnly),
    );
  }

  void go(int i) => setState(() {
    index = i;
    fabVisible = true;
  });

  static const _nav = [
    PillNavItem(Icons.space_dashboard_outlined, 'Dashboard'),
    PillNavItem(Icons.receipt_long_outlined, 'Payments'),
    PillNavItem(Icons.savings_outlined, 'Budgets'),
    PillNavItem(Icons.lightbulb_outline, 'Insights'),
    PillNavItem(Icons.more_horiz, 'More'),
  ];

  /// "Import statement" on the welcome screen: import with the shell's context, which stays mounted when the
  /// welcome screen goes away. Only an import that adds payments finishes the welcome
  /// ([AppState.importParsed] marks it); a cancelled or failed one keeps the welcome screen.
  Future<void> _importFromWelcome() => importStatement(context);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (s.showWelcome) {
      return WelcomeScreen(onImport: _importFromWelcome, onSkip: s.setOnboarded);
    }
    final pages = [
      const DashboardScreen(),
      TransactionsScreen(key: txKey),
      const BudgetsScreen(),
      const InsightsScreen(),
      const MoreScreen(),
    ];
    return Scaffold(
      // The pill nav floats over the content. The Dashboard and More pad their own lists; the other
      // screens (restyled in WP8 and WP9) stop above the nav.
      extendBody: true,
      body: Builder(
        builder: (context) {
          final navGap = MediaQuery.paddingOf(context).bottom;
          return NotificationListener<UserScrollNotification>(
            onNotification: _onScroll,
            child: IndexedStack(
              index: index,
              children: [
                for (final (i, p) in pages.indexed)
                  i == 0 || i == 4
                      ? p
                      : Padding(
                          padding: EdgeInsets.only(bottom: navGap),
                          child: MediaQuery.removePadding(context: context, removeBottom: true, child: p),
                        ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: index == 1
          ? IgnorePointer(
              ignoring: !fabVisible,
              child: AnimatedSlide(
                offset: fabVisible ? Offset.zero : const Offset(0, 0.5),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: AnimatedScale(
                  scale: fabVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  child: GradientIconButton(icon: Icons.add, tooltip: 'Add', onPressed: () => showAddMenu(context)),
                ),
              ),
            )
          : null,
      bottomNavigationBar: PillNavBar(items: _nav, selectedIndex: index, onSelected: go),
    );
  }
}
