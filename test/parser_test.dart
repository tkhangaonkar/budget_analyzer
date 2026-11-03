import 'dart:io';

import 'package:budget_analyzer/parser/narration.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SBI sample PDF', () {
    late ParseResult r;
    setUpAll(() {
      r = parseStatementWords(extractWords(File('test/fixtures/sbi_sample.pdf').readAsBytesSync()));
    });

    test('reads every row with consistent balances', () {
      for (final row in r.rows.take(16)) {
        // ignore: avoid_print
        print(row);
      }
      expect(r.rows.length, 60);
      expect(r.balanceMismatches, 0);
      expect(r.bankName, 'SBI');
      expect(r.accountHint, '6789');
      expect(r.rows.last.balance, 109122.0);
      expect(r.rows.first.credit, 45000);
      expect(r.rows[3].debit, 10000);
    });

    test('every row has a full narration with its own UPI ref', () {
      for (final row in r.rows) {
        expect(row.narration, startsWith(row.credit > 0 ? 'DEP TFR UPI/CR/' : 'WDL TFR UPI/DR/'));
        expect(row.narration, endsWith('INDUSTRIAL ESTATE KAKATI'));
        expect(RegExp('UPI/').allMatches(row.narration).length, 1, reason: row.narration);
      }
    });

    test('notes are extracted', () {
      final notes = r.rows.take(15).map((x) => parseNarration(x.narration).note).toList();
      expect(notes, [
        'sala',
        null,
        null,
        null,
        null,
        null,
        null,
        'lunc',
        'coff',
        null,
        null,
        null,
        'juic',
        'groc',
        null,
      ]);
      final juice = parseNarration(r.rows[12].narration);
      expect(juice.payee, 'Shri Gan');
      expect(juice.upiId, 'q360170108');
    });
  });

  test('password protected PDF', () {
    final bytes = File('test/fixtures/sbi_sample_locked.pdf').readAsBytesSync();
    expect(() => extractWords(bytes), throwsA(isA<PdfPasswordRequired>()));
    expect(() => extractWords(bytes, password: 'wrong'), throwsA(isA<PdfPasswordRequired>()));
    expect(parseStatementWords(extractWords(bytes, password: '12345')).rows.length, 60);
  });

  group('narration parsing (real SBI samples)', () {
    test('word-wrapped name with note', () {
      final n = parseNarration(
        'WDL TFR UPI/DR/664447357452/SHUKRIYA /YESB/paytmqr60v/coff 0097690162095 AT 15454 INDUSTRIAL ESTATE KAKATI',
      );
      expect(n.note, 'coff');
      expect(n.payee, 'Shukriya');
      expect(n.upiId, 'paytmqr60v');
      expect(n.upiRef, '664447357452');
    });
    test('default notes are ignored', () {
      for (final s in [
        'WDL TFR UPI/DR/664326414011/SANTHOSH S/YESB/paytm.s21p/UP 0097696162090 AT 15454 INDUSTRIAL ESTATE KAKATI',
        'DEP TFR UPI/CR/820992265294/TEJAS S /HDFC/8073733616/Paym 0097732162091 AT 15454 INDUSTRIAL ESTATE KAKATI',
        'WDL TFR UPI/DR/664450884005/RAKESH/FDRL/bharatpe.0/Pay To 0097690162095 AT 15454 INDUSTRIAL ESTATE KAKATI',
        'WDL TFR UPI/DR/664322450794/TAJ CAFE/YESB/q984159551/UPI 0097696162090 AT 15454 INDUSTRIAL ESTATE KAKATI',
      ]) {
        expect(parseNarration(s).note, isNull, reason: s);
      }
    });
    test('non UPI', () {
      final n = parseNarration('ATM WDL ATM CASH 1234 SBI KAKATI');
      expect(n.isUpi, false);
      expect(n.payee, startsWith('ATM WDL'));
    });
  });
}
