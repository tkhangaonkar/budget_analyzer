import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../models/models.dart';
import 'common.dart';
import 'theme.dart';

class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({super.key});
  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> with MonthSelection {
  /// Average monthly spend over up to 3 full months before [m].
  double _avg(AppState s, Month m, String? cat) {
    final ms = s.months.where((x) => x.compareTo(m) < 0).toList();
    final last = ms.length > 3 ? ms.sublist(ms.length - 3) : ms;
    if (last.isEmpty) return 0;
    var sum = 0.0;
    for (final x in last) {
      final su = s.summary(x);
      sum += cat == null ? su.spent : (su.byCategory[cat] ?? 0);
    }
    return sum / last.length;
  }

  Future<void> _edit(AppState s, String key, String name, double? current, double suggestion) async {
    final ctl = TextEditingController(text: current?.round().toString() ?? '');
    final v = await showDialog<double?>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Budget for $name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctl,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                prefixText: '₹ ',
                labelText: 'Monthly limit',
                border: OutlineInputBorder(),
              ),
            ),
            if (suggestion > 0) ...[
              const SizedBox(height: 8),
              ActionChip(
                avatar: const Icon(Icons.auto_awesome, size: 16),
                label: Text('Suggested: ${money(_round(suggestion * 0.9))} (10% below your average)'),
                onPressed: () => ctl.text = _round(suggestion * 0.9).round().toString(),
              ),
            ],
          ],
        ),
        actions: [
          if (current != null) TextButton(onPressed: () => Navigator.pop(c, -1.0), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, double.tryParse(ctl.text.replaceAll(',', '').trim())),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (v == null) return;
    await s.setBudget(key, v < 0 ? null : v);
  }

  double _round(double v) => v < 1000 ? (v / 50).ceil() * 50 : (v / 500).ceil() * 500;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final m = currentMonth(s);
    final cur = s.summary(m);
    final total = s.budgets['__total'];
    final cats = s.categories.where((c) => c.id != uncategorized && c.id != 'salary').toList()
      ..sort((a, b) {
        final ba = s.budgets.containsKey(a.id) ? 0 : 1, bb = s.budgets.containsKey(b.id) ? 0 : 1;
        if (ba != bb) return ba.compareTo(bb);
        return (cur.byCategory[b.id] ?? 0).compareTo(cur.byCategory[a.id] ?? 0);
      });
    final theme = Theme.of(context);
    final isCurrent = m.contains(DateTime.now());
    final daysLeft = isCurrent ? m.days - DateTime.now().day : 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          if (s.txns.isNotEmpty) MonthBar(month: m, onChanged: setMonth),
          SectionCard(
            title: 'Total monthly budget',
            trailing: IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => _edit(s, '__total', 'the whole month', total, _avg(s, m, null)),
            ),
            child: total == null
                ? const Text('Set an overall limit to track how much of the month is left.')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${money(cur.spent)} of ${money(total)}', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      BudgetBar(spent: cur.spent, limit: total),
                      const SizedBox(height: 6),
                      Text(
                        cur.spent > total
                            ? 'Over by ${money(cur.spent - total)}'
                            : isCurrent && daysLeft > 0
                            ? '${money(total - cur.spent)} left · ${money((total - cur.spent) / daysLeft)}/day for $daysLeft days'
                            : '${money(total - cur.spent)} left',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          Text('Category budgets', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Tap a category to set a limit. Suggestions are based on your past months.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final c in cats) _row(s, c, cur, m),
        ],
      ),
    );
  }

  Widget _row(AppState s, SpendCategory c, MonthSummary cur, Month m) {
    final spent = cur.byCategory[c.id] ?? 0;
    final limit = s.budgets[c.id];
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: AppTokens.of(context).catColor(c).withValues(alpha: 0.15),
        child: Icon(c.iconData, color: AppTokens.of(context).catColor(c), size: 20),
      ),
      title: Row(
        children: [
          Expanded(child: Text(c.name)),
          Text(limit == null ? money(spent) : '${money(spent)} / ${money(limit)}', style: theme.textTheme.bodyMedium),
        ],
      ),
      subtitle: limit == null
          ? Text('No limit', style: theme.textTheme.bodySmall)
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: BudgetBar(spent: spent, limit: limit, color: AppTokens.of(context).catColor(c)),
            ),
      onTap: () => _edit(s, c.id, c.name, limit, _avg(s, m, c.id)),
    );
  }
}
