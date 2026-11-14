// "Missing money": the balance in an SBI alert SMS against the balance the app expects
// (docs/wiki/capture-without-pdf.md, feature 3). Pure Dart.
//
// Expected balance = the last trusted balance of the account, plus and minus the payments the app has recorded
// since. The last trusted balance is the newer of (a) the account's latest statement balance and (b) the
// balance of the previous SMS we judged. Each SMS becomes the next anchor, so gaps never overlap: one missing
// payment gives one flag, however many SMS follow.
import '../models/models.dart';
import 'analytics.dart';
import 'sms_parser.dart';

/// A gap of at most this many rupees is rounding, not missing money.
const missingMoneyTolerance = 1.0;

/// A trusted balance older than this is not compared against: too many payments could have happened outside the
/// app. The SMS is then only recorded and becomes the new anchor. Also bounds how stale a first flag can be.
const anchorMaxAge = Duration(days: 3);

/// An SMS whose payment is already in the app: same direction and amount within this many calendar days.
const smsMatchDays = 1;

/// Judged SMS kept for anchors and duplicate checks.
const smsMemoryLimit = 50;

/// Queued messages older than this are dropped when the app next reads them.
const smsQueueMaxAge = Duration(days: 7);

enum SmsFlagState { open, added, dismissed }

enum SmsFlagEvent { added, dismissed }

extension SmsFlagStateNext on SmsFlagState {
  /// The one transition. Only an open flag changes; "added" and "dismissed" are final.
  SmsFlagState next(SmsFlagEvent e) => switch ((this, e)) {
    (SmsFlagState.open, SmsFlagEvent.added) => SmsFlagState.added,
    (SmsFlagState.open, SmsFlagEvent.dismissed) => SmsFlagState.dismissed,
    _ => this,
  };
}

/// What the owner is told about one SMS.
class SmsFlag {
  /// SMS balance minus expected balance, in rupees. Negative: money left that the app does not know of.
  final double gap;

  /// The gap is the SMS's own amount (within [missingMoneyTolerance]): this one payment is the missing one.
  final bool equalsSmsAmount;
  final SmsFlagState state;
  const SmsFlag({required this.gap, required this.equalsSmsAmount, this.state = SmsFlagState.open});

  SmsFlag withState(SmsFlagState s) => SmsFlag(gap: gap, equalsSmsAmount: equalsSmsAmount, state: s);

  /// The missing payment is money out.
  bool get missingIsDebit => gap < 0;
  double get missingAmount => gap.abs();

  Map<String, dynamic> toJson() => {'gap': gap, 'eq': equalsSmsAmount, 'state': state.name};

  static SmsFlag? fromJson(Object? j) {
    if (j is! Map) return null;
    final gap = j['gap'];
    if (gap is! num || !gap.isFinite) return null;
    final state = SmsFlagState.values.asNameMap()[j['state']] ?? SmsFlagState.dismissed;
    return SmsFlag(gap: gap.toDouble(), equalsSmsAmount: j['eq'] == true, state: state);
  }
}

/// One judged SMS: only parsed fields, never the text. Saved in the data file (not in backups).
class SmsRecord {
  /// Direction, amount, balance and reference joined: the same alert delivered twice has the same key.
  final String key;
  final DateTime at;
  final bool isDebit;
  final double amount;
  final double balance;

  /// The app's account label ("SBI ••1234"), or null when the SMS could not be tied to one account.
  final String? account;

  /// The payment the app already had for this SMS, when it did (so a later SMS does not claim it again).
  final String? matchedTxnId;
  final SmsFlag? flag;
  const SmsRecord({
    required this.key,
    required this.at,
    required this.isDebit,
    required this.amount,
    required this.balance,
    this.account,
    this.matchedTxnId,
    this.flag,
  });

  SmsRecord withFlag(SmsFlag? f) => SmsRecord(
    key: key,
    at: at,
    isDebit: isDebit,
    amount: amount,
    balance: balance,
    account: account,
    matchedTxnId: matchedTxnId,
    flag: f,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'at': at.toIso8601String(),
    'debit': isDebit,
    'amount': amount,
    'bal': balance,
    'acct': ?account,
    'match': ?matchedTxnId,
    'flag': ?flag?.toJson(),
  };

  /// Null when the entry is malformed; the loader skips it.
  static SmsRecord? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = j['at'] is String ? DateTime.tryParse(j['at'] as String) : null;
    final amount = j['amount'], bal = j['bal'];
    if (j['key'] is! String || at == null || amount is! num || bal is! num) return null;
    if (!amount.isFinite || !bal.isFinite) return null;
    return SmsRecord(
      key: j['key'] as String,
      at: at,
      isDebit: j['debit'] == true,
      amount: amount.toDouble(),
      balance: bal.toDouble(),
      account: j['acct'] is String ? j['acct'] as String : null,
      matchedTxnId: j['match'] is String ? j['match'] as String : null,
      flag: SmsFlag.fromJson(j['flag']),
    );
  }
}

String smsKey(SmsRead sms) =>
    '${sms.isDebit ? 'D' : 'C'}|${sms.amount.toStringAsFixed(2)}|${sms.balance.toStringAsFixed(2)}|${sms.ref ?? ''}';

enum NoAnchorReason {
  /// The SMS names no account and the app does not have exactly one SBI account.
  unknownAccount,

  /// Neither a statement balance nor an earlier SMS for this account.
  nothingToCompare,

  /// The newest trusted balance is older than [anchorMaxAge].
  tooOld,
}

/// What [judgeSms] decided.
sealed class SmsVerdict {
  const SmsVerdict();
}

/// The same alert was already judged. Nothing changes.
class SmsDuplicate extends SmsVerdict {
  const SmsDuplicate();
}

/// Older than the balance already trusted (a late or out-of-order SMS): not stored, never flagged, never an
/// anchor.
class SmsStale extends SmsVerdict {
  const SmsStale();
}

/// Recorded as the new anchor; nothing to compare against.
class SmsNoAnchor extends SmsVerdict {
  final NoAnchorReason reason;
  final SmsRecord record;
  const SmsNoAnchor(this.reason, this.record);
}

/// The balance matches what the app expects.
class SmsConsistent extends SmsVerdict {
  final double gap;
  final SmsRecord record;
  const SmsConsistent(this.gap, this.record);
}

/// The balance is off by more than [missingMoneyTolerance]; [record] carries the open [SmsFlag].
class SmsMissing extends SmsVerdict {
  final SmsRecord record;
  const SmsMissing(this.record);
  SmsFlag get flag => record.flag!;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// The app account an SMS belongs to: the bank account whose label ends with the SMS's last 4 digits, or when
/// the SMS names none, the only SBI bank account. Null when that is not clear.
String? resolveSmsAccount(String? tail, Iterable<Txn> txns) {
  final labels = {
    for (final t in txns)
      if (t.source == TxnSource.bank && t.account.toLowerCase().contains('sbi')) t.account,
  };
  if (tail != null) {
    final hit = labels.where((l) => l.contains('••') && l.endsWith(tail)).toList();
    return hit.length == 1 ? hit.first : null;
  }
  return labels.length == 1 ? labels.first : null;
}

double _signed(Txn t) => t.isDebit ? -t.amount : t.amount;

/// The payment the app already has for [sms]: same direction, same amount, within [smsMatchDays] calendar days,
/// not claimed by an earlier SMS, and dated on or after [notBefore] (a payment dated before the trusted balance
/// is already inside that balance, so it cannot be this SMS's). The closest day wins.
Txn? findRecordedPayment(
  SmsRead sms,
  DateTime at,
  Iterable<Txn> txns,
  Set<String> claimed, {
  required DateTime notBefore,
}) {
  Txn? best;
  var bestDays = 1 << 30;
  for (final t in txns) {
    if (t.isDebit != sms.isDebit || (t.amount - sms.amount).abs() > 0.009) continue;
    if (claimed.contains(t.id) || t.aliases.any(claimed.contains)) continue;
    if (_day(t.date).isBefore(_day(notBefore))) continue;
    final days = _day(t.date).difference(_day(at)).inDays.abs();
    if (days > smsMatchDays || days >= bestDays) continue;
    best = t;
    bestDays = days;
  }
  return best;
}

/// Decides what one parsed SMS means. [history] is every judged SMS so far (any order). Pure: the caller
/// applies the result.
SmsVerdict judgeSms({
  required SmsRead sms,
  required DateTime at,
  required Iterable<Txn> txns,
  required Iterable<SmsRecord> history,
}) {
  final key = smsKey(sms);
  if (history.any((r) => r.key == key)) return const SmsDuplicate();

  final account = resolveSmsAccount(sms.accountTail, txns);
  SmsRecord record({String? matched, SmsFlag? flag}) => SmsRecord(
    key: key,
    at: at,
    isDebit: sms.isDebit,
    amount: sms.amount,
    balance: sms.balance,
    account: account,
    matchedTxnId: matched,
    flag: flag,
  );
  if (account == null) return SmsNoAnchor(NoAnchorReason.unknownAccount, record());

  // The newest trusted balance of this account.
  final prior = history.where((r) => r.account == account).toList()..sort((a, b) => a.at.compareTo(b.at));
  final lastSms = prior.lastOrNull;
  final statement = latestBalances(txns.where((t) => t.account == account)).firstOrNull;
  // A statement covers its whole last day, so it counts as trusted from the start of the next day.
  final statementEnd = statement == null ? null : _day(statement.asOf).add(const Duration(days: 1));
  final useSms = lastSms != null && (statementEnd == null || !lastSms.at.isBefore(statementEnd));
  final anchorAt = useSms ? lastSms.at : statementEnd;
  final anchorBalance = useSms ? lastSms.balance : statement?.balance;
  if (anchorAt == null || anchorBalance == null) return SmsNoAnchor(NoAnchorReason.nothingToCompare, record());
  if (at.isBefore(anchorAt)) return const SmsStale();
  if (at.difference(anchorAt) > anchorMaxAge) return SmsNoAnchor(NoAnchorReason.tooOld, record());

  // Payments of the account dated after the anchor's day. Same-day payments are taken to be in the anchor
  // already; the SMS's own payment, when the app has it, always counts. A statement covers its whole day, so
  // only later payments can be the SMS's; after an SMS anchor, same-day payments not claimed by an earlier SMS can.
  final anchorDay = useSms ? _day(lastSms.at) : _day(statement!.asOf);
  final claimed = {for (final r in prior) ?r.matchedTxnId};
  final matched = findRecordedPayment(
    sms,
    at,
    txns,
    claimed,
    notBefore: useSms ? anchorDay : anchorDay.add(const Duration(days: 1)),
  );
  var expected = anchorBalance;
  for (final t in txns) {
    if (identical(t, matched) || t.account != account) continue;
    if (_day(t.date).isAfter(anchorDay)) expected += _signed(t);
  }
  if (matched != null) expected += _signed(matched);

  final gap = sms.balance - expected;
  if (gap.abs() <= missingMoneyTolerance) return SmsConsistent(gap, record(matched: matched?.id));
  final signedSms = sms.isDebit ? -sms.amount : sms.amount;
  final flag = SmsFlag(gap: gap, equalsSmsAmount: (gap - signedSms).abs() <= missingMoneyTolerance);
  return SmsMissing(record(matched: matched?.id, flag: flag));
}

/// Rupees as the owner reads them: "1,23,456" with Indian grouping, paise only when present.
String rupees(double v) {
  final neg = v < 0;
  final fixed = v.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final whole = parts[0];
  String grouped;
  if (whole.length <= 3) {
    grouped = whole;
  } else {
    final head = whole.substring(0, whole.length - 3);
    final tail = whole.substring(whole.length - 3);
    final pairs = <String>[];
    for (var i = head.length; i > 0; i -= 2) {
      pairs.insert(0, head.substring(i - 2 < 0 ? 0 : i - 2, i));
    }
    grouped = '${pairs.join(',')},$tail';
  }
  final paise = parts[1] == '00' ? '' : '.${parts[1]}';
  return '${neg ? '-' : ''}$grouped$paise';
}

/// The notification and card wording for a flag.
String flagTitle(SmsFlag f) => f.missingIsDebit
    ? 'Possible missing payment of Rs ${rupees(f.missingAmount)}'
    : 'Possible missing deposit of Rs ${rupees(f.missingAmount)}';

String flagDetail(SmsRecord r) {
  final f = r.flag!;
  final why = f.equalsSmsAmount
      ? 'The SMS balance is Rs ${rupees(r.balance)}, which is exactly this payment away from what the app expects.'
      : 'The SMS balance is Rs ${rupees(r.balance)}, Rs ${rupees(f.missingAmount)} '
            '${f.gap < 0 ? 'lower' : 'higher'} than the app expects; '
            'the SMS itself was for Rs ${rupees(r.amount)}.';
  return '$why Tap to add it.';
}

/// What the More screen shows: the switch, and whether Android has granted the SMS permission.
enum SmsPhase { off, needsPermission, active }

SmsPhase smsPhase({required bool enabled, required bool permissionGranted}) => switch ((enabled, permissionGranted)) {
  (false, _) => SmsPhase.off,
  (true, false) => SmsPhase.needsPermission,
  (true, true) => SmsPhase.active,
};
