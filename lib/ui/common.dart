import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';

/// Month picker with arrows + account filter, shared by several screens.
class MonthBar extends StatelessWidget {
  final Month month;
  final ValueChanged<Month> onChanged;
  const MonthBar({super.key, required this.month, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final months = s.months;
    final i = months.indexOf(month);
    return Row(
      children: [
        IconButton(icon: const Icon(Icons.chevron_left), onPressed: i > 0 ? () => onChanged(months[i - 1]) : null),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: months.isEmpty
                ? null
                : () async {
                    final m = await showModalBottomSheet<Month>(
                      context: context,
                      builder: (c) => ListView(
                        shrinkWrap: true,
                        children: [
                          for (final m in months.reversed)
                            ListTile(
                              title: Text(m.label),
                              trailing: m == month ? const Icon(Icons.check) : null,
                              onTap: () => Navigator.pop(c, m),
                            ),
                        ],
                      ),
                    );
                    if (m != null) onChanged(m);
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(month.label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          onPressed: i >= 0 && i < months.length - 1 ? () => onChanged(months[i + 1]) : null,
        ),
        if (s.accounts.length > 1)
          PopupMenuButton<String>(
            icon: const Icon(Icons.account_balance),
            tooltip: 'Account',
            onSelected: (v) => s.selectAccount(v == '*' ? null : v),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: '*', checked: s.selectedAccount == null, child: const Text('All accounts')),
              for (final a in s.accounts)
                CheckedPopupMenuItem(value: a, checked: s.selectedAccount == a, child: Text(a)),
            ],
          ),
      ],
    );
  }
}

/// Keeps a selected month valid as data changes; defaults to latest month with data.
mixin MonthSelection<T extends StatefulWidget> on State<T> {
  Month? _month;
  Month currentMonth(AppState s) {
    final ms = s.months;
    if (ms.isEmpty) return Month.of(DateTime.now());
    if (_month == null || !ms.contains(_month)) _month = ms.last;
    return _month!;
  }

  void setMonth(Month m) => setState(() => _month = m);
}

class SectionCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;
  const SectionCard({
    super.key,
    this.title,
    required this.child,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleSmall)),
                    ?trailing,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final String text;
  const EmptyState(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.picture_as_pdf_outlined, size: 64, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

Color levelColor(BuildContext context, InsightLevel l) => switch (l) {
  InsightLevel.bad => Theme.of(context).colorScheme.error,
  InsightLevel.warn => const Color(0xFFE08600),
  InsightLevel.good => const Color(0xFF1E9E5A),
  InsightLevel.info => Theme.of(context).colorScheme.primary,
};

IconData levelIcon(InsightLevel l) => switch (l) {
  InsightLevel.bad => Icons.error_outline,
  InsightLevel.warn => Icons.warning_amber,
  InsightLevel.good => Icons.thumb_up_alt_outlined,
  InsightLevel.info => Icons.insights,
};

class InsightTile extends StatelessWidget {
  final Insight insight;
  const InsightTile(this.insight, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = levelColor(context, insight.level);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(levelIcon(insight.level), color: c, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(insight.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (insight.detail.isNotEmpty) Text(insight.detail, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class BudgetBar extends StatelessWidget {
  final double spent, limit;
  final Color? color;
  const BudgetBar({super.key, required this.spent, required this.limit, this.color});
  @override
  Widget build(BuildContext context) {
    final pct = limit <= 0 ? 0.0 : spent / limit;
    final c = pct > 1
        ? Theme.of(context).colorScheme.error
        : pct > 0.8
        ? const Color(0xFFE08600)
        : (color ?? Theme.of(context).colorScheme.primary);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        value: pct.clamp(0, 1).toDouble(),
        minHeight: 10,
        color: c,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    );
  }
}
