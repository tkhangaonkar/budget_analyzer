import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../models/models.dart';
import 'txn_edit_screen.dart';
import 'theme.dart';

/// Returns category id, or '' when cleared (if [allowClear]).
Future<String?> pickCategory(BuildContext context, AppState s, {bool allowClear = false, String? selected}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (c, sc) => ListView(
        controller: sc,
        children: [
          if (allowClear)
            ListTile(
              leading: const Icon(Icons.clear_all),
              title: const Text('All categories'),
              onTap: () => Navigator.pop(c, ''),
            ),
          for (final cat in s.categories)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: AppTokens.of(context).catColor(cat).withValues(alpha: 0.15),
                child: Icon(cat.iconData, color: AppTokens.of(context).catColor(cat), size: 20),
              ),
              title: Text(cat.name),
              trailing: selected == cat.id ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, cat.id),
            ),
        ],
      ),
    ),
  );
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

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = widget.t;
    final theme = Theme.of(context);
    final c = s.cat(t.category);
    final samePayee = s.txns.where((x) => x.payeeKey == t.payeeKey).length;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(t.payee, style: theme.textTheme.titleLarge)),
                IconButton.filledTonal(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit),
                  onPressed: () =>
                      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TxnEditScreen(txn: t))),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${t.isDebit ? 'Paid' : 'Received'} ${money(t.amount)} · ${DateFormat('d MMM yyyy').format(t.date)}',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (t.note != null)
                  Chip(avatar: const Icon(Icons.sticky_note_2_outlined, size: 16), label: Text('Note: ${t.note}')),
                if (t.upiId != null) Chip(avatar: const Icon(Icons.alternate_email, size: 16), label: Text(t.upiId!)),
                for (final a in t.seenIn)
                  Chip(
                    avatar: Icon(t.source == TxnSource.manual ? Icons.edit_note : Icons.account_balance, size: 16),
                    label: Text(a),
                  ),
                if (t.edited) const Chip(avatar: Icon(Icons.edit, size: 16), label: Text('edited')),
              ],
            ),
            const SizedBox(height: 16),
            Text('Category', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Card(
              elevation: 0,
              color: theme.colorScheme.surfaceContainerHigh,
              child: ListTile(
                leading: Icon(c.iconData, color: AppTokens.of(context).catColor(c)),
                title: Text(c.name),
                trailing: const Icon(Icons.edit),
                onTap: () async {
                  final id = await pickCategory(context, s, selected: t.category);
                  if (id == null || id.isEmpty) return;
                  final n = await s.setCategory(t, id, applyToPayee: applyAll);
                  if (!context.mounted) return;
                  if (applyAll && n > 1) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Updated $n payments to ${t.payee}. Future imports will use this too.')),
                    );
                  }
                },
              ),
            ),
            if (samePayee > 1 || applyAll)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: applyAll,
                onChanged: (v) => setState(() => applyAll = v),
                title: Text('Remember for ${t.payee}'),
                subtitle: Text(
                  samePayee > 1
                      ? 'Apply to all $samePayee payments with this payee and future imports'
                      : 'Apply to future payments to this payee',
                ),
              ),
            const SizedBox(height: 8),
            Text('Counts as', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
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
            const SizedBox(height: 4),
            Text(switch (t.kind) {
              TxnKind.transfer => 'Ignored in spending/income (e.g. moving money to your own account or wallet).',
              TxnKind.refund => 'Reduces the spending of its category (refunds, friends paying back their share).',
              TxnKind.income => 'Counted as money received.',
              TxnKind.expense => 'Counted as spending.',
            }, style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Bank statement details'),
              children: [
                SelectableText(t.narration, style: theme.textTheme.bodySmall),
                if (t.balance != null) Text('Balance after: ${money(t.balance!)}', style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (t.manual)
                  TextButton.icon(
                    icon: const Icon(Icons.restore),
                    label: const Text('Auto-categorize'),
                    onPressed: () => s.resetTxn(t),
                  ),
                const Spacer(),
                TextButton.icon(
                  icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                  label: Text('Delete', style: TextStyle(color: theme.colorScheme.error)),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Delete this payment?'),
                        content: const Text('It will be re-added if you import the same statement again.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await s.deleteTxn(t);
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
