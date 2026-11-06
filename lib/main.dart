import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import 'data/app_state.dart';
import 'ui/budgets_screen.dart';
import 'ui/add_menu.dart';
import 'ui/dashboard_screen.dart';
import 'ui/import_flow.dart';
import 'ui/insights_screen.dart';
import 'ui/more_screen.dart';
import 'ui/theme.dart';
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
  // damaged file is reported through AppState.loadError, shown as a banner on the Dashboard.
  await state.load();
}

class BudgetApp extends StatelessWidget {
  /// Overrides the saved Appearance setting ([AppState.themeMode], dark by default, docs/PLAN.md B1).
  /// Tests pass a mode to render a given theme; the app passes none.
  final ThemeMode? themeMode;

  /// Passed to [LockGate]; tests pass a fake prompt and clock.
  final Future<bool> Function()? authenticate;
  final DateTime Function() now;
  const BudgetApp({super.key, this.themeMode, this.authenticate, this.now = DateTime.now});

  @override
  Widget build(BuildContext context) {
    final saved = context.select<AppState, ThemeMode>((s) => s.themeMode);
    return MaterialApp(
      title: 'Budget Analyzer',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: themeMode ?? saved,
      // The gate wraps the Navigator, so when locked it covers every route, sheet and dialog, and the
      // Navigator (with whatever was open) stays in the tree to come back on unlock.
      builder: (context, child) => GlowBackground(
        child: LockGate(authenticate: authenticate, now: now, child: child ?? const SizedBox.shrink()),
      ),
      home: const HomeShell(),
    );
  }
}

/// Asks for fingerprint / screen lock when app lock is on.
///
/// The system prompt opens by itself once per lock; after a cancel only the Unlock button asks again
/// (PLAN.md A1-5). The app locks again only after more than [lockAfter] in the background. The lifecycle
/// changes the prompt itself causes on Android (inactive, sometimes paused, then resumed) are not time in
/// the background.
class LockGate extends StatefulWidget {
  final Widget child;

  /// Shows the system unlock prompt; returns true when unlocked. A thrown error counts as "not unlocked".
  /// Tests pass a fake.
  final Future<bool> Function()? authenticate;

  /// The time, for the background timer. Tests pass a fake clock.
  final DateTime Function() now;

  static const lockAfter = Duration(minutes: 2);
  const LockGate({super.key, required this.child, this.authenticate, this.now = DateTime.now});
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool _unlocked = false;

  /// A prompt is open. While it is, lifecycle changes come from the prompt, not from leaving the app.
  bool _asking = false;

  /// The prompt opens by itself once per lock. After a cancel only the Unlock button asks again (PLAN.md A1-5).
  bool _autoAsked = false;

  /// When the app went to the background, while unlocked; cleared on every resume. Before 2026-11-06 the
  /// pause time was never cleared, so any later resume (such as the one after the prompt closes) re-locked.
  DateTime? _backgroundSince;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        // Only time spent unlocked counts: a locked app has nothing to re-lock, and the prompt pauses the
        // activity on some phones.
        if (_unlocked && !_asking) _backgroundSince ??= widget.now();
      case AppLifecycleState.resumed:
        final since = _backgroundSince;
        _backgroundSince = null;
        if (since != null && _unlocked && widget.now().difference(since) > LockGate.lockAfter) {
          setState(() {
            _unlocked = false;
            _autoAsked = false;
          });
        }
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _auth() async {
    if (_asking || _unlocked) return;
    _asking = true;
    var ok = false;
    try {
      ok = await (widget.authenticate ?? _systemAuth)();
    } catch (e) {
      debugPrint('Unlock failed: $e');
    } finally {
      _asking = false;
    }
    if (mounted && ok) setState(() => _unlocked = true);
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
    if (!s.loaded) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(semanticsLabel: 'Loading your data')),
      );
    }
    final locked = s.appLock && !_unlocked;
    if (locked && !_autoAsked) {
      _autoAsked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _auth());
    }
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

  /// "Import statement" on the welcome screen: mark the welcome as done, then import with the shell's
  /// context, which stays mounted when the welcome screen goes away.
  Future<void> _importFromWelcome() async {
    await context.read<AppState>().setOnboarded();
    if (!mounted) return;
    await importStatement(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.onboarded && s.txns.isEmpty && s.loadError == null) {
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
