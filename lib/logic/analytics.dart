import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../models/models.dart';

final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final inr2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

/// The one rounding rule for totals, summaries and insights: whole rupees, half away from zero (₹21,681.50 is
/// ₹21,682 everywhere it appears).
int rupees(double v) => v.round();

/// A total, summary or insight amount in whole rupees.
String money(double v) => inr.format(rupees(v));

/// [a] minus [b] in whole rupees, from the rounded values, so "spent" plus "left" adds up to the budget
/// (₹30,000 − ₹21,681.50 is ₹8,318, next to "₹21,682 of ₹30,000").
double rupeeDiff(double a, double b) => (rupees(a) - rupees(b)).toDouble();

/// One payment's own amount: paise are shown when it has any.
String paymentMoney(double v) => v == v.roundToDouble() ? inr.format(v) : inr2.format(v);

class Month implements Comparable<Month> {
  final int year, month;
  const Month(this.year, this.month);
  factory Month.of(DateTime d) => Month(d.year, d.month);
  Month get prev => month == 1 ? Month(year - 1, 12) : Month(year, month - 1);
  Month get next => month == 12 ? Month(year + 1, 1) : Month(year, month + 1);
  int get days => DateTime(year, month + 1, 0).day;
  bool contains(DateTime d) => d.year == year && d.month == month;
  String get label => DateFormat('MMM yyyy').format(DateTime(year, month));
  String get short => DateFormat('MMM').format(DateTime(year, month));
  @override
  bool operator ==(Object other) => other is Month && other.year == year && other.month == month;
  @override
  int get hashCode => year * 13 + month;
  @override
  int compareTo(Month other) => year != other.year ? year.compareTo(other.year) : month.compareTo(other.month);
}

class MonthSummary {
  final Month month;
  final List<Txn> txns;
  final double spent; // expenses minus refunds
  final double income;
  final double transfers;
  final Map<String, double> byCategory; // net spend per category (desc)
  final Map<String, double> byPayee;
  final List<double> daily; // index 0 = day 1
  final int expenseCount;

  MonthSummary._(
    this.month,
    this.txns,
    this.spent,
    this.income,
    this.transfers,
    this.byCategory,
    this.byPayee,
    this.daily,
    this.expenseCount,
  );

  factory MonthSummary.build(Month m, Iterable<Txn> all) {
    final txns = all.where((t) => m.contains(t.date)).toList()..sort((a, b) => b.date.compareTo(a.date));
    var spent = 0.0, income = 0.0, transfers = 0.0;
    var count = 0;
    final byCat = <String, double>{};
    final byPayee = <String, double>{};
    final daily = List<double>.filled(m.days, 0);
    for (final t in txns) {
      switch (t.kind) {
        case TxnKind.income:
          income += t.amount;
        case TxnKind.transfer:
          transfers += t.amount;
        case TxnKind.expense:
        case TxnKind.refund:
          spent += t.spend;
          if (t.kind == TxnKind.expense) count++;
          byCat[t.category] = (byCat[t.category] ?? 0) + t.spend;
          byPayee[t.payee] = (byPayee[t.payee] ?? 0) + t.spend;
          daily[t.date.day - 1] += t.spend;
      }
    }
    byCat.removeWhere((k, v) => v <= 0.005);
    byPayee.removeWhere((k, v) => v <= 0.005);
    final sortedCat = Map.fromEntries(byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
    final sortedPayee = Map.fromEntries(byPayee.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
    return MonthSummary._(m, txns, spent, income, transfers, sortedCat, sortedPayee, daily, count);
  }

  double get net => income - spent;
  double? get savingsRate => income > 0 ? (income - spent) / income : null;
}

enum InsightLevel { good, info, warn, bad }

class Insight {
  final InsightLevel level;
  final String title;
  final String detail;
  const Insight(this.level, this.title, [this.detail = '']);
}

class RecurringPayment {
  final String payee;
  final String payeeKey;
  final String category;
  final double typicalAmount;
  final int months;
  final DateTime lastDate;
  final bool isNew; // first seen recurring in the latest 2 months
  RecurringPayment(
    this.payee,
    this.payeeKey,
    this.category,
    this.typicalAmount,
    this.months,
    this.lastDate,
    this.isNew,
  );
  DateTime get nextExpected => lastDate.add(const Duration(days: 30));
}

/// Payees paid a similar amount in at least 2 different months.
List<RecurringPayment> detectRecurring(List<Txn> txns) {
  final byPayee = <String, List<Txn>>{};
  for (final t in txns) {
    if (t.kind != TxnKind.expense || t.amount < 50) continue;
    byPayee.putIfAbsent(t.payeeKey, () => []).add(t);
  }
  final latest = txns.isEmpty ? null : Month.of(txns.map((t) => t.date).reduce((a, b) => a.isAfter(b) ? a : b));
  final out = <RecurringPayment>[];
  for (final e in byPayee.entries) {
    final list = e.value..sort((a, b) => a.date.compareTo(b.date));
    // Cluster by amount around the median.
    final amounts = list.map((t) => t.amount).toList()..sort();
    final median = amounts[amounts.length ~/ 2];
    final similar = list.where((t) => (t.amount - median).abs() <= math.max(median * 0.12, 5)).toList();
    final months = similar.map((t) => Month.of(t.date)).toSet();
    if (months.length < 2) continue;
    // Not "recurring" if paid many times per month (that's a habit, e.g. daily tea).
    if (similar.length > months.length * 2) continue;
    final sortedMonths = months.toList()..sort();
    final first = sortedMonths.first;
    final isNew = latest != null && (first == latest.prev || first == latest);
    out.add(
      RecurringPayment(
        similar.last.payee,
        e.key,
        similar.last.category,
        median,
        months.length,
        similar.last.date,
        isNew && months.length == 2,
      ),
    );
  }
  out.sort((a, b) => b.typicalAmount.compareTo(a.typicalAmount));
  return out;
}

List<Insight> buildInsights({
  required MonthSummary cur,
  required MonthSummary? prev,
  required Map<String, double> budgets,
  required Map<String, String> categoryNames,
  required List<RecurringPayment> recurring,
  DateTime? today,
}) {
  final out = <Insight>[];
  String name(String id) => categoryNames[id] ?? id;
  final now = today ?? DateTime.now();
  final isCurrent = cur.month.contains(now);
  final elapsed = isCurrent ? now.day : cur.month.days;
  final lastTxnDay = cur.txns.isEmpty ? elapsed : cur.txns.map((t) => t.date.day).reduce(math.max);
  final dataDays = isCurrent ? elapsed : math.max(lastTxnDay, 1);

  if (cur.txns.isEmpty) {
    return [
      const Insight(InsightLevel.info, 'No transactions this month', 'Import your bank statement PDF to see insights.'),
    ];
  }

  // Budgets
  final totalBudget = budgets['__total'];
  if (totalBudget != null && totalBudget > 0) {
    final pct = cur.spent / totalBudget;
    if (pct > 1) {
      out.add(
        Insight(
          InsightLevel.bad,
          'Over your monthly budget by ${money(rupeeDiff(cur.spent, totalBudget))}',
          'Spent ${money(cur.spent)} of ${money(totalBudget)}.',
        ),
      );
    } else if (isCurrent) {
      final projected = cur.spent / elapsed * cur.month.days;
      if (projected > totalBudget * 1.05) {
        out.add(
          Insight(
            InsightLevel.warn,
            'On track to overshoot budget',
            'At this pace you will spend about ${money(projected)} vs a budget of ${money(totalBudget)}. '
                'Keep daily spend under ${money(math.max(0, totalBudget - cur.spent) / math.max(1, cur.month.days - elapsed))} for the rest of the month.',
          ),
        );
      }
    } else if (pct <= 0.9) {
      out.add(
        Insight(
          InsightLevel.good,
          'Stayed within budget 🎉',
          'Spent ${(pct * 100).round()}% of your ${money(totalBudget)} budget – saved ${money(rupeeDiff(totalBudget, cur.spent))}.',
        ),
      );
    }
  }
  for (final e in budgets.entries) {
    if (e.key == '__total' || e.value <= 0) continue;
    final s = cur.byCategory[e.key] ?? 0;
    final pct = s / e.value;
    if (pct > 1) {
      out.add(
        Insight(
          InsightLevel.bad,
          '${name(e.key)}: over budget by ${money(rupeeDiff(s, e.value))}',
          '${money(s)} spent against a limit of ${money(e.value)}.',
        ),
      );
    } else if (pct >= 0.8 && isCurrent) {
      out.add(
        Insight(
          InsightLevel.warn,
          '${name(e.key)}: ${(pct * 100).round()}% of budget used',
          '${money(rupeeDiff(e.value, s))} left for ${cur.month.days - elapsed} more days.',
        ),
      );
    }
  }

  // Biggest category
  final categorized = cur.byCategory.entries.where((e) => e.key != uncategorized);
  if (categorized.isNotEmpty && cur.spent > 0) {
    final top = categorized.first;
    out.add(
      Insight(
        InsightLevel.info,
        '${name(top.key)} is your biggest expense',
        '${money(top.value)} – ${(top.value / cur.spent * 100).round()}% of everything you spent.',
      ),
    );
  }

  // Month over month per category
  if (prev != null && prev.txns.isNotEmpty) {
    final scale = isCurrent ? cur.month.days / elapsed : 1.0; // compare like-for-like when mid-month
    final changes = <(String, double, double)>[];
    final keys = {...cur.byCategory.keys, ...prev.byCategory.keys};
    for (final k in keys) {
      if (k == uncategorized) continue;
      final c = (cur.byCategory[k] ?? 0) * scale;
      final p = prev.byCategory[k] ?? 0;
      if ((c - p).abs() >= 500 && p > 0 && ((c - p) / p).abs() >= 0.2) changes.add((k, c, p));
    }
    changes.sort((a, b) => (b.$2 - b.$3).abs().compareTo((a.$2 - a.$3).abs()));
    for (final ch in changes.take(3)) {
      final up = ch.$2 > ch.$3;
      // Putting more into savings is good news and putting in less is the warning, unlike every other category.
      final good = ch.$1 == 'invest' ? up : !up;
      final pct = ((ch.$2 - ch.$3) / ch.$3 * 100).abs().round();
      out.add(
        Insight(
          good ? InsightLevel.good : InsightLevel.warn,
          '${name(ch.$1)} ${up ? 'up' : 'down'} $pct% vs ${prev.month.short}',
          '${isCurrent ? 'Projected ' : ''}${money(ch.$2)} vs ${money(ch.$3)} last month.',
        ),
      );
    }
    final totalScaled = cur.spent * scale;
    if (prev.spent > 0) {
      final d = (totalScaled - prev.spent) / prev.spent;
      if (d.abs() >= 0.1) {
        out.add(
          Insight(
            d > 0 ? InsightLevel.warn : InsightLevel.good,
            'Total spending ${d > 0 ? 'up' : 'down'} ${(d.abs() * 100).round()}% vs ${prev.month.short}',
            '${isCurrent ? 'Projected ' : ''}${money(totalScaled)} vs ${money(prev.spent)}.',
          ),
        );
      }
    }
  }

  // Small frequent payments
  final small = cur.txns.where((t) => t.kind == TxnKind.expense && t.amount <= 100).toList();
  if (small.length >= 10) {
    final sum = small.fold<double>(0, (a, t) => a + t.amount);
    out.add(
      Insight(
        InsightLevel.info,
        '${small.length} small payments added up to ${money(sum)}',
        'Payments of ₹100 or less (tea, snacks, auto…) are ${(sum / math.max(cur.spent, 1) * 100).round()}% of your spending.',
      ),
    );
  }

  // Biggest single expense
  final expenses = cur.txns.where((t) => t.kind == TxnKind.expense).toList();
  if (expenses.isNotEmpty) {
    final big = expenses.reduce((a, b) => a.amount >= b.amount ? a : b);
    if (big.amount >= cur.spent * 0.15) {
      out.add(
        Insight(
          InsightLevel.info,
          'Largest payment: ${money(big.amount)} to ${big.payee}',
          'On ${DateFormat('d MMM').format(big.date)} · ${name(big.category)}',
        ),
      );
    }
  }

  // Savings
  final rate = cur.savingsRate;
  if (rate != null && cur.income >= 1000) {
    if (rate < 0) {
      out.add(
        Insight(
          InsightLevel.bad,
          'You spent more than you received',
          'Spent ${money(cur.spent)} vs ${money(cur.income)} received.',
        ),
      );
    } else if (rate >= 0.3) {
      out.add(
        Insight(
          InsightLevel.good,
          'You saved ${(rate * 100).round()}% of what came in',
          '${money(rupeeDiff(cur.income, cur.spent))} left over this month.',
        ),
      );
    } else {
      out.add(
        Insight(
          InsightLevel.info,
          'Saving ${(rate * 100).round()}% of income',
          'A common target is 20–30%. Trimming your top category by 10% would save ${money((cur.byCategory.values.isEmpty ? 0 : cur.byCategory.values.first) * 0.1)}.',
        ),
      );
    }
  }

  // Weekend vs weekday
  var we = 0.0, wd = 0.0;
  for (final t in expenses) {
    if (t.date.weekday >= 6) {
      we += t.amount;
    } else {
      wd += t.amount;
    }
  }
  final weDays = List.generate(
    dataDays,
    (i) => DateTime(cur.month.year, cur.month.month, i + 1),
  ).where((d) => d.weekday >= 6).length;
  final wdDays = dataDays - weDays;
  if (weDays > 0 && wdDays > 0) {
    final weAvg = we / weDays, wdAvg = wd / wdDays;
    if (weAvg > wdAvg * 1.5 && we > 1000) {
      // With no weekday spend the ratio is infinite, so say it in words (PLAN.md A1-20).
      out.add(
        Insight(
          InsightLevel.info,
          wdAvg <= 0
              ? 'All your spending was on weekends'
              : 'Weekends cost you ${(weAvg / wdAvg).toStringAsFixed(1)}× more per day',
          wdAvg <= 0
              ? '${money(weAvg)}/day on weekends and nothing on weekdays.'
              : '${money(weAvg)}/day on weekends vs ${money(wdAvg)}/day on weekdays.',
        ),
      );
    }
  }

  // Daily average
  out.add(
    Insight(
      InsightLevel.info,
      'Average ${money(cur.spent / dataDays)} per day',
      '${cur.expenseCount} payments across $dataDays days.',
    ),
  );

  // Recurring
  final newRec = recurring.where((r) => r.isNew).toList();
  if (newRec.isNotEmpty) {
    out.add(
      Insight(
        InsightLevel.warn,
        '${newRec.length} new repeating payment${newRec.length > 1 ? 's' : ''}',
        newRec.take(3).map((r) => '${r.payee} (${money(r.typicalAmount)})').join(', '),
      ),
    );
  }

  // Uncategorized
  final unc = cur.txns.where((t) => t.category == uncategorized && t.kind == TxnKind.expense).toList();
  if (unc.isNotEmpty) {
    final sum = unc.fold<double>(0, (a, t) => a + t.amount);
    out.add(
      Insight(
        InsightLevel.warn,
        '${unc.length} payments need a category',
        '${money(sum)} is uncategorized. Tag them once and the app remembers the payee next time.',
      ),
    );
  }

  const order = {InsightLevel.bad: 0, InsightLevel.warn: 1, InsightLevel.good: 2, InsightLevel.info: 3};
  out.sort((a, b) => order[a.level]!.compareTo(order[b.level]!));
  return out;
}

/// Net spend (expenses minus refunds) in [categoryId] for the [n] months ending with [endMonth], oldest first.
/// Feeds the category sparklines (docs/PLAN.md B1). With [fromFirstData], the months before the first one with
/// spending in the category are dropped, so a new category does not draw as flat-then-jump.
List<double> categoryTrend(
  Iterable<Txn> txns,
  String categoryId,
  Month endMonth, {
  int n = 6,
  bool fromFirstData = false,
}) {
  final months = <Month>[];
  var m = endMonth;
  for (var i = 0; i < n; i++) {
    months.insert(0, m);
    m = m.prev;
  }
  final out = List<double>.filled(months.length, 0);
  for (final t in txns) {
    if (t.category != categoryId) continue;
    final i = months.indexOf(Month.of(t.date));
    if (i >= 0) out[i] += t.spend;
  }
  if (!fromFirstData) return out;
  final first = out.indexWhere((x) => x != 0);
  return first < 0 ? <double>[] : out.sublist(first);
}

/// Change in spending of [cur] against [prev], comparing like for like: when [today] falls in [cur],
/// only days 1..today are counted in both months (capped at the length of [prev]). Otherwise whole months
/// are compared. Returns a fraction (0.12 = 12% more), or null when [prev] has no spend in that window.
double? monthToDateDelta(MonthSummary cur, MonthSummary prev, DateTime today) {
  final mtd = cur.month.contains(today);
  double upTo(MonthSummary s, int d) => s.daily.take(math.min(d, s.daily.length)).fold(0.0, (a, x) => a + x);
  final c = upTo(cur, mtd ? today.day : cur.month.days);
  final p = upTo(prev, mtd ? today.day : prev.month.days);
  if (p <= 0) return null;
  return (c - p) / p;
}

/// The latest statement balance of one bank account.
class AccountBalance {
  final String account;
  final double balance;
  final DateTime asOf;
  const AccountBalance(this.account, this.balance, this.asOf);
}

/// For every bank account (not UPI-app or manual entries), the balance after its most recent statement row.
/// On the latest day that is the row with the largest statement position ([Txn.seq]). Data saved before
/// 2026-11-06 has no positions: then the running balance decides (the row whose balance is not the starting
/// balance of another row that day), and among several such rows the one latest in [txns] order. Sorted by
/// account name.
List<AccountBalance> latestBalances(Iterable<Txn> txns) {
  final byAccount = <String, List<Txn>>{};
  for (final t in txns) {
    if (t.source == TxnSource.bank && t.balance != null) byAccount.putIfAbsent(t.account, () => []).add(t);
  }
  final out = <AccountBalance>[];
  for (final e in byAccount.entries) {
    DateTime day(Txn t) => DateTime(t.date.year, t.date.month, t.date.day);
    final last = e.value.map(day).reduce((a, b) => a.isAfter(b) ? a : b);
    final sameDay = e.value.where((t) => day(t) == last).toList();
    // balance before a row: undo its amount
    double before(Txn t) => t.balance! + (t.isDebit ? t.amount : -t.amount);
    final closing = sameDay
        .where((t) => !sameDay.any((o) => !identical(o, t) && (before(o) - t.balance!).abs() < 0.005))
        .toList();
    final Txn pick;
    if (sameDay.every((t) => t.seq != null)) {
      pick = sameDay.reduce((a, b) => (b.seq ?? 0) > (a.seq ?? 0) ? b : a);
    } else {
      pick = closing.lastOrNull ?? sameDay.last;
    }
    out.add(AccountBalance(e.key, pick.balance!, last));
  }
  return out..sort((a, b) => a.account.compareTo(b.account));
}
