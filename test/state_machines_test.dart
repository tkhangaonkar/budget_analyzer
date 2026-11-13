// State machine audit 2026-11-13 (docs/wiki/state-machine-audit-2026-11-13.md).
// Data layer (fix107-a): the account filter, the load outcome and saving, what a payment has pinned,
// deleteCategory on a failed save, two-sided statement rows.
// UI (fix107-b, items #4-#8, #10, #11, #14): each implicit state machine became an explicit type with one
// transition point. One test per fix; each failed before it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/logic/analytics.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:budget_analyzer/ui/categories_screen.dart';
import 'package:budget_analyzer/ui/common.dart';
import 'package:budget_analyzer/ui/data_banners.dart';
import 'package:budget_analyzer/ui/import_flow.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:budget_analyzer/ui/txn_edit_screen.dart';
import 'package:budget_analyzer/ui/voice_screen.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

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

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

Future<AppState> _state(WidgetTester tester, [Future<void> Function(AppState)? setup]) async {
  final s = AppState();
  await tester.runAsync(() async {
    await s.load(file: File('${Directory.systemTemp.createTempSync('sm').path}/d.json'));
    await s.setOnboarded();
    if (setup != null) await setup(s);
  });
  return s;
}

/// Lets real async work (file IO) finish, pumping frames, until [done] or a timeout.
Future<void> _waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

Future<void> _settleIo(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

Iterable<Txn> _manual(AppState s) => s.txns.where((t) => t.source == TxnSource.manual);

Widget _app(AppState s, Widget home) => ChangeNotifierProvider.value(
  value: s,
  child: MaterialApp(theme: buildTheme(Brightness.dark), home: home),
);

/// A speech service whose answers the test gives.
class _FakeSpeech implements SpeechInput {
  int inits = 0, listens = 0, stops = 0;
  Completer<bool>? init;
  void Function(String)? status;
  void Function(String words, bool isFinal)? result;

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String errorMsg) onError,
  }) {
    inits++;
    status = onStatus;
    return (init = Completer<bool>()).future;
  }

  @override
  Future<void> listen({required void Function(String words, bool isFinal) onResult}) async {
    listens++;
    result = onResult;
  }

  @override
  Future<void> stop() async => stops++; // never says "done"

  @override
  Future<void> cancel() async {}
}

class _Clock {
  DateTime t = DateTime(2026, 11, 13, 10);
  DateTime now() => t;
}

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

  // #4
  testWidgets('edit screen: a double tap on Save adds one payment and pops it', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    Object? popped;
    await tester.pumpWidget(
      _app(
        s,
        Builder(
          builder: (c) => TextButton(
            onPressed: () async => popped = await Navigator.push<Object?>(
              c,
              MaterialPageRoute<Object?>(builder: (_) => const TxnEditScreen(amount: 120, payee: 'Tea')),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await tester.pump();
    // While saving the button is disabled.
    expect(tester.widget<GradientButton>(find.byType(GradientButton)).onPressed, isNull);
    await _waitFor(tester, () => find.text('open').evaluate().isNotEmpty);
    await _settleIo(tester);
    expect(_manual(s), hasLength(1));
    expect(popped, same(_manual(s).single));
  });

  // #4 + #5: voice Edit links the payment the edit screen created, not the newest manual id.
  testWidgets('voice: a draft saved through Edit is linked to that payment, and Undo removes it', (tester) async {
    _phone(tester);
    final other = Txn(
      id: 'manual|99999999999999999999',
      date: DateTime(2026, 11, 1),
      amount: 5,
      isDebit: true,
      balance: null,
      narration: 'x',
      payee: 'Older',
      payeeKey: 'older',
      upiId: null,
      note: null,
      account: 'Cash',
      category: 'food',
      kind: TxnKind.expense,
      source: TxnSource.manual,
    );
    final s = await _state(tester, (s) async => s.txns.add(other));
    await tester.pumpWidget(_app(s, VoiceScreen(speech: _FakeSpeech())));
    await tester.enterText(find.byType(TextField), 'tea 20');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(_manual(s), hasLength(2));
    await tester.tap(find.text('Undo'));
    await _settleIo(tester);
    expect(_manual(s).single, same(other));
  });

  // #5
  testWidgets('voice: Discard and Edit are disabled while a draft saves, and Undo stays reachable', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await tester.pumpWidget(_app(s, VoiceScreen(speech: _FakeSpeech())));
    await tester.enterText(find.byType(TextField), 'tea 20');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump(); // the save's file write has not finished
    await tester.tap(find.text('Discard'), warnIfMissed: false);
    await tester.tap(find.text('Edit'), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(TxnEditScreen), findsNothing);
    await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(_manual(s), hasLength(1));
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await _waitFor(tester, () => find.text('Save').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(_manual(s), isEmpty);
    expect(find.text('Save'), findsOneWidget);
  });

  // #6
  testWidgets('voice mic: no double initialise; a stop that never ends falls back to ready', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    final speech = _FakeSpeech();
    await tester.pumpWidget(_app(s, VoiceScreen(speech: speech)));
    await tester.tap(find.byTooltip('Speak'));
    await tester.pump();
    await tester.tap(find.byTooltip('Speak'));
    await tester.pump();
    expect(speech.inits, 1);
    speech.init!.complete(true);
    await tester.pump();
    expect(speech.listens, 1);
    expect(find.text('Listening…'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop listening'));
    await tester.pump();
    expect(speech.stops, 1);
    await tester.tap(find.byTooltip('Stop listening')); // stopping: ignored
    await tester.pump();
    expect(speech.stops, 1);
    await tester.pump(VoiceScreen.stopTimeout + const Duration(milliseconds: 100));
    expect(find.byTooltip('Speak'), findsOneWidget);
    expect(find.text('Listening…'), findsNothing);
  });

  testWidgets('voice mic: leaving the screen while it starts up is safe', (tester) async {
    final s = await _state(tester);
    final speech = _FakeSpeech();
    await tester.pumpWidget(
      _app(
        s,
        Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => VoiceScreen(speech: speech))),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Speak'));
    await tester.pump();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    speech.init!.complete(true);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(speech.listens, 0);
  });

  // Review fix (2026-11-13): Android reports notListening/done before the final words after a Stop.
  for (final finalFirst in [false, true]) {
    testWidgets('voice mic: final words are kept when they arrive ${finalFirst ? 'before' : 'after'} the stop status', (
      tester,
    ) async {
      _phone(tester);
      final s = await _state(tester);
      final speech = _FakeSpeech();
      await tester.pumpWidget(_app(s, VoiceScreen(speech: speech)));
      await tester.tap(find.byTooltip('Speak'));
      await tester.pump();
      speech.init!.complete(true);
      await tester.pump();
      speech.result!('tea', false);
      await tester.pump();
      if (finalFirst) {
        speech.result!('tea 20', true);
        speech.status!('notListening');
      } else {
        await tester.tap(find.byTooltip('Stop listening'));
        await tester.pump();
        speech.status!('notListening');
        speech.status!('done');
        await tester.pump();
        expect(find.byTooltip('Speak'), findsOneWidget);
        speech.result!('tea 20', true);
      }
      await tester.pumpAndSettle();
      expect(find.text('Got it – check and save:'), findsOneWidget);
      expect(find.text('tea 20'), findsOneWidget);
      // A late duplicate final result for the same session adds nothing.
      speech.result!('tea 20', true);
      await tester.pumpAndSettle();
      expect(find.text('Got it – check and save:'), findsOneWidget);
    });
  }

  // Review fix (2026-11-13): Back during a save used to let the save's pop close the screen below.
  testWidgets('edit screen: Back while saving is ignored, and the shell below stays', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(HomeShell)))
        .push(MaterialPageRoute<void>(builder: (_) => const TxnEditScreen(amount: 50, payee: 'Tea')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await _waitFor(tester, () => find.byType(TxnEditScreen).evaluate().isEmpty);
    await _settleIo(tester);
    expect(find.byType(HomeShell), findsOneWidget);
    expect(_manual(s), hasLength(1));
  });

  testWidgets('voice Edit: Back while saving keeps the voice screen and links the payment', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await tester.pumpWidget(_app(s, VoiceScreen(speech: _FakeSpeech())));
    await tester.enterText(find.byType(TextField), 'tea 20');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.byType(VoiceScreen), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(_manual(s), hasLength(1));
  });

  // Review fix (2026-11-13): large text sizes.
  for (final size in const [Size(360, 640), Size(412, 915)]) {
    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets('layout at ${size.width.toInt()}x${size.height.toInt()}, text x$scale: edit screen and voice card', (
        tester,
      ) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final s = await _state(tester);
        await tester.pumpWidget(_app(s, const TxnEditScreen(amount: 1234.5, payee: 'Big Bazaar Hypermarket')));
        await tester.pumpAndSettle();
        for (var i = 0; i < 8; i++) {
          await tester.drag(find.byType(ListView), const Offset(0, -200));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        final list = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
        expect(list.pixels, list.maxScrollExtent, reason: 'every row was laid out');

        await tester.pumpWidget(_app(s, VoiceScreen(speech: _FakeSpeech())));
        await tester.enterText(find.byType(TextField), 'spent 1250 on groceries at DMart and auto 60');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Save').first);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  // #7
  group('app lock', () {
    tearDown(() => TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed));

    Future<void> background(WidgetTester tester, _Clock clock, Duration d) async {
      for (final st in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(st);
        await tester.pump();
      }
      clock.t = clock.t.add(d);
      for (final st in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(st);
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    for (final how in ['the switch', 'a restored backup']) {
      testWidgets('turning it on with $how keeps this session unlocked until 2 min in the background', (tester) async {
        final s = await _state(tester);
        final clock = _Clock();
        var prompts = 0;
        await tester.pumpWidget(
          _app(
            s,
            LockGate(
              authenticate: () async {
                prompts++;
                return false;
              },
              now: clock.now,
              child: const Text('app'),
            ),
          ),
        );
        expect(find.text('app'), findsOneWidget);
        await tester.runAsync(() async {
          if (how == 'the switch') {
            await s.setAppLock(true);
          } else {
            final j = jsonDecode(s.exportBackup()) as Map<String, dynamic>;
            await s.restoreBackup(jsonEncode({...j, 'lock': true}));
          }
        });
        await tester.pump();
        await tester.pump();
        expect(s.appLock, isTrue);
        expect(find.text('app'), findsOneWidget);
        expect(prompts, 0);

        await background(tester, clock, const Duration(minutes: 1));
        expect(find.text('app'), findsOneWidget);
        await background(tester, clock, const Duration(minutes: 3));
        expect(find.text('app'), findsNothing);
        expect(find.text('Budget Analyzer is locked'), findsOneWidget);
        expect(prompts, 1);
      });
    }

    testWidgets('system Back while locked does not close the page under the lock screen', (tester) async {
      final s = await _state(tester, (s) => s.setAppLock(true));
      final clock = _Clock();
      var answer = Completer<bool>()..complete(true);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: BudgetApp(authenticate: () => answer.future, now: clock.now),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HomeShell), findsOneWidget);
      Navigator.of(tester.element(find.byType(HomeShell)))
          .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('secret'))));
      await tester.pumpAndSettle();

      answer = Completer<bool>();
      await background(tester, clock, const Duration(minutes: 3));
      expect(find.text('Budget Analyzer is locked'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      answer.complete(true);
      await tester.pumpAndSettle();
      expect(find.text('secret'), findsOneWidget);

      // Unlocked, Back works as usual.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('secret'), findsNothing);
    });

    test('the transition function in one table', () {
      final t = DateTime(2026, 11, 13);
      const locked = LockLocked(LockPrompt.due);
      expect(AppLockState.loading.next(const LockLoaded(true)), isA<LockLocked>());
      expect(AppLockState.loading.next(const LockLoaded(false)), isA<LockOff>());
      expect(const LockOff().next(const LockSettingChanged(true)), isA<LockUnlocked>());
      expect(locked.next(const LockSettingChanged(false)), isA<LockOff>());
      expect(locked.next(LockWentToBackground(t)), same(locked));
      expect(locked.next(const LockPromptClosed(unlocked: true)), same(locked), reason: 'no prompt was open');
      final open = locked.next(const LockPromptOpened());
      expect(open.next(const LockPromptClosed(unlocked: false)), isA<LockLocked>());
      expect(open.next(const LockPromptClosed(unlocked: true)), isA<LockUnlocked>());
      final bg = const LockUnlocked().next(LockWentToBackground(t));
      expect(bg.next(LockCameBack(t.add(const Duration(minutes: 2)))), isA<LockUnlocked>());
      expect(bg.next(LockCameBack(t.add(const Duration(minutes: 2, seconds: 1)))), isA<LockLocked>());
    });
  });

  // #8
  group('import', () {
    late Future<Uint8List?> Function() oldPick;
    late Future<ParseResult> Function(Uint8List, {String? password}) oldRead;
    setUp(() {
      oldPick = pickStatementPdf;
      oldRead = readStatementPdf;
    });
    tearDown(() {
      pickStatementPdf = oldPick;
      readStatementPdf = oldRead;
    });

    Future<void> openPage(WidgetTester tester, AppState s) async {
      await tester.pumpWidget(
        _app(
          s,
          Builder(
            builder: (c) => TextButton(
              onPressed: () => Navigator.push(
                c,
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: Builder(
                      builder: (c) => TextButton(onPressed: () => importStatement(c), child: const Text('import')),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('a second tap while one import runs is ignored', (tester) async {
      final s = await _state(tester);
      final pick = Completer<Uint8List?>();
      var picks = 0;
      pickStatementPdf = () {
        picks++;
        return pick.future;
      };
      await openPage(tester, s);
      await tester.tap(find.text('import'));
      await tester.tap(find.text('import'));
      await tester.pump();
      expect(picks, 1);
      pick.complete(null);
      await tester.pumpAndSettle();
      expect(importPhase, ImportPhase.idle);
    });

    testWidgets('a picker error is shown, not thrown', (tester) async {
      final s = await _state(tester);
      pickStatementPdf = () async => throw PlatformException(code: 'already_active');
      await openPage(tester, s);
      await tester.tap(find.text('import'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Could not open the file'), findsOneWidget);
      expect(importPhase, ImportPhase.idle);
    });

    testWidgets('leaving the page while reading still closes the dialog and imports the statement', (tester) async {
      _phone(tester);
      final s = await _state(tester);
      final parsed = parseStatementWords(extractWords(File('test/fixtures/sbi_sample.pdf').readAsBytesSync()));
      final read = Completer<ParseResult>();
      pickStatementPdf = () async => Uint8List(1);
      readStatementPdf = (bytes, {password}) => read.future;
      await openPage(tester, s);
      await tester.tap(find.text('import'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Reading statement…'), findsOneWidget);
      // The page that started the import goes away underneath the dialog.
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.removeRoute(ModalRoute.of(tester.element(find.text('import')))!);
      await tester.pump();
      read.complete(parsed);
      await _waitFor(tester, () => find.text('Done').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Reading statement…'), findsNothing);
      expect(s.txns, isNotEmpty);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(importPhase, ImportPhase.idle);
    });
  });

  // #10
  testWidgets('month: screens following the latest month move to a newer import; a picked month stays', (tester) async {
    _phone(tester);
    Future<void> add(AppState s, DateTime d) =>
        s.addManual(date: d, amount: 10, isDebit: true, payee: 'Shop', category: 'food');
    final s = await _state(tester, (s) async {
      for (final m in [6, 9, 10]) {
        await add(s, DateTime(2026, m, 5));
      }
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    expect(find.text('Oct 2026'), findsOneWidget);
    await tester.runAsync(() => add(s, DateTime(2026, 11, 3)));
    await tester.pumpAndSettle();
    expect(find.text('Nov 2026'), findsOneWidget, reason: 'following the latest month');

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('Sep 2026'), findsOneWidget);
    await tester.runAsync(() => add(s, DateTime(2026, 12, 3)));
    await tester.pumpAndSettle();
    expect(find.text('Sep 2026'), findsOneWidget, reason: 'a picked month stays');

    // The picked month's payments go: the nearest month shows (Oct), not the latest (Dec).
    await tester.runAsync(() => s.deleteTxn(s.txns.firstWhere((t) => t.date.month == 9)));
    await tester.pumpAndSettle();
    expect(find.text('Oct 2026'), findsOneWidget);
  });

  test('resolveMonth: latest, picked, nearest (newer on a tie), and no data', () {
    const jun = Month(2026, 6), aug = Month(2026, 8), oct = Month(2026, 10);
    expect(resolveMonth(const FollowLatest(), [jun, oct]), oct);
    expect(resolveMonth(const PickedMonth(jun), [jun, oct]), jun);
    expect(resolveMonth(const PickedMonth(Month(2026, 7)), [jun, oct]), jun);
    expect(resolveMonth(const PickedMonth(aug), [jun, oct]), oct);
    expect(resolveMonth(const PickedMonth(aug), [], now: DateTime(2026, 11, 13)), const Month(2026, 11));
  });

  // #11
  testWidgets('payments: a category and Needs category exclude each other; a deleted category resets to All', (
    tester,
  ) async {
    _phone(tester);
    late SpendCategory pets;
    final s = await _state(tester, (s) async {
      pets = await s.addCategory('Pets', AppTokens.categoryPalette.first, 'pets');
      await s.addManual(date: DateTime(2026, 11, 2), amount: 10, isDebit: true, payee: 'Vet', category: pets.id);
      await s.addManual(date: DateTime(2026, 11, 3), amount: 20, isDebit: true, payee: 'Zz', category: uncategorized);
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    tester.state<HomeShellState>(find.byType(HomeShell)).go(1);
    await tester.pumpAndSettle();
    FilterPill pill(String label) => tester.widget<FilterPill>(find.widgetWithText(FilterPill, label));
    Future<void> pickPets() async {
      await tester.ensureVisible(find.text('Category'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Category'));
      await tester.pumpAndSettle();
      final inSheet = find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.text('Pets'));
      // Open the sheet fully; the new category is last.
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(inSheet, 100, scrollable: find.byType(Scrollable).last);
      await tester.tap(inSheet);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Needs category'));
    await tester.pumpAndSettle();
    expect(pill('Needs category').selected, isTrue);
    await pickPets();
    expect(pill('Pets').selected, isTrue);
    expect(pill('Needs category').selected, isFalse);
    expect(find.text('1 payment'), findsOneWidget);

    await tester.tap(find.text('Needs category'));
    await tester.pumpAndSettle();
    expect(pill('Category').selected, isFalse);

    await pickPets();
    await tester.runAsync(() => s.deleteCategory(pets.id));
    await tester.pumpAndSettle();
    expect(pill('Category').selected, isFalse);
    expect(find.text('2 payments'), findsOneWidget);
  });

  // #14
  testWidgets('dashboard: the donut selection resets when the month changes', (tester) async {
    _phone(tester);
    final s = await _state(tester, (s) async {
      for (final (m, cat) in [(10, 'food'), (10, 'travel'), (11, 'travel'), (11, 'food')]) {
        await s.addManual(date: DateTime(2026, m, 5), amount: 10.0 * m, isDebit: true, payee: 'P', category: cat);
      }
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const BudgetApp()));
    await tester.pumpAndSettle();
    final chart = tester.widget<PieChart>(find.byType(PieChart));
    chart.data.pieTouchData.touchCallback!(
      FlTapDownEvent(TapDownDetails(localPosition: Offset.zero)),
      PieTouchResponse(touchLocation: Offset.zero, touchedSection: PieTouchedSection(chart.data.sections[0], 0, 0, 0)),
    );
    await tester.pump();
    final centre = find.descendant(
      of: find.ancestor(of: find.byType(PieChart), matching: find.byType(Stack)).first,
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(centre.first).data, isNot('Total'));
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(centre.first).data, 'Total');
  });

  // Category editor: Save is disabled (visibly) while it runs.
  testWidgets('category editor: Save is disabled while saving', (tester) async {
    _phone(tester);
    final s = await _state(tester);
    await tester.pumpWidget(
      _app(
        s,
        Builder(
          builder: (c) => TextButton(onPressed: () => showCategoryEditor(c, s, null), child: const Text('new')),
        ),
      ),
    );
    await tester.tap(find.text('new'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Pets');
    await tester.tap(find.text('Add category'));
    await tester.pump();
    expect(tester.widget<GradientButton>(find.widgetWithText(GradientButton, 'Add category')).onPressed, isNull);
    await _waitFor(tester, () => find.text('Add category').evaluate().isEmpty);
    await tester.pumpAndSettle();
    expect(s.customCategories.map((c) => c.name), ['Pets']);
  });

  // Review finding F3 (2026-11-13): addManual keeps the payment in memory before it saves, and save() reports a
  // failed write in saveError instead of throwing. The edit screen and a voice draft must then treat the
  // payment as saved: one payment, the save banner, and no Save button left to add it again.
  group('a failed write while adding a payment (F3)', () {
    Future<AppState> blocked(WidgetTester tester) async {
      final s = AppState();
      await tester.runAsync(() async {
        final f = File('${Directory.systemTemp.createTempSync('sm').path}/d.json');
        await s.load(file: f);
        await s.setOnboarded();
        _blockWrites(f);
      });
      return s;
    }

    Future<void> expectBanner(WidgetTester tester, AppState s) async {
      expect(s.saveError, isNotNull);
      await tester.pumpWidget(
        _app(
          s,
          Builder(
            builder: (c) => Scaffold(
              body: ListView(children: dataBanners(c.watch<AppState>(), gap: const SizedBox(height: 8))),
            ),
          ),
        ),
      );
      expect(find.byType(SaveProblemBanner), findsOneWidget);
    }

    testWidgets('edit screen', (tester) async {
      _phone(tester);
      final s = await blocked(tester);
      Object? popped;
      await tester.pumpWidget(
        _app(
          s,
          Builder(
            builder: (c) => TextButton(
              onPressed: () async => popped = await Navigator.push<Object?>(
                c,
                MaterialPageRoute<Object?>(builder: (_) => const TxnEditScreen(amount: 120, payee: 'Tea')),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await _waitFor(tester, () => find.text('open').evaluate().isNotEmpty);
      await _settleIo(tester);
      expect(find.byType(TxnEditScreen), findsNothing); // closed as saved, no Save to tap again
      expect(find.textContaining('Could not save'), findsNothing);
      expect(_manual(s), hasLength(1));
      expect(popped, same(_manual(s).single));
      await expectBanner(tester, s);
    });

    testWidgets('voice draft', (tester) async {
      _phone(tester);
      final s = await blocked(tester);
      await tester.pumpWidget(_app(s, VoiceScreen(speech: _FakeSpeech())));
      await tester.enterText(find.byType(TextField), 'tea 20');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await _waitFor(tester, () => find.text('Saved').evaluate().isNotEmpty);
      await _settleIo(tester);
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Save'), findsNothing); // no retry that would add a second payment
      expect(find.textContaining('Could not save'), findsNothing);
      expect(_manual(s), hasLength(1));
      await expectBanner(tester, s);
    });
  });
}
