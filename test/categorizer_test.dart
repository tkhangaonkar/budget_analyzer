// Categorizer and merge (docs/PLAN.md WP3: A1 items 3, 7, 8, 15, 17).
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/logic/categorizer.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/narration.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

final _c = Categorizer(tags: defaultTags, payeeRules: {});

(String, TxnKind) _classify(String payee, {String? note, String narration = '', bool isDebit = true}) => _c.classify(
  info: NarrationInfo(payee: payee, note: note),
  narration: narration.isEmpty ? payee : narration,
  isDebit: isDebit,
);

void main() {
  group('merchant keywords match whole words (item 8)', () {
    for (final (text, want) in <(String, String?)>[
      ('Ravi Kumar', null), // was bills via "vi "
      ('Public Store', null), // was invest via "lic"
      ('Steam', null), // was food via "tea"
      ('Team Sports', null),
      ('Pvr Cinemas', 'entertainment'),
      ('Vi Prepaid', 'bills'),
      ('LIC of India', 'invest'),
      ('Tea Stall', 'food'),
      ('Taj Cafe', 'food'),
      ('Swiggy swiggy@icici', 'food'),
      ('Paytm paytm-swiggyinstamart@paytm', 'food'),
      ('Netflix netflix@hd', 'entertainment'),
      ('Kfc kfc.india@hdfc', 'food'),
      // brands that sit inside joined VPAs and names
      ('Recharge myjio@sbi', 'bills'),
      ('Trip uberindia@axis', 'transport'),
      ('Chaipoint', 'food'),
      ('PVRINOX', 'entertainment'),
      ('Movies inoxleisure@icici', 'entertainment'),
      ('Ride olamoney@ybl', 'transport'),
      // ...without bringing back substring false positives
      ('Chaitanya Rao', null),
      ('Rajiv Mehta', null),
      ('Steam steamgames@ybl', null),
      ('Tubers Farm', null),
      ('Kolar Traders', null),
      ('Olakkal Stores', null),
      ('Olafsson', null),
      ('Cab olacabs@icici', 'transport'),
      ('olamoney', 'transport'),
    ]) {
      test('"$text" -> $want', () => expect(_c.categoryForMerchant(text), want));
    }
  });

  group('bank charges keywords (item 7)', () {
    for (final (payee, narration, want) in <(String, String, String)>[
      ('Airtel Recharge', 'UPI/DR/1/AIRTEL RECHARGE/YESB/airtel@ybl/UPI', 'bills'),
      ('Cafe Coffee Day', 'UPI/DR/1/CAFE COFFEE DAY/HDFC/ccd@hdfc/UPI', 'food'),
      ('Bank', 'SMS ALERT CHARGES JUN', 'charges'),
      ('Bank', 'DEBIT CARD ANNUAL FEE', 'charges'),
      ('Bank', 'DEBIT CARD AMC CHRG INCL GST', 'charges'),
      ('Bank', 'SERVICECHARGE', 'charges'),
    ]) {
      test('"$narration" -> $want', () => expect(_classify(payee, narration: narration).$1, want));
    }
  });

  group('note prefix fallback (item 15)', () {
    for (final (note, want) in <(String, String?)>[
      ('pet food', null), // was fuel via "pet"
      ('sales', null), // was salary via "sal"
      ('pet', 'fuel'),
      ('grocery', 'groceries'),
      ('groc', 'groceries'),
      ('vegetables', 'groceries'),
      ('ration', 'groceries'),
      ('salary oct', 'salary'),
    ]) {
      test('"$note" -> $want', () => expect(_c.categoryForNote(note), want));
    }
    test('a long user tag still matches the bank-cut note', () {
      final c = Categorizer(tags: {...defaultTags, 'stationery': 'education'}, payeeRules: {});
      expect(c.categoryForNote('stati'), 'education');
    });
  });

  group('payee rule kind respects direction (item 3)', () {
    const info = NarrationInfo(payee: 'Arjun', upiId: 'arjun@okaxis');
    (String, TxnKind) run(TxnKind? ruleKind, {required bool isDebit}) => Categorizer(
      tags: defaultTags,
      payeeRules: {info.payeeKey: PayeeRule('family', ruleKind)},
    ).classify(info: info, narration: 'UPI/x/Arjun/UTIB/arjun@okaxis/UPI', isDebit: isDebit);

    for (final (ruleKind, isDebit, want) in <(TxnKind?, bool, TxnKind)>[
      (TxnKind.refund, true, TxnKind.expense), // was refund: a debit reduced spending
      (TxnKind.income, true, TxnKind.expense),
      (TxnKind.expense, false, TxnKind.income),
      (TxnKind.refund, false, TxnKind.refund),
      (TxnKind.income, false, TxnKind.income),
      (TxnKind.transfer, true, TxnKind.transfer),
      (TxnKind.transfer, false, TxnKind.transfer),
      (null, true, TxnKind.expense),
      (null, false, TxnKind.income),
    ]) {
      test('rule $ruleKind on ${isDebit ? 'debit' : 'credit'} -> $want', () {
        expect(run(ruleKind, isDebit: isDebit), ('family', want));
      });
    }
  });

  group('merge (item 17)', () {
    Future<AppState> fresh() async {
      final s = AppState();
      await s.load(file: File('${Directory.systemTemp.createTempSync('cat').path}/d.json'));
      return s;
    }

    final day = DateTime(2026, 10, 5);
    ParseResult bank(String narration) =>
        ParseResult([ParsedRow(day, narration, 250, 0, 1000)], bankName: 'SBI', accountHint: '6789');
    ParseResult app(String payee, String upi) => ParseResult(
      [ParsedRow(day, 'Paid to $payee', 250, 0, null, payee: payee, upiId: upi, note: 'coffee')],
      bankName: 'POP UPI',
      kind: SourceKind.upiApp,
    );

    test('same amount and day but different payees sharing "store" stay separate', () async {
      final s = await fresh();
      // SBI cut the VPA to 3 characters, so only the names can tell them apart
      await s.importParsed(bank('WDL TFR UPI/DR/111/SHARMA GENERAL STORE/YESB/q36/UPI'));
      final sum = await s.importParsed(app('Gupta Kirana Store', 'guptakirana@ybl'));
      expect(sum.merged, 0);
      expect(s.txns, hasLength(2));
    });

    test('a distinctive shared name still merges without VPAs', () async {
      final s = await fresh();
      await s.importParsed(bank('WDL TFR UPI/DR/111/SHARMA GENERAL STORE/YESB/q36/UPI'));
      final sum = await s.importParsed(app('Sharma Stores', 'q3@ybl'));
      expect(sum.merged, 1);
    });

    test('the same payment from bank and app still merges', () async {
      final s = await fresh();
      await s.importParsed(bank('WDL TFR UPI/DR/111/SHARMA GENERAL STORE/YESB/sharmagen/UPI'));
      final sum = await s.importParsed(app('Sharma General Store', 'sharmagenstore@ybl'));
      expect(sum.merged, 1);
      expect(s.txns.single.note, 'coffee');
    });
  });
}
