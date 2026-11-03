import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../logic/analytics.dart';
import '../logic/categorizer.dart';
import '../models/models.dart';
import '../parser/narration.dart';
import '../parser/statement_parser.dart';

class ImportSummary {
  final int added;
  final int duplicates;
  final DateTime? from, to;
  final int uncategorized;
  final List<String> warnings;
  final String account;
  ImportSummary(this.added, this.duplicates, this.from, this.to, this.uncategorized, this.warnings, this.account);
}

/// All app data, persisted as a single JSON file on the device.
class AppState extends ChangeNotifier {
  final List<Txn> txns = [];
  final List<SpendCategory> customCategories = [];
  final Map<String, String> userTags = {}; // tag -> category (overrides defaults)
  final Map<String, PayeeRule> payeeRules = {};
  final Map<String, double> budgets = {}; // category id or '__total' -> monthly limit
  bool appLock = false;
  bool loaded = false;
  String? selectedAccount; // null = all accounts

  File? _file;

  // ---------- derived ----------
  List<SpendCategory> get categories => [...defaultCategories, ...customCategories];
  Map<String, SpendCategory> get categoryById => {for (final c in categories) c.id: c};
  SpendCategory cat(String id) => categoryById[id] ?? defaultCategories.last;
  Map<String, String> get tags => {...defaultTags, ...userTags};
  Categorizer get categorizer => Categorizer(tags: tags, payeeRules: payeeRules);

  List<String> get accounts => (txns.map((t) => t.account).toSet().toList()..sort());

  List<Txn> get visibleTxns =>
      selectedAccount == null ? txns : txns.where((t) => t.account == selectedAccount).toList();

  List<Month> get months {
    final s = visibleTxns.map((t) => Month.of(t.date)).toSet().toList()..sort();
    return s;
  }

  MonthSummary summary(Month m) => MonthSummary.build(m, visibleTxns);

  // ---------- persistence ----------
  Future<void> load({File? file}) async {
    _file = file ?? File('${(await getApplicationDocumentsDirectory()).path}/budget_data.json');
    if (await _file!.exists()) {
      try {
        fromJson(jsonDecode(await _file!.readAsString()) as Map<String, dynamic>);
      } catch (e) {
        debugPrint('Failed to load data: $e');
      }
    }
    loaded = true;
    notifyListeners();
  }

  Map<String, dynamic> toJson() => {
    'v': 1,
    'txns': txns.map((t) => t.toJson()).toList(),
    'cats': customCategories.map((c) => c.toJson()).toList(),
    'tags': userTags,
    'rules': payeeRules.map((k, v) => MapEntry(k, v.toJson())),
    'budgets': budgets,
    'lock': appLock,
  };

  void fromJson(Map<String, dynamic> j) {
    txns
      ..clear()
      ..addAll((j['txns'] as List? ?? []).map((e) => Txn.fromJson(e as Map<String, dynamic>)));
    customCategories
      ..clear()
      ..addAll((j['cats'] as List? ?? []).map((e) => SpendCategory.fromJson(e as Map<String, dynamic>)));
    userTags
      ..clear()
      ..addAll((j['tags'] as Map? ?? {}).cast<String, String>());
    payeeRules
      ..clear()
      ..addAll(
        (j['rules'] as Map? ?? {}).map((k, v) => MapEntry(k as String, PayeeRule.fromJson(v as Map<String, dynamic>))),
      );
    budgets
      ..clear()
      ..addAll((j['budgets'] as Map? ?? {}).map((k, v) => MapEntry(k as String, (v as num).toDouble())));
    appLock = j['lock'] as bool? ?? false;
  }

  Future<void> save() async {
    notifyListeners();
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(toJson()));
    await tmp.rename(f.path);
  }

  String exportBackup() => const JsonEncoder.withIndent(' ').convert(toJson());

  Future<void> restoreBackup(String json) async {
    fromJson(jsonDecode(json) as Map<String, dynamic>);
    await save();
  }

  // ---------- import ----------
  Future<ImportSummary> importParsed(ParseResult r) async {
    final account = '${r.bankName ?? 'Bank'}${r.accountHint != null ? ' ••${r.accountHint}' : ''}';
    final existing = txns.map((t) => t.id).toSet();
    final c = categorizer;
    var added = 0, dup = 0, unc = 0;
    final seenInFile = <String, int>{};
    for (final row in r.rows) {
      final info = parseNarration(row.narration);
      final isDebit = row.debit > 0;
      final amount = isDebit ? row.debit : row.credit;
      var id = [
        account,
        row.date.toIso8601String().substring(0, 10),
        amount.toStringAsFixed(2),
        isDebit ? 'D' : 'C',
        row.balance?.toStringAsFixed(2) ?? '',
        info.upiRef ?? row.narration.hashCode.toString(),
      ].join('|');
      // Identical rows inside one statement are legit (two ₹10 teas without balance column).
      final n = seenInFile[id] = (seenInFile[id] ?? 0) + 1;
      if (n > 1) id = '$id#$n';
      if (existing.contains(id)) {
        dup++;
        continue;
      }
      final (category, kind) = c.classify(info: info, narration: row.narration, isDebit: isDebit);
      if (category == uncategorized) unc++;
      txns.add(
        Txn(
          id: id,
          date: row.date,
          amount: amount,
          isDebit: isDebit,
          balance: row.balance,
          narration: row.narration,
          payee: info.payee,
          payeeKey: info.payeeKey,
          upiId: info.upiId,
          note: info.note,
          account: account,
          category: category,
          kind: kind,
        ),
      );
      existing.add(id);
      added++;
    }
    txns.sort((a, b) => b.date.compareTo(a.date));
    await save();
    final dates = r.rows.map((e) => e.date).toList()..sort();
    return ImportSummary(
      added,
      dup,
      dates.isEmpty ? null : dates.first,
      dates.isEmpty ? null : dates.last,
      unc,
      r.warnings,
      account,
    );
  }

  // ---------- edits ----------
  /// Re-runs automatic categorisation for every transaction the user hasn't set by hand.
  void _reclassify({String? onlyPayeeKey}) {
    final c = categorizer;
    for (final t in txns) {
      if (t.manual) continue;
      if (onlyPayeeKey != null && t.payeeKey != onlyPayeeKey) continue;
      final info = parseNarration(t.narration);
      final (cat, kind) = c.classify(info: info, narration: t.narration, isDebit: t.isDebit);
      t.category = cat;
      t.kind = kind;
    }
  }

  Future<int> setCategory(Txn t, String category, {TxnKind? kind, bool applyToPayee = false}) async {
    if (applyToPayee) {
      final k = kind ?? (t.kind == TxnKind.transfer ? TxnKind.transfer : null);
      payeeRules[t.payeeKey] = PayeeRule(category, k);
      final before = txns.where((x) => x.payeeKey == t.payeeKey && !x.manual).length;
      _reclassify(onlyPayeeKey: t.payeeKey);
      // the one the user tapped should reflect the choice even if a note overrides
      t.category = category;
      if (kind != null) t.kind = kind;
      t.manual = true;
      await save();
      return before;
    }
    t.category = category;
    if (kind != null) t.kind = kind;
    t.manual = true;
    await save();
    return 1;
  }

  Future<void> setKind(Txn t, TxnKind kind, {bool applyToPayee = false}) async {
    t.kind = kind;
    t.manual = true;
    if (applyToPayee) {
      payeeRules[t.payeeKey] = PayeeRule(t.category, kind);
      for (final x in txns.where((x) => x.payeeKey == t.payeeKey && !x.manual)) {
        if (kind == TxnKind.transfer || x.isDebit == t.isDebit) x.kind = kind;
      }
    }
    await save();
  }

  Future<void> resetTxn(Txn t) async {
    t.manual = false;
    _reclassify(onlyPayeeKey: t.payeeKey);
    await save();
  }

  Future<void> deleteTxn(Txn t) async {
    txns.remove(t);
    await save();
  }

  Future<void> deleteAccount(String account) async {
    txns.removeWhere((t) => t.account == account);
    if (selectedAccount == account) selectedAccount = null;
    await save();
  }

  Future<void> setTag(String tag, String? category) async {
    final k = tag.trim().toLowerCase();
    if (k.isEmpty) return;
    if (category == null) {
      userTags.remove(k);
    } else {
      userTags[k] = category;
    }
    _reclassify();
    await save();
  }

  Future<void> removeRule(String payeeKey) async {
    payeeRules.remove(payeeKey);
    _reclassify(onlyPayeeKey: payeeKey);
    await save();
  }

  Future<void> setBudget(String key, double? amount) async {
    if (amount == null || amount <= 0) {
      budgets.remove(key);
    } else {
      budgets[key] = amount;
    }
    await save();
  }

  Future<SpendCategory> addCategory(String name, int color, String icon) async {
    final id = 'c_${DateTime.now().millisecondsSinceEpoch}';
    final c = SpendCategory(id, name, color, icon);
    customCategories.add(c);
    await save();
    return c;
  }

  Future<void> setAppLock(bool v) async {
    appLock = v;
    await save();
  }

  void selectAccount(String? a) {
    selectedAccount = a;
    notifyListeners();
  }

  Future<void> clearAll() async {
    txns.clear();
    payeeRules.clear();
    await save();
  }

  /// Notes seen in transactions that don't map to any category yet.
  Map<String, int> get unknownNotes {
    final c = categorizer;
    final out = <String, int>{};
    for (final t in txns) {
      final n = t.note;
      if (n == null) continue;
      if (c.categoryForNote(n) == null) out[n] = (out[n] ?? 0) + 1;
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  String toCsv() {
    final b = StringBuffer('Date,Account,Payee,UPI ID,Note,SpendCategory,Type,Debit,Credit,Balance,Details\n');
    String q(String? s) => '"${(s ?? '').replaceAll('"', '""')}"';
    for (final t in [...txns]..sort((a, b) => a.date.compareTo(b.date))) {
      b.writeln(
        [
          t.date.toIso8601String().substring(0, 10),
          q(t.account),
          q(t.payee),
          q(t.upiId),
          q(t.note),
          q(cat(t.category).name),
          t.kind.name,
          t.isDebit ? t.amount.toStringAsFixed(2) : '',
          t.isDebit ? '' : t.amount.toStringAsFixed(2),
          t.balance?.toStringAsFixed(2) ?? '',
          q(t.narration),
        ].join(','),
      );
    }
    return b.toString();
  }
}
