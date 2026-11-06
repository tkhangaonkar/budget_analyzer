import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../models/models.dart';
import 'common.dart';
import 'theme.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> with MonthSelection {
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // Clears the floating nav bar whether or not the shell already stops this screen above it.
    final bottom = MediaQuery.paddingOf(context).bottom + AppTokens.s6;
    if (s.txns.isEmpty) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, 0),
                child: ScreenHeader(title: 'Insights'),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottom),
                  child: const EmptyState('Import a statement to get insights.', icon: Icons.lightbulb_outline),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final t = AppTokens.of(context);
    final m = currentMonth(s);
    final cur = s.summary(m);
    final prev = s.months.contains(m.prev) ? s.summary(m.prev) : null;
    final rec = detectRecurring(s.visibleTxns);
    final names = {for (final c in s.categories) c.id: c.name};
    final insights = buildInsights(cur: cur, prev: prev, budgets: s.budgets, categoryNames: names, recurring: rec);

    // Category history: the last 4 months that have data, oldest first.
    final months = <Month>[];
    var x = m;
    for (var i = 0; i < 4; i++) {
      if (s.months.contains(x)) months.insert(0, x);
      x = x.prev;
    }
    final sums = {for (final mm in months) mm: s.summary(mm)};
    final catIds = <String>{for (final su in sums.values) ...su.byCategory.keys}.toList()
      ..sort((a, b) => (cur.byCategory[b] ?? 0).compareTo(cur.byCategory[a] ?? 0));
    const gap = SizedBox(height: AppTokens.s3);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, bottom),
          children: [
            const ScreenHeader(title: 'Insights'),
            MonthBar(month: m, onChanged: setMonth),
            const SizedBox(height: AppTokens.s2),
            GlassCard(
              title: 'What stands out',
              trailing: Text('${insights.length}', style: t.caption),
              child: Column(
                children: [
                  for (final (k, i) in insights.indexed) ...[
                    if (k > 0) Divider(color: t.border, height: AppTokens.s3),
                    InsightTile(i),
                  ],
                ],
              ),
            ),
            gap,
            if (months.length > 1) ...[
              GlassCard(
                title: 'Category trend',
                trailing: Text('${months.first.short} – ${months.last.short}', style: t.caption),
                child: Column(
                  children: [
                    for (final id in catIds)
                      _TrendRow(
                        cat: s.cat(id),
                        values: [for (final mm in months) sums[mm]?.byCategory[id] ?? 0],
                        months: months,
                        trend: categoryTrend(s.visibleTxns, id, m),
                      ),
                    Divider(color: t.border, height: AppTokens.s4),
                    _TrendRow(
                      values: [for (final mm in months) sums[mm]?.spent ?? 0],
                      months: months,
                      trend: [for (final mm in months) sums[mm]?.spent ?? 0],
                    ),
                  ],
                ),
              ),
              gap,
            ],
            GlassCard(
              title: 'Repeating payments',
              child: rec.isEmpty
                  ? Text(
                      'None found yet. Subscriptions, rent and EMIs show up here once you import 2+ months.',
                      style: t.body,
                    )
                  : Column(
                      children: [
                        for (final r in rec) _RecurringRow(r, s.cat(r.category)),
                        Divider(color: t.border, height: AppTokens.s4),
                        Padding(
                          padding: const EdgeInsets.only(top: AppTokens.s1),
                          child: Row(
                            children: [
                              Expanded(child: Text('Total committed every month', style: t.body)),
                              Text(
                                money(rec.fold<double>(0, (a, r) => a + r.typicalAmount)),
                                style: t.amount.copyWith(fontSize: 16),
                              ),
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
}

/// One category (or the total, when [cat] is null): badge, name, the 6-month sparkline and this month's
/// amount, with the earlier months of [months] in a grey line underneath.
class _TrendRow extends StatelessWidget {
  final SpendCategory? cat;
  final List<double> values; // one per entry of [months]
  final List<Month> months;
  final List<double> trend;
  const _TrendRow({this.cat, required this.values, required this.months, required this.trend});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final c = cat;
    final color = c == null ? t.primary : t.catColor(c);
    final last = safeIndex(values, values.length - 1) ?? 0;
    final earlier = [
      for (var i = 0; i < months.length - 1; i++) '${months[i].short} ${money(safeIndex(values, i) ?? 0)}',
    ];
    final nameStyle = t.title.copyWith(fontSize: 14);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
      child: Row(
        children: [
          IconBadge(icon: c?.iconData ?? Icons.functions, color: color, size: 36),
          const SizedBox(width: AppTokens.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c?.name ?? 'Total', maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
                const SizedBox(height: 2),
                Text(earlier.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.caption),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s2),
          Sparkline(trend, width: 44, height: 20, colors: [color.withValues(alpha: 0.3), color]),
          const SizedBox(width: AppTokens.s3),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Text(
              money(last),
              textAlign: TextAlign.end,
              style: t.amount.copyWith(fontSize: c == null ? 15 : 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// A repeating payment: category badge, payee with a NEW tag, how long it has repeated, and the monthly amount.
class _RecurringRow extends StatelessWidget {
  final RecurringPayment r;
  final SpendCategory cat;
  const _RecurringRow(this.r, this.cat);

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
      child: Row(
        children: [
          IconBadge(icon: cat.iconData, color: t.catColor(cat)),
          const SizedBox(width: AppTokens.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        r.payee,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.title.copyWith(fontSize: 14),
                      ),
                    ),
                    if (r.isNew) ...[const SizedBox(width: 6), TagPill('NEW', color: t.warn)],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${r.months} months · last ${DateFormat('d MMM').format(r.lastDate)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s2),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(money(r.typicalAmount), style: t.amount.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text('a month', style: t.caption),
            ],
          ),
        ],
      ),
    );
  }
}
