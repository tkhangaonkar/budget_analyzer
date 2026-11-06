// POP UPI exports whose date "/" decodes to U+0000 and time ":" to U+2236 (owner report, 2026-11-06).
// Fixture: test/fixtures/pop_upi_nul_sep.pdf, made by tool/fixtures/make_pop_odd_separator.py (fake data).
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/parser/pdf_reader.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

ParseResult parse(String f) => parseStatementWords(extractWords(File('test/fixtures/$f.pdf').readAsBytesSync()));

/// The owner's real statement, kept outside the repo. The test is skipped where it is missing (CI).
const _private = '/home/user/private_fixtures/pop_real_2026-11-06.pdf';

void main() {
  test('fixture really extracts the separator as U+0000 and the time colon as U+2236', () {
    final words = extractWords(File('test/fixtures/pop_upi_nul_sep.pdf').readAsBytesSync());
    final text = words.map((w) => w.text).join(' ');
    expect(text, contains('\u0000'));
    expect(text, contains('∶'));
    expect(text, isNot(contains('05/11/2026')));
  });

  test('POP UPI statement with U+0000 date separators imports every successful row', () {
    final r = parse('pop_upi_nul_sep');
    expect(r.kind, SourceKind.upiApp);
    expect(r.accountLabel, 'POP UPI');
    expect(r.strategy, 'table');
    expect(r.skippedFailed, 2, reason: 'one failed, one pending');
    expect(r.rows.length, 5, reason: r.rows.join('\n'));
    // oldest first; the Date Range line is not a row
    expect(r.rows.map((x) => x.date.day).toList(), [2, 4, 5, 5, 5]);
    expect(r.rows.every((x) => x.date.month == 11 && x.date.year == 2026), isTrue);
    final rent = r.rows.firstWhere((x) => x.note == 'room rent');
    expect(rent.debit, 6300);
    expect(rent.credit, 0);
    expect(rent.payee, 'ASHA HOUSING');
    expect(rent.upiId, 'landlord.flat12@okax');
    final breakfast = r.rows.firstWhere((x) => x.note == 'breakfast');
    expect(breakfast.debit, 30);
    expect(breakfast.payee, 'SUNRISE TIFFIN CENT');
    final received = r.rows.firstWhere((x) => x.credit > 0);
    expect(received.credit, 250);
    expect(received.payee, 'RAVI KUMAR');
    expect(received.upiId, 'friend.k@okicici');
    expect(received.note, 'movie share');
    final chai = r.rows.firstWhere((x) => x.payee == 'CHAI POINT');
    expect(chai.debit, 15);
    expect(chai.upiId, 'q100200300@ybl');
    expect(chai.note, 'UPI');
    for (final x in r.rows) {
      expect(x.narration, isNot(contains('∶')), reason: 'time is not part of the narration');
      expect(x.narration, isNot(contains('\u0000')));
    }
    expect(r.rows.map((x) => x.debit + x.credit).reduce((a, b) => a + b), 15 + 6300 + 30 + 250 + 90);
  });

  test('SBI then the odd-separator POP statement still merges and adds', () async {
    final dir = Directory.systemTemp.createTempSync('nulsep');
    final s = AppState();
    await s.load(file: File('${dir.path}/d.json'));
    await s.importParsed(parse('sbi_sample'));
    final before = s.txns.length;
    final pop = await s.importParsed(parse('pop_upi_nul_sep'));
    expect(pop.isUpiApp, isTrue);
    expect(pop.merged + pop.added, 5);
    expect(s.txns.length, before + pop.added);
    expect(s.txns.where((t) => t.note == 'room rent').length, 1);
    // re-import adds nothing
    expect((await s.importParsed(parse('pop_upi_nul_sep'))).added, 0);
  });

  test('owner real POP statement (local only)', () {
    final r = parseStatementWords(extractWords(File(_private).readAsBytesSync()));
    expect(r.kind, SourceKind.upiApp);
    expect(r.rows.length, 3);
    expect(r.skippedFailed, 0);
    expect(r.rows.every((x) => x.debit > 0 && x.credit == 0), isTrue);
    expect(r.rows.map((x) => x.debit).reduce((a, b) => a + b), 6345);
    expect(r.rows.every((x) => x.date == DateTime(2026, 11, 5)), isTrue);
    expect(r.rows.every((x) => x.payee != null && x.upiId != null && x.note != null), isTrue);
  }, skip: File(_private).existsSync() ? false : 'private fixture not present');
}
