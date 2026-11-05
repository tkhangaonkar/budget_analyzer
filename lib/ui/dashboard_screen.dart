import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../main.dart';
import '../models/models.dart';
import 'common.dart';
import 'theme.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with MonthSelection {
  int? _touchedPie;

  bool _validPie(MonthSummary cur) => _touchedPie != null && _touchedPie! >= 0 && _touchedPie! < cur.byCategory.length;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final shell = context.findAncestorStateOfType<HomeShellState>();
    if (s.txns.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Budget Analyzer')),
        body: const EmptyState(
          'Tap "Add" to import your bank or UPI app statement PDF, or add expenses by voice.\n\n'
          'Tip: add a short note like "groc", "food", "fuel", "rent" when you pay by UPI – '
          'SBI keeps only the first 4 letters of the note.',
        ),
      );
    }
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
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Budget Analyzer')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        children: [
          MonthBar(month: m, onChanged: setMonth),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: _Stat('Spent', money(cur.spent), theme.colorScheme.error, Icons.arrow_upward)),
              const SizedBox(width: 8),
              Expanded(child: _Stat('Received', money(cur.income), const Color(0xFF1E9E5A), Icons.arrow_downward)),
              const SizedBox(width: 8),
              Expanded(
                child: _Stat(
                  cur.net >= 0 ? 'Saved' : 'Overspent',
                  money(cur.net.abs()),
                  cur.net >= 0 ? theme.colorScheme.primary : theme.colorScheme.error,
                  Icons.savings_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (s.budgets['__total'] != null) ...[
            SectionCard(
              title: 'Monthly budget',
              trailing: Text('${money(cur.spent)} / ${money(s.budgets['__total']!)}'),
              child: BudgetBar(spent: cur.spent, limit: s.budgets['__total']!),
            ),
            const SizedBox(height: 12),
          ],
          SectionCard(
            title: 'Where your money went',
            child: cur.byCategory.isEmpty
                ? const Padding(padding: EdgeInsets.all(16), child: Text('No spending this month.'))
                : Column(
                    children: [
                      SizedBox(
                        height: 200,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            PieChart(
                              PieChartData(
                                sectionsSpace: 2,
                                centerSpaceRadius: 58,
                                pieTouchData: PieTouchData(
                                  touchCallback: (e, r) {
                                    if (!e.isInterestedForInteractions || r?.touchedSection == null) {
                                      setState(() => _touchedPie = null);
                                      return;
                                    }
                                    // -1 = the hole in the middle / gaps between slices
                                    final i = r!.touchedSection!.touchedSectionIndex;
                                    setState(() => _touchedPie = i < 0 ? null : i);
                                  },
                                ),
                                sections: [
                                  for (final (i, e) in cur.byCategory.entries.indexed)
                                    PieChartSectionData(
                                      value: e.value,
                                      color: s.cat(e.key).col,
                                      radius: _touchedPie == i ? 42 : 34,
                                      title: '',
                                    ),
                                ],
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _validPie(cur) ? s.cat(cur.byCategory.keys.elementAt(_touchedPie!)).name : 'Total',
                                  style: theme.textTheme.bodySmall,
                                ),
                                Text(
                                  money(_validPie(cur) ? cur.byCategory.values.elementAt(_touchedPie!) : cur.spent),
                                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final e in cur.byCategory.entries)
                        _CategoryRow(
                          cat: s.cat(e.key),
                          amount: e.value,
                          share: cur.spent <= 0 ? 0 : e.value / cur.spent,
                          prev: prev?.byCategory[e.key],
                          budget: s.budgets[e.key],
                          onTap: () => shell?.openTransactions(category: e.key),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Insights',
            trailing: TextButton(onPressed: () => shell?.go(3), child: const Text('See all')),
            child: Column(children: [for (final i in insights.take(4)) InsightTile(i)]),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Daily spending',
            child: SizedBox(height: 160, child: _DailyChart(cur)),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Last 6 months',
            child: SizedBox(height: 180, child: _TrendChart(month: m)),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Top payees',
            child: Column(
              children: [
                for (final e in cur.byPayee.entries.take(6))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(e.key, overflow: TextOverflow.ellipsis)),
                        Text(money(e.value), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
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

class _Stat extends StatelessWidget {
  final String label, value;
  final Color color;
  final IconData icon;
  const _Stat(this.label, this.value, this.color, this.icon);
  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final SpendCategory cat;
  final double amount, share;
  final double? prev, budget;
  final VoidCallback onTap;
  const _CategoryRow({
    required this.cat,
    required this.amount,
    required this.share,
    this.prev,
    this.budget,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String? delta;
    Color? deltaColor;
    if (prev != null && prev! > 0) {
      final d = (amount - prev!) / prev! * 100;
      if (d.abs() >= 1) {
        delta = '${d > 0 ? '▲' : '▼'} ${d.abs().round()}%';
        deltaColor = d > 0 ? theme.colorScheme.error : const Color(0xFF1E9E5A);
      }
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: cat.col.withValues(alpha: 0.15),
              child: Icon(cat.iconData, size: 18, color: cat.col),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(cat.name, overflow: TextOverflow.ellipsis)),
                      Text(money(amount), style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: budget != null
                            ? BudgetBar(spent: amount, limit: budget!, color: cat.col)
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: share,
                                  minHeight: 6,
                                  color: cat.col,
                                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 92,
                        child: Text(
                          budget != null
                              ? 'of ${money(budget!)}'
                              : '${(share * 100).round()}%${delta != null ? '  ' : ''}',
                          textAlign: TextAlign.right,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  if (delta != null)
                    Text('$delta vs last month', style: theme.textTheme.bodySmall?.copyWith(color: deltaColor)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyChart extends StatelessWidget {
  final MonthSummary s;
  const _DailyChart(this.s);
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxY = s.daily.isEmpty ? 1.0 : math.max(1.0, s.daily.reduce(math.max));
    return BarChart(
      BarChartData(
        maxY: maxY * 1.1,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (g, gi, rod, ri) =>
                BarTooltipItem('${g.x + 1} ${s.month.short}\n${money(rod.toY)}', const TextStyle(color: Colors.white)),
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
                  child: Text('$d', style: theme.textTheme.bodySmall),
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
                  width: 6,
                  color: theme.colorScheme.primary,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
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
    final theme = Theme.of(context);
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
              borderData: FlBorderData(show: false),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                    '${ri == 0 ? 'Spent' : 'Received'}\n${money(rod.toY)}',
                    const TextStyle(color: Colors.white),
                  ),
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
                      child: Text(safeIndex(months, v.toInt())?.short ?? '', style: theme.textTheme.bodySmall),
                    ),
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < sums.length; i++)
                  BarChartGroupData(
                    x: i,
                    barsSpace: 3,
                    barRods: [
                      BarChartRodData(
                        toY: math.max(0, sums[i].spent),
                        width: 10,
                        color: theme.colorScheme.error,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                      ),
                      BarChartRodData(
                        toY: sums[i].income,
                        width: 10,
                        color: const Color(0xFF1E9E5A),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Legend(theme.colorScheme.error, 'Spent'),
            const SizedBox(width: 16),
            const _Legend(Color(0xFF1E9E5A), 'Received'),
          ],
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  final Color c;
  final String t;
  const _Legend(this.c, this.t);
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
      ),
      const SizedBox(width: 4),
      Text(t, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
