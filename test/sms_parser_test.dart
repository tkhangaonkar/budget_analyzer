// SBI alert SMS reader (docs/wiki/capture-without-pdf.md, feature 3). Table-driven corpus in the style of
// test/parser_corpus_test.dart.
//
// EVERY SAMPLE HERE IS SYNTHETIC: invented account tails, names and references, written from commonly seen SBI
// alert layouts. No real SMS is in the repo. When the owner supplies redacted real messages (kept in
// /home/user/private_fixtures/, never committed), add them as rows below, marked real.
import 'dart:io';

import 'package:budget_analyzer/logic/sms_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// A synthetic message and what must be read from it. [bal] null: a transaction alert with no balance.
class S {
  final String name;
  final String text;
  final bool isDebit;
  final double amount;
  final double? bal;
  final String? ref, tail;
  const S(this.name, this.text, this.isDebit, this.amount, this.bal, {this.ref, this.tail});
}

const read = <S>[
  S(
    'synthetic debit by transfer, Avl Bal, Rs, grouping',
    'Your A/C XXXXXX1234 has a debit by TRANSFER of Rs 250.00 on 12/11/26. Avl Bal Rs 12,345.67.-SBI',
    true,
    250,
    12345.67,
    tail: '1234',
  ),
  S(
    'synthetic credit by transfer, Avl Bal, Rs.',
    'Dear Customer, your A/c X1234 is credited by Rs.1,500.00 on 12Nov26 by transfer from SITA TEST. Ref No 123456789012. Avl Bal Rs.14,000.50 -SBI',
    false,
    1500,
    14000.50,
    ref: '123456789012',
    tail: '1234',
  ),
  S(
    'synthetic ATM withdrawal, INR, Indian digit grouping',
    'A/C X1234 debited by 20,000.00 on 12Nov26 ATM WDL Avl Bal INR 1,23,456.78 -SBI',
    true,
    20000,
    123456.78,
    tail: '1234',
  ),
  S(
    'synthetic UPI debit, amount without currency sign, Bal text',
    'Dear UPI user A/C X1234 debited by 250.0 on date 12Nov26 trf to TEST PAYEE Refno 123456789012. Bal Rs 900.00 -SBI',
    true,
    250,
    900,
    ref: '123456789012',
    tail: '1234',
  ),
  S(
    'synthetic debit, "Available Balance is", rupee sign',
    'A/c X5678 debited by ₹75.50 on 12-11-26 by UPI. Available Balance is ₹ 1,024.50',
    true,
    75.5,
    1024.5,
    tail: '5678',
  ),
  S(
    'synthetic credit, lowercase, Bal: INR with no space',
    'your a/c no. xxxxxxxx9876 is credited by rs 5000 on 12-11-26 (ref no 99887766554) bal:INR5,300.25',
    false,
    5000,
    5300.25,
    ref: '99887766554',
    tail: '9876',
  ),
  S(
    'synthetic overdrawn: negative balance',
    'A/C X1234 debited by Rs 500.00 on 12Nov26 Avl Bal Rs -120.00',
    true,
    500,
    -120,
    tail: '1234',
  ),
  S(
    'synthetic message with no account named',
    'Rs 40.00 debited on 12Nov26 UPI transfer. Avl Bal Rs 960.00 -SBI',
    true,
    40,
    960,
  ),
  S(
    'synthetic multi-line text',
    'Dear Customer,\nA/c X1234 credited Rs 10.00\non 12Nov26.\nAvl Bal Rs 110.00',
    false,
    10,
    110,
    tail: '1234',
  ),
];

const noBalance = <S>[
  S(
    'synthetic UPI debit with no balance',
    'Dear UPI user A/C X1234 debited by 250.00 on date 12Nov26 trf to TEST PAYEE Refno 123456789012. If not u? call 1800111109 -SBI',
    true,
    250,
    null,
  ),
  S(
    'synthetic credit with no balance',
    'Dear SBI User, your A/c X1234-credited by Rs.300.00 on 12Nov26 transfer from TEST PERSON Ref No 123456789012 -SBI',
    false,
    300,
    null,
  ),
];

const ignored = <(String, String, SmsIgnoredReason)>[
  ('synthetic OTP', 'OTP is 123456 for your SBI online transaction. Do not share.', SmsIgnoredReason.noDirection),
  (
    'synthetic promotion',
    'Dear Customer, pre-approved personal loan up to Rs 5,00,000 waiting for you. -SBI',
    SmsIgnoredReason.noDirection,
  ),
  (
    'synthetic mandate reminder',
    'Your A/c X1234 will be debited with Rs 500.00 on 15Nov26 for SI. Avl Bal Rs 900.00',
    SmsIgnoredReason.upcoming,
  ),
  (
    'synthetic failed transaction',
    'Your UPI transaction of Rs 250.00 debit failed due to insufficient funds. Avl Bal Rs 100.00',
    SmsIgnoredReason.notCompleted,
  ),
  (
    'synthetic reversal',
    'Rs 250.00 credited to A/c X1234 on 12Nov26, reversal of failed txn. Avl Bal Rs 1,100.00',
    SmsIgnoredReason.notCompleted,
  ),
  (
    'synthetic both directions',
    'A/c X1234 debited Rs 10.00 and credited Rs 10.00 on 12Nov26. Avl Bal Rs 100.00',
    SmsIgnoredReason.ambiguousDirection,
  ),
  ('synthetic debit word, no amount', 'A/c X1234 debit alert. Please check your account.', SmsIgnoredReason.noAmount),
  ('empty text', '', SmsIgnoredReason.noDirection),
];

const senders = <(String, bool)>[
  // named SBI sender ids (shapes from public SBI notices; no real message needed)
  ('XX-SBIUPI', true),
  ('VM-SBIINB', true),
  ('AX-SBIINB-S', true),
  ('JD-ATMSBI-T', true),
  ('ATMSBI', true),
  ('SBIPSG', true),
  ('CP-SBIPSG', true),
  ('VK-SBICRD', true), // SBI Card: matches the sender rule; the parser then finds no bank balance
  ('xx-sbiupi', true),
  ('  VM-SBIUPI  ', true),
  // not SBI
  ('VM-HDFCBK', false),
  ('AX-ICICIB', false),
  ('JM-POPCLB', false),
  ('+919876543210', false),
  ('9876543210', false),
  ('SBI', true), // a bare "SBI" id
  ('VM-SBI UPI', false),
  ('NOTSBIEVERYTHINGELSE', false), // too long around SBI
  ('', false),
];

void main() {
  group('parseSbiSms: reads', () {
    for (final s in read) {
      test(s.name, () {
        final r = parseSbiSms(s.text);
        expect(r, isA<SmsRead>(), reason: s.text);
        r as SmsRead;
        expect(r.isDebit, s.isDebit);
        expect(r.amount, closeTo(s.amount, 0.001));
        expect(r.balance, closeTo(s.bal!, 0.001));
        expect(r.ref, s.ref);
        expect(r.accountTail, s.tail);
      });
    }
  });

  group('parseSbiSms: no balance means no SmsRead', () {
    for (final s in noBalance) {
      test(s.name, () {
        final r = parseSbiSms(s.text);
        expect(r, isA<SmsNoBalance>(), reason: s.text);
        r as SmsNoBalance;
        expect(r.isDebit, s.isDebit);
        expect(r.amount, closeTo(s.amount, 0.001));
      });
    }
  });

  group('parseSbiSms: ignored', () {
    for (final (name, text, why) in ignored) {
      test(name, () {
        final r = parseSbiSms(text);
        expect(r, isA<SmsIgnored>(), reason: text);
        expect((r as SmsIgnored).reason, why);
      });
    }
  });

  test('the balance figure is never taken as the amount', () {
    final r = parseSbiSms('A/c X1234 debited by 10.00 on 12Nov26. Avl Bal Rs 99,999.00') as SmsRead;
    expect(r.amount, 10);
    expect(r.balance, 99999);
  });

  test('a long reference number is a ref, an account number is not', () {
    final r = parseSbiSms('A/c X1234 debited Rs 5.00 Ref No 123456789012 Avl Bal Rs 50.00') as SmsRead;
    expect(r.ref, '123456789012');
    expect(r.accountTail, '1234');
  });

  group('isSbiSender', () {
    for (final (id, expected) in senders) {
      test('"$id" -> $expected', () => expect(isSbiSender(id), expected));
    }
    test('null is not SBI', () => expect(isSbiSender(null), isFalse));
  });

  test('looksLikeMoneyMessage', () {
    expect(looksLikeMoneyMessage('A/c X1 DEBITED by 5'), isTrue);
    expect(looksLikeMoneyMessage('credit alert'), isTrue);
    expect(looksLikeMoneyMessage('Cash withdrawn'), isTrue);
    expect(looksLikeMoneyMessage('OTP is 123456'), isFalse);
  });

  // The receiver runs without the Flutter engine, so its two patterns exist twice. Same idea as the nudge
  // constants test (test/nudge_test.dart): the text must match, and the Kotlin one is run through the same
  // cases by reading the pattern back.
  group('Kotlin copy (drift guard)', () {
    const dir = 'android/app/src/main/kotlin/com/tkhangaonkar/budget_analyzer';
    final kt = File('$dir/SmsRules.kt').readAsStringSync();
    String pattern(String name) => RegExp('const val $name = """(.*)"""').firstMatch(kt)!.group(1)!;

    test('sender pattern text is identical', () => expect(pattern('SENDER_PATTERN'), sbiSenderPattern));
    test('marker pattern text is identical', () => expect(pattern('MARKER_PATTERN'), smsMarkerPattern));
    test('the Kotlin sender pattern accepts and rejects the same ids', () {
      final re = RegExp(pattern('SENDER_PATTERN'));
      for (final (id, expected) in senders) {
        expect(re.hasMatch(id.trim()), expected, reason: id);
      }
    });
    test('Kotlin trims like Dart and rejects an empty id', () {
      expect(kt, contains('address?.trim()'));
      expect(kt, contains('a.isNotEmpty()'));
      expect(kt, contains('RegexOption.IGNORE_CASE'));
    });
  });

  group('Kotlin receiver (source guards, Kotlin is not compiled here)', () {
    const dir = 'android/app/src/main/kotlin/com/tkhangaonkar/budget_analyzer';
    final receiver = File('$dir/SmsReceiver.kt').readAsStringSync();
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final kotlinAll = [
      for (final f in Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.kt')))
        f.readAsStringSync(),
    ].join('\n');

    test('the sender is checked before the body is read', () {
      final sender = receiver.indexOf('SmsRules.isSbiSender');
      final body = receiver.indexOf('messageBody');
      expect(sender, greaterThan(0));
      expect(body, greaterThan(sender));
    });
    test('the switch is checked before anything is read', () {
      expect(receiver.indexOf('SmsPrefs(context).enabled'), lessThan(receiver.indexOf('getMessagesFromIntent')));
    });
    test('no SMS text is logged', () {
      expect(RegExp(r'\bLog\.|println|Timber|printStackTrace').hasMatch(kotlinAll), isFalse);
    });
    test('the manifest asks for RECEIVE_SMS only, never READ_SMS or INTERNET', () {
      expect(manifest, contains('android.permission.RECEIVE_SMS'));
      expect(manifest, isNot(contains('READ_SMS')));
      expect(manifest, isNot(contains('android.permission.INTERNET')));
      expect(manifest, contains('android.permission.BROADCAST_SMS'));
    });
    test('the queue file is in the no-backup directory', () {
      expect(File('$dir/SmsQueue.kt').readAsStringSync(), contains('noBackupFilesDir'));
    });
  });
}
