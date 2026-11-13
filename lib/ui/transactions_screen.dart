import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
import '../models/models.dart';
import 'common.dart';
import 'txn_sheet.dart';
import 'theme.dart';

/// The Payments category filter (state machine audit #11, 2026-11-13). One value, so "Needs category" and
/// a category can no longer combine into an always-empty list.
sealed class CategoryFilter {
  const CategoryFilter();
}

class AllCategories extends CategoryFilter {
  const AllCategories();
}

/// Expenses still in Uncategorized.
class NeedsCategory extends CategoryFilter {
  const NeedsCategory();
}

class OneCategory extends CategoryFilter {
  final String id;
  const OneCategory(this.id);
}

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});
  @override
  State<TransactionsScreen> createState() => TransactionsScreenState();
}

class TransactionsScreenState extends State<TransactionsScreen> with MonthSelection {
  CategoryFilter _filter = const AllCategories();
  bool _allMonths = false;
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void applyFilter({String? category, bool uncategorizedOnly = false}) {
    setState(() {
      _filter = uncategorizedOnly
          ? const NeedsCategory()
          : (category == null ? const AllCategories() : OneCategory(category));
      _allMonths = uncategorizedOnly;
    });
  }

  /// The one place [_filter] changes.
  void _setFilter(CategoryFilter f) => setState(() => _filter = f);

  /// A filter on a category that was deleted, or hidden and has no payments left, would only ever show an
  /// empty list: it falls back to All. A hidden category that still has payments can be filtered on.
  static CategoryFilter _valid(CategoryFilter f, AppState s) => switch (f) {
    OneCategory(:final id)
        when !s.categoryById.containsKey(id) || (s.hiddenCategories.contains(id) && s.paymentCount(id) == 0) =>
      const AllCategories(),
    _ => f,
  };

  void _clearFilters() => setState(() {
    _filter = const AllCategories();
    _allMonths = false;
    _search.clear();
    _query = '';
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    if (s.txns.isEmpty) {
      return const Scaffold(body: SafeArea(child: EmptyState('No payments yet. Import a statement PDF.')));
    }
    _filter = _valid(_filter, s);
    final filter = _filter;
    final m = currentMonth(s);
    var list = s.visibleTxns.where((t) => _allMonths || m.contains(t.date));
    switch (filter) {
      case AllCategories():
        break;
      case NeedsCategory():
        list = list.where((t) => t.category == uncategorized && t.kind == TxnKind.expense);
      case OneCategory(:final id):
        list = list.where((t) => t.category == id);
    }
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

    // One glass card per day, newest first.
    final days = <(DateTime, List<Txn>)>[];
    for (final x in items) {
      final day = DateTime(x.date.year, x.date.month, x.date.day);
      if (days.isEmpty || days.last.$1 != day) days.add((day, []));
      days.last.$2.add(x);
    }
    final cat = filter is OneCategory ? s.cat(filter.id) : null;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s3, AppTokens.s4, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Payments', style: t.title.copyWith(fontSize: 22)),
                  const SizedBox(height: AppTokens.s3),
                  _SearchField(
                    controller: _search,
                    onChanged: (v) => setState(() => _query = v.trim()),
                    onClear: () => setState(() {
                      _search.clear();
                      _query = '';
                    }),
                  ),
                  if (!_allMonths) MonthBar(month: m, onChanged: setMonth) else const SizedBox(height: AppTokens.s2),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4),
              child: Row(
                children: [
                  FilterPill(
                    label: 'All months',
                    icon: Icons.date_range_outlined,
                    selected: _allMonths,
                    onTap: () => setState(() => _allMonths = !_allMonths),
                  ),
                  const SizedBox(width: AppTokens.s2),
                  FilterPill(
                    label: 'Needs category',
                    icon: Icons.help_outline,
                    selected: filter is NeedsCategory,
                    onTap: () => _setFilter(filter is NeedsCategory ? const AllCategories() : const NeedsCategory()),
                  ),
                  const SizedBox(width: AppTokens.s2),
                  FilterPill(
                    label: cat?.name ?? 'Category',
                    icon: cat?.iconData ?? Icons.filter_list,
                    selected: cat != null,
                    trailing: const Icon(Icons.expand_more),
                    onTap: () async {
                      final c = await pickCategory(
                        context,
                        s,
                        allowClear: true,
                        selected: filter is OneCategory ? filter.id : null,
                        includeHidden: true,
                      );
                      if (c != null && mounted) _setFilter(c.isEmpty ? const AllCategories() : OneCategory(c));
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4 + 4, AppTokens.s4, AppTokens.s4 + 4, AppTokens.s1),
              child: Row(
                children: [
                  Text(
                    '${items.length} ${items.length == 1 ? 'payment' : 'payments'}',
                    style: t.caption.copyWith(color: t.textMid),
                  ),
                  const Spacer(),
                  Text('Net spend ', style: t.caption.copyWith(color: t.textMid)),
                  Text(money(total), style: t.amount.copyWith(fontSize: 13)),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? _NoMatches(onClear: _clearFilters)
                  : ListView.builder(
                      // Room for the Add button that floats over the end of the list.
                      padding: const EdgeInsets.fromLTRB(AppTokens.s4, 0, AppTokens.s4, 88),
                      itemCount: days.length,
                      itemBuilder: (context, i) => _DayGroup(day: days[i].$1, txns: days[i].$2),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The glass search pill at the top of Payments.
class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  const _SearchField({required this.controller, required this.onChanged, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppTokens.rPill),
      borderSide: BorderSide(color: t.border),
    );
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, v, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: t.body.copyWith(color: t.textHi, height: 1.2),
        decoration: InputDecoration(
          hintText: 'Search payee, note, amount',
          prefixIcon: Icon(Icons.search, color: t.textMid),
          suffixIcon: v.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: Icon(Icons.close, color: t.textMid),
                  onPressed: onClear,
                ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: pill,
          enabledBorder: pill,
          focusedBorder: pill.copyWith(borderSide: BorderSide(color: t.primary, width: 1.5)),
        ),
      ),
    );
  }
}

/// Shown when no payment matches the search and filters.
class _NoMatches extends StatelessWidget {
  final VoidCallback onClear;
  const _NoMatches({required this.onClear});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AppTokens.s6, 48, AppTokens.s6, 88),
      child: Column(
        children: [
          IconBadge(icon: Icons.search_off, color: t.primary, size: 64),
          const SizedBox(height: AppTokens.s4),
          Text('Nothing matches these filters', style: t.title),
          const SizedBox(height: AppTokens.s1),
          Text('Try another month or search.', style: t.body),
          const SizedBox(height: AppTokens.s4),
          PillButton(icon: Icons.filter_alt_off_outlined, label: 'Clear filters', onPressed: onClear),
        ],
      ),
    );
  }
}

/// A day's payments: a quiet date header with the day's net spend, then the rows in a glass card.
class _DayGroup extends StatelessWidget {
  final DateTime day;
  final List<Txn> txns;
  const _DayGroup({required this.day, required this.txns});

  static String label(DateTime day, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    if (day == today) return 'Today';
    if (day == DateTime(now.year, now.month, now.day - 1)) return 'Yesterday';
    return DateFormat(day.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(day);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final spend = txns.fold<double>(0, (a, x) => a + x.spend);
    final header = t.caption.copyWith(letterSpacing: 0.3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, AppTokens.s4, 4, AppTokens.s2),
          child: Row(
            children: [
              Semantics(header: true, child: Text(label(day, DateTime.now()), style: header)),
              const Spacer(),
              if (spend != 0) Text(money(spend), style: header.copyWith(fontFeatures: t.amount.fontFeatures)),
            ],
          ),
        ),
        GlassCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [for (final x in txns) TxnTile(x)]),
        ),
      ],
    );
  }
}

class TxnTile extends StatelessWidget {
  final Txn t;
  const TxnTile(this.t, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final tk = AppTokens.of(context);
    final c = s.cat(t.category);
    final subtitle = [
      c.name,
      if (t.note != null) '“${t.note}”',
      if (t.kind == TxnKind.transfer) 'own transfer',
      if (t.kind == TxnKind.refund) 'refund',
    ].join(' · ');
    final amountStyle = tk.amount.copyWith(fontSize: 14);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      minVerticalPadding: 6,
      visualDensity: const VisualDensity(vertical: -2),
      horizontalTitleGap: AppTokens.s3,
      leading: IconBadge(icon: c.iconData, color: tk.catColor(c)),
      title: Text(t.payee, maxLines: 1, overflow: TextOverflow.ellipsis, style: tk.title.copyWith(fontSize: 14)),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: tk.caption),
      // Own transfers are not spending or income, so their amount is muted.
      trailing: t.kind == TxnKind.transfer
          ? Text('${t.isDebit ? '-' : '+'}${paymentMoney(t.amount)}', style: amountStyle.copyWith(color: tk.textLo))
          : MoneyText(t.amount, credit: !t.isDebit, style: amountStyle),
      onTap: () => showTxnSheet(context, t),
    );
  }
}
