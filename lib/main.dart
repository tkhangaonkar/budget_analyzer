import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import 'data/app_state.dart';
import 'ui/budgets_screen.dart';
import 'ui/dashboard_screen.dart';
import 'ui/add_menu.dart';
import 'ui/insights_screen.dart';
import 'ui/more_screen.dart';
import 'ui/theme.dart';
import 'ui/transactions_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Release builds show a plain grey box when a screen fails to draw.
  // Show what went wrong instead, so it can be reported and fixed.
  ErrorWidget.builder = (details) => Material(
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.redAccent),
            const SizedBox(height: 12),
            const Text(
              'Something went wrong on this screen',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text('Closing and reopening the app should clear it. Please send a screenshot of this message:'),
            const SizedBox(height: 12),
            SelectableText(details.exceptionAsString(), style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    ),
  );
  final state = AppState();
  state.load();
  runApp(ChangeNotifierProvider.value(value: state, child: const BudgetApp()));
}

class BudgetApp extends StatelessWidget {
  /// Dark by default (docs/PLAN.md B1). Tests pass other modes to render the light theme.
  final ThemeMode themeMode;
  const BudgetApp({super.key, this.themeMode = ThemeMode.dark});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Budget Analyzer',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: themeMode,
      builder: (context, child) => GlowBackground(child: child ?? const SizedBox.shrink()),
      home: const LockGate(child: HomeShell()),
    );
  }
}

/// Asks for fingerprint / screen lock when app lock is on.
class LockGate extends StatefulWidget {
  final Widget child;

  /// Shows the system unlock prompt; returns true when unlocked. Tests pass a fake.
  final Future<bool> Function()? authenticate;
  const LockGate({super.key, required this.child, this.authenticate});
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool _unlocked = false;
  bool _asking = false;

  /// The prompt opens by itself once per lock. After a cancel only the Unlock button asks again (PLAN.md A1-5).
  bool _autoAsked = false;
  DateTime? _pausedAt;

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
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (s == AppLifecycleState.resumed && _pausedAt != null) {
      // re-lock after 2 minutes in background
      if (DateTime.now().difference(_pausedAt!) > const Duration(minutes: 2)) {
        setState(() {
          _unlocked = false;
          _autoAsked = false;
        });
      }
    }
  }

  Future<void> _auth() async {
    if (_asking) return;
    _asking = true;
    try {
      final ok = await (widget.authenticate ?? _systemAuth)();
      if (mounted) setState(() => _unlocked = ok);
    } catch (_) {
      if (mounted) setState(() => _unlocked = false);
    } finally {
      _asking = false;
    }
  }

  static Future<bool> _systemAuth() async {
    final auth = LocalAuthentication();
    if (!await auth.isDeviceSupported()) return true;
    return auth.authenticate(localizedReason: 'Unlock Budget Analyzer', persistAcrossBackgrounding: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!s.appLock || _unlocked) return widget.child;
    if (!_autoAsked) {
      _autoAsked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _auth());
    }
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock, size: 56),
            const SizedBox(height: 16),
            const Text('Budget Analyzer is locked'),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: _auth, icon: const Icon(Icons.fingerprint), label: const Text('Unlock')),
          ],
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

  void openTransactions({String? category, bool uncategorizedOnly = false}) {
    setState(() => index = 1);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => txKey.currentState?.applyFilter(category: category, uncategorizedOnly: uncategorizedOnly),
    );
  }

  void go(int i) => setState(() => index = i);

  @override
  Widget build(BuildContext context) {
    final pages = [
      const DashboardScreen(),
      TransactionsScreen(key: txKey),
      const BudgetsScreen(),
      const InsightsScreen(),
      const MoreScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      floatingActionButton: index <= 1
          ? FloatingActionButton.extended(
              onPressed: () => showAddMenu(context),
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: go,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Payments',
          ),
          NavigationDestination(
            icon: Icon(Icons.savings_outlined),
            selectedIcon: Icon(Icons.savings),
            label: 'Budgets',
          ),
          NavigationDestination(
            icon: Icon(Icons.lightbulb_outline),
            selectedIcon: Icon(Icons.lightbulb),
            label: 'Insights',
          ),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}
