import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import 'txn_sheet.dart';
import 'theme.dart';

/// Where the edit screen's save is (state machine audit #4, 2026-11-13). Changed only in
/// `_TxnEditScreenState._go`: editing → saving → done, or saving → editing when the save fails.
enum EditPhase { editing, saving, done }

/// Add a new transaction, or edit an existing one ([txn] != null). Pops the saved [Txn] (the new one, or
/// [txn] after the edit), or nothing when left without saving.
class TxnEditScreen extends StatefulWidget {
  final Txn? txn;
  final double? amount;
  final bool? isDebit;
  final String? payee;
  final String? note;
  final DateTime? date;
  final String? category;

  /// The account a new payment is for (the SBI account of an SMS flag); the picker lists it.
  final String? account;
  const TxnEditScreen({
    super.key,
    this.txn,
    this.amount,
    this.isDebit,
    this.payee,
    this.note,
    this.date,
    this.category,
    this.account,
  });

  @override
  State<TxnEditScreen> createState() => _TxnEditScreenState();
}

class _TxnEditScreenState extends State<TxnEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _AmountController _amount;
  late final TextEditingController _payee, _note;
  late DateTime _date;
  late bool _isDebit;
  String? _category; // null = automatic
  late TxnKind _kind;
  late String _account;
  bool _kindTouched = false;
  EditPhase _phase = EditPhase.editing;

  /// The one place [_phase] changes. Only the moves of the save flow are allowed.
  void _go(EditPhase next) {
    final ok = switch ((_phase, next)) {
      (EditPhase.editing, EditPhase.saving) || (EditPhase.saving, EditPhase.editing) => true,
      (EditPhase.saving, EditPhase.done) => true,
      _ => false,
    };
    assert(ok, 'TxnEditScreen: $_phase -> $next');
    if (ok && mounted) setState(() => _phase = next);
  }

  @override
  void initState() {
    super.initState();
    final t = widget.txn;
    final amt = t?.amount ?? widget.amount;
    _amount = _AmountController(
      text: amt == null ? '' : (amt == amt.roundToDouble() ? amt.toStringAsFixed(0) : amt.toStringAsFixed(2)),
    );
    _payee = TextEditingController(text: t?.payee ?? widget.payee ?? '');
    _note = TextEditingController(text: t?.note ?? widget.note ?? '');
    _date = t?.date ?? widget.date ?? DateTime.now();
    _isDebit = t?.isDebit ?? widget.isDebit ?? true;
    _category = t?.category ?? widget.category;
    _kind = t?.kind ?? (_isDebit ? TxnKind.expense : TxnKind.income);
    _account = t?.account ?? widget.account ?? 'Cash';
  }

  @override
  void dispose() {
    _amount.dispose();
    _payee.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // A second tap while the first save runs does nothing: one tap, one payment (audit #4).
    if (_phase != EditPhase.editing || !_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    final amount = double.parse(_amount.text.replaceAll(',', '').trim());
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final t = widget.txn;
    _go(EditPhase.saving);
    final Txn saved;
    try {
      if (t == null) {
        saved = await s.addManual(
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
        saved = t;
      }
    } catch (e) {
      if (!mounted) return;
      _go(EditPhase.editing);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
      return;
    }
    if (!mounted) return;
    _go(EditPhase.done);
    // Back is blocked while saving, but never pop a route under this one (review fix, 2026-11-13).
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context, saved);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      // Older payments (imported or entered before 2015) must stay inside the picker's range.
      firstDate: _date.isBefore(DateTime(2015)) ? DateTime(_date.year, _date.month, _date.day) : DateTime(2015),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d != null) setState(() => _date = d);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = widget.txn;
    final fromStatement = t != null && t.source != TxnSource.manual;
    final tk = AppTokens.of(context);
    final cat = _category == null ? null : s.cat(_category!);
    final accounts = {
      'Cash',
      ...s.accounts.where((a) => !a.contains('••')),
      if (t != null) t.account,
      ?widget.account,
    }.toList();
    final note = tk.caption.copyWith(color: tk.textMid, height: 1.4);
    // As wide as its longest item, but never wider than the row: at large text sizes the label is cut with an
    // ellipsis instead of overflowing (review fix, 2026-11-13).
    Widget dropdown<T>(T value, List<(T, String)> items, ValueChanged<T> onChanged) => IntrinsicWidth(
      child: DropdownButton<T>(
        value: value,
        isExpanded: true,
        underline: const SizedBox.shrink(),
        borderRadius: BorderRadius.circular(AppTokens.rSm),
        isDense: true,
        // DropdownButton does not inherit the default text style, so start from the theme's.
        style: Theme.of(context).textTheme.labelLarge?.merge(tk.label.copyWith(color: tk.textMid)),
        iconEnabledColor: tk.textLo,
        items: [
          for (final (v, label) in items)
            DropdownMenuItem(
              value: v,
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => v == null ? null : onChanged(v),
      ),
    );

    // System Back waits for a running save: leaving mid-save made the save's pop close the screen below.
    return PopScope(
      canPop: _phase != EditPhase.saving,
      child: Scaffold(
        appBar: AppBar(title: Text(t == null ? 'Add transaction' : 'Edit transaction')),
        body: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, AppTokens.s6),
            children: [
              Center(
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: true, label: Text('Money spent'), icon: Icon(Icons.arrow_upward, size: 18)),
                    ButtonSegment(
                      value: false,
                      label: Text('Money received'),
                      icon: Icon(Icons.arrow_downward, size: 18),
                    ),
                  ],
                  selected: {_isDebit},
                  onSelectionChanged: (v) => setState(() {
                    _isDebit = v.first;
                    if (_kind != TxnKind.transfer) _kind = _isDebit ? TxnKind.expense : TxnKind.income;
                  }),
                ),
              ),
              const SizedBox(height: AppTokens.s6),
              _AmountField(controller: _amount, autofocus: t == null && widget.amount == null, credit: !_isDebit),
              const SizedBox(height: AppTokens.s6),
              _FieldLabel(_isDebit ? 'Paid to' : 'Received from'),
              TextFormField(
                controller: _payee,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  hintText: _isDebit ? 'e.g. DMart, auto, Ramesh' : 'e.g. Salary, Tejas',
                  prefixIcon: Icon(_isDebit ? Icons.storefront_outlined : Icons.person_outline, color: tk.textMid),
                ),
              ),
              const SizedBox(height: AppTokens.s3),
              const _FieldLabel('Note'),
              TextFormField(
                controller: _note,
                decoration: InputDecoration(
                  hintText: 'e.g. groceries, lunch, petrol',
                  prefixIcon: Icon(Icons.sticky_note_2_outlined, color: tk.textMid),
                ),
              ),
              const SizedBox(height: AppTokens.s4),
              GlassCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    _Row(
                      icon: Icons.event_outlined,
                      title: 'Date',
                      trailing: Text(
                        DateFormat('EEE, d MMM yyyy').format(_date),
                        style: tk.label.copyWith(color: tk.textMid),
                      ),
                      onTap: _pickDate,
                    ),
                    const _RowDivider(),
                    _Row(
                      icon: cat?.iconData ?? Icons.auto_awesome,
                      color: cat == null ? null : tk.catColor(cat),
                      title: 'Category',
                      trailing: Text(cat?.name ?? 'Automatic', style: tk.label.copyWith(color: tk.textMid)),
                      onTap: () async {
                        final id = await pickCategory(context, s, selected: _category);
                        if (id != null && id.isNotEmpty) setState(() => _category = id);
                      },
                    ),
                    const _RowDivider(),
                    _Row(
                      icon: Icons.swap_horiz,
                      title: 'Counts as',
                      trailing: dropdown<TxnKind>(
                        _kind,
                        [
                          if (_isDebit) (TxnKind.expense, 'Expense'),
                          if (!_isDebit) (TxnKind.income, 'Income'),
                          if (!_isDebit) (TxnKind.refund, 'Refund'),
                          (TxnKind.transfer, 'Own transfer'),
                        ],
                        (v) => setState(() {
                          _kind = v;
                          _kindTouched = true;
                        }),
                      ),
                    ),
                    if (!fromStatement) ...[
                      const _RowDivider(),
                      _Row(
                        icon: Icons.account_balance_wallet_outlined,
                        title: 'Paid with',
                        trailing: dropdown<String>(_account, [
                          for (final a in accounts) (a, a),
                        ], (v) => setState(() => _account = v)),
                      ),
                    ],
                  ],
                ),
              ),
              if (fromStatement) ...[
                const SizedBox(height: AppTokens.s3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'This payment came from ${t.seenIn.join(' + ')}. Your changes are kept even if you import '
                    'the statement again.',
                    style: note,
                  ),
                ),
              ],
              if (t == null) ...[
                const SizedBox(height: AppTokens.s3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Use this for cash payments or anything that is not in a statement yet. '
                    'If the same payment later shows up in an imported statement, you can delete one of them.',
                    style: note,
                  ),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppTokens.s4,
              AppTokens.s2,
              AppTokens.s4,
              AppTokens.s3 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: GradientButton(
              label: _phase == EditPhase.editing ? 'Save' : 'Saving…',
              icon: Icons.check,
              onPressed: _phase == EditPhase.editing ? _save : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// A big, thin, centred amount input with the rupee sign beside it. The paise after the dot are dimmed,
/// as in [HeroAmount]. Validation errors show centred below it.
class _AmountField extends StatelessWidget {
  final _AmountController controller;
  final bool autofocus;
  final bool credit;
  const _AmountField({required this.controller, required this.autofocus, required this.credit});

  static String? validate(String? v) {
    final d = double.tryParse((v ?? '').replaceAll(',', '').trim());
    return d == null || d <= 0 ? 'Enter an amount' : null;
  }

  @override
  Widget build(BuildContext context) {
    final tk = AppTokens.of(context);
    final style = tk.heroAmount.copyWith(color: credit ? tk.success : tk.textHi);
    return FormField<String>(
      initialValue: controller.text,
      validator: (_) => validate(controller.text),
      builder: (state) => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('₹', style: style.copyWith(color: tk.textMid)),
              const SizedBox(width: AppTokens.s2),
              Flexible(
                child: IntrinsicWidth(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 40),
                    child: Semantics(
                      label: 'Amount',
                      child: TextField(
                        controller: controller,
                        autofocus: autofocus,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
                        style: style,
                        cursorColor: tk.primary,
                        onChanged: (v) {
                          state.didChange(v);
                          if (state.hasError) state.validate();
                        },
                        decoration: InputDecoration(
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: '0',
                          hintStyle: style.copyWith(color: tk.textLo),
                          contentPadding: EdgeInsets.zero,
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (state.errorText != null) ...[
            const SizedBox(height: AppTokens.s1),
            Text(state.errorText!, style: tk.caption.copyWith(color: tk.danger, fontSize: 13)),
          ],
        ],
      ),
    );
  }
}

/// Draws the part after the dot at 40% opacity, like [HeroAmount]'s paise.
class _AmountController extends TextEditingController {
  _AmountController({super.text});

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final dot = text.indexOf('.');
    if (dot < 0 || style == null) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: text.substring(0, dot)),
        TextSpan(
          text: text.substring(dot),
          style: style.copyWith(color: style.color?.withValues(alpha: 0.4)),
        ),
      ],
    );
  }
}

/// One row of the glass details list: a small badge, a title and a value on the right.
class _Row extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String title;
  final Widget trailing;
  final VoidCallback? onTap;
  const _Row({required this.icon, this.color, required this.title, required this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    final tk = AppTokens.of(context);
    // Title and value share one line when they fit; at large text sizes the value moves below the title
    // (a ListTile threw "Trailing widget consumes the entire tile width" at 1.5x, review fix 2026-11-13).
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          children: [
            IconBadge(icon: icon, color: color ?? tk.primary, size: 34),
            const SizedBox(width: AppTokens.s3),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppTokens.s2,
                runSpacing: 2,
                children: [
                  Text(title, style: tk.label),
                  trailing,
                ],
              ),
            ),
            if (onTap != null) Icon(Icons.chevron_right, color: tk.textLo, size: 20),
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppTokens.s2),
      child: Text(text, style: t.caption.copyWith(color: t.textMid, letterSpacing: 0.3)),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();
  @override
  Widget build(BuildContext context) => const Divider(indent: 62, endIndent: 14);
}
