import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../main.dart';
import '../models/models.dart';
import 'add_menu.dart';
import 'common.dart';
import 'import_flow.dart';
import 'theme.dart';
import 'voice_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with MonthSelection {
  /// The donut slice held down, with the month and account it was chosen in (audit #14, 2026-11-13). A
  /// different month or account makes it void, so the centre never names a slice of another view.
  ({Month month, String? account, int index})? _pie;

  /// The held slice's index in [cur], or null.
  int? _touchedPie(AppState s, MonthSummary cur) => switch (_pie) {
    (:final month, :final account, :final index)
        when month == cur.month && account == s.selectedAccount && index >= 0 && index < cur.byCategory.length =>
      index,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    // The floating nav bar sits over the bottom of the list (the shell uses extendBody).
    final bottom = MediaQuery.paddingOf(context).bottom + AppTokens.s6;
    if (s.txns.isEmpty) return _EmptyDashboard(bottom: bottom);

    final shell = HomeShellState.maybeOf(context);
    final m = currentMonth(s);
    final cur = s.summary(m);
    final prev = s.months.contains(m.prev) ? s.summary(m.prev) : null;
    final names = {for (final c in s.categories) c.id: c.name};
    final insights = buildInsights(
      cur: cur,
      prev: prev,
      budgets: s.budgets,
      categoryNames: names,
      recurring: detectRecurring(s.visibleTxns),
    );
    final counts = <String, int>{};
    for (final x in cur.txns) {
      if (x.kind == TxnKind.expense) counts[x.category] = (counts[x.category] ?? 0) + 1;
    }
    final total = s.budgets['__total'];
    const gap = SizedBox(height: AppTokens.s3);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, bottom),
          children: [
            const _Header(),
            MonthBar(month: m, onChanged: setMonth),
            if (s.loadError != null) ...[const LoadProblemBanner(), gap],
            const SizedBox(height: AppTokens.s2),
            HeroAmount(
              label: 'Spent in ${m.label}',
              value: cur.spent,
              paise: false,
              delta: prev == null ? null : monthToDateDelta(cur, prev, DateTime.now()),
              deltaLabel: 'vs ${m.prev.short}',
            ),
            const SizedBox(height: AppTokens.s6),
            const QuickActions(),
            const SizedBox(height: AppTokens.s4),
            _SummaryRow(cur),
            gap,
            if (latestBalances(s.visibleTxns) case final balances when balances.isNotEmpty) ...[
              _BalanceCard(balances),
              gap,
            ],
            if (total != null) ...[
              GlassCard(
                title: 'Monthly budget',
                trailing: Text('${money(cur.spent)} of ${money(total)}', style: t.caption.copyWith(color: t.textMid)),
                child: BudgetBar(spent: cur.spent, limit: total),
              ),
              gap,
            ],
            GlassCard(
              title: 'Where your money went',
              child: cur.byCategory.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(AppTokens.s4),
                      child: Text('No spending this month.', style: t.body),
                    )
                  : Column(
                      children: [
                        _donut(s, t, cur),
                        const SizedBox(height: AppTokens.s3),
                        for (final e in cur.byCategory.entries)
                          _CategoryRow(
                            cat: s.cat(e.key),
                            amount: e.value,
                            count: counts[e.key] ?? 0,
                            share: cur.spent <= 0 ? 0 : e.value / cur.spent,
                            prev: prev?.byCategory[e.key],
                            budget: s.budgets[e.key],
                            trend: categoryTrend(s.visibleTxns, e.key, m, fromFirstData: true),
                            onTap: () => shell?.openTransactions(category: e.key),
                          ),
                      ],
                    ),
            ),
            gap,
            if (insights.isNotEmpty) ...[
              GlassCard(
                title: 'Insights',
                trailing: _SeeAll(onTap: () => shell?.go(3)),
                child: Column(children: [for (final i in insights.take(3)) InsightTile(i)]),
              ),
              gap,
            ],
            GlassCard(
              title: 'Daily spending',
              child: SizedBox(height: 150, child: _DailyChart(cur)),
            ),
            gap,
            GlassCard(
              title: 'Last 6 months',
              child: SizedBox(height: 190, child: _TrendChart(month: m)),
            ),
            gap,
            GlassCard(
              title: 'Top payees',
              child: Column(
                children: [
                  for (final e in cur.byPayee.entries.take(6))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          IconBadge(icon: Icons.storefront_outlined, color: t.primary, size: 36),
                          const SizedBox(width: AppTokens.s3),
                          Expanded(
                            child: Text(e.key, overflow: TextOverflow.ellipsis, style: t.title.copyWith(fontSize: 14)),
                          ),
                          const SizedBox(width: AppTokens.s2),
                          Text(money(e.value), style: t.amount.copyWith(fontSize: 14)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _donut(AppState s, AppTokens t, MonthSummary cur) {
    final touched = _touchedPie(s, cur);
    return SizedBox(
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sectionsSpace: 3,
              centerSpaceRadius: 74,
              startDegreeOffset: -90,
              pieTouchData: PieTouchData(
                touchCallback: (e, r) {
                  if (!e.isInterestedForInteractions || r?.touchedSection == null) {
                    setState(() => _pie = null);
                    return;
                  }
                  // -1 = the hole in the middle / gaps between slices
                  final i = r!.touchedSection!.touchedSectionIndex;
                  setState(() => _pie = i < 0 ? null : (month: cur.month, account: s.selectedAccount, index: i));
                },
              ),
              sections: [
                for (final (i, e) in cur.byCategory.entries.indexed)
                  PieChartSectionData(
                    value: e.value,
                    color: t.catColor(s.cat(e.key)),
                    radius: touched == i ? 20 : 14,
                    showTitle: false,
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 128,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  touched != null ? s.cat(cur.byCategory.keys.elementAt(touched)).name : 'Total',
                  style: t.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    money(touched != null ? cur.byCategory.values.elementAt(touched) : cur.spent),
                    style: t.amount.copyWith(fontSize: 20),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The app name with a small badge, at the top of the Dashboard.
class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppTokens.s2),
      child: Row(
        children: [
          IconBadge(icon: Icons.account_balance_wallet_outlined, color: t.primary, size: 36),
          const SizedBox(width: AppTokens.s3),
          Text('Budget Analyzer', style: t.title.copyWith(fontSize: 18)),
        ],
      ),
    );
  }
}

/// Import PDF, Voice and Add, as three glass pills. They run with this screen's context, which is under
/// the shell, so "Categorize now" after an import can switch tabs (PLAN.md A1-6).
class QuickActions extends StatelessWidget {
  const QuickActions({super.key});
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: PillButton(
            icon: Icons.picture_as_pdf_outlined,
            label: 'Import',
            onPressed: () => importStatement(context),
          ),
        ),
        const SizedBox(width: AppTokens.s2),
        Expanded(
          child: PillButton(
            icon: Icons.mic_none,
            label: 'Voice',
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const VoiceScreen())),
          ),
        ),
        const SizedBox(width: AppTokens.s2),
        Expanded(
          child: PillButton(icon: Icons.add, label: 'Add', onPressed: () => showAddMenu(context)),
        ),
      ],
    );
  }
}

/// Shows [AppState.loadError] (a damaged data file at start-up) until the user dismisses it.
class LoadProblemBanner extends StatelessWidget {
  const LoadProblemBanner({super.key});

  static const recoveredTitle = 'Your data file was damaged — restored from the last good copy';
  static const failedTitle = 'Your saved data could not be read';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final error = s.loadError;
    if (error == null) return const SizedBox.shrink();
    final color = s.recoveredFromBackup ? t.warn : t.danger;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s3, AppTokens.s1, AppTokens.s3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: Icons.warning_amber_rounded, color: color, size: 36),
          const SizedBox(width: AppTokens.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.recoveredFromBackup ? recoveredTitle : failedTitle, style: t.title.copyWith(fontSize: 14)),
                const SizedBox(height: AppTokens.s1),
                Text(error, style: t.caption.copyWith(color: t.textMid)),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 20),
            color: t.textMid,
            tooltip: 'Dismiss',
            onPressed: s.dismissLoadError,
          ),
        ],
      ),
    );
  }
}

class _SeeAll extends StatelessWidget {
  final VoidCallback onTap;
  const _SeeAll({required this.onTap});
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return GlassPill(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Text('See all', style: t.caption.copyWith(color: t.textMid)),
    );
  }
}

/// The latest statement balance of each bank account, with a total when there are several. Shown so the
/// month's "Saved" figure is not mistaken for what is in the bank (owner report, 2026-11-06).
class _BalanceCard extends StatelessWidget {
  final List<AccountBalance> balances;
  const _BalanceCard(this.balances);
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final df = DateFormat('d MMM yyyy');
    final total = balances.fold(0.0, (a, b) => a + b.balance);
    // the amount gets what it needs, up to half the row; the name and date wrap in the rest
    Widget row(String name, String sub, double value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            IconBadge(
              icon: strong ? Icons.account_balance_wallet_outlined : Icons.account_balance_outlined,
              color: t.primary,
              size: 36,
            ),
            const SizedBox(width: AppTokens.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.title.copyWith(fontSize: 14)),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.caption),
                ],
              ),
            ),
            const SizedBox(width: AppTokens.s2),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  paymentMoney(value),
                  style: t.amount.copyWith(fontSize: strong ? 16 : 14, color: value < 0 ? t.danger : null),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return GlassCard(
      title: 'Account balance',
      child: Column(
        children: [
          for (final b in balances) row(b.account, 'as of ${df.format(b.asOf)}', b.balance),
          if (balances.length > 1) ...[
            Divider(color: t.border, height: AppTokens.s4),
            row('Total balance', '${balances.length} accounts', total, strong: true),
          ],
        ],
      ),
    );
  }
}

/// Received and saved (or overspent) in the month shown, in one glass row.
class _SummaryRow extends StatelessWidget {
  final MonthSummary cur;
  const _SummaryRow(this.cur);
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final saved = cur.net >= 0;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4, vertical: AppTokens.s3),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(child: _Stat('Received in ${cur.month.short}', money(cur.income), t.success, Icons.south_west)),
            VerticalDivider(color: t.border, width: AppTokens.s6),
            Expanded(
              child: _Stat(
                // "in Nov": this month's income minus spending, not an account balance
                '${saved ? 'Saved' : 'Overspent'} in ${cur.month.short}',
                money(rupeeDiff(cur.income, cur.spent).abs()),
                saved ? t.primary : t.danger,
                saved ? Icons.savings_outlined : Icons.north_east,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label, value;
  final Color color;
  final IconData icon;
  const _Stat(this.label, this.value, this.color, this.icon);
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Row(
      children: [
        IconBadge(icon: icon, color: color, size: 34),
        const SizedBox(width: AppTokens.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.caption),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: t.amount.copyWith(fontSize: 16)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final SpendCategory cat;
  final double amount, share;
  final int count;
  final double? prev, budget;
  final List<double> trend;
  final VoidCallback onTap;
  const _CategoryRow({
    required this.cat,
    required this.amount,
    required this.count,
    required this.share,
    this.prev,
    this.budget,
    required this.trend,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final color = t.catColor(cat);
    final p = prev;
    final delta = p != null && p > 0 ? (amount - p) / p : null;
    final subtitle = [
      '$count payment${count == 1 ? '' : 's'}',
      '${(share * 100).round()}%',
      if (budget != null) 'of ${money(budget!)}',
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.rSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
        child: Column(
          children: [
            Row(
              children: [
                IconBadge(icon: cat.iconData, color: color, size: 40),
                const SizedBox(width: AppTokens.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cat.name,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: t.title.copyWith(fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, overflow: TextOverflow.ellipsis, maxLines: 1, style: t.caption),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.s2),
                // A line needs two months; the space stays reserved so rows line up.
                trend.length < 2
                    ? const SizedBox(width: 48, height: 22)
                    : Sparkline(trend, width: 48, height: 22, colors: [color.withValues(alpha: 0.3), color]),
                const SizedBox(width: AppTokens.s3),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 72),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(money(amount), style: t.amount.copyWith(fontSize: 14)),
                      const SizedBox(height: 2),
                      _Delta(delta),
                    ],
                  ),
                ),
              ],
            ),
            if (budget != null)
              Padding(
                padding: const EdgeInsets.only(left: 52, top: AppTokens.s2),
                child: BudgetBar(spent: amount, limit: budget!, color: color, height: 4),
              ),
          ],
        ),
      ),
    );
  }
}

/// Change against last month: more spending in red, less in green; "same" when under 1%; nothing
/// without last month's figure.
class _Delta extends StatelessWidget {
  final double? d;
  const _Delta(this.d);
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final d = this.d;
    if (d == null || !d.isFinite) return const SizedBox.shrink();
    final pct = (d.abs() * 100).round();
    if (pct < 1) return Text('same', style: t.caption);
    final up = d > 0;
    final c = up ? t.danger : t.success;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(up ? Icons.arrow_drop_up : Icons.arrow_drop_down, size: 16, color: c, semanticLabel: up ? 'up' : 'down'),
        Text('$pct%', style: t.caption.copyWith(color: c)),
      ],
    );
  }
}

class _DailyChart extends StatelessWidget {
  final MonthSummary s;
  const _DailyChart(this.s);
  @override
  Widget build(BuildContext context) {
    final cs = ChartStyle.of(context);
    final maxY = s.daily.isEmpty ? 1.0 : math.max(1.0, s.daily.reduce(math.max));
    return BarChart(
      BarChartData(
        maxY: maxY * 1.1,
        gridData: const FlGridData(show: false),
        borderData: cs.border,
        barTouchData: BarTouchData(
          touchTooltipData: cs.barTooltip(
            getTooltipItem: (g, gi, rod, ri) =>
                BarTooltipItem('${g.x + 1} ${s.month.short}\n${money(rod.toY)}', cs.tooltipText),
          ),
        ),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (v, meta) {
                final d = v.toInt() + 1;
                if (d != 1 && d % 5 != 0) return const SizedBox.shrink();
                return SideTitleWidget(
                  meta: meta,
                  child: Text('$d', style: cs.axisLabel),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < s.daily.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: math.max(0, s.daily[i]),
                  width: 5,
                  gradient: cs.spentGradient,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  final Month month;
  const _TrendChart({required this.month});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cs = ChartStyle.of(context);
    final months = <Month>[];
    var m = month;
    for (var i = 0; i < 6; i++) {
      months.insert(0, m);
      m = m.prev;
    }
    final sums = months.map((m) => s.summary(m)).toList();
    final maxY = math.max(1.0, sums.map((x) => math.max(x.spent, x.income)).reduce(math.max));
    return Column(
      children: [
        Expanded(
          child: BarChart(
            BarChartData(
              maxY: maxY * 1.1,
              gridData: const FlGridData(show: false),
              borderData: cs.border,
              barTouchData: BarTouchData(
                touchTooltipData: cs.barTooltip(
                  getTooltipItem: (g, gi, rod, ri) =>
                      BarTooltipItem('${ri == 0 ? 'Spent' : 'Received'}\n${money(rod.toY)}', cs.tooltipText),
                ),
              ),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (v, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(safeIndex(months, v.toInt())?.short ?? '', style: cs.axisLabel),
                    ),
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < sums.length; i++)
                  BarChartGroupData(
                    x: i,
                    barsSpace: 4,
                    barRods: [
                      BarChartRodData(
                        toY: math.max(0, sums[i].spent),
                        width: 9,
                        gradient: cs.spentGradient,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                      BarChartRodData(
                        toY: sums[i].income,
                        width: 9,
                        color: cs.received,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppTokens.s2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Legend(cs.t.primary, 'Spent'),
            const SizedBox(width: AppTokens.s4),
            _Legend(cs.received, 'Received'),
          ],
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  final Color c;
  final String label;
  const _Legend(this.c, this.label);
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: AppTokens.of(context).caption),
    ],
  );
}

/// The Dashboard before any payment exists: what to do first, and the same quick actions.
class _EmptyDashboard extends StatelessWidget {
  final double bottom;
  const _EmptyDashboard({required this.bottom});
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final s = context.watch<AppState>();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, bottom),
          children: [
            const _Header(),
            const SizedBox(height: AppTokens.s4),
            if (s.loadError != null) ...[const LoadProblemBanner(), const SizedBox(height: AppTokens.s4)],
            const SizedBox(height: 40),
            Center(
              child: IconBadge(icon: Icons.receipt_long_outlined, color: t.primary, size: 88),
            ),
            const SizedBox(height: AppTokens.s6),
            Text('No payments yet', textAlign: TextAlign.center, style: t.title.copyWith(fontSize: 22)),
            const SizedBox(height: AppTokens.s2),
            Text(
              'Import your bank or UPI app statement PDF, or add expenses by voice.',
              textAlign: TextAlign.center,
              style: t.body,
            ),
            const SizedBox(height: AppTokens.s6),
            const QuickActions(),
            const SizedBox(height: AppTokens.s6),
            GlassCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBadge(icon: Icons.lightbulb_outline, color: t.warn, size: 36),
                  const SizedBox(width: AppTokens.s3),
                  Expanded(
                    child: Text(
                      'Tip: add a short note like "groc", "food", "fuel" or "rent" when you pay by UPI. '
                      'SBI keeps only the first 4 letters of the note.',
                      style: t.caption.copyWith(color: t.textMid, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
