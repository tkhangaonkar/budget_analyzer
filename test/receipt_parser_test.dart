// Corpus for the share-a-receipt reader (docs/wiki/capture-without-pdf.md, feature 2). Pure Dart: it gets the
// text the phone's OCR recognised, never an image.
//
// EVERY FIXTURE HERE IS SYNTHETIC: invented names, VPAs and reference numbers laid out the way UPI receipts
// are commonly seen. No real POP receipt is in the repo. When the owner supplies redacted real ones (kept in
// /home/user/private_fixtures/, never committed), add rows from them. Rule (CODING_STANDARDS.md): a change
// to the reader adds its rows here and keeps every existing row passing.
import 'package:budget_analyzer/logic/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

class R {
  final String name;
  final String text;
  final double amount;
  final String? payee; // null: the layout has no payee, so the result is ReceiptAmountOnly
  final DateTime? date;
  final String? ref;
  const R(this.name, this.text, this.amount, this.payee, {this.date, this.ref});
}

final rows = <R>[
  const R(
    'synthetic: payment successful, amount first, paid to + VPA',
    'Payment successful\n₹1,250\nPaid to\nASHA KIRANA STORE\nasha.kirana@oksbi\n12 Nov 2026, 03:45 PM\nUPI Ref No: 612345678901\nPaid from SBI ****1234',
    1250,
    'ASHA KIRANA STORE',
    ref: '612345678901',
  ),
  const R(
    'synthetic: Rs. with decimals, label and value on one line',
    'Paid to: Ravi Tea Stall\nAmount: Rs. 45.50\nUPI transaction ID\n301234567890\n05/11/2026 09:12 AM',
    45.5,
    'Ravi Tea Stall',
    ref: '301234567890',
  ),
  const R(
    'synthetic: Indian lakh grouping, INR, phone and balance are not the amount',
    'To: Meena Sharma\n9876543210\nAmount paid INR 12,34,567.00\nAvailable balance Rs 5,000.00\nTransaction ID: 412345678901',
    1234567,
    'Meena Sharma',
    ref: '412345678901',
  ),
  const R(
    'synthetic: cashback line after the paid line is not the amount',
    'Paid ₹250\nto Demo Chai Wala\nYou earned ₹5 cashback\nUPI Ref: 512345678901',
    250,
    'Demo Chai Wala',
    ref: '512345678901',
  ),
  const R(
    'synthetic: text/plain share, inline sentence',
    'Paid ₹250.00 to Test Chai Wala via POP UPI on 14 Nov 2026',
    250,
    'Test Chai Wala',
  ),
  const R(
    'synthetic: Total Amount label on the next line, payee after "Paying"',
    'Payment Successful\nTotal Amount\n₹ 99\nPaying Sample Bookstore\n14-11-2026',
    99,
    'Sample Bookstore',
  ),
  const R(
    'synthetic: no currency sign (OCR dropped it), bare number under the success header',
    'Payment successful\n1,800\nPaid to Fake Gym Club\nfakegym@okaxis',
    1800,
    'Fake Gym Club',
  ),
  const R(
    'synthetic: only a VPA is shown for the payee',
    'Money sent\nAmount ₹75\nTo: dummy.shop@ybl\nUPI Ref ID 712345678901',
    75,
    'dummy.shop@ybl',
    ref: '712345678901',
  ),
  const R(
    'synthetic: sign glued to the digits (Rs250, INR250)',
    'Sent to Imaginary Cafe\nRs250',
    250,
    'Imaginary Cafe',
  ),
  const R(
    'synthetic: transfer fee and limit lines are skipped',
    'Paid to Mock Pharmacy\n₹ 640\nConvenience fee ₹2\nDaily limit ₹1,00,000',
    640,
    'Mock Pharmacy',
  ),
  const R('synthetic: amount only, no payee in the layout', 'Payment successful\nAmount paid ₹310', 310, null),
];

void main() {
  group('receipt parser corpus (synthetic fixtures)', () {
    for (final r in rows) {
      test(r.name, () {
        final res = parseReceipt(r.text, now: DateTime(2026, 11, 14));
        switch (res) {
          case ReceiptRead(:final amount, :final payee, :final upiRef):
            expect(amount, r.amount);
            expect(payee, r.payee);
            expect(upiRef, r.ref);
          case ReceiptAmountOnly(:final amount, :final upiRef):
            expect(r.payee, isNull, reason: 'a payee was in the text');
            expect(amount, r.amount);
            expect(upiRef, r.ref);
          case ReceiptUnreadable(:final problem):
            fail('unreadable: $problem');
        }
      });
    }
  });

  group('receipt parser dates (synthetic)', () {
    final now = DateTime(2026, 11, 14);
    DateTime? dateOf(String t) => switch (parseReceipt(t, now: now)) {
      ReceiptRead(:final date) => date,
      ReceiptAmountOnly(:final date) => date,
      ReceiptUnreadable() => null,
    };
    test(
      '12 Nov 2026, 03:45 PM',
      () => expect(dateOf('Paid to A B\n₹10\n12 Nov 2026, 03:45 PM'), DateTime(2026, 11, 12)),
    );
    test('Nov 12, 2026', () => expect(dateOf('Paid to A B\n₹10\nNov 12, 2026'), DateTime(2026, 11, 12)));
    test('dd/MM/yyyy is day first', () => expect(dateOf('Paid to A B\n₹10\n05/11/2026'), DateTime(2026, 11, 5)));
    test('impossible date is ignored', () => expect(dateOf('Paid to A B\n₹10\n31/02/2026'), isNull));
    test('no date', () => expect(dateOf('Paid to A B\n₹10'), isNull));
  });

  group('receipt parser unreadable outcomes (synthetic)', () {
    final now = DateTime(2026, 11, 14);
    ReceiptProblem? why(String t) => switch (parseReceipt(t, now: now)) {
      ReceiptUnreadable(:final problem) => problem,
      _ => null,
    };
    test('empty text', () => expect(why('  \n '), ReceiptProblem.noText));
    test('text without any amount', () => expect(why('Hello there\nSee you at 5'), ReceiptProblem.noAmount));
    test('only a phone number and a ref', () {
      expect(why('To: Meena Sharma\n9876543210\nUPI Ref No: 612345678901'), ReceiptProblem.noAmount);
    });
    test('zero amount', () => expect(why('Paid to X Y\n₹0'), ReceiptProblem.noAmount));
    test('failed payment is not offered for adding', () {
      expect(why('Payment failed\n₹500\nPaid to Demo Shop'), ReceiptProblem.paymentFailed);
    });
  });
}
