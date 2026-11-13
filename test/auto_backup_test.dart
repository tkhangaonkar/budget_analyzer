// Automatic backups (owner request 2026-11-13): BackupState transitions, the 24-hour rule, the after-import
// trigger, rotation, no concurrent runs, read-only and empty skips, failure → banner → choose the folder again,
// and the `backup` key in the data file. The SAF layer is faked ([_FakeFolder]).
// SHOTS=1 flutter test --update-goldens test/auto_backup_test.dart writes renders of More's Backup section to
// test/shots/ (gitignored).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/data/backup.dart';
import 'package:budget_analyzer/main.dart';
import 'package:budget_analyzer/parser/statement_parser.dart';
import 'package:budget_analyzer/ui/backup_section.dart';
import 'package:budget_analyzer/ui/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final _shots = Platform.environment['SHOTS'] == '1';
const _dir = BackupFolderRef('content://tree/Download', 'Download');
final _now = DateTime(2026, 11, 13, 9, 30);

/// An in-memory SAF folder. [access] says what [check] reports; [blockWrites] holds writes until completed;
/// [failWrites] makes them throw.
class _FakeFolder implements BackupFolder {
  final files = <String, String>{}; // name -> content
  FolderAccess access = FolderAccess.ok;
  BackupFolderRef? nextPick = _dir;
  Completer<void>? blockWrites;
  bool failWrites = false;
  int writes = 0;
  final deleted = <String>[];

  @override
  Future<BackupFolderRef?> pick() async => nextPick;
  @override
  Future<FolderAccess> check(String uri) async => access;
  @override
  Future<List<BackupFile>> list(String uri) async => [for (final n in files.keys) BackupFile('file:$n', n)];

  /// The app is killed halfway through the next write: half the bytes land, then the write throws.
  bool cutShort = false;

  @override
  Future<BackupFile> write(String uri, String name, Uint8List bytes) async {
    writes++;
    await blockWrites?.future;
    if (failWrites) throw const FileSystemException('No space left on device');
    if (cutShort) {
      cutShort = false;
      files[name] = utf8.decode(bytes.sublist(0, bytes.length ~/ 2), allowMalformed: true);
      throw const FileSystemException('killed');
    }
    files[name] = utf8.decode(bytes);
    return BackupFile('file:$name', name);
  }

  @override
  Future<BackupFile> rename(String fileUri, String newName) async {
    final old = fileUri.substring('file:'.length);
    files[newName] = files.remove(old)!;
    return BackupFile('file:$newName', newName);
  }

  @override
  Future<void> delete(String fileUri) async {
    final n = fileUri.substring('file:'.length);
    deleted.add(n);
    files.remove(n);
  }

  @override
  Future<Uint8List> read(String fileUri) async => utf8.encode(files[fileUri.substring('file:'.length)]!);
}

File _tempFile() => File('${Directory.systemTemp.createTempSync('autobak').path}/budget_data.json');

/// A loaded state with one payment and the fake folder chosen (no backup yet), at [_now].
Future<(AppState, _FakeFolder, File)> _setup({bool withPayment = true, DateTime? lastAt}) async {
  final fake = _FakeFolder();
  final f = _tempFile();
  final s = AppState(backupFolder: fake)..clock = () => _now;
  await s.load(file: f);
  if (withPayment) await s.addManual(date: DateTime(2026, 11, 10), amount: 250, isDebit: true, payee: 'DMart');
  s.applyBackupEvent(const BackupFolderChosen(_dir));
  if (lastAt != null) {
    s.applyBackupEvent(const BackupStarted());
    s.applyBackupEvent(BackupSucceeded(lastAt));
  }
  return (s, fake, f);
}

void main() {
  group('BackupState.next', () {
    const other = BackupFolderRef('content://tree/Drive', 'Drive');
    final t = DateTime(2026, 11, 12);
    test('choosing a folder', () {
      expect(const BackupNotConfigured().next(const BackupFolderChosen(_dir)), isA<BackupIdle>());
      // the same folder keeps its time, another starts with none
      expect(BackupIdle(_dir, t).next(const BackupFolderChosen(_dir)).lastAt, t);
      expect(BackupIdle(_dir, t).next(const BackupFolderChosen(other)).lastAt, isNull);
      // a failed folder chosen again is idle
      final again = BackupFailed(_dir, t, BackupFailure.permissionLost, null).next(const BackupFolderChosen(_dir));
      expect(again, isA<BackupIdle>());
      expect(again.lastAt, t);
      // not while a backup runs
      final running = BackupRunning(_dir, t);
      expect(running.next(const BackupFolderChosen(other)), same(running));
    });

    test('a run starts from idle or failed only and ends in success, skip or failure', () {
      const none = BackupNotConfigured();
      expect(none.next(const BackupStarted()), same(none));
      final running = BackupIdle(_dir, t).next(const BackupStarted());
      expect(running, isA<BackupRunning>());
      expect(running.next(const BackupStarted()), same(running)); // never two at once
      expect(BackupFailed(_dir, t, BackupFailure.writeFailed, 'x').next(const BackupStarted()), isA<BackupRunning>());
      expect(running.next(BackupSucceeded(_now)), isA<BackupIdle>().having((s) => s.lastAt, 'lastAt', _now));
      expect(running.next(const BackupSkipped()), isA<BackupIdle>().having((s) => s.lastAt, 'lastAt', t));
      expect(
        running.next(const BackupFailedEvent(BackupFailure.folderMissing)),
        isA<BackupFailed>().having((s) => s.failure, 'failure', BackupFailure.folderMissing),
      );
      // results only count while running
      final idle = BackupIdle(_dir, t);
      expect(idle.next(BackupSucceeded(_now)), same(idle));
      expect(idle.next(const BackupFailedEvent(BackupFailure.writeFailed)), same(idle));
    });
  });

  group('when a backup runs', () {
    test('daily: only when the last backup is over 24 hours old (or the clock went back)', () async {
      final (s, fake, _) = await _setup(lastAt: _now.subtract(const Duration(hours: 23)));
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.notDue);
      expect(fake.writes, 0);
      s.clock = () => _now.add(const Duration(hours: 1, minutes: 1));
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.written);
      expect(fake.files.keys, ['budget_backup_2026-11-13_1031.json']);
      expect(s.backupState, isA<BackupIdle>().having((b) => b.lastAt, 'lastAt', s.clock()));
      s.clock = () => _now.subtract(const Duration(days: 3)); // phone clock set back
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.written);
    });

    test('a new folder backs up at once; nothing runs without a folder', () async {
      final fake = _FakeFolder();
      final s = AppState(backupFolder: fake)..clock = () => _now;
      await s.load(file: _tempFile());
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.notDue);
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.notDue);
      await s.addManual(date: DateTime(2026, 11, 10), amount: 250, isDebit: true, payee: 'DMart');
      expect(await s.autoBackup.chooseFolder(), isTrue);
      await pumpEventQueue();
      expect(fake.files.keys, ['budget_backup_2026-11-13_0930.json']);
    });

    test('a saved import backs up at once, even within 24 hours, in the same format restore accepts', () async {
      final (s, fake, _) = await _setup(lastAt: _now.subtract(const Duration(hours: 1)));
      s.clock = () => _now.add(const Duration(minutes: 5));
      await s.importParsed(
        ParseResult(
          [ParsedRow(DateTime(2026, 11, 11), 'WDL TFR UPI/DR/1/SHOP/YESB/shop@ybl/groc', 90, 0, 1000)],
          bankName: 'SBI',
          accountHint: '6789',
        ),
      );
      await pumpEventQueue();
      expect(fake.files.keys, ['budget_backup_2026-11-13_0935.json']);
      final json = fake.files.values.single;
      expect(jsonDecode(json), isNot(contains('backup'))); // the phone's folder grant is not in backups
      final other = AppState();
      await other.restoreBackup(json);
      expect(other.txns, hasLength(2));
      // an import that adds nothing does not back up
      s.clock = () => _now.add(const Duration(minutes: 9));
      await s.importParsed(ParseResult(const [], bankName: 'SBI', accountHint: '6789'));
      await pumpEventQueue();
      expect(fake.files, hasLength(1));
    });

    test('rotation keeps the newest 7 of the app\'s own files and never touches other files', () async {
      final (s, fake, _) = await _setup();
      for (var d = 1; d <= 8; d++) {
        fake.files['budget_backup_2026-11-${d.toString().padLeft(2, '0')}_0800.json'] = '{}';
      }
      const unrelated = [
        'budget_backup_2026-10-01.json', // the shared ("Share a backup file") name
        'budget_backup_2026-10-01_0800 (1).json',
        'budget_backup_2026-10-01_0800.json.txt',
        'my_budget_backup_2026-10-01_0800.json',
        'notes.txt',
      ];
      for (final n in unrelated) {
        fake.files[n] = 'keep';
      }
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.written);
      final ours = fake.files.keys.where(backupNamePattern.hasMatch).toList()..sort();
      expect(ours, [
        for (var d = 3; d <= 8; d++) 'budget_backup_2026-11-0${d}_0800.json',
        'budget_backup_2026-11-13_0930.json',
      ]);
      expect(ours, hasLength(7));
      expect(
        fake.deleted,
        unorderedEquals(['budget_backup_2026-11-01_0800.json', 'budget_backup_2026-11-02_0800.json']),
      );
      for (final n in unrelated) {
        expect(fake.files[n], 'keep', reason: n);
      }
    });

    test('never two at once: a request while one runs is busy and writes nothing', () async {
      final (s, fake, _) = await _setup();
      fake.blockWrites = Completer<void>();
      final first = s.autoBackup.run(BackupTrigger.manual);
      expect(s.backupState, isA<BackupRunning>());
      await pumpEventQueue();
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.busy);
      fake.blockWrites!.complete();
      expect(await first, BackupResult.written);
      expect(fake.writes, 1);
      expect(s.backupState, isA<BackupIdle>());
    });

    test('no backups before the data has loaded or after a read-only start', () async {
      final fake = _FakeFolder();
      final s = AppState(backupFolder: fake)..clock = () => _now;
      s.applyBackupEvent(const BackupFolderChosen(_dir));
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.notDue); // not loaded
      final f = _tempFile()..writeAsStringSync('{"v":1,"txns":[{"id"');
      final ro = AppState(backupFolder: fake)
        ..renameFile = ((f, _) async => throw const FileSystemException('read-only folder'));
      ro.clock = () => _now;
      await ro.load(file: f);
      expect(ro.loadOutcome, LoadOutcome.readOnly);
      ro.applyBackupEvent(const BackupFolderChosen(_dir));
      expect(await ro.autoBackup.run(BackupTrigger.daily), BackupResult.notDue);
      expect(await ro.autoBackup.run(BackupTrigger.manual), BackupResult.notDue);
      expect(fake.writes, 0);
    });

    test('an empty app never backs up over existing backups', () async {
      final (s, fake, _) = await _setup(withPayment: false);
      fake.files['budget_backup_2026-11-01_0800.json'] = 'good';
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.skippedEmpty);
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.skippedEmpty);
      expect(fake.writes, 0);
      expect(s.backupState, isA<BackupIdle>().having((b) => b.lastAt, 'lastAt', isNull));
      // a previous backup time alone is enough (the folder was emptied by hand)
      final (s2, fake2, _) = await _setup(withPayment: false, lastAt: DateTime(2026, 11, 1));
      expect(await s2.autoBackup.run(BackupTrigger.daily), BackupResult.skippedEmpty);
      expect(fake2.writes, 0);
      // a first backup of an empty app into an empty folder is fine
      final (s3, fake3, _) = await _setup(withPayment: false);
      expect(await s3.autoBackup.run(BackupTrigger.daily), BackupResult.written);
      expect(fake3.files, hasLength(1));
    });

    test('failures: permission lost, folder gone, write error; retried at the next check', () async {
      final (s, fake, _) = await _setup();
      fake.access = FolderAccess.permissionLost;
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.failed);
      expect(s.backupState, isA<BackupFailed>().having((b) => b.failure, 'f', BackupFailure.permissionLost));
      fake.access = FolderAccess.missing;
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.failed);
      expect(s.backupState, isA<BackupFailed>().having((b) => b.failure, 'f', BackupFailure.folderMissing));
      fake
        ..access = FolderAccess.ok
        ..failWrites = true;
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.failed);
      expect(
        s.backupState,
        isA<BackupFailed>()
            .having((b) => b.failure, 'f', BackupFailure.writeFailed)
            .having((b) => b.detail, 'detail', contains('No space')),
      );
      fake.failWrites = false;
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.written);
      expect(s.backupState, isA<BackupIdle>());
    });
  });

  group('review fixes (2026-11-13)', () {
    final ourName = RegExp(r'^budget_backup_\d{4}-\d{2}-\d{2}_\d{4}(-\d+)?\.json$');
    String backupWith(int n) => jsonEncode({
      'v': 1,
      'txns': [
        for (var i = 0; i < n; i++)
          {'id': 'x$i', 'date': '2026-10-0${i + 1}T00:00:00.000', 'amount': 10, 'isDebit': true, 'payee': 'P'},
      ],
    });

    test('a write cut short never leaves a backup-named file; the next run cleans it up', () async {
      final (s, fake, _) = await _setup();
      fake.cutShort = true;
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.failed);
      for (final n in fake.files.keys.where(ourName.hasMatch)) {
        expect(
          jsonDecode(fake.files[n]!),
          isA<Map<String, dynamic>>(),
          reason: '$n is a backup name but not a whole backup',
        );
      }
      expect(await s.autoBackup.listBackups(), isEmpty);
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.written);
      expect(fake.files.keys, ['budget_backup_2026-11-13_0930.json']); // the leftover partial file is gone
      expect(jsonDecode(fake.files.values.single), containsPair('v', 1));
    });

    test('a second backup in the same minute never replaces the first', () async {
      final (s, fake, _) = await _setup();
      fake.files['budget_backup_2026-11-13_0930.json'] = backupWith(3);
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.written);
      expect(fake.files['budget_backup_2026-11-13_0930.json'], backupWith(3));
      expect(fake.files.keys.where(ourName.hasMatch), hasLength(2));
    });

    test('after a startedEmpty start, automatic backups wait for "Back up now" or a restore', () async {
      Future<AppState> startedEmpty(_FakeFolder fake) async {
        final f = _tempFile()..writeAsStringSync('{"v":1,"txns":[{"id"');
        final s = AppState(backupFolder: fake)..clock = () => _now;
        await s.load(file: f);
        expect(s.loadOutcome, LoadOutcome.startedEmpty);
        await s.addManual(date: DateTime(2026, 11, 10), amount: 250, isDebit: true, payee: 'DMart');
        s.applyBackupEvent(const BackupFolderChosen(_dir));
        return s;
      }

      final fake = _FakeFolder();
      final s = await startedEmpty(fake);
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.notDue);
      expect(await s.autoBackup.run(BackupTrigger.afterImport), BackupResult.notDue);
      expect(fake.writes, 0);
      expect(await s.autoBackup.run(BackupTrigger.manual), BackupResult.written);
      s.clock = () => _now.add(const Duration(hours: 25));
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.written);

      final fake2 = _FakeFolder();
      final s2 = await startedEmpty(fake2);
      final full = AppState();
      for (var i = 1; i <= 4; i++) {
        await full.addManual(date: DateTime(2026, 10, i), amount: 10, isDebit: true, payee: 'Shop $i');
      }
      await s2.restoreBackup(full.exportBackup());
      expect(await s2.autoBackup.run(BackupTrigger.daily), BackupResult.written);
    });

    test('rotation keeps the newest backup with more payments than the new one', () async {
      final (s, fake, _) = await _setup(); // 1 payment
      for (var d = 1; d <= 8; d++) {
        fake.files['budget_backup_2026-11-0${d}_0800.json'] = backupWith(d <= 2 ? 5 : 1);
      }
      expect(await s.autoBackup.run(BackupTrigger.daily), BackupResult.written);
      expect(fake.deleted, ['budget_backup_2026-11-01_0800.json']);
      expect(fake.files, contains('budget_backup_2026-11-02_0800.json'));
      expect(fake.files.keys.where(ourName.hasMatch), hasLength(8));
    });

    test('choosing a folder while a backup runs waits for it, then really uses the new folder', () async {
      const drive = BackupFolderRef('content://tree/Drive', 'Drive');
      final (s, fake, _) = await _setup();
      fake
        ..blockWrites = Completer<void>()
        ..nextPick = drive;
      final first = s.autoBackup.run(BackupTrigger.manual);
      final chose = s.autoBackup.chooseFolder();
      await pumpEventQueue();
      fake.blockWrites!.complete();
      expect(await first, BackupResult.written);
      expect(await chose, isTrue);
      await pumpEventQueue();
      expect(s.backupState.folder, drive);
    });

    test('an import saved while a backup runs is backed up once that run ends', () async {
      final (s, fake, _) = await _setup();
      fake.blockWrites = Completer<void>();
      final first = s.autoBackup.run(BackupTrigger.daily);
      expect(await s.autoBackup.run(BackupTrigger.afterImport), BackupResult.busy);
      fake.blockWrites!.complete();
      await first;
      s.clock = () => _now.add(const Duration(minutes: 1));
      await pumpEventQueue();
      expect(fake.writes, 2);
      expect(s.backupState, isA<BackupIdle>());
    });
  });

  group('the `backup` key in the data file', () {
    test('round-trips folder, time and failure; a running backup loads as idle', () async {
      final (s, fake, f) = await _setup(lastAt: DateTime(2026, 11, 12, 8));
      fake.access = FolderAccess.permissionLost;
      await s.autoBackup.run(BackupTrigger.manual);
      await s.save(); // queued behind the save the failure made
      final back = AppState();
      await back.load(file: f);
      expect(
        back.backupState,
        isA<BackupFailed>()
            .having((b) => b.folder, 'folder', _dir)
            .having((b) => b.lastAt, 'lastAt', DateTime(2026, 11, 12, 8))
            .having((b) => b.failure, 'failure', BackupFailure.permissionLost),
      );
      expect(BackupState.fromJson(const BackupRunning(_dir, null).toJson()), isA<BackupIdle>());
    });

    test(
      'old files load unchanged with no folder; malformed values are ignored; foreign files still rejected',
      () async {
        final f = _tempFile()..writeAsStringSync(File('test/fixtures/v106_data.json').readAsStringSync());
        final s = AppState();
        await s.load(file: f);
        expect(s.loadOutcome, LoadOutcome.ok);
        expect(s.backupState, isA<BackupNotConfigured>());
        expect(s.toJson(), isNot(contains('backup')));
        for (final bad in [
          'x',
          {'uri': 5},
          {'uri': '', 'name': 'x'},
          {'name': 'x'},
        ]) {
          expect(BackupState.fromJson(bad), isA<BackupNotConfigured>(), reason: '$bad');
        }
        expect(
          BackupState.fromJson({'uri': 'u', 'name': 'n', 'lastAt': 'soon', 'failure': 'meteor'}),
          isA<BackupIdle>().having((b) => b.lastAt, 'lastAt', isNull),
        );
        final (keep, _, _) = await _setup();
        await expectLater(
          keep.restoreBackup(jsonEncode({'backup': _dir.uri, 'txns': <Object>[]})),
          throwsA(isA<FormatException>()),
        );
        expect(keep.txns, hasLength(1));
      },
    );

    test('restoring a backup keeps this phone\'s folder setting', () async {
      final (s, _, _) = await _setup(lastAt: DateTime(2026, 11, 12));
      await s.restoreBackup(
        jsonEncode({
          'v': 1,
          'txns': <Object>[],
          'backup': {'uri': 'content://elsewhere', 'name': 'Elsewhere'},
        }),
      );
      expect(s.backupState.folder, _dir);
      expect(s.backupState.lastAt, DateTime(2026, 11, 12));
    });
  });

  group('More → Backup', () {
    Future<void> openMore(WidgetTester tester, AppState s, {ThemeMode mode = ThemeMode.dark}) async {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: BudgetApp(themeMode: mode),
        ),
      );
      await tester.pumpAndSettle();
      tester.state<HomeShellState>(find.byType(HomeShell)).go(4);
      await tester.pumpAndSettle();
    }

    final more = find.descendant(of: find.byType(MoreScreen), matching: find.byType(Scrollable)).first;

    testWidgets('failure shows a banner; "Choose folder again" re-picks, backs up and clears it', (tester) async {
      late AppState s;
      late _FakeFolder fake;
      await tester.runAsync(() async {
        (s, fake, _) = await _setup(lastAt: DateTime(2026, 11, 10, 7, 5));
        fake.access = FolderAccess.permissionLost;
        await s.autoBackup.run(BackupTrigger.daily);
      });
      await openMore(tester, s);
      expect(find.text(BackupProblemBanner.permissionTitle), findsOneWidget);
      expect(find.textContaining('Last backup: 10 Nov 2026, 07:05'), findsOneWidget);
      fake.access = FolderAccess.ok;
      await tester.runAsync(() async {
        await tester.tap(find.text(BackupProblemBanner.chooseAgain));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.text(BackupProblemBanner.permissionTitle), findsNothing);
      expect(s.backupState, isA<BackupIdle>().having((b) => b.lastAt, 'lastAt', _now));
      expect(fake.files.keys, contains('budget_backup_2026-11-13_0930.json'));
    });

    testWidgets('restore offers the folder\'s backups, newest first, and restores the chosen one', (tester) async {
      late AppState s;
      late _FakeFolder fake;
      await tester.runAsync(() async {
        (s, fake, _) = await _setup();
        fake.files['budget_backup_2026-11-01_0800.json'] = jsonEncode({'v': 1, 'txns': <Object>[]});
        fake.files['budget_backup_2026-11-02_0800.json'] = 'not json';
        fake.files['notes.txt'] = 'x';
      });
      await openMore(tester, s);
      await tester.scrollUntilVisible(find.text('Restore from backup'), 100, scrollable: more);
      await tester.drag(more, const Offset(0, -150));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Restore from backup'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      final names = tester.widgetList<Text>(find.textContaining('budget_backup_')).map((t) => t.data).toList();
      expect(names, ['budget_backup_2026-11-02_0800.json', 'budget_backup_2026-11-01_0800.json']);
      expect(find.text('notes.txt'), findsNothing);
      await tester.runAsync(() async {
        await tester.tap(find.text('budget_backup_2026-11-02_0800.json'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Not a valid backup'), findsOneWidget); // validation unchanged
      expect(s.txns, hasLength(1));
    });

    // Renders at the owner's phone size in both themes and at a small phone with large text. Overflow errors
    // fail these tests whether or not SHOTS is set.
    for (final (name, size, text, mode) in [
      ('412_dark', const Size(412, 915), 1.5, ThemeMode.dark),
      ('412_light', const Size(412, 915), 1.5, ThemeMode.light),
      ('360_dark', const Size(360, 640), 1.5, ThemeMode.dark),
      ('360_light', const Size(360, 640), 1.5, ThemeMode.light),
    ]) {
      testWidgets('Backup section renders ($name)', (tester) async {
        await tester.runAsync(_loadFonts);
        tester.view.devicePixelRatio = 2.625;
        tester.view.physicalSize = size * 2.625;
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        late AppState s;
        late _FakeFolder fake;
        await tester.runAsync(() async {
          (s, fake, _) = await _setup(lastAt: DateTime(2026, 11, 12, 21, 4));
          fake.access = FolderAccess.missing;
          await s.autoBackup.run(BackupTrigger.manual);
        });
        await openMore(tester, s, mode: mode);
        Future<void> shot(String what) async {
          if (_shots) await expectLater(find.byType(BudgetApp), matchesGoldenFile('shots/backup_${what}_$name.png'));
        }

        await shot('banner');
        await tester.scrollUntilVisible(find.text('Back up now'), 100, scrollable: more);
        await tester.ensureVisible(find.text('Backup folder'));
        await tester.drag(more, const Offset(0, 60));
        await tester.pumpAndSettle();
        await shot('section');
        s.applyBackupEvent(const BackupFolderChosen(BackupFolderRef('content://x', 'New folder')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.textContaining('None yet'), -100, scrollable: more);
        expect(find.text('None yet\nDaily and after each import; the newest 7 are kept'), findsOneWidget);
        final none = AppState(backupFolder: _FakeFolder());
        await tester.runAsync(() async {
          await none.load(file: _tempFile());
          await none.setOnboarded();
        });
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: none,
            child: BudgetApp(themeMode: mode),
          ),
        );
        await tester.pumpAndSettle();
        tester.state<HomeShellState>(find.byType(HomeShell)).go(4);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Choose backup folder'), 100, scrollable: more);
        await tester.ensureVisible(find.text('Choose backup folder'));
        await tester.drag(more, const Offset(0, 60));
        await tester.pumpAndSettle();
        await shot('not_configured');
      });
    }
  });
}

Future<void> _loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter-sdk/flutter'}/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Light.ttf', 'Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    roboto.addFont(Future.value(ByteData.sublistView(File('$dir/$f').readAsBytesSync())));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons');
  icons.addFont(Future.value(ByteData.sublistView(File('$dir/MaterialIcons-Regular.otf').readAsBytesSync())));
  await icons.load();
}
