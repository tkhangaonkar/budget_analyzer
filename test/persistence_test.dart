// Persistence safety (docs/PLAN.md WP2: A1 items 1, 2, 4, 22, 23).
import 'dart:convert';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/models/models.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _txnJson(String id, {String kind = 'expense', double amount = 120, bool debit = true}) => {
  'id': id,
  'date': '2026-10-01T00:00:00.000',
  'amount': amount,
  'debit': debit,
  'bal': null,
  'narr': 'UPI/DR/1/Shukriya/SBIN/shukriya@ybl/food',
  'payee': 'Shukriya',
  'pk': 'upi:shukriya',
  'upi': 'shukriya@ybl',
  'note': 'food',
  'acct': 'SBI ••6789',
  'cat': 'food',
  'kind': kind,
};

Future<(AppState, File)> _stateWithData() async {
  final dir = Directory.systemTemp.createTempSync('persist');
  final f = File('${dir.path}/budget_data.json');
  final s = AppState();
  await s.load(file: f);
  await s.addManual(date: DateTime(2026, 10, 2), amount: 250, isDebit: true, payee: 'Cafe', note: 'coffee');
  await s.addManual(date: DateTime(2026, 10, 3), amount: 900, isDebit: false, payee: 'Mom', note: 'gift');
  await s.setBudget('__total', 20000);
  return (s, f);
}

void main() {
  group('restoreBackup', () {
    for (final (name, json) in [
      ('empty map', '{}'),
      ('another app export', '{"items":[1,2,3],"version":"2.0"}'),
      ('txns without version', '{"txns":[]}'),
      ('version without txns', '{"v":1}'),
      ('not a map', '[1,2,3]'),
      ('not JSON', 'hello'),
    ]) {
      test('foreign JSON ($name) is rejected and data stays intact', () async {
        final (s, f) = await _stateWithData();
        final before = jsonEncode(s.toJson());
        final onDisk = f.readAsStringSync();
        await expectLater(s.restoreBackup(json), throwsA(isA<FormatException>()));
        expect(jsonEncode(s.toJson()), before);
        expect(f.readAsStringSync(), onDisk);
      });
    }

    test('malformed backup fails without half-replacing state', () async {
      final (s, f) = await _stateWithData();
      final before = jsonEncode(s.toJson());
      final onDisk = f.readAsStringSync();
      final bad = jsonEncode({
        'v': 1,
        'txns': [
          _txnJson('a'),
          {'id': 'b'}, // missing every other field
        ],
        'tags': {'chai': 'food'},
      });
      await expectLater(s.restoreBackup(bad), throwsA(isA<FormatException>()));
      expect(jsonEncode(s.toJson()), before);
      expect(f.readAsStringSync(), onDisk);
      // a later save still writes the intact data
      await s.save();
      expect(jsonDecode(f.readAsStringSync()), jsonDecode(before));
    });

    test('a real backup round-trips', () async {
      final (s, _) = await _stateWithData();
      final backup = s.exportBackup();
      final dir = Directory.systemTemp.createTempSync('persist');
      final s2 = AppState();
      await s2.load(file: File('${dir.path}/budget_data.json'));
      await s2.restoreBackup(backup);
      expect(jsonEncode(s2.toJson()), jsonEncode(s.toJson()));
      final s3 = AppState();
      await s3.load(file: File('${dir.path}/budget_data.json'));
      expect(jsonEncode(s3.toJson()), jsonEncode(s.toJson()));
      expect(s3.budgets['__total'], 20000);
    });
  });

  group('load', () {
    test('a corrupt file is kept aside and never overwritten', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      const garbage = '{"v":1,"txns":[{"id":"x","date":';
      f.writeAsStringSync(garbage);
      final s = AppState();
      await s.load(file: f);
      expect(s.loaded, isTrue);
      expect(s.loadOutcome, LoadOutcome.startedEmpty);
      final aside = dir.listSync().whereType<File>().where((e) => e.path.contains('budget_data.corrupt-')).toList();
      expect(aside, hasLength(1));
      expect(aside.single.readAsStringSync(), garbage);
      await s.addManual(date: DateTime(2026, 10, 2), amount: 10, isDebit: true, payee: 'Tea');
      expect(aside.single.readAsStringSync(), garbage);
      expect(jsonDecode(f.readAsStringSync()), isA<Map<String, dynamic>>());
    });

    test('a file with one bad field is kept aside, not overwritten by the next save', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      final content = jsonEncode({
        'v': 1,
        'txns': [
          _txnJson('a'),
          {..._txnJson('b'), 'amount': 'lots'},
        ],
      });
      f.writeAsStringSync(content);
      final s = AppState();
      await s.load(file: f);
      expect(s.loadOutcome, LoadOutcome.startedEmpty);
      await s.save();
      final aside = dir.listSync().whereType<File>().where((e) => e.path.contains('budget_data.corrupt-'));
      expect(aside.single.readAsStringSync(), content);
    });

    test('corrupt main file with a valid .bak: data is recovered from the .bak', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      final good = jsonEncode({
        'v': 1,
        'txns': [_txnJson('a'), _txnJson('b', amount: 80)],
      });
      File('${f.path}.bak').writeAsStringSync(good);
      f.writeAsStringSync(good.substring(0, 40)); // truncated by a crash
      final s = AppState();
      await s.load(file: f);
      expect(s.txns.map((t) => t.id), ['a', 'b']);
      expect(s.loadOutcome, LoadOutcome.recoveredDamaged);
      expect(s.loadDetail, contains('budget_data.corrupt-'));
      await s.setBudget('food', 100);
      await s.setBudget('food', 200);
      final bak = jsonDecode(File('${f.path}.bak').readAsStringSync()) as Map<String, dynamic>;
      expect(bak['txns'] as List, hasLength(2));
      expect(dir.listSync().where((e) => e.path.contains('budget_data.corrupt-')), hasLength(1));
      final s2 = AppState();
      await s2.load(file: f);
      expect(s2.txns, hasLength(2));
      expect(s2.loadOutcome, LoadOutcome.ok);
    });

    test('corrupt main file and corrupt .bak: both kept aside, nothing overwritten', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      const badMain = '{"v":1,"txns":[{"id"', badBak = '{"v":1,"txns":[1,2';
      f.writeAsStringSync(badMain);
      File('${f.path}.bak').writeAsStringSync(badBak);
      final s = AppState();
      await s.load(file: f);
      expect(s.txns, isEmpty);
      expect(s.loadOutcome, LoadOutcome.startedEmpty);
      for (var i = 0; i < 4; i++) {
        await s.setBudget('food', 100.0 + i);
      }
      final files = {for (final e in dir.listSync().whereType<File>()) e.uri.pathSegments.last: e.readAsStringSync()};
      expect(files.entries.where((e) => e.key.startsWith('budget_data.corrupt-')).single.value, badMain);
      expect(files.entries.where((e) => e.key.startsWith('budget_data.bak-corrupt-')).single.value, badBak);
    });

    test('a missing main file with a valid .bak is recovered', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      File('${f.path}.bak').writeAsStringSync(
        jsonEncode({
          'v': 1,
          'txns': [_txnJson('a')],
        }),
      );
      final s = AppState();
      await s.load(file: f);
      expect(s.txns, hasLength(1));
      // Nothing was damaged: the notice says the file was missing (audit 2026-11-13, item 2).
      expect(s.loadOutcome, LoadOutcome.recoveredMissing);
      expect(s.loadDetail, isNot(contains('could not be read')));
    });

    test('an unknown kind from a newer build loads as expense', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      f.writeAsStringSync(
        jsonEncode({
          'v': 1,
          'txns': [_txnJson('a', kind: 'cashback'), _txnJson('b', kind: 'refund', debit: false)],
          'rules': {
            'upi:shukriya': {'cat': 'food', 'kind': 'subscription'},
          },
        }),
      );
      final s = AppState();
      await s.load(file: f);
      expect(s.loadOutcome, LoadOutcome.ok);
      expect(s.txns.map((t) => t.kind), [TxnKind.expense, TxnKind.refund]);
      expect(s.payeeRules['upi:shukriya']?.category, 'food');
      expect(s.payeeRules['upi:shukriya']?.kind, isNull);
    });

    test('never throws when there is no documents directory', () async {
      final s = AppState();
      await s.load(); // no path_provider plugin in unit tests
      expect(s.loaded, isTrue);
      expect(s.loadOutcome, LoadOutcome.readOnly);
      expect(s.notSavingReason, isNotNull);
    });
  });

  group('save', () {
    test('20 concurrent saves produce valid JSON with the latest data', () async {
      final (s, f) = await _stateWithData();
      final futures = <Future<void>>[];
      for (var i = 0; i < 20; i++) {
        s.budgets['b$i'] = i + 1.0;
        futures.add(s.save());
      }
      await Future.wait(futures);
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect((j['budgets'] as Map).length, 21);
      expect(File('${f.path}.tmp').existsSync(), isFalse);
    });

    test('keeps the previous file as .bak', () async {
      final (s, f) = await _stateWithData();
      final previous = f.readAsStringSync();
      await s.setBudget('food', 3000);
      expect(File('${f.path}.bak').readAsStringSync(), previous);
      expect(f.readAsStringSync(), isNot(previous));
    });

    for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
      test('budget $bad is not stored and save still works', () async {
        final (s, f) = await _stateWithData();
        await s.setBudget('food', bad);
        expect(s.budgets.containsKey('food'), isFalse);
        expect(jsonDecode(f.readAsStringSync()), isA<Map<String, dynamic>>());
      });
    }
  });

  group('onboarded (WP7 welcome screen)', () {
    test('a new install is not onboarded; the flag round-trips through save and load', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      final s = AppState();
      await s.load(file: f);
      expect(s.onboarded, isFalse);
      await s.setOnboarded();
      final s2 = AppState();
      await s2.load(file: f);
      expect(s2.onboarded, isTrue);
      expect(jsonDecode(f.readAsStringSync()), containsPair('onboarded', true));
    });

    test('a file from an older build (no key) counts as onboarded', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      f.writeAsStringSync(jsonEncode({'v': 1, 'txns': <Object>[]}));
      final s = AppState();
      await s.load(file: f);
      expect(s.onboarded, isTrue);
    });

    test('custom category colours still load and save unchanged', () async {
      final (s, f) = await _stateWithData();
      final c = await s.addCategory('Pets', 0xFF945ECF, 'pets');
      final s2 = AppState();
      await s2.load(file: f);
      expect(s2.cat(c.id).color, 0xFF945ECF);
      expect(s2.cat('food').color, SpendCategory.builtinColor);
    });
  });

  group('theme (WP10 Appearance setting)', () {
    test('a new install is dark; the choice round-trips through save and load', () async {
      final dir = Directory.systemTemp.createTempSync('persist');
      final f = File('${dir.path}/budget_data.json');
      final s = AppState();
      await s.load(file: f);
      expect(s.themeMode, ThemeMode.dark);
      for (final m in [ThemeMode.light, ThemeMode.system, ThemeMode.dark]) {
        await s.setThemeMode(m);
        expect(jsonDecode(f.readAsStringSync()), containsPair('theme', m.name));
        final s2 = AppState();
        await s2.load(file: f);
        expect(s2.themeMode, m);
      }
    });

    test('a file from an older build (no key) or with an unknown value loads as dark', () async {
      for (final extra in [
        <String, Object?>{},
        {'theme': 'sepia'},
        {'theme': 3},
        {'theme': null},
      ]) {
        final dir = Directory.systemTemp.createTempSync('persist');
        final f = File('${dir.path}/budget_data.json');
        f.writeAsStringSync(jsonEncode({'v': 1, 'txns': <Object>[], ...extra}));
        final s = AppState();
        await s.load(file: f);
        expect(s.loadOutcome, LoadOutcome.ok, reason: '$extra');
        expect(s.themeMode, ThemeMode.dark, reason: '$extra');
      }
    });

    test('a backup carries the theme; restore applies it and still rejects foreign files', () async {
      final (s, _) = await _stateWithData();
      await s.setThemeMode(ThemeMode.light);
      final backup = s.exportBackup();
      expect(jsonDecode(backup), containsPair('theme', 'light'));

      final (other, _) = await _stateWithData();
      await other.restoreBackup(backup);
      expect(other.themeMode, ThemeMode.light);
      expect(other.txns, hasLength(2));

      // An old backup (no theme) restores as dark.
      await other.restoreBackup(jsonEncode({'v': 1, 'txns': <Object>[]}));
      expect(other.themeMode, ThemeMode.dark);

      // A foreign file that happens to have a "theme" key is still rejected, and nothing changes.
      await s.setThemeMode(ThemeMode.system);
      await expectLater(s.restoreBackup('{"theme":"light","items":[]}'), throwsFormatException);
      expect(s.themeMode, ThemeMode.system);
      expect(s.txns, hasLength(2));
    });
  });
}
