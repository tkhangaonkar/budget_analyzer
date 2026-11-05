import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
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
    if (s.txns.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Insights')),
        body: const EmptyState('Import a statement to get insights.'),
      );
    }
    final m = currentMonth(s);
    final cur = s.summary(m);
    final prev = s.months.contains(m.prev) ? s.summary(m.prev) : null;
    final rec = detectRecurring(s.visibleTxns);
    final names = {for (final c in s.categories) c.id: c.name};
    final insights = buildInsights(cur: cur, prev: prev, budgets: s.budgets, categoryNames: names, recurring: rec);
    final theme = Theme.of(context);

    // category history table (last 4 months)
    final months = <Month>[];
    var x = m;
    for (var i = 0; i < 4; i++) {
      if (s.months.contains(x)) months.insert(0, x);
      x = x.prev;
    }
    final sums = {for (final mm in months) mm: s.summary(mm)};
    final catIds = <String>{for (final su in sums.values) ...su.byCategory.keys}.toList()
      ..sort((a, b) => (cur.byCategory[b] ?? 0).compareTo(cur.byCategory[a] ?? 0));

    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          MonthBar(month: m, onChanged: setMonth),
          SectionCard(
            title: 'What stands out',
            child: Column(children: [for (final i in insights) InsightTile(i)]),
          ),
          const SizedBox(height: 12),
          if (months.length > 1)
            SectionCard(
              title: 'Category trend',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  horizontalMargin: 0,
                  headingRowHeight: 32,
                  dataRowMinHeight: 32,
                  dataRowMaxHeight: 36,
                  columns: [
                    const DataColumn(label: Text('Category')),
                    for (final mm in months) DataColumn(numeric: true, label: Text(mm.short)),
                  ],
                  rows: [
                    for (final id in catIds)
                      DataRow(
                        cells: [
                          DataCell(
                            Row(
                              children: [
                                Icon(s.cat(id).iconData, size: 16, color: AppTokens.of(context).catColor(s.cat(id))),
                                const SizedBox(width: 6),
                                Text(s.cat(id).name),
                              ],
                            ),
                          ),
                          for (final mm in months) DataCell(Text(money(sums[mm]!.byCategory[id] ?? 0))),
                        ],
                      ),
                    DataRow(
                      cells: [
                        const DataCell(Text('Total', style: TextStyle(fontWeight: FontWeight.bold))),
                        for (final mm in months)
                          DataCell(Text(money(sums[mm]!.spent), style: const TextStyle(fontWeight: FontWeight.bold))),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Repeating payments',
            child: rec.isEmpty
                ? Text(
                    'None found yet. Subscriptions, rent and EMIs show up here once you import 2+ months.',
                    style: theme.textTheme.bodySmall,
                  )
                : Column(
                    children: [
                      for (final r in rec)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: AppTokens.of(context).catColor(s.cat(r.category)).withValues(alpha: 0.15),
                            child: Icon(
                              s.cat(r.category).iconData,
                              color: AppTokens.of(context).catColor(s.cat(r.category)),
                              size: 20,
                            ),
                          ),
                          title: Row(
                            children: [
                              Flexible(child: Text(r.payee, overflow: TextOverflow.ellipsis)),
                              if (r.isNew) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE08600).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text('NEW', style: TextStyle(fontSize: 10, color: Color(0xFFE08600))),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text('${r.months} months · last ${DateFormat('d MMM').format(r.lastDate)}'),
                          trailing: Text(
                            '${money(r.typicalAmount)}/mo',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      const Divider(),
                      Row(
                        children: [
                          const Expanded(child: Text('Total committed every month')),
                          Text(
                            money(rec.fold<double>(0, (a, r) => a + r.typicalAmount)),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
