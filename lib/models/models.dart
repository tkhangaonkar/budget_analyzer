import 'package:flutter/material.dart';

/// How a transaction counts in the analysis.
enum TxnKind {
  expense, // money spent
  income, // money received
  transfer, // between your own accounts – ignored in spending
  refund, // money back – reduces spending of its category
}

/// Whether [kind] is allowed for a payment in this direction: money out is an expense or a transfer; money in
/// is income, a refund or a transfer. The one place this rule lives (state machine audit 2026-11-13, item 3).
bool kindFits(bool isDebit, TxnKind kind) =>
    isDebit ? (kind == TxnKind.expense || kind == TxnKind.transfer) : kind != TxnKind.expense;

/// [kind] if it fits the direction ([kindFits]), else the direction's plain kind: expense for money out,
/// income for money in. Every way a payment's kind or direction is set goes through this.
TxnKind fitKind(bool isDebit, TxnKind kind) =>
    kindFits(isDebit, kind) ? kind : (isDebit ? TxnKind.expense : TxnKind.income);

/// What the user fixed by hand on one payment, so automatic categorisation leaves it alone.
/// Saved as `pin`; files from before v1.0.7 have only `manual` (true = [categoryAndKind]).
enum TxnPin {
  /// Category and kind both come from the categorizer.
  none,

  /// The user chose the kind (e.g. "own transfer" when adding it); the category still follows the rules.
  kind,

  /// The user chose the category, and with it the kind.
  categoryAndKind;

  bool get categoryPinned => this == categoryAndKind;
  bool get kindPinned => this != none;
}

class SpendCategory {
  final String id;
  final String name;

  /// ARGB colour a user picked for a custom category (stored in the data file as `color`).
  /// Built-in categories store [builtinColor]: their colours are theme tokens, looked up by id
  /// (`AppTokens.catColor` in lib/ui/theme.dart), so this file holds no colours.
  final int color;
  final String icon; // key into [categoryIcons]
  const SpendCategory(this.id, this.name, this.color, this.icon);
  const SpendCategory.builtin(this.id, this.name, this.icon) : color = builtinColor;

  /// [color] of a built-in category: "use the theme's colour for this id".
  static const builtinColor = 0;

  IconData get iconData => categoryIcons[icon] ?? Icons.category;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color, 'icon': icon};
  factory SpendCategory.fromJson(Map<String, dynamic> j) =>
      SpendCategory(j['id'] as String, j['name'] as String, j['color'] as int, j['icon'] as String);
}

const uncategorized = 'uncat';

// Icons must be const for release builds (icon tree shaking), so categories
// reference them by key.
const categoryIcons = <String, IconData>{
  'restaurant': Icons.restaurant,
  'local_grocery_store': Icons.local_grocery_store,
  'directions_bus': Icons.directions_bus,
  'local_gas_station': Icons.local_gas_station,
  'shopping_bag': Icons.shopping_bag,
  'receipt_long': Icons.receipt_long,
  'home': Icons.home,
  'local_hospital': Icons.local_hospital,
  'movie': Icons.movie,
  'school': Icons.school,
  'account_balance': Icons.account_balance,
  'savings': Icons.savings,
  'people': Icons.people,
  'spa': Icons.spa,
  'atm': Icons.atm,
  'money_off': Icons.money_off,
  'payments': Icons.payments,
  'category': Icons.category,
  'help_outline': Icons.help_outline,
  'pets': Icons.pets,
  'flight': Icons.flight,
  'fitness_center': Icons.fitness_center,
  'card_giftcard': Icons.card_giftcard,
  'local_cafe': Icons.local_cafe,
  'phone_android': Icons.phone_android,
  'child_care': Icons.child_care,
  'volunteer_activism': Icons.volunteer_activism,
  'build': Icons.build,
};

final defaultCategories = <SpendCategory>[
  const SpendCategory.builtin('food', 'Food & Drinks', 'restaurant'),
  const SpendCategory.builtin('groceries', 'Groceries', 'local_grocery_store'),
  const SpendCategory.builtin('transport', 'Transport', 'directions_bus'),
  const SpendCategory.builtin('fuel', 'Fuel', 'local_gas_station'),
  const SpendCategory.builtin('shopping', 'Shopping', 'shopping_bag'),
  const SpendCategory.builtin('bills', 'Bills & Recharge', 'receipt_long'),
  const SpendCategory.builtin('rent', 'Rent & Home', 'home'),
  const SpendCategory.builtin('health', 'Health', 'local_hospital'),
  const SpendCategory.builtin('entertainment', 'Entertainment', 'movie'),
  const SpendCategory.builtin('education', 'Education', 'school'),
  const SpendCategory.builtin('emi', 'EMI & Loans', 'account_balance'),
  const SpendCategory.builtin('invest', 'Savings & Investments', 'savings'),
  const SpendCategory.builtin('family', 'Family & Friends', 'people'),
  const SpendCategory.builtin('personal', 'Personal Care', 'spa'),
  const SpendCategory.builtin('cash', 'Cash Withdrawal', 'atm'),
  const SpendCategory.builtin('charges', 'Bank Charges', 'money_off'),
  const SpendCategory.builtin('salary', 'Salary / Income', 'payments'),
  const SpendCategory.builtin('other', 'Other', 'category'),
  const SpendCategory.builtin(uncategorized, 'Uncategorized', 'help_outline'),
];

/// Where a transaction came from.
enum TxnSource { bank, app, manual }

class Txn {
  String id; // stable dedupe key
  DateTime date;
  double amount; // always positive
  double? balance;
  String narration;
  String payee;
  String payeeKey;
  String? upiId;
  String? note;
  String account;
  String category;

  /// What the user pinned by hand ([TxnPin]).
  TxnPin pin;
  TxnSource source;
  bool edited; // amount/date/payee/note changed by the user

  /// Position of the statement row this payment came from: rows of one import count up in statement order
  /// (oldest first) and each import continues after the largest value already stored. A merged payment keeps
  /// the bank row's value. `null` for manual entries and for data saved before 2026-11-06.
  int? seq;

  /// Other statement rows merged into this one (e.g. the POP UPI row of an SBI payment).
  final List<String> aliases;

  /// Which statements this payment was seen in ("SBI ••6789", "POP UPI").
  final List<String> seenIn;

  Txn({
    required this.id,
    required this.date,
    required this.amount,
    required bool isDebit,
    required this.balance,
    required this.narration,
    required this.payee,
    required this.payeeKey,
    required this.upiId,
    required this.note,
    required this.account,
    required this.category,
    required TxnKind kind,
    this.pin = TxnPin.none,
    this.source = TxnSource.bank,
    this.edited = false,
    this.seq,
    List<String>? aliases,
    List<String>? seenIn,
  }) : _isDebit = isDebit,
       _kind = fitKind(isDebit, kind),
       aliases = aliases ?? [],
       seenIn = seenIn ?? [account];

  bool _isDebit;
  TxnKind _kind;

  /// Money out (true) or in. Changing it moves [kind] to one that fits ([fitKind]).
  bool get isDebit => _isDebit;
  set isDebit(bool v) {
    _isDebit = v;
    _kind = fitKind(v, _kind);
  }

  /// How the payment counts. Always fits [isDebit]: a kind that does not is replaced ([fitKind]).
  TxnKind get kind => _kind;
  set kind(TxnKind k) => _kind = fitKind(_isDebit, k);

  /// The user pinned the category or the kind ("Auto-categorize" undoes it).
  bool get isPinned => pin != TxnPin.none;

  /// Signed effect on spending: expenses positive, refunds negative.
  double get spend => switch (kind) {
    TxnKind.expense => amount,
    TxnKind.refund => -amount,
    _ => 0,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    'amount': amount,
    'debit': isDebit,
    'bal': balance,
    'narr': narration,
    'payee': payee,
    'pk': payeeKey,
    'upi': upiId,
    'note': note,
    'acct': account,
    'cat': category,
    'kind': kind.name,
    'pin': pin.name,
    // For v1.0.6 and older, which know only `manual` (category and kind kept as they are).
    'manual': isPinned,
    'src': source.name,
    'edited': edited,
    'seq': seq,
    'aliases': aliases,
    'seen': seenIn,
  };

  factory Txn.fromJson(Map<String, dynamic> j) => Txn(
    id: j['id'] as String,
    date: DateTime.parse(j['date'] as String),
    amount: (j['amount'] as num).toDouble(),
    isDebit: j['debit'] as bool,
    balance: (j['bal'] as num?)?.toDouble(),
    narration: j['narr'] as String,
    payee: j['payee'] as String,
    payeeKey: j['pk'] as String,
    upiId: j['upi'] as String?,
    note: j['note'] as String?,
    account: j['acct'] as String,
    category: j['cat'] as String,
    kind: TxnKind.values.asNameMap()[j['kind']] ?? TxnKind.expense, // unknown kind from a newer build
    pin: _pinFromJson(j['pin'], j['manual'], j['src'], j['kind']),
    source: TxnSource.values.asNameMap()[j['src']] ?? TxnSource.bank,
    edited: j['edited'] as bool? ?? false,
    seq: switch (j['seq']) {
      final int v => v,
      _ => null,
    },
    aliases: (j['aliases'] as List?)?.cast<String>().toList(),
    seenIn: (j['seen'] as List?)?.cast<String>().toList(),
  );
}

/// `pin` as saved since v1.0.7; files without it (or with an unknown value) use v1.0.6's `manual`, where
/// true meant the user set the category and kind. v1.0.6 saved a hand-typed own transfer with `manual: false`
/// (the kind was not pinned), so such a payment reads as kind-pinned instead of turning into an expense at the
/// next rule change. Other kinds are not migrated: telling a hand-picked kind from a rule's would need the rules.
TxnPin _pinFromJson(Object? pin, Object? manual, Object? src, Object? kind) =>
    TxnPin.values.asNameMap()[pin] ??
    switch ((manual, src, kind)) {
      (true, _, _) => TxnPin.categoryAndKind,
      (_, 'manual', 'transfer') => TxnPin.kind,
      _ => TxnPin.none,
    };

/// Remembered decision for a payee ("always put Shukriya in Food").
class PayeeRule {
  final String category;
  final TxnKind? kind;
  const PayeeRule(this.category, [this.kind]);
  Map<String, dynamic> toJson() => {'cat': category, 'kind': kind?.name};
  factory PayeeRule.fromJson(Map<String, dynamic> j) =>
      PayeeRule(j['cat'] as String, TxnKind.values.asNameMap()[j['kind']]); // unknown kind -> no kind
}
