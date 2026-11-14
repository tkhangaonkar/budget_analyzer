// The SBI SMS flag, phone side and data side (docs/wiki/capture-without-pdf.md, feature 3): draining the queue,
// storing only parsed fields, the notification, the tap to add, the More switch, and the data file rules.
// Every message here is synthetic.
import 'dart:convert';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/data/sms_capture.dart';
import 'package:budget_analyzer/data/sms_host.dart';
import 'package:budget_analyzer/logic/missing_money.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:budget_analyzer/ui/data_banners.dart';
import 'package:budget_analyzer/ui/sms_section.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:budget_analyzer/ui/txn_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const acct = 'SBI ••1234';
final now = DateTime(2026, 11, 14, 18);
DateTime d(int day, [int h = 12]) => DateTime(2026, 11, day, h);

Txn _bank(DateTime day, double amount, bool debit, double bal) => Txn(
  id: 'bank|$day|$amount',
  date: day,
  amount: amount,
  isDebit: debit,
  balance: bal,
  narration: 'x',
  payee: 'x',
  payeeKey: 'x',
  upiId: null,
  note: null,
  account: acct,
  category: 'other',
  kind: debit ? TxnKind.expense : TxnKind.income,
);

const debit250 = 'Your A/C XXXXXX1234 has a debit by TRANSFER of Rs 250.00 on 13/11/26. Avl Bal Rs 9,750.00.-SBI';
const noBal = 'Dear UPI user A/C X1234 debited by 250.00 on date 13Nov26 trf to TEST PAYEE Refno 123456789012. -SBI';
const otp = 'OTP is 123456 for your transaction of Rs 250.00 debit. Do not share.';

Future<(AppState, File)> _loadedState() async {
  final dir = Directory.systemTemp.createTempSync('smsflag');
  final f = File('${dir.path}/budget_data.json');
  final s = AppState();
  s.clock = () => now;
  await s.load(file: f);
  s.txns.add(_bank(DateTime(2026, 11, 12), 100, true, 10000));
  return (s, f);
}

void main() {
  late _FakeHost host;
  setUp(() {
    host = _FakeHost();
    smsHost = host;
  });
  tearDown(() {
    smsHost = ChannelSmsHost();
    smsCapture = null;
  });

  group('draining the queue', () {
    test('a missing payment is judged, stored as parsed fields only, and notified once', () async {
      final (s, f) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      final c = SmsCaptureController(host, s, GlobalKey<NavigatorState>());
      await c.drain();
      expect(s.smsLog, hasLength(1));
      expect(host.notified, hasLength(1));
      expect(host.notified.single.title, 'Possible missing payment of Rs 250');
      expect(host.notified.single.key, s.smsLog.single.key);
      expect(s.openSmsFlags, hasLength(1));
      // nothing of the text is on disk
      final saved = f.readAsStringSync();
      for (final word in ['TRANSFER', 'Avl Bal', 'A/C', 'XXXXXX1234']) {
        expect(saved, isNot(contains(word)));
      }
      expect(host.queue, isEmpty);
    });

    test('the same alert delivered twice gives one flag and one notification', () async {
      final (s, _) = await _loadedState();
      host.queue = [RawSms(d(13), debit250), RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      expect(s.smsLog, hasLength(1));
      expect(host.notified, hasLength(1));
    });

    test('no balance, an OTP and rubbish store nothing and notify nothing', () async {
      final (s, _) = await _loadedState();
      host.queue = [RawSms(d(13), noBal), RawSms(d(13), otp), RawSms(d(13), 'hello'), RawSms(d(13), '')];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      expect(s.smsLog, isEmpty);
      expect(host.notified, isEmpty);
    });

    test('messages are judged oldest first, whatever order the queue holds', () async {
      final (s, _) = await _loadedState();
      const later = 'A/C X1234 debited by Rs 50.00 on 13Nov26 Avl Bal Rs 9,700.00';
      host.queue = [RawSms(d(13, 15), later), RawSms(d(13, 9), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      expect(s.smsLog.map((r) => r.amount), [250, 50]);
      expect(host.notified.map((n) => n.title), [
        'Possible missing payment of Rs 250',
        'Possible missing payment of Rs 50',
      ]);
    });

    test('an alert older than the queue limit is dropped', () async {
      final (s, _) = await _loadedState();
      host.queue = [RawSms(now.subtract(smsQueueMaxAge + const Duration(hours: 1)), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      expect(s.smsLog, isEmpty);
    });

    test('a read-only start leaves the queue alone', () async {
      final s = AppState(); // never loaded
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      expect(host.queue, hasLength(1));
    });

    test('two drains at once judge each alert once', () async {
      final (s, _) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      final c = SmsCaptureController(host, s, GlobalKey<NavigatorState>());
      await Future.wait([c.drain(), c.drain()]);
      expect(s.smsLog, hasLength(1));
      expect(host.notified, hasLength(1));
    });

    test('the log keeps at most smsMemoryLimit records', () async {
      final (s, _) = await _loadedState();
      for (var i = 0; i < smsMemoryLimit + 5; i++) {
        final at = d(13).add(Duration(minutes: i));
        host.queue = [RawSms(at, 'A/C X1234 debited by Rs 1.00 Avl Bal Rs ${9000 - i}.00')];
        await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      }
      expect(s.smsLog.length, smsMemoryLimit);
    });
  });

  group('data file and backups', () {
    test('smsLog round-trips through the data file', () async {
      final (s, f) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      final s2 = AppState();
      await s2.load(file: f);
      expect(s2.loadOutcome, LoadOutcome.ok);
      expect(s2.smsLog.map((r) => r.toJson()), s.smsLog.map((r) => r.toJson()));
      expect(s2.openSmsFlags, hasLength(1));
    });

    test('a backup does not hold the SMS records, and restoring keeps this phone\'s', () async {
      final (s, _) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      final backup = s.exportBackup();
      expect(jsonDecode(backup), isNot(contains('sms')));
      expect(backup, isNot(contains('9750')));
      await s.restoreBackup(backup);
      expect(s.smsLog, hasLength(1));
    });

    test('a file from before this feature loads with an empty log', () async {
      final (s, f) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect(j, contains('sms'));
      j.remove('sms');
      f.writeAsStringSync(jsonEncode(j));
      final s2 = AppState();
      await s2.load(file: f);
      expect(s2.loadOutcome, LoadOutcome.ok);
      expect(s2.smsLog, isEmpty);
      expect(s2.txns, isNotEmpty);
    });

    for (final (name, bad) in <(String, Object?)>[
      ('a string', 'garbage'),
      ('a map', {'a': 1}),
      (
        'entries with the wrong types',
        [
          1,
          'x',
          {'key': 5},
          null,
          {'key': 'k', 'at': 'nope'},
        ],
      ),
    ]) {
      test('a damaged sms key ($name) loads without error and is skipped', () async {
        final (s, f) = await _loadedState();
        await s.save();
        final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        j['sms'] = bad;
        f.writeAsStringSync(jsonEncode(j));
        final s2 = AppState();
        await s2.load(file: f);
        expect(s2.loadOutcome, LoadOutcome.ok);
        expect(s2.smsLog, isEmpty);
        expect(s2.txns, hasLength(1));
      });
    }

    test('a foreign file with an sms key is still rejected', () async {
      final s = AppState();
      expect(() => s.restoreBackup('{"sms": []}'), throwsA(isA<FormatException>()));
    });

    test('clear all also clears the SMS records', () async {
      final (s, _) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      await s.clearAll();
      expect(s.smsLog, isEmpty);
    });

    test('a flag disappears once its payment is in the app, and the owner can dismiss it', () async {
      final (s, _) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s, GlobalKey<NavigatorState>()).drain();
      expect(s.openSmsFlags, hasLength(1));
      await s.addManual(date: d(13), amount: 250, isDebit: true, payee: 'x', account: acct);
      expect(s.openSmsFlags, isEmpty);
      final (s2, _) = await _loadedState();
      host.queue = [RawSms(d(13), debit250)];
      await SmsCaptureController(host, s2, GlobalKey<NavigatorState>()).drain();
      await s2.applySmsFlagEvent(s2.smsLog.single.key, SmsFlagEvent.dismissed);
      expect(s2.openSmsFlags, isEmpty);
    });
  });

  group('tap to add', () {
    Future<(SmsCaptureController, AppState, GlobalKey<NavigatorState>)> boot(WidgetTester tester) async {
      final s = AppState();
      s.clock = () => now;
      s.txns.add(_bank(DateTime(2026, 11, 12), 100, true, 10000));
      s.smsLog.add(
        SmsRecord(
          key: 'D|250.00|9750.00|',
          at: d(13),
          isDebit: true,
          amount: 250,
          balance: 9750,
          account: acct,
          flag: const SmsFlag(gap: -250, equalsSmsAmount: true),
        ),
      );
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: MaterialApp(navigatorKey: key, theme: buildTheme(Brightness.light), home: const SizedBox()),
        ),
      );
      return (SmsCaptureController(host, s, key), s, key);
    }

    testWidgets('the tap opens the add screen prefilled and saves nothing', (tester) async {
      final (c, s, key) = await boot(tester);
      host.flagRequest = 'D|250.00|9750.00|';
      await c.start();
      await tester.pumpAndSettle();
      expect(find.byType(TxnEditScreen), findsOneWidget);
      expect(find.text('250'), findsOneWidget);
      expect(find.text(acct), findsWidgets); // "Paid with" shows the SBI account
      expect(s.txns, hasLength(1));
      key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(s.openSmsFlags, hasLength(1)); // backing out leaves the flag open
      expect(host.cancelled, isEmpty);
      c.dispose();
    });

    testWidgets('a tap while the app runs opens it too; Save adds the payment and clears the flag', (tester) async {
      final (c, s, _) = await boot(tester);
      await c.start();
      host.flagRequest = 'D|250.00|9750.00|';
      host.onTapped!();
      await tester.pumpAndSettle();
      expect(find.byType(TxnEditScreen), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(s.txns, hasLength(2));
      final added = s.txns.firstWhere((t) => t.source == TxnSource.manual);
      expect(added.amount, 250);
      expect(added.isDebit, isTrue);
      expect(added.account, acct);
      expect(s.smsLog.single.flag!.state, SmsFlagState.added);
      expect(host.cancelled, ['D|250.00|9750.00|']);
      c.dispose();
    });

    testWidgets('a tap for an unknown or finished flag opens nothing', (tester) async {
      final (c, s, _) = await boot(tester);
      host.flagRequest = 'nope';
      await c.start();
      await tester.pumpAndSettle();
      expect(find.byType(TxnEditScreen), findsNothing);
      await s.applySmsFlagEvent('D|250.00|9750.00|', SmsFlagEvent.dismissed);
      await c.openFlag('D|250.00|9750.00|');
      await tester.pumpAndSettle();
      expect(find.byType(TxnEditScreen), findsNothing);
      c.dispose();
    });

    testWidgets('the Dashboard banner shows the flag; tapping it opens the add screen, the close button dismisses', (
      tester,
    ) async {
      final (c, s, _) = await boot(tester);
      smsCapture = c;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: MaterialApp(
            navigatorKey: GlobalKey<NavigatorState>(),
            theme: buildTheme(Brightness.light),
            home: Scaffold(
              body: Consumer<AppState>(
                builder: (_, st, _) => ListView(children: dataBanners(st, gap: const SizedBox(height: 8))),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Possible missing payment of Rs 250'), findsOneWidget);
      expect(find.textContaining('exactly this payment'), findsOneWidget);
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.text('Possible missing payment of Rs 250'), findsNothing);
      expect(host.cancelled, ['D|250.00|9750.00|']);
    });
  });

  group('More: Bank SMS alerts', () {
    Widget app() => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const Scaffold(
        body: SingleChildScrollView(child: SmsSection(gap: SizedBox(height: 8))),
      ),
    );

    testWidgets('off by default; switching on asks for the permission; the state shows', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('SMS permission: not allowed'), findsOneWidget);
      expect(find.textContaining('never the message text'), findsOneWidget);
      expect(find.textContaining('Old messages are not read'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(host.enabled, isTrue);
      expect(find.textContaining('allow SMS for Budget Analyzer'), findsOneWidget);
      host.granted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('SMS permission: allowed'), findsOneWidget);
      expect(find.textContaining('Working.'), findsOneWidget);
      await tester.tap(find.text('SMS permission: allowed'));
      expect(host.openedSettings, 1);
    });

    testWidgets('hidden when there is no phone side', (tester) async {
      host.unavailable = true;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Bank SMS alerts'), findsNothing);
    });
  });
}

class _Notified {
  final String key, title, text;
  _Notified(this.key, this.title, this.text);
}

class _FakeHost implements SmsHost {
  bool enabled = false, granted = false, unavailable = false;
  int openedSettings = 0;
  List<RawSms> queue = [];
  final notified = <_Notified>[];
  final cancelled = <String>[];
  String? flagRequest;
  void Function()? onArrived0, onTapped;

  @override
  set onArrived(void Function()? f) => onArrived0 = f;
  @override
  set onFlagTapped(void Function()? f) => onTapped = f;
  @override
  Future<SmsStatus?> status() async =>
      unavailable ? null : SmsStatus(enabled: enabled, permissionGranted: granted, postAllowed: true);
  @override
  Future<void> setEnabled(bool v) async => enabled = v;
  @override
  Future<void> openAppSettings() async => openedSettings++;
  @override
  Future<List<RawSms>> drain() async {
    final q = queue;
    queue = [];
    return q;
  }

  @override
  Future<void> notifyFlag({required String flagKey, required String title, required String text}) async =>
      notified.add(_Notified(flagKey, title, text));
  @override
  Future<void> cancelFlag(String flagKey) async => cancelled.add(flagKey);
  @override
  Future<String?> takeFlagRequest() async {
    final k = flagRequest;
    flagRequest = null;
    return k;
  }
}
