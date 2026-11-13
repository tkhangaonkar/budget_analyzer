// State machine audit 2026-11-13 (docs/wiki/state-machine-audit-2026-11-13.md): the account filter, the load
// outcome and saving, what a payment has pinned, deleteCategory on a failed save, two-sided statement rows.
import 'dart:convert';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/logic/analytics.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

Future<(AppState, File)> _fresh() async {
  final dir = Directory.systemTemp.createTempSync('sm');
  final f = File('${dir.path}/budget_data.json');
  final s = AppState();
  await s.load(file: f);
  return (s, f);
}

final _day = DateTime(2026, 10, 5);

ParseResult _bank(List<ParsedRow> rows) => ParseResult(rows, bankName: 'SBI', accountHint: '6789');

/// Makes the next writes fail: a directory where the temporary file goes.
Directory _blockWrites(File f) => Directory('${f.path}.tmp')..createSync();

void main() {
  group('account filter is always one of the accounts (item 1)', () {
    Future<AppState> withCash() async {
      final (s, _) = await _fresh();
      await s.importParsed(_bank([ParsedRow(_day, 'WDL TFR UPI/DR/1/SHOP/YESB/shop@ybl/groc', 250, 0, 1000)]));
      await s.addManual(date: _day, amount: 40, isDebit: true, payee: 'Tea');
      s.selectAccount('Cash');
      expect(s.selectedAccount, 'Cash');
      expect(s.visibleTxns, hasLength(1));
      return s;
    }

    test('deleting the only Cash payment goes back to all accounts', () async {
      final s = await withCash();
      await s.deleteTxn(s.txns.firstWhere((t) => t.account == 'Cash'));
      expect(s.selectedAccount, isNull);
      expect(s.visibleTxns, hasLength(1));
      // A later Cash payment does not bring the old selection back.
      await s.addManual(date: _day, amount: 10, isDebit: true, payee: 'Tea');
      expect(s.selectedAccount, isNull);
    });

    test('clearAll, restoreBackup and deleteAccount drop the selection', () async {
      final s = await withCash();
      await s.clearAll();
      expect(s.selectedAccount, isNull);

      final s2 = await withCash();
      await s2.restoreBackup(jsonEncode({'v': 1, 'txns': <Object>[]}));
      expect(s2.selectedAccount, isNull);

      final s3 = await withCash();
      await s3.deleteAccount('Cash');
      expect(s3.selectedAccount, isNull);
      expect(s3.visibleTxns, hasLength(1));
    });

    test('moving the only Cash payment to another account drops the selection', () async {
      final s = await withCash();
      final t = s.txns.firstWhere((t) => t.account == 'Cash');
      await s.updateTxn(
        t,
        date: t.date,
        amount: t.amount,
        isDebit: true,
        payee: t.payee,
        category: t.category,
        kind: t.kind,
        account: 'Wallet',
      );
      expect(s.selectedAccount, isNull);
      expect(s.visibleTxns, hasLength(2));
    });

    test('an app row merged into a bank row takes its account away', () async {
      final (s, _) = await _fresh();
      await s.importParsed(
        ParseResult(
          [ParsedRow(_day, 'Paid to Sharma', 250, 0, null, payee: 'Sharma General Store', upiId: 'sharmagen@ybl')],
          bankName: 'POP UPI',
          kind: SourceKind.upiApp,
        ),
      );
      s.selectAccount('POP UPI');
      expect(s.selectedAccount, 'POP UPI');
      await s.importParsed(
        _bank([ParsedRow(_day, 'WDL TFR UPI/DR/111/SHARMA GENERAL STORE/YESB/sharmagen/UPI', 250, 0, 900)]),
      );
      expect(s.txns, hasLength(1));
      expect(s.selectedAccount, isNull);
      expect(s.visibleTxns, hasLength(1));
    });

    test('selecting an account with no payments selects all', () async {
      final s = await withCash();
      s.selectAccount('HDFC');
      expect(s.selectedAccount, isNull);
    });
  });

  test('visibleTxns reads the selected account once: 5000 payments, 50 calls stay fast', () {
    final s = AppState();
    for (var i = 0; i < 5000; i++) {
      s.txns.add(
        Txn(
          id: '$i',
          date: _day,
          amount: 1,
          isDebit: true,
          balance: null,
          narration: '',
          payee: 'P',
          payeeKey: 'p',
          upiId: null,
          note: null,
          account: i == 4999 ? 'Cash' : 'SBI',
          category: 'other',
          kind: TxnKind.expense,
        ),
      );
    }
    s.selectAccount('Cash');
    final sw = Stopwatch()..start();
    for (var i = 0; i < 50; i++) {
      expect(s.visibleTxns, hasLength(1));
    }
    expect(sw.elapsedMilliseconds, lessThan(500));
  });

  group('load outcome and saving (item 2)', () {
    test('a bad file that cannot be moved aside: read-only, nothing written, restore and import say so', () async {
      final dir = Directory.systemTemp.createTempSync('sm');
      final f = File('${dir.path}/budget_data.json')..writeAsStringSync('{"v":1,"txns":[{"id"');
      final s = AppState()..renameFile = (f, _) async => throw const FileSystemException('read-only folder');
      await s.load(file: f);
      expect(s.loadOutcome, LoadOutcome.readOnly);
      expect(s.notSavingReason, contains('left as it is'));
      expect(s.showLoadNotice, isFalse); // the read-only banner is the one that shows, and it cannot be dismissed
      s.dismissLoadNotice();
      expect(s.notSavingReason, isNotNull);
      expect(s.showWelcome, isFalse);

      await s.addManual(date: _day, amount: 10, isDebit: true, payee: 'Tea'); // does not throw
      expect(f.readAsStringSync(), '{"v":1,"txns":[{"id"');
      await expectLater(s.restoreBackup(jsonEncode({'v': 1, 'txns': <Object>[]})), throwsA(isA<SaveFailure>()));
      final sum = await s.importParsed(_bank([ParsedRow(_day, 'WDL TFR UPI/DR/1/SHOP/YESB/shop@ybl/groc', 5, 0, 1)]));
      expect(sum.warnings.last, contains('could not be saved'));
      expect(f.readAsStringSync(), '{"v":1,"txns":[{"id"');
      expect(dir.listSync(), hasLength(1));
    });

    test('a bad .bak that cannot be moved aside is read-only too, not "started empty"', () async {
      final dir = Directory.systemTemp.createTempSync('sm');
      final f = File('${dir.path}/budget_data.json');
      File('${f.path}.bak').writeAsStringSync('nope');
      final s = AppState()..renameFile = (f, _) async => throw const FileSystemException('read-only folder');
      await s.load(file: f);
      expect(s.loadOutcome, LoadOutcome.readOnly);
      await s.setBudget('food', 10);
      expect(f.existsSync(), isFalse);
    });

    test('the outer failure (no data folder) does what it says: nothing is saved', () async {
      final s = AppState();
      await s.load();
      expect(s.loadOutcome, LoadOutcome.readOnly);
      expect(s.notSavingReason, contains('could not be opened'));
      await expectLater(s.restoreBackup(jsonEncode({'v': 1, 'txns': <Object>[]})), throwsA(isA<SaveFailure>()));
    });

    test('dismissing the started-empty notice keeps the outcome; the welcome screen does not come back', () async {
      final dir = Directory.systemTemp.createTempSync('sm');
      final f = File('${dir.path}/budget_data.json')..writeAsStringSync('not json');
      final s = AppState();
      await s.load(file: f);
      expect(s.loadOutcome, LoadOutcome.startedEmpty);
      expect(s.showLoadNotice, isTrue);
      expect(s.showWelcome, isFalse);
      s.dismissLoadNotice();
      expect(s.showLoadNotice, isFalse);
      expect(s.loadOutcome, LoadOutcome.startedEmpty);
      expect(s.showWelcome, isFalse);
      expect(s.onboarded, isTrue);
    });

    test('a failed write is kept in saveError and cleared by the next good one', () async {
      final (s, f) = await _fresh();
      final block = _blockWrites(f);
      await s.setBudget('food', 100); // does not throw
      expect(s.saveError, isNotNull);
      block.deleteSync();
      await s.setBudget('food', 200);
      expect(s.saveError, isNull);
      expect(jsonDecode(f.readAsStringSync()), containsPair('budgets', {'food': 200.0}));
    });

    test('a failed write during restore is reported as not saved, not as an invalid backup', () async {
      final (s, f) = await _fresh();
      _blockWrites(f);
      await expectLater(
        s.restoreBackup(jsonEncode({'v': 1, 'txns': <Object>[]})),
        throwsA(isA<SaveFailure>().having((e) => '$e', 'message', contains('could not be saved'))),
      );
    });
  });

  group('what a payment has pinned (item 3)', () {
    test('a manual own transfer stays a transfer when the rules run again', () async {
      final (s, _) = await _fresh();
      final t = await s.addManual(
        date: _day,
        amount: 2000,
        isDebit: true,
        payee: 'My HDFC',
        note: 'groc',
        kind: TxnKind.transfer,
      );
      expect(t.pin, TxnPin.kind);
      await s.setTag('groc', 'shopping'); // re-runs the categorizer on every payment
      expect(t.kind, TxnKind.transfer);
      expect(t.category, 'shopping'); // the category still follows the rules
    });

    test('updateTxn keeps seenIn with the account and compares the trimmed payee', () async {
      final (s, _) = await _fresh();
      final t = await s.addManual(date: _day, amount: 40, isDebit: true, payee: 'Tea');
      await s.updateTxn(
        t,
        date: t.date,
        amount: 40,
        isDebit: true,
        payee: '  Tea ',
        note: '  ',
        category: t.category,
        kind: t.kind,
        account: 'Wallet',
      );
      expect(t.edited, isFalse);
      expect(t.account, 'Wallet');
      expect(t.seenIn, ['Wallet']);
    });

    test('direction and kind always fit, whichever way they are set', () {
      for (final debit in [true, false]) {
        for (final k in TxnKind.values) {
          final t = Txn(
            id: 'x',
            date: _day,
            amount: 1,
            isDebit: debit,
            balance: null,
            narration: '',
            payee: 'P',
            payeeKey: 'p',
            upiId: null,
            note: null,
            account: 'Cash',
            category: 'other',
            kind: k,
          );
          expect(kindFits(t.isDebit, t.kind), isTrue, reason: '$debit $k');
          t.isDebit = !debit;
          expect(kindFits(t.isDebit, t.kind), isTrue, reason: 'flipped $debit $k');
          for (final k2 in TxnKind.values) {
            t.kind = k2;
            expect(kindFits(t.isDebit, t.kind), isTrue, reason: 'set $k2');
          }
        }
      }
      expect(fitKind(true, TxnKind.refund), TxnKind.expense);
      expect(fitKind(false, TxnKind.expense), TxnKind.income);
      expect(fitKind(false, TxnKind.refund), TxnKind.refund);
      expect(fitKind(true, TxnKind.transfer), TxnKind.transfer);
    });

    test('setKind pins only the kind; Auto-categorize clears it', () async {
      final (s, _) = await _fresh();
      final t = await s.addManual(date: _day, amount: 40, isDebit: true, payee: 'Tea');
      expect(t.pin, TxnPin.none);
      await s.setKind(t, TxnKind.refund); // not a debit kind
      expect(t.kind, TxnKind.expense);
      await s.setKind(t, TxnKind.transfer);
      expect(t.pin, TxnPin.kind);
      await s.setCategory(t, 'food');
      expect(t.pin, TxnPin.categoryAndKind);
      await s.resetTxn(t);
      expect(t.pin, TxnPin.none);
      expect(t.kind, TxnKind.expense);
    });

    test('pin round-trips; v1.0.6 "manual" reads as both pinned and is still written for old builds', () {
      Map<String, dynamic> j(Map<String, Object?> extra) => {
        'id': 'a',
        'date': '2026-10-01T00:00:00.000',
        'amount': 1,
        'debit': true,
        'narr': '',
        'payee': 'P',
        'pk': 'p',
        'acct': 'Cash',
        'cat': 'food',
        'kind': 'transfer',
        ...extra,
      };
      expect(Txn.fromJson(j({'manual': true})).pin, TxnPin.categoryAndKind);
      expect(Txn.fromJson(j({'manual': false})).pin, TxnPin.none);
      expect(Txn.fromJson(j({})).pin, TxnPin.none);
      expect(Txn.fromJson(j({'pin': 'kind', 'manual': true})).pin, TxnPin.kind);
      expect(Txn.fromJson(j({'pin': 'sideways', 'manual': true})).pin, TxnPin.categoryAndKind);
      for (final p in TxnPin.values) {
        final out = (Txn.fromJson(j({'pin': p.name}))).toJson();
        expect(Txn.fromJson(out).pin, p);
        expect(out['manual'], p != TxnPin.none);
      }
    });

    test('a data file written by v1.0.6 (origin/main c994a8d) loads, restores and keeps every value', () async {
      final v106 = File('test/fixtures/v106_data.json').readAsStringSync();
      final dir = Directory.systemTemp.createTempSync('sm');
      final f = File('${dir.path}/budget_data.json')..writeAsStringSync(v106);
      final s = AppState();
      await s.load(file: f);
      expect(s.loadOutcome, LoadOutcome.ok);
      expect(s.txns, hasLength(5));
      final own = s.txns.firstWhere((t) => t.amount == 2000);
      expect((own.kind, own.pin), (TxnKind.transfer, TxnPin.categoryAndKind));
      expect(s.txns.firstWhere((t) => t.payee == 'Tea stall').pin, TxnPin.none);

      final (s2, _) = await _fresh();
      await s2.restoreBackup(v106);
      expect(jsonEncode(s2.toJson()), jsonEncode(s.toJson()));

      // Every key v1.0.6 wrote comes back with the same value; v1.0.7 only adds `pin`.
      final before = jsonDecode(v106) as Map<String, dynamic>;
      final after = jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>;
      expect({...after}..remove('txns'), {...before}..remove('txns'));
      for (final (i, t) in (before['txns'] as List).indexed) {
        final a = Map<String, dynamic>.of((after['txns'] as List)[i] as Map<String, dynamic>)..remove('pin');
        expect(a, t);
      }
    });

    test('a v1.0.6 hand-typed own transfer (manual:false) stays a transfer after a tag change', () async {
      final dir = Directory.systemTemp.createTempSync('sm');
      final f = File('${dir.path}/budget_data.json')
        ..writeAsStringSync(
          jsonEncode({
            'v': 1,
            'txns': [
              {
                'id': 'manual|1',
                'date': '2026-10-06T00:00:00.000',
                'amount': 2000.0,
                'debit': true,
                'bal': null,
                'narr': 'My HDFC · groc',
                'payee': 'My HDFC',
                'pk': 'name:my hdfc',
                'upi': null,
                'note': 'groc',
                'acct': 'Cash',
                'cat': 'groceries',
                'kind': 'transfer',
                'manual': false, // the v1.0.6 bug: an explicit kind did not set manual
                'src': 'manual',
                'edited': false,
                'seq': null,
                'aliases': <String>[],
                'seen': ['Cash'],
              },
            ],
          }),
        );
      final s = AppState();
      await s.load(file: f);
      final t = s.txns.single;
      expect(t.pin, TxnPin.kind);
      await s.setTag('groc', 'shopping');
      expect(t.kind, TxnKind.transfer);
      expect(s.summary(Month.of(t.date)).spent, 0);
    });

    test('foreign files are still rejected', () async {
      final (s, _) = await _fresh();
      for (final bad in ['{}', '[1]', '{"txns":[]}', 'hello']) {
        await expectLater(s.restoreBackup(bad), throwsFormatException);
      }
    });
  });

  group('deleteCategory when the save fails (item 6)', () {
    test('nothing changes in memory, the error comes through, and a retry works', () async {
      final (s, f) = await _fresh();
      final pets = await s.addCategory('Pets', 0xFF945ECF, 'pets');
      final t = await s.addManual(date: _day, amount: 300, isDebit: true, payee: 'Vet', category: pets.id);
      await s.setBudget(pets.id, 1500);
      await s.setTag('vet', pets.id);
      final block = _blockWrites(f);
      await expectLater(s.deleteCategory(pets.id), throwsA(isA<SaveFailure>()));
      expect(s.isCustomCategory(pets.id), isTrue);
      expect(t.category, pets.id);
      expect(s.budgets[pets.id], 1500);
      expect(s.userTags['vet'], pets.id);
      block.deleteSync();
      expect(await s.deleteCategory(pets.id), 1);
      expect(t.category, 'other');
      expect(s.isCustomCategory(pets.id), isFalse);
    });
  });

  group('import (parser item)', () {
    test('a row with both a debit and a credit keeps both sides and says so', () async {
      final (s, _) = await _fresh();
      final sum = await s.importParsed(_bank([ParsedRow(_day, 'REV UPI/111/SHOP/YESB/shop@ybl', 250, 250, 1000)]));
      expect(sum.added, 2);
      expect(s.txns.map((t) => (t.isDebit, t.amount)).toSet(), {(true, 250.0), (false, 250.0)});
      expect(sum.warnings.single, contains('both a debit and a credit'));
      // importing the same statement again finds both as duplicates
      expect(
        (await s.importParsed(_bank([ParsedRow(_day, 'REV UPI/111/SHOP/YESB/shop@ybl', 250, 250, 1000)]))).duplicates,
        2,
      );
    });

    test('only an import that adds payments finishes the welcome', () async {
      final (s, _) = await _fresh();
      expect(s.showWelcome, isTrue);
      await s.importParsed(_bank(const []));
      expect(s.onboarded, isFalse);
      await s.importParsed(_bank([ParsedRow(_day, 'WDL TFR UPI/DR/1/SHOP/YESB/shop@ybl/groc', 5, 0, 1)]));
      expect(s.onboarded, isTrue);
    });
  });
}
