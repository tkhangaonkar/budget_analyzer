import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import 'txn_sheet.dart';
import 'theme.dart';

/// Add a new transaction, or edit an existing one ([txn] != null).
class TxnEditScreen extends StatefulWidget {
  final Txn? txn;
  final double? amount;
  final bool? isDebit;
  final String? payee;
  final String? note;
  final DateTime? date;
  final String? category;
  const TxnEditScreen({
    super.key,
    this.txn,
    this.amount,
    this.isDebit,
    this.payee,
    this.note,
    this.date,
    this.category,
  });

  @override
  State<TxnEditScreen> createState() => _TxnEditScreenState();
}

class _TxnEditScreenState extends State<TxnEditScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount, _payee, _note;
  late DateTime _date;
  late bool _isDebit;
  String? _category; // null = automatic
  late TxnKind _kind;
  late String _account;
  bool _kindTouched = false;

  @override
  void initState() {
    super.initState();
    final t = widget.txn;
    final amt = t?.amount ?? widget.amount;
    _amount = TextEditingController(
      text: amt == null ? '' : (amt == amt.roundToDouble() ? amt.toStringAsFixed(0) : amt.toStringAsFixed(2)),
    );
    _payee = TextEditingController(text: t?.payee ?? widget.payee ?? '');
    _note = TextEditingController(text: t?.note ?? widget.note ?? '');
    _date = t?.date ?? widget.date ?? DateTime.now();
    _isDebit = t?.isDebit ?? widget.isDebit ?? true;
    _category = t?.category ?? widget.category;
    _kind = t?.kind ?? (_isDebit ? TxnKind.expense : TxnKind.income);
    _account = t?.account ?? 'Cash';
  }

  @override
  void dispose() {
    _amount.dispose();
    _payee.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    final amount = double.parse(_amount.text.replaceAll(',', '').trim());
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final t = widget.txn;
    if (t == null) {
      await s.addManual(
        date: _date,
        amount: amount,
        isDebit: _isDebit,
        payee: _payee.text,
        note: note,
        category: _category,
        kind: _kindTouched ? _kind : null,
        account: _account,
      );
    } else {
      await s.updateTxn(
        t,
        date: _date,
        amount: amount,
        isDebit: _isDebit,
        payee: _payee.text,
        note: note,
        category: _category ?? t.category,
        kind: _kind,
        account: _account,
      );
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = widget.txn;
    final fromStatement = t != null && t.source != TxnSource.manual;
    final theme = Theme.of(context);
    final cat = _category == null ? null : s.cat(_category!);
    final accounts = {'Cash', ...s.accounts.where((a) => !a.contains('••')), if (t != null) t.account}.toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(t == null ? 'Add transaction' : 'Edit transaction'),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Money spent'), icon: Icon(Icons.arrow_upward)),
                ButtonSegment(value: false, label: Text('Money received'), icon: Icon(Icons.arrow_downward)),
              ],
              selected: {_isDebit},
              onSelectionChanged: (v) => setState(() {
                _isDebit = v.first;
                if (_kind != TxnKind.transfer) _kind = _isDebit ? TxnKind.expense : TxnKind.income;
              }),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amount,
              autofocus: t == null && widget.amount == null,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
              style: theme.textTheme.headlineSmall,
              decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹ ', border: OutlineInputBorder()),
              validator: (v) {
                final d = double.tryParse((v ?? '').replaceAll(',', '').trim());
                return d == null || d <= 0 ? 'Enter an amount' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _payee,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: _isDebit ? 'Paid to' : 'Received from',
                hintText: _isDebit ? 'e.g. DMart, auto, Ramesh' : 'e.g. Salary, Tejas',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Note',
                hintText: 'e.g. groceries, lunch, petrol',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: theme.colorScheme.surfaceContainerHigh,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.event),
                    title: const Text('Date'),
                    trailing: Text(DateFormat('EEE, d MMM yyyy').format(_date)),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2015),
                        lastDate: DateTime.now().add(const Duration(days: 1)),
                      );
                      if (d != null) setState(() => _date = d);
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      cat?.iconData ?? Icons.auto_awesome,
                      color: cat == null ? null : AppTokens.of(context).catColor(cat),
                    ),
                    title: const Text('Category'),
                    trailing: Text(cat?.name ?? 'Automatic'),
                    onTap: () async {
                      final id = await pickCategory(context, s, selected: _category);
                      if (id != null && id.isNotEmpty) setState(() => _category = id);
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.swap_horiz),
                    title: const Text('Counts as'),
                    trailing: DropdownButton<TxnKind>(
                      value: _kind,
                      underline: const SizedBox.shrink(),
                      items: [
                        if (_isDebit) const DropdownMenuItem(value: TxnKind.expense, child: Text('Expense')),
                        if (!_isDebit) const DropdownMenuItem(value: TxnKind.income, child: Text('Income')),
                        if (!_isDebit) const DropdownMenuItem(value: TxnKind.refund, child: Text('Refund')),
                        const DropdownMenuItem(value: TxnKind.transfer, child: Text('Own transfer')),
                      ],
                      onChanged: (v) => setState(() {
                        _kind = v!;
                        _kindTouched = true;
                      }),
                    ),
                  ),
                  if (!fromStatement) ...[
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.account_balance_wallet_outlined),
                      title: const Text('Paid with'),
                      trailing: DropdownButton<String>(
                        value: _account,
                        underline: const SizedBox.shrink(),
                        items: [for (final a in accounts) DropdownMenuItem(value: a, child: Text(a))],
                        onChanged: (v) => setState(() => _account = v!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (fromStatement) ...[
              const SizedBox(height: 12),
              Text(
                'This payment came from ${t.seenIn.join(' + ')}. Your changes are kept even if you import '
                'the statement again.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (t == null) ...[
              const SizedBox(height: 12),
              Text(
                'Use this for cash payments or anything that is not in a statement yet. '
                'If the same payment later shows up in an imported statement, you can delete one of them.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check), label: const Text('Save')),
          ],
        ),
      ),
    );
  }
}
