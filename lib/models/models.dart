import 'package:flutter/material.dart';

/// How a transaction counts in the analysis.
enum TxnKind {
  expense, // money spent
  income, // money received
  transfer, // between your own accounts – ignored in spending
  refund, // money back – reduces spending of its category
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
  bool isDebit;
  double? balance;
  String narration;
  String payee;
  String payeeKey;
  String? upiId;
  String? note;
  String account;
  String category;
  TxnKind kind;
  bool manual; // category/kind set by the user for this transaction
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
    required this.isDebit,
    required this.balance,
    required this.narration,
    required this.payee,
    required this.payeeKey,
    required this.upiId,
    required this.note,
    required this.account,
    required this.category,
    required this.kind,
    this.manual = false,
    this.source = TxnSource.bank,
    this.edited = false,
    this.seq,
    List<String>? aliases,
    List<String>? seenIn,
  }) : aliases = aliases ?? [],
       seenIn = seenIn ?? [account];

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
    'manual': manual,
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
    manual: j['manual'] as bool? ?? false,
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

/// Remembered decision for a payee ("always put Shukriya in Food").
class PayeeRule {
  final String category;
  final TxnKind? kind;
  const PayeeRule(this.category, [this.kind]);
  Map<String, dynamic> toJson() => {'cat': category, 'kind': kind?.name};
  factory PayeeRule.fromJson(Map<String, dynamic> j) =>
      PayeeRule(j['cat'] as String, TxnKind.values.asNameMap()[j['kind']]); // unknown kind -> no kind
}
