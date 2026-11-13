import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../models/models.dart';
import 'txn_edit_screen.dart';
import 'theme.dart';

/// A grid of category badges in a sheet. Returns the category id, or '' for "All categories" (only
/// offered when [allowClear]). [selected] is ringed and ticked. Hidden categories are left out unless
/// [includeHidden] (filters over existing payments) or one is [selected]; [exclude] ids are never offered.
Future<String?> pickCategory(
  BuildContext context,
  AppState s, {
  bool allowClear = false,
  String? selected,
  bool includeHidden = false,
  Set<String> exclude = const {},
}) {
  final cats = [
    for (final c
        in includeHidden
            ? s.categories
            : s.categories.where((c) => c.id == selected || !s.hiddenCategories.contains(c.id)))
      if (!exclude.contains(c.id)) c,
  ];
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (c, sc) {
        final t = AppTokens.of(c);
        // Cell height: padding, badge and gap (82) plus two label lines at the current text scale, so long
        // names never overflow at large text sizes.
        final line = MediaQuery.textScalerOf(c).scale(_CategoryCell.labelSize) * _CategoryCell.labelHeight;
        return CustomScrollView(
          controller: sc,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s6, 0, AppTokens.s6, AppTokens.s3),
              sliver: SliverToBoxAdapter(child: Text('Choose a category', style: t.title.copyWith(fontSize: 18))),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s3, 0, AppTokens.s3, AppTokens.s6),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisExtent: 82 + 2 * line + AppTokens.s2,
                ),
                delegate: SliverChildListDelegate([
                  if (allowClear)
                    _CategoryCell(
                      icon: Icons.clear_all,
                      color: t.textMid,
                      name: 'All categories',
                      selected: selected == null,
                      onTap: () => Navigator.pop(c, ''),
                    ),
                  for (final cat in cats)
                    _CategoryCell(
                      icon: cat.iconData,
                      color: t.catColor(cat),
                      name: cat.name,
                      selected: selected == cat.id,
                      onTap: () => Navigator.pop(c, cat.id),
                    ),
                ]),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _CategoryCell extends StatelessWidget {
  static const labelSize = 12.0, labelHeight = 1.2;
  final IconData icon;
  final Color color;
  final String name;
  final bool selected;
  final VoidCallback onTap;
  const _CategoryCell({
    required this.icon,
    required this.color,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.rSm),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: AppTokens.s2),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: selected ? t.primary : Colors.transparent, width: 2),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: IconBadge(icon: icon, color: color, size: 48),
                    ),
                  ),
                  if (selected)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: t.primary),
                        padding: const EdgeInsets.all(2),
                        child: Icon(Icons.check, size: 12, color: Theme.of(context).colorScheme.onPrimary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.caption.copyWith(
                  color: selected ? t.textHi : t.textMid,
                  fontSize: labelSize,
                  height: labelHeight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showTxnSheet(BuildContext context, Txn t) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => _TxnSheet(t),
  );
}

class _TxnSheet extends StatefulWidget {
  final Txn t;
  const _TxnSheet(this.t);
  @override
  State<_TxnSheet> createState() => _TxnSheetState();
}

class _TxnSheetState extends State<_TxnSheet> {
  late bool applyAll;

  @override
  void initState() {
    super.initState();
    // Remember the payee by default unless this payment had its own note.
    applyAll = widget.t.note == null;
  }

  Future<void> _changeCategory(AppState s) async {
    final t = widget.t;
    final id = await pickCategory(context, s, selected: t.category);
    if (id == null || id.isEmpty) return;
    final n = await s.setCategory(t, id, applyToPayee: applyAll);
    if (!mounted) return;
    if (applyAll && n > 1) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Updated $n payments to ${t.payee}. Future imports will use this too.')));
    }
  }

  Future<void> _delete(AppState s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this payment?'),
        content: const Text('It will be re-added if you import the same statement again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTokens.of(c).danger),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await s.deleteTxn(widget.t);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = widget.t;
    final tk = AppTokens.of(context);
    final c = s.cat(t.category);
    final samePayee = s.txns.where((x) => x.payeeKey == t.payeeKey).length;
    const gap = SizedBox(height: AppTokens.s4);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.s6,
          0,
          AppTokens.s6,
          AppTokens.s4 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(t: t, cat: c),
            const SizedBox(height: AppTokens.s3),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppTokens.s2,
              runSpacing: AppTokens.s2,
              children: [
                if (t.note != null) _InfoPill(icon: Icons.sticky_note_2_outlined, text: 'Note: ${t.note}'),
                if (t.upiId != null) _InfoPill(icon: Icons.alternate_email, text: t.upiId!),
                for (final a in t.seenIn)
                  _InfoPill(icon: t.source == TxnSource.manual ? Icons.edit_note : Icons.account_balance, text: a),
                if (t.edited) const _InfoPill(icon: Icons.edit, text: 'edited'),
              ],
            ),
            const SizedBox(height: AppTokens.s6),
            const _SectionLabel('Category'),
            GlassCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    leading: IconBadge(icon: c.iconData, color: tk.catColor(c), size: 36),
                    title: Text(c.name, style: tk.title),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Change', style: tk.caption.copyWith(color: tk.primary, fontSize: 13)),
                        Icon(Icons.chevron_right, color: tk.textLo),
                      ],
                    ),
                    onTap: () => _changeCategory(s),
                  ),
                  if (samePayee > 1 || applyAll) ...[
                    const Divider(indent: 14, endIndent: 14),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
                      value: applyAll,
                      onChanged: (v) => setState(() => applyAll = v),
                      title: Text('Remember for ${t.payee}', style: tk.label),
                      subtitle: Text(
                        samePayee > 1
                            ? 'Apply to all $samePayee payments with this payee and future imports'
                            : 'Apply to future payments to this payee',
                        style: tk.caption,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            gap,
            const _SectionLabel('Counts as'),
            SegmentedButton<TxnKind>(
              showSelectedIcon: false,
              segments: [
                if (t.isDebit) const ButtonSegment(value: TxnKind.expense, label: Text('Expense')),
                if (!t.isDebit) const ButtonSegment(value: TxnKind.income, label: Text('Income')),
                if (!t.isDebit) const ButtonSegment(value: TxnKind.refund, label: Text('Refund')),
                const ButtonSegment(value: TxnKind.transfer, label: Text('Own transfer')),
              ],
              selected: {t.kind},
              onSelectionChanged: (v) => s.setKind(t, v.first, applyToPayee: applyAll),
            ),
            const SizedBox(height: AppTokens.s2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(switch (t.kind) {
                TxnKind.transfer => 'Ignored in spending/income (e.g. moving money to your own account or wallet).',
                TxnKind.refund => 'Reduces the spending of its category (refunds, friends paying back their share).',
                TxnKind.income => 'Counted as money received.',
                TxnKind.expense => 'Counted as spending.',
              }, style: tk.caption),
            ),
            gap,
            GlassCard(
              padding: EdgeInsets.zero,
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  leading: Icon(Icons.receipt_long_outlined, color: tk.textMid, size: 20),
                  iconColor: tk.textMid,
                  collapsedIconColor: tk.textLo,
                  title: Text('Bank statement details', style: tk.label),
                  children: [
                    SelectableText(t.narration, style: tk.caption.copyWith(color: tk.textMid)),
                    if (t.balance != null) ...[
                      const SizedBox(height: AppTokens.s1),
                      Text('Balance after: ${paymentMoney(t.balance!)}', style: tk.caption.copyWith(color: tk.textMid)),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppTokens.s3),
            Wrap(
              alignment: t.isPinned ? WrapAlignment.spaceBetween : WrapAlignment.end,
              children: [
                if (t.isPinned)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: tk.textMid),
                    icon: const Icon(Icons.restore),
                    label: const Text('Auto-categorize'),
                    onPressed: () => s.resetTxn(t),
                  ),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: tk.danger),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                  onPressed: () => _delete(s),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The top of the sheet: category badge, payee, the amount large and thin, then date and account.
/// The Edit button sits in the top right corner.
class _Header extends StatelessWidget {
  final Txn t;
  final SpendCategory cat;
  const _Header({required this.t, required this.cat});

  @override
  Widget build(BuildContext context) {
    final tk = AppTokens.of(context);
    final (rupees, paise) = HeroAmount.split(t.amount);
    final sign = t.isDebit ? '-' : '+';
    final color = t.kind == TxnKind.transfer
        ? tk.textMid
        : t.isDebit
        ? tk.textHi
        : tk.success;
    final style = tk.heroAmount.copyWith(fontSize: 40, color: color);
    return Stack(
      children: [
        SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              IconBadge(icon: cat.iconData, color: tk.catColor(cat), size: 52),
              const SizedBox(height: AppTokens.s3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: Text(
                  t.payee,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tk.title.copyWith(fontSize: 18),
                ),
              ),
              const SizedBox(height: AppTokens.s1),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '$sign$rupees', style: style),
                    TextSpan(
                      text: paise,
                      style: style.copyWith(color: color.withValues(alpha: 0.4)),
                    ),
                  ],
                ),
                semanticsLabel: '${t.isDebit ? 'Paid' : 'Received'} $rupees$paise',
              ),
              const SizedBox(height: AppTokens.s1),
              Text(
                '${t.isDebit ? 'Paid' : 'Received'} · ${DateFormat('EEE, d MMM yyyy').format(t.date)} · ${t.account}',
                textAlign: TextAlign.center,
                style: tk.caption.copyWith(color: tk.textMid, fontSize: 13),
              ),
            ],
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: 'Edit',
            style: IconButton.styleFrom(
              backgroundColor: tk.surfaceRaised,
              side: BorderSide(color: tk.border),
              foregroundColor: tk.textHi,
            ),
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TxnEditScreen(txn: t))),
          ),
        ),
      ],
    );
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoPill({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return GlassPill(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.caption.copyWith(color: t.textMid, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppTokens.s2),
      child: Text(text, style: t.caption.copyWith(color: t.textMid, letterSpacing: 0.3)),
    );
  }
}
