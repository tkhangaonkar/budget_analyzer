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
  final int color;
  final String icon; // key into [categoryIcons]
  const SpendCategory(this.id, this.name, this.color, this.icon);

  Color get col => Color(color);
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

const categoryPalette = <int>[
  0xFFE8743B,
  0xFF19A979,
  0xFF5899DA,
  0xFFBF399E,
  0xFFED4A7B,
  0xFF945ECF,
  0xFF13A4B4,
  0xFFD9534F,
  0xFF6C8893,
  0xFF2F6497,
  0xFF8C564B,
  0xFFF0AB00,
];

final defaultCategories = <SpendCategory>[
  const SpendCategory('food', 'Food & Drinks', 0xFFE8743B, 'restaurant'),
  const SpendCategory('groceries', 'Groceries', 0xFF19A979, 'local_grocery_store'),
  const SpendCategory('transport', 'Transport', 0xFF5899DA, 'directions_bus'),
  const SpendCategory('fuel', 'Fuel', 0xFFBF399E, 'local_gas_station'),
  const SpendCategory('shopping', 'Shopping', 0xFFED4A7B, 'shopping_bag'),
  const SpendCategory('bills', 'Bills & Recharge', 0xFF945ECF, 'receipt_long'),
  const SpendCategory('rent', 'Rent & Home', 0xFF13A4B4, 'home'),
  const SpendCategory('health', 'Health', 0xFFD9534F, 'local_hospital'),
  const SpendCategory('entertainment', 'Entertainment', 0xFF6C8893, 'movie'),
  const SpendCategory('education', 'Education', 0xFF2F6497, 'school'),
  const SpendCategory('emi', 'EMI & Loans', 0xFF8C564B, 'account_balance'),
  const SpendCategory('invest', 'Savings & Investments', 0xFF2CA02C, 'savings'),
  const SpendCategory('family', 'Family & Friends', 0xFFF0AB00, 'people'),
  const SpendCategory('personal', 'Personal Care', 0xFFDC8EC0, 'spa'),
  const SpendCategory('cash', 'Cash Withdrawal', 0xFF7F7F7F, 'atm'),
  const SpendCategory('charges', 'Bank Charges', 0xFFA05195, 'money_off'),
  const SpendCategory('salary', 'Salary / Income', 0xFF19A979, 'payments'),
  const SpendCategory('other', 'Other', 0xFF9E9E9E, 'category'),
  const SpendCategory(uncategorized, 'Uncategorized', 0xFFBDBDBD, 'help_outline'),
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
