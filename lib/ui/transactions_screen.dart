import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../models/models.dart';
import 'common.dart';
import 'txn_sheet.dart';
import 'theme.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});
  @override
  State<TransactionsScreen> createState() => TransactionsScreenState();
}

class TransactionsScreenState extends State<TransactionsScreen> with MonthSelection {
  String? _category;
  bool _uncatOnly = false;
  bool _allMonths = false;
  String _query = '';
  final _search = TextEditingController();

  void applyFilter({String? category, bool uncategorizedOnly = false}) {
    setState(() {
      _category = category;
      _uncatOnly = uncategorizedOnly;
      _allMonths = uncategorizedOnly;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final m = currentMonth(s);
    var list = s.visibleTxns.where((t) => _allMonths || m.contains(t.date));
    if (_uncatOnly) list = list.where((t) => t.category == uncategorized && t.kind == TxnKind.expense);
    if (_category != null) list = list.where((t) => t.category == _category);
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      list = list.where(
        (t) =>
            t.payee.toLowerCase().contains(q) ||
            (t.note ?? '').toLowerCase().contains(q) ||
            (t.upiId ?? '').toLowerCase().contains(q) ||
            t.amount.toStringAsFixed(2).contains(q),
      );
    }
    final items = list.toList()..sort((a, b) => b.date.compareTo(a.date));
    final total = items.fold<double>(0, (a, t) => a + t.spend);
    final df = DateFormat('EEE, d MMM');

    final rows = <Widget>[];
    DateTime? lastDay;
    for (final t in items) {
      final day = DateTime(t.date.year, t.date.month, t.date.day);
      if (day != lastDay) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(df.format(day), style: Theme.of(context).textTheme.labelMedium),
          ),
        );
        lastDay = day;
      }
      rows.add(TxnTile(t));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Payments'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SearchBar(
              controller: _search,
              hintText: 'Search payee, note, amount',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(0),
              trailing: [
                if (_query.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      _search.clear();
                      _query = '';
                    }),
                  ),
              ],
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
        ),
      ),
      body: s.txns.isEmpty
          ? const EmptyState('No payments yet. Import a statement PDF.')
          : Column(
              children: [
                if (!_allMonths)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: MonthBar(month: m, onChanged: setMonth),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('All months'),
                        selected: _allMonths,
                        onSelected: (v) => setState(() => _allMonths = v),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('Needs category'),
                        selected: _uncatOnly,
                        onSelected: (v) => setState(() {
                          _uncatOnly = v;
                          if (v) _category = null;
                        }),
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        avatar: Icon(_category == null ? Icons.filter_list : s.cat(_category!).iconData, size: 18),
                        label: Text(_category == null ? 'Category' : s.cat(_category!).name),
                        onPressed: () async {
                          final c = await pickCategory(context, s, allowClear: true);
                          if (c != null) setState(() => _category = c.isEmpty ? null : c);
                        },
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      Text('${items.length} payments', style: Theme.of(context).textTheme.bodySmall),
                      const Spacer(),
                      Text('Net spend ${money(total)}', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? const Center(child: Text('Nothing matches these filters 🎉'))
                      : ListView(padding: const EdgeInsets.only(bottom: 96), children: rows),
                ),
              ],
            ),
    );
  }
}

class TxnTile extends StatelessWidget {
  final Txn t;
  const TxnTile(this.t, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final c = s.cat(t.category);
    final theme = Theme.of(context);
    final color = switch (t.kind) {
      TxnKind.expense => theme.colorScheme.onSurface,
      TxnKind.income => const Color(0xFF1E9E5A),
      TxnKind.refund => const Color(0xFF1E9E5A),
      TxnKind.transfer => theme.colorScheme.outline,
    };
    final subtitle = [
      c.name,
      if (t.note != null) '“${t.note}”',
      if (t.kind == TxnKind.transfer) 'own transfer',
      if (t.kind == TxnKind.refund) 'refund',
    ].join(' · ');
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: AppTokens.of(context).catColor(c).withValues(alpha: 0.15),
        child: Icon(c.iconData, color: AppTokens.of(context).catColor(c), size: 20),
      ),
      title: Text(t.payee, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        '${t.isDebit ? '-' : '+'}${money(t.amount)}',
        style: TextStyle(fontWeight: FontWeight.w600, color: color),
      ),
      onTap: () => showTxnSheet(context, t),
    );
  }
}
