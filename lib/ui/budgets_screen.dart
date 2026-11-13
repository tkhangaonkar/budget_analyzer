import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../models/models.dart';
import 'common.dart';
import 'theme.dart';

/// The key of the whole-month budget in [AppState.budgets].
const totalBudgetKey = '__total';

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

  Future<void> _edit(
    AppState s,
    String key,
    String name,
    IconData icon,
    Color color,
    double? current,
    double average,
  ) async {
    final r = await showModalBottomSheet<BudgetSheetResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _BudgetSheet(
        name: name,
        icon: icon,
        color: color,
        current: current,
        suggestion: average > 0 ? suggestedBudget(average) : null,
        average: average,
      ),
    );
    switch (r ?? const BudgetCancelled()) {
      case BudgetCancelled():
        return;
      case BudgetRemoved():
        await s.setBudget(key, null);
      case BudgetSet(:final amount):
        await s.setBudget(key, amount);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final m = currentMonth(s);
    final cur = s.summary(m);
    final total = s.budgets[totalBudgetKey];
    // A hidden category shows only while it has a limit or spending this month.
    bool shown(SpendCategory c) =>
        !s.hiddenCategories.contains(c.id) || s.budgets.containsKey(c.id) || (cur.byCategory[c.id] ?? 0) != 0;
    final cats = s.categories.where((c) => c.id != uncategorized && c.id != 'salary' && shown(c)).toList()
      ..sort((a, b) => (cur.byCategory[b.id] ?? 0).compareTo(cur.byCategory[a.id] ?? 0));
    final limited = cats.where((c) => s.budgets.containsKey(c.id)).toList();
    final open = cats.where((c) => !s.budgets.containsKey(c.id)).toList();
    final now = DateTime.now();
    final daysLeft = m.contains(now) ? m.days - now.day + 1 : 0;
    // Clears the floating nav bar whether or not the shell already stops this screen above it.
    final bottom = MediaQuery.paddingOf(context).bottom + AppTokens.s6;

    void editTotal() =>
        _edit(s, totalBudgetKey, 'the whole month', Icons.savings_outlined, t.primary, total, _avg(s, m, null));
    Widget rows(List<SpendCategory> list) => Column(
      children: [
        for (final c in list)
          _BudgetRow(
            cat: c,
            spent: cur.byCategory[c.id] ?? 0,
            limit: s.budgets[c.id],
            average: _avg(s, m, c.id),
            onTap: () => _edit(s, c.id, c.name, c.iconData, t.catColor(c), s.budgets[c.id], _avg(s, m, c.id)),
          ),
      ],
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, bottom),
          children: [
            const ScreenHeader(title: 'Budgets'),
            if (s.txns.isNotEmpty) MonthBar(month: m, onChanged: setMonth),
            const SizedBox(height: AppTokens.s2),
            if (total == null)
              _SetTotalCard(average: _avg(s, m, null), onTap: editTotal)
            else
              _TotalHero(month: m, spent: cur.spent, total: total, daysLeft: daysLeft, onEdit: editTotal),
            const SizedBox(height: AppTokens.s6),
            if (limited.isNotEmpty) ...[
              GlassCard(
                title: 'Category budgets',
                trailing: Text('${limited.length} set', style: t.caption),
                child: rows(limited),
              ),
              const SizedBox(height: AppTokens.s3),
            ],
            GlassCard(
              title: limited.isEmpty ? 'Category budgets' : 'No limit yet',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Tap a category to set a limit. Suggestions come from your past months.', style: t.caption),
                  const SizedBox(height: AppTokens.s2),
                  rows(open),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round budget 10% below [average]: to ₹50 under ₹1,000, otherwise to ₹500.
double suggestedBudget(double average) {
  final v = average * 0.9;
  return v < 1000 ? (v / 50).ceil() * 50 : (v / 500).ceil() * 500;
}

/// The whole-month budget: what is left (or how much over) as a hero amount, a progress bar and a daily pace.
class _TotalHero extends StatelessWidget {
  final Month month;
  final double spent, total;
  final int daysLeft;
  final VoidCallback onEdit;
  const _TotalHero({
    required this.month,
    required this.spent,
    required this.total,
    required this.daysLeft,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    // Refunds can make a month's net spend negative; count that as nothing spent.
    final used = spent < 0 ? 0.0 : spent;
    final over = used > total;
    final left = total - used;
    final pct = total <= 0 ? 0 : (used / total * 100).round();
    final mid = t.caption.copyWith(color: t.textMid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              // One line however large the amount or the text scale: shrink rather than wrap mid-number.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: HeroAmount(
                  label: over ? 'Over budget in ${month.label}' : 'Left to spend in ${month.label}',
                  value: rupeeDiff(total, used).abs(),
                  paise: false,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.s2),
            GlassPill(
              onTap: onEdit,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(Icons.edit_outlined, size: 16), SizedBox(width: 6), Text('Edit')],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s4),
        BudgetBar(spent: used, limit: total, height: 6),
        const SizedBox(height: AppTokens.s2),
        // A Wrap, so at large text sizes the pace moves to its own line instead of cutting the numbers.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppTokens.s3,
          runSpacing: AppTokens.s1,
          children: [
            Text('${money(used)} of ${money(total)} · $pct%', style: mid),
            if (over)
              Text('Over by ${money(rupeeDiff(used, total))}', style: t.caption.copyWith(color: t.danger))
            else if (daysLeft > 0)
              Text('${money(left / daysLeft)}/day · $daysLeft day${daysLeft == 1 ? '' : 's'} left', style: mid),
          ],
        ),
      ],
    );
  }
}

/// Shown until a whole-month budget is set.
class _SetTotalCard extends StatelessWidget {
  final double average;
  final VoidCallback onTap;
  const _SetTotalCard({required this.average, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return GlassCard(
      padding: const EdgeInsets.all(AppTokens.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(icon: Icons.savings_outlined, color: t.primary),
              const SizedBox(width: AppTokens.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Set a monthly budget', style: t.title),
                    const SizedBox(height: 2),
                    Text(
                      average > 0
                          ? 'You usually spend ${money(average)} a month.'
                          : 'Track how much of the month is left.',
                      style: t.caption.copyWith(color: t.textMid),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.s4),
          GradientButton(label: 'Set total budget', icon: Icons.add, onPressed: onTap),
        ],
      ),
    );
  }
}

/// One category: badge, name, what is left (or the average when there is no limit), the amount spent and a
/// slim progress bar when a limit is set.
class _BudgetRow extends StatelessWidget {
  final SpendCategory cat;
  final double spent, average;
  final double? limit;
  final VoidCallback onTap;
  const _BudgetRow({required this.cat, required this.spent, required this.average, this.limit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final color = t.catColor(cat);
    final l = limit;
    final over = l != null && spent > l;
    final subtitle = l == null
        ? (average > 0 ? 'No limit · avg ${money(average)}/mo' : 'No limit')
        : over
        ? 'Over by ${money(rupeeDiff(spent, l))}'
        : '${money(rupeeDiff(l, spent))} left';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.rSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
        child: Column(
          children: [
            Row(
              children: [
                IconBadge(icon: cat.iconData, color: color),
                const SizedBox(width: AppTokens.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cat.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.title.copyWith(fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.caption.copyWith(color: over ? t.danger : null),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.s2),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(money(spent), style: t.amount.copyWith(fontSize: 14, color: spent > 0 ? null : t.textLo)),
                    const SizedBox(height: 2),
                    l == null
                        ? Text('Set limit', style: t.caption.copyWith(color: t.primary))
                        : Text('of ${money(l)}', style: t.caption),
                  ],
                ),
              ],
            ),
            if (l != null)
              Padding(
                padding: const EdgeInsets.only(left: 52, top: AppTokens.s2),
                child: BudgetBar(spent: spent, limit: l, color: color, height: 4),
              ),
          ],
        ),
      ),
    );
  }
}

/// What the budget sheet closed with (2026-11-13; before, one double: the limit, -1 to remove, or null).
sealed class BudgetSheetResult {
  const BudgetSheetResult();
}

/// Cancel, or the sheet was dismissed (it pops nothing then).
class BudgetCancelled extends BudgetSheetResult {
  const BudgetCancelled();
}

class BudgetRemoved extends BudgetSheetResult {
  const BudgetRemoved();
}

/// A new monthly limit, always more than zero.
class BudgetSet extends BudgetSheetResult {
  final double amount;
  const BudgetSet(this.amount);
}

/// The edit sheet: a large amount field, a suggestion pill, Save, and Remove when a limit exists.
/// Pops a [BudgetSheetResult].
class _BudgetSheet extends StatefulWidget {
  final String name;
  final IconData icon;
  final Color color;
  final double? current, suggestion;
  final double average;
  const _BudgetSheet({
    required this.name,
    required this.icon,
    required this.color,
    required this.current,
    required this.suggestion,
    required this.average,
  });
  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  late final _ctl = TextEditingController(text: widget.current?.round().toString() ?? '');

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  String? _error;

  void _save() {
    final v = double.tryParse(_ctl.text.replaceAll(',', '').trim());
    if (v == null || !v.isFinite || v < 0) {
      setState(() => _error = 'Enter an amount');
      return;
    }
    // setBudget(0) would remove the limit; make that an explicit choice.
    if (v == 0) {
      setState(() => _error = 'Use Remove to clear the limit');
      return;
    }
    Navigator.pop<BudgetSheetResult>(context, BudgetSet(v));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final sug = widget.suggestion;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppTokens.s6, 0, AppTokens.s6, AppTokens.s4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconBadge(icon: widget.icon, color: widget.color),
                  const SizedBox(width: AppTokens.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Budget for ${widget.name}', style: t.title.copyWith(fontSize: 17)),
                        if (widget.average > 0)
                          Text('Average ${money(widget.average)} a month', style: t.caption.copyWith(color: t.textMid)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.s4),
              TextField(
                controller: _ctl,
                autofocus: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                style: t.heroAmount.copyWith(fontSize: 32),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: InputDecoration(prefixText: '₹ ', labelText: 'Monthly limit', errorText: _error),
              ),
              if (sug != null) ...[
                const SizedBox(height: AppTokens.s3),
                Align(
                  alignment: Alignment.centerLeft,
                  child: GlassPill(
                    onTap: () => _ctl.text = sug.round().toString(),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome, size: 16, color: t.primary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Suggested ${money(sug)} · 10% below average',
                            style: t.caption.copyWith(color: t.textHi),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppTokens.s6),
              GradientButton(label: 'Save', onPressed: _save),
              const SizedBox(height: AppTokens.s2),
              Row(
                children: [
                  if (widget.current != null)
                    TextButton(
                      onPressed: () => Navigator.pop<BudgetSheetResult>(context, const BudgetRemoved()),
                      style: TextButton.styleFrom(foregroundColor: t.danger),
                      child: const Text('Remove'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop<BudgetSheetResult>(context, const BudgetCancelled()),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
