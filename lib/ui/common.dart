import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import 'theme.dart';

/// The old card name, kept so screens not yet migrated (WP8 to WP10) build unchanged.
typedef SectionCard = GlassCard;

/// The month picker (a glass pill with chevrons) and, with more than one account, the account filter.
/// Shared by several screens.
class MonthBar extends StatelessWidget {
  final Month month;
  final ValueChanged<Month> onChanged;
  const MonthBar({super.key, required this.month, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final months = s.months;
    final i = months.indexOf(month);
    Widget chevron(IconData icon, String tip, VoidCallback? onTap) => IconButton(
      icon: Icon(icon, size: 20),
      tooltip: tip,
      color: t.textHi,
      disabledColor: t.textLo,
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
      child: Row(
        children: [
          GlassPill(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                chevron(Icons.chevron_left, 'Previous month', i > 0 ? () => onChanged(months[i - 1]) : null),
                InkWell(
                  borderRadius: BorderRadius.circular(AppTokens.rPill),
                  onTap: months.isEmpty ? null : () => _pick(context, months),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                    child: Text(month.label, style: t.label),
                  ),
                ),
                chevron(
                  Icons.chevron_right,
                  'Next month',
                  i >= 0 && i < months.length - 1 ? () => onChanged(months[i + 1]) : null,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s2),
          const Spacer(),
          if (s.accounts.length > 1) Flexible(flex: 3, child: _AccountPill(s)),
        ],
      ),
    );
  }

  Future<void> _pick(BuildContext context, List<Month> months) async {
    final m = await showModalBottomSheet<Month>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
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
      ),
    );
    if (m != null) onChanged(m);
  }
}

class _AccountPill extends StatelessWidget {
  final AppState s;
  const _AccountPill(this.s);

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Account',
      onSelected: (v) => s.selectAccount(v == '*' ? null : v),
      itemBuilder: (_) => [
        CheckedPopupMenuItem(value: '*', checked: s.selectedAccount == null, child: const Text('All accounts')),
        for (final a in s.accounts) CheckedPopupMenuItem(value: a, checked: s.selectedAccount == a, child: Text(a)),
      ],
      child: IgnorePointer(
        child: GlassPill(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.account_balance_wallet_outlined, size: 16),
              const SizedBox(width: 6),
              Flexible(child: Text(s.selectedAccount ?? 'All accounts', maxLines: 1, overflow: TextOverflow.ellipsis)),
              const Icon(Icons.expand_more, size: 18),
            ],
          ),
        ),
      ),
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

/// A centred message for a screen with nothing to show yet.
class EmptyState extends StatelessWidget {
  final String text;
  final IconData icon;
  const EmptyState(this.text, {super.key, this.icon = Icons.picture_as_pdf_outlined});
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconBadge(icon: icon, color: t.primary, size: 72),
            const SizedBox(height: AppTokens.s4),
            Text(text, textAlign: TextAlign.center, style: t.body),
          ],
        ),
      ),
    );
  }
}

Color levelColor(BuildContext context, InsightLevel l) {
  final t = AppTokens.of(context);
  return switch (l) {
    InsightLevel.bad => t.danger,
    InsightLevel.warn => t.warn,
    InsightLevel.good => t.success,
    InsightLevel.info => t.primary,
  };
}

IconData levelIcon(InsightLevel l) => switch (l) {
  InsightLevel.bad => Icons.error_outline,
  InsightLevel.warn => Icons.warning_amber,
  InsightLevel.good => Icons.thumb_up_alt_outlined,
  InsightLevel.info => Icons.insights,
};

/// One insight as a row: a tinted round badge, the title and a grey detail line.
class InsightTile extends StatelessWidget {
  final Insight insight;
  const InsightTile(this.insight, {super.key});
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: levelIcon(insight.level), color: levelColor(context, insight.level), size: 36),
          const SizedBox(width: AppTokens.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(insight.title, style: t.title.copyWith(fontSize: 14)),
                if (insight.detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(insight.detail, style: t.caption.copyWith(color: t.textMid)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded progress bar for a budget: [color] (or the blue gradient) while under 80%, then warn, then
/// danger once over the limit.
class BudgetBar extends StatelessWidget {
  final double spent, limit;
  final Color? color;
  final double height;
  const BudgetBar({super.key, required this.spent, required this.limit, this.color, this.height = 8});
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pct = limit <= 0 ? 0.0 : spent / limit;
    final fill = pct > 1
        ? [t.danger, t.danger]
        : pct > 0.8
        ? [t.warn, t.warn]
        : color != null
        ? [color!.withValues(alpha: 0.6), color!]
        : [t.gradient[0], t.gradient[2]];
    return Semantics(
      value: '${(pct * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTokens.rPill),
        // Full width even under loose constraints, so the track shows behind a partial fill.
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: t.surfaceRaised)),
              FractionallySizedBox(
                widthFactor: pct.isFinite ? pct.clamp(0, 1).toDouble() : 0,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: fill),
                    borderRadius: BorderRadius.circular(AppTokens.rPill),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
