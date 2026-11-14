// "Missing money" judgement (docs/wiki/capture-without-pdf.md, feature 3). All data synthetic.
import 'package:budget_analyzer/logic/missing_money.dart';
import 'package:budget_analyzer/logic/sms_parser.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

const acct = 'SBI ••1234';

Txn _txn(String id, DateTime d, double amount, bool debit, {double? bal, String account = acct, TxnSource? source}) =>
    Txn(
      id: id,
      date: d,
      amount: amount,
      isDebit: debit,
      balance: bal,
      narration: 'x',
      payee: 'x',
      payeeKey: 'x',
      upiId: null,
      note: null,
      account: account,
      category: 'other',
      kind: debit ? TxnKind.expense : TxnKind.income,
      source: source ?? (bal != null ? TxnSource.bank : TxnSource.manual),
    );

SmsRead _sms(bool debit, double amount, double bal, {String? tail = '1234', String? ref}) =>
    SmsRead(isDebit: debit, amount: amount, balance: bal, accountTail: tail, ref: ref);

DateTime d(int day, [int h = 12, int m = 0]) => DateTime(2026, 11, day, h, m);

/// A statement closing on 10 Nov at 10,000.
List<Txn> statement() => [_txn('s1', d(10, 0), 100, true, bal: 10000)];

/// Judges [sms] and appends its record to [history], like AppState.recordSms.
SmsVerdict judge(List<Txn> txns, List<SmsRecord> history, SmsRead sms, DateTime at) {
  final v = judgeSms(sms: sms, at: at, txns: txns, history: history);
  switch (v) {
    case SmsNoAnchor(:final record) || SmsConsistent(:final record) || SmsMissing(:final record):
      history.add(record);
    default:
  }
  return v;
}

void main() {
  group('judgeSms', () {
    test('the payment is not in the app: flagged, and the gap is the SMS amount', () {
      final v = judge(statement(), [], _sms(true, 250, 9750), d(11));
      expect(v, isA<SmsMissing>());
      final f = (v as SmsMissing).flag;
      expect(f.gap, closeTo(-250, 0.001));
      expect(f.equalsSmsAmount, isTrue);
      expect(f.missingIsDebit, isTrue);
      expect(f.state, SmsFlagState.open);
      expect(v.record.account, acct);
    });

    test('the payment is already in the app as a manual entry: no flag', () {
      final t = [...statement(), _txn('m1', d(11, 0), 250, true)];
      final v = judge(t, [], _sms(true, 250, 9750), d(11));
      expect(v, isA<SmsConsistent>());
      expect((v as SmsConsistent).record.matchedTxnId, 'm1');
    });

    test('the payment is in the app as a POP UPI row (another account): no flag', () {
      final t = [...statement(), _txn('p1', d(11, 0), 250, true, account: 'POP UPI', source: TxnSource.app)];
      expect(judge(t, [], _sms(true, 250, 9750), d(11)), isA<SmsConsistent>());
    });

    test('the payment is a day off (statement date vs SMS date) and still matches', () {
      final t = [...statement(), _txn('p1', d(12, 0), 250, true, account: 'POP UPI', source: TxnSource.app)];
      expect(judge(t, [], _sms(true, 250, 9750), d(11)), isA<SmsConsistent>());
    });

    test('the SMS payment is in the app but more money is missing: flagged, gap is not the SMS amount', () {
      final t = [...statement(), _txn('m1', d(11, 0), 100, true)];
      final v = judge(t, [], _sms(true, 100, 9650), d(11));
      expect(v, isA<SmsMissing>());
      final f = (v as SmsMissing).flag;
      expect(f.gap, closeTo(-250, 0.001)); // expected 9900, bank says 9650
      expect(f.equalsSmsAmount, isFalse);
    });

    test('a missing credit is a missing deposit', () {
      final v = judge(statement(), [], _sms(false, 500, 10500), d(11)) as SmsMissing;
      expect(v.flag.gap, closeTo(500, 0.001));
      expect(v.flag.missingIsDebit, isFalse);
      expect(v.flag.equalsSmsAmount, isTrue);
      expect(flagTitle(v.flag), 'Possible missing deposit of Rs 500');
    });

    test('a gap inside the tolerance is rounding, not missing money', () {
      final t = [...statement(), _txn('m1', d(11, 0), 250, true)];
      expect(judge(t, [], _sms(true, 250, 9750 + missingMoneyTolerance), d(11)), isA<SmsConsistent>());
      expect(judge(t, [], _sms(true, 250, 9750 + missingMoneyTolerance + 0.01), d(11, 13)), isA<SmsMissing>());
    });

    test('payments recorded after the statement day count in the expected balance', () {
      final t = [...statement(), _txn('m0', d(11, 0), 40, true), _txn('m1', d(12, 0), 250, true)];
      // 10000 - 40 - 250 = 9710
      expect(judge(t, [], _sms(true, 250, 9710), d(12)), isA<SmsConsistent>());
    });

    test('no statement and no earlier SMS: only recorded, then the next SMS is compared', () {
      final history = <SmsRecord>[];
      final v1 = judge([], history, _sms(true, 100, 5000), d(11));
      expect(v1, isA<SmsNoAnchor>());
      expect((v1 as SmsNoAnchor).reason, NoAnchorReason.unknownAccount); // the app knows no SBI account yet
      expect(history, hasLength(1));
    });

    test('a known account with no statement balance and no history has nothing to compare', () {
      final t = [_txn('m1', d(11, 0), 10, true, account: acct, source: TxnSource.bank)];
      final v = judge(t, [], _sms(true, 100, 5000), d(11));
      expect(v, isA<SmsNoAnchor>());
      expect((v as SmsNoAnchor).reason, NoAnchorReason.nothingToCompare);
    });

    test('the first SMS becomes the anchor: the second one is compared with it', () {
      final t = [_txn('m1', d(9, 0), 10, true, account: acct, source: TxnSource.bank)];
      final history = <SmsRecord>[];
      expect(judge(t, history, _sms(true, 100, 5000), d(11)), isA<SmsNoAnchor>());
      expect(judge(t, history, _sms(true, 30, 4970), d(11, 15)), isA<SmsMissing>());
    });

    test('one missing payment gives one flag: later SMS are compared with the SMS before, not the statement', () {
      final history = <SmsRecord>[];
      final t = statement();
      final first = judge(t, history, _sms(true, 250, 9750), d(11, 9)) as SmsMissing;
      expect(first.flag.gap, closeTo(-250, 0.001));
      // the owner ignores it; the next payment (50) is also missing
      final second = judge(t, history, _sms(true, 50, 9700), d(11, 15)) as SmsMissing;
      expect(second.flag.gap, closeTo(-50, 0.001));
      expect(second.flag.equalsSmsAmount, isTrue);
      // a third one whose payment IS in the app: consistent, however the earlier two ended
      final t2 = [...t, _txn('m3', d(11, 0), 20, true)];
      expect(judge(t2, history, _sms(true, 20, 9680), d(11, 18)), isA<SmsConsistent>());
    });

    test('a duplicate SMS is not judged again', () {
      final history = <SmsRecord>[];
      final t = statement();
      expect(judge(t, history, _sms(true, 250, 9750, ref: '111222333444'), d(11)), isA<SmsMissing>());
      expect(judge(t, history, _sms(true, 250, 9750, ref: '111222333444'), d(11, 12, 1)), isA<SmsDuplicate>());
      expect(history, hasLength(1));
    });

    test('an out-of-order SMS (older than the trusted balance) is stale: never flagged, never an anchor', () {
      final history = <SmsRecord>[];
      final t = statement();
      expect(judge(t, history, _sms(true, 50, 9700, ref: '1'), d(11, 18)), isA<SmsMissing>());
      final late = judge(t, history, _sms(true, 250, 9950, ref: '2'), d(11, 9));
      expect(late, isA<SmsStale>());
      expect(history, hasLength(1));
    });

    test('an SMS the statement already covers (its day or earlier) is stale', () {
      expect(judge(statement(), [], _sms(true, 100, 10000), d(10, 20)), isA<SmsStale>());
    });

    test('a trusted balance older than anchorMaxAge is not compared with', () {
      final v = judge(statement(), [], _sms(true, 250, 9750), d(10).add(anchorMaxAge + const Duration(days: 2)));
      expect(v, isA<SmsNoAnchor>());
      expect((v as SmsNoAnchor).reason, NoAnchorReason.tooOld);
    });

    test('an SMS that names no account when two SBI accounts exist is only recorded', () {
      final t = [...statement(), _txn('o1', d(10, 0), 5, true, bal: 700, account: 'SBI ••9999')];
      final v = judge(t, [], _sms(true, 250, 9750, tail: null), d(11));
      expect(v, isA<SmsNoAnchor>());
      expect((v as SmsNoAnchor).reason, NoAnchorReason.unknownAccount);
    });

    test('an SMS that names no account is tied to the only SBI account', () {
      final v = judge(statement(), [], _sms(true, 250, 9750, tail: null), d(11));
      expect(v, isA<SmsMissing>());
    });

    test('a payment already claimed by an earlier SMS is not claimed twice', () {
      // two identical Rs 100 debits on one day; the app has only one of them
      final t = [...statement(), _txn('m1', d(11, 0), 100, true)];
      final history = <SmsRecord>[];
      expect(judge(t, history, _sms(true, 100, 9900, ref: 'a'), d(11, 9)), isA<SmsConsistent>());
      final second = judge(t, history, _sms(true, 100, 9800, ref: 'b'), d(11, 15));
      expect(second, isA<SmsMissing>());
      expect((second as SmsMissing).flag.equalsSmsAmount, isTrue);
      expect(second.record.matchedTxnId, isNull);
    });

    test('the same-day payment of an earlier SMS is not counted twice', () {
      // SMS 1 (the anchor, 9 am) and SMS 2 (3 pm) are on the same day; the app gets each payment in turn
      final t = [...statement(), _txn('m1', d(11, 0), 100, true)];
      final history = <SmsRecord>[];
      expect(judge(t, history, _sms(true, 100, 9900, ref: 'a'), d(11, 9)), isA<SmsConsistent>());
      t.add(_txn('m2', d(11, 0), 40, true));
      expect(judge(t, history, _sms(true, 40, 9860, ref: 'b'), d(11, 15)), isA<SmsConsistent>());
    });

    test('a payment dated before the statement day is never taken as the SMS payment', () {
      // the statement row s1 (Rs 100 on 10 Nov) is inside the statement balance; an SMS for another Rs 100 on
      // 11 Nov is a new payment
      final v = judge(statement(), [], _sms(true, 100, 9900), d(11));
      expect(v, isA<SmsMissing>());
      expect((v as SmsMissing).flag.equalsSmsAmount, isTrue);
    });
  });

  group('SmsFlagState.next', () {
    test('an open flag becomes added or dismissed', () {
      expect(SmsFlagState.open.next(SmsFlagEvent.added), SmsFlagState.added);
      expect(SmsFlagState.open.next(SmsFlagEvent.dismissed), SmsFlagState.dismissed);
    });
    test('added and dismissed are final', () {
      for (final s in [SmsFlagState.added, SmsFlagState.dismissed]) {
        for (final e in SmsFlagEvent.values) {
          expect(s.next(e), s);
        }
      }
    });
  });

  test('smsPhase from the switch and the permission', () {
    expect(smsPhase(enabled: false, permissionGranted: false), SmsPhase.off);
    expect(smsPhase(enabled: false, permissionGranted: true), SmsPhase.off);
    expect(smsPhase(enabled: true, permissionGranted: false), SmsPhase.needsPermission);
    expect(smsPhase(enabled: true, permissionGranted: true), SmsPhase.active);
  });

  test('rupees uses Indian grouping and shows paise only when present', () {
    expect(rupees(0), '0');
    expect(rupees(250), '250');
    expect(rupees(1500), '1,500');
    expect(rupees(123456.78), '1,23,456.78');
    expect(rupees(12345678), '1,23,45,678');
    expect(rupees(-99.5), '-99.50');
  });

  test('SmsRecord round-trips and a malformed one is skipped', () {
    final r = SmsRecord(
      key: 'D|1.00|2.00|',
      at: d(11),
      isDebit: true,
      amount: 1,
      balance: 2,
      account: acct,
      matchedTxnId: 'm',
      flag: const SmsFlag(gap: -1, equalsSmsAmount: true),
    );
    final back = SmsRecord.fromJson(r.toJson())!;
    expect(back.toJson(), r.toJson());
    expect(SmsRecord.fromJson({'key': 1}), isNull);
    expect(SmsRecord.fromJson('x'), isNull);
    expect(SmsRecord.fromJson({'key': 'k', 'at': 'nope', 'amount': 1, 'bal': 2}), isNull);
  });
}
