// Automatic backups to a folder the owner picks (owner request 2026-11-13, docs/wiki/persistence-and-backups.md).
//
// The folder is reached through Android's Storage Access Framework (SAF): the owner picks it once in the system
// folder picker and the app keeps a persisted URI permission, so no storage or internet permission is needed.
// [BackupFolder] hides SAF so tests can fake it. [BackupState] is the one state machine; [BackupState.next] is
// its only transition function and [AppState.applyBackupEvent] the only place that applies it.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';

/// A folder the owner picked: its SAF tree URI and the name the picker showed.
@immutable
class BackupFolderRef {
  final String uri;
  final String name;
  const BackupFolderRef(this.uri, this.name);

  @override
  bool operator ==(Object other) => other is BackupFolderRef && other.uri == uri && other.name == name;
  @override
  int get hashCode => Object.hash(uri, name);
}

/// A file in the backup folder.
@immutable
class BackupFile {
  final String uri;
  final String name;
  const BackupFile(this.uri, this.name);
}

/// The folder as the app can reach it right now.
enum FolderAccess { ok, permissionLost, missing }

/// The storage layer: SAF on the phone ([SafBackupFolder]), a fake in tests.
abstract class BackupFolder {
  /// Opens the system folder picker; null when the owner cancels. The grant must persist across restarts.
  Future<BackupFolderRef?> pick();

  /// Whether the app may still write to [uri] and the folder is still there.
  Future<FolderAccess> check(String uri);
  Future<List<BackupFile>> list(String uri);

  /// Writes [name] in the folder [uri], replacing a file of that name. Only used for temporary names: a
  /// replaced file is truncated in place, so a write cut short leaves a partial file.
  Future<BackupFile> write(String uri, String name, Uint8List bytes);

  /// Renames the file [fileUri] to [newName] in its folder.
  Future<BackupFile> rename(String fileUri, String newName);
  Future<void> delete(String fileUri);
  Future<Uint8List> read(String fileUri);
}

/// [BackupFolder] on Android, through the saf_util (folder picker, permission, list, delete) and saf_stream
/// (read, write) plugins.
class SafBackupFolder implements BackupFolder {
  final _util = SafUtil();
  final _stream = SafStream();

  @override
  Future<BackupFolderRef?> pick() async {
    final d = await _util.pickDirectory(writePermission: true, persistablePermission: true);
    return d == null ? null : BackupFolderRef(d.uri, d.name);
  }

  @override
  Future<FolderAccess> check(String uri) async {
    if (!await _util.hasPersistedPermission(uri, checkRead: true, checkWrite: true)) {
      return FolderAccess.permissionLost;
    }
    return await _util.exists(uri, true) ? FolderAccess.ok : FolderAccess.missing;
  }

  @override
  Future<List<BackupFile>> list(String uri) async => [
    for (final f in await _util.list(uri))
      if (!f.isDir) BackupFile(f.uri, f.name),
  ];

  @override
  Future<BackupFile> write(String uri, String name, Uint8List bytes) async {
    final f = await _stream.writeFileBytes(uri, name, 'application/octet-stream', bytes, overwrite: true);
    return BackupFile(f.uri.toString(), f.fileName ?? name);
  }

  @override
  Future<BackupFile> rename(String fileUri, String newName) async {
    final f = await _util.rename(fileUri, false, newName);
    return BackupFile(f.uri, f.name);
  }

  @override
  Future<void> delete(String fileUri) => _util.delete(fileUri, false);

  @override
  Future<Uint8List> read(String fileUri) => _stream.readFileBytes(fileUri);
}

/// Why the last backup failed.
enum BackupFailure {
  /// The app no longer has access to the folder (revoked in settings, app data cleared, or a storage app
  /// removed).
  permissionLost,

  /// The folder was deleted or its storage is gone.
  folderMissing,

  /// The folder is there but writing the file failed.
  writeFailed,
}

/// Where automatic backups stand. Persisted in the data file as `backup` ([toJson]); [BackupRunning] is saved
/// as [BackupIdle], so a run cut short by closing the app is retried.
sealed class BackupState {
  const BackupState();

  /// The chosen folder; null before one is chosen.
  BackupFolderRef? get folder => switch (this) {
    BackupNotConfigured() => null,
    BackupIdle(:final folder) || BackupRunning(:final folder) || BackupFailed(:final folder) => folder,
  };

  /// When the last backup was written; null if never (to this folder).
  DateTime? get lastAt => switch (this) {
    BackupNotConfigured() => null,
    BackupIdle(:final lastAt) || BackupRunning(:final lastAt) || BackupFailed(:final lastAt) => lastAt,
  };

  /// The one transition function. Pure, so the rules read in one place:
  /// - Choosing a folder (not while a backup runs) makes it the folder; a different folder starts with no
  ///   backup time, so the next check backs up at once.
  /// - A backup starts from idle or failed, never while one runs (so two never run at once).
  /// - A running backup ends in success (idle, new time), skipped (idle, time unchanged) or failure.
  BackupState next(BackupEvent e) => switch ((this, e)) {
    (BackupRunning(), BackupFolderChosen()) => this,
    (_, BackupFolderChosen(:final folder)) => BackupIdle(folder, folder == this.folder ? lastAt : null),
    (BackupIdle(:final folder, :final lastAt) || BackupFailed(:final folder, :final lastAt), BackupStarted()) =>
      BackupRunning(folder, lastAt),
    (BackupRunning(:final folder), BackupSucceeded(:final at)) => BackupIdle(folder, at),
    (BackupRunning(:final folder, :final lastAt), BackupSkipped()) => BackupIdle(folder, lastAt),
    (BackupRunning(:final folder, :final lastAt), BackupFailedEvent(:final failure, :final detail)) => BackupFailed(
      folder,
      lastAt,
      failure,
      detail,
    ),
    _ => this,
  };

  Map<String, dynamic>? toJson() => switch (this) {
    BackupNotConfigured() => null,
    BackupIdle(:final folder, :final lastAt) || BackupRunning(:final folder, :final lastAt) => {
      'uri': folder.uri,
      'name': folder.name,
      'lastAt': ?lastAt?.toIso8601String(),
    },
    BackupFailed(:final folder, :final lastAt, :final failure, :final detail) => {
      'uri': folder.uri,
      'name': folder.name,
      'lastAt': ?lastAt?.toIso8601String(),
      'failure': failure.name,
      'detail': ?detail,
    },
  };

  /// The saved `backup` value. A file without it (before 2026-11-13), or with a malformed one, has no folder.
  static BackupState fromJson(Object? j) {
    if (j is! Map) return const BackupNotConfigured();
    final uri = j['uri'], name = j['name'];
    if (uri is! String || uri.isEmpty || name is! String) return const BackupNotConfigured();
    final folder = BackupFolderRef(uri, name);
    final lastAt = j['lastAt'] is String ? DateTime.tryParse(j['lastAt'] as String) : null;
    final failure = BackupFailure.values.where((f) => f.name == j['failure']).firstOrNull;
    if (failure == null) return BackupIdle(folder, lastAt);
    return BackupFailed(folder, lastAt, failure, j['detail'] is String ? j['detail'] as String : null);
  }
}

/// No folder chosen yet: nothing is backed up automatically.
class BackupNotConfigured extends BackupState {
  const BackupNotConfigured();
}

class BackupIdle extends BackupState {
  @override
  final BackupFolderRef folder;
  @override
  final DateTime? lastAt;
  const BackupIdle(this.folder, this.lastAt);
}

class BackupRunning extends BackupState {
  @override
  final BackupFolderRef folder;
  @override
  final DateTime? lastAt;
  const BackupRunning(this.folder, this.lastAt);
}

class BackupFailed extends BackupState {
  @override
  final BackupFolderRef folder;
  @override
  final DateTime? lastAt;
  final BackupFailure failure;

  /// The error, in a few words, for a write failure.
  final String? detail;
  const BackupFailed(this.folder, this.lastAt, this.failure, this.detail);
}

sealed class BackupEvent {
  const BackupEvent();
}

class BackupFolderChosen extends BackupEvent {
  final BackupFolderRef folder;
  const BackupFolderChosen(this.folder);
}

class BackupStarted extends BackupEvent {
  const BackupStarted();
}

class BackupSucceeded extends BackupEvent {
  final DateTime at;
  const BackupSucceeded(this.at);
}

/// Nothing was written (an empty app over existing backups); the folder works.
class BackupSkipped extends BackupEvent {
  const BackupSkipped();
}

class BackupFailedEvent extends BackupEvent {
  final BackupFailure failure;
  final String? detail;
  const BackupFailedEvent(this.failure, [this.detail]);
}

/// What asked for a backup.
enum BackupTrigger {
  /// The app started or came back to the front: backs up when the last backup is over [AutoBackup.every] old.
  daily,

  /// A statement import was saved.
  afterImport,

  /// "Back up now" in More.
  manual,
}

/// How a backup request ended, for the caller (More shows it for "Back up now").
enum BackupResult {
  written,

  /// Not due, no folder, data not loaded, or read-only start: nothing happened.
  notDue,

  /// Another backup is running.
  busy,

  /// The app has no payments and the folder already has a backup, which an empty one must not replace.
  skippedEmpty,
  failed,
}

/// Names of the files the app writes: `budget_backup_YYYY-MM-DD_HHMM.json`, or `..._HHMM-2.json` when that
/// minute's file already exists. Rotation deletes only these (and stale [partialNamePattern] files).
final backupNamePattern = RegExp(r'^budget_backup_\d{4}-\d{2}-\d{2}_\d{4}(-\d+)?\.json$');

/// A backup being written: `<final name>.partial`. It is renamed to the final name only after it was read
/// back and checked, so a write cut short never leaves a backup-named file; a leftover one is deleted.
final partialNamePattern = RegExp(r'^budget_backup_\d{4}-\d{2}-\d{2}_\d{4}(-\d+)?\.json\.partial$');

/// Newest first: by time, then by the -N suffix.
int _newestFirst(BackupFile a, BackupFile b) => _sortKey(b.name).compareTo(_sortKey(a.name));
String _sortKey(String name) {
  final m = RegExp(r'^(.*_\d{4})(?:-(\d+))?\.json$').firstMatch(name);
  if (m == null) return name;
  return '${m.group(1)}#${(m.group(2) ?? '1').padLeft(4, '0')}';
}

/// The number of payments in a backup's JSON, or null when it is not a backup.
int? backupPaymentCount(String json) {
  try {
    final j = jsonDecode(json);
    return j is Map && j['v'] is int && j['txns'] is List ? (j['txns'] as List).length : null;
  } catch (_) {
    return null;
  }
}

String backupFileName(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'budget_backup_${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}_${two(t.hour)}${two(t.minute)}.json';
}

/// What [AutoBackup] needs from the app's data ([AppState] implements it).
abstract class BackupHost {
  BackupState get backupState;
  void applyBackupEvent(BackupEvent e);

  /// Data loaded, and changes are saved (not a read-only start).
  bool get backupAllowed;
  bool get hasPayments;

  /// Automatic backups wait: the app started empty after a problem ([LoadOutcome.startedEmpty]), so its
  /// data is not worth pushing older backups out until the owner restores or taps "Back up now".
  bool get autoBackupsHeld;

  /// "Back up now" worked: automatic backups may run again.
  void releaseAutoBackups();
  String exportBackup();

  /// Throws [FormatException] when [json] is not a backup restore would accept.
  void validateBackup(String json);
  DateTime now();
}

/// Runs backups: decides whether one is due, writes it, keeps the newest [keep] of the app's own files.
class AutoBackup {
  final BackupHost host;
  final BackupFolder folder;
  AutoBackup(this.host, this.folder);

  static const every = Duration(hours: 24);
  static const keep = 7;

  /// The running backup, so a second request while it runs gets the same answer instead of a second run.
  Future<BackupResult>? _current;

  /// An after-import request that came while a backup ran: it runs once more when that one ends.
  bool _importWaiting = false;

  /// Whether [trigger] calls for a backup now (before looking at the folder).
  bool due(BackupTrigger trigger) {
    if (!host.backupAllowed) return false;
    if (trigger != BackupTrigger.manual && host.autoBackupsHeld) return false;
    final s = host.backupState;
    if (s is BackupNotConfigured || s is BackupRunning) return false;
    if (trigger != BackupTrigger.daily) return true;
    final last = s.lastAt;
    if (last == null) return true;
    final age = host.now().difference(last);
    return age > every || age.isNegative; // a clock set back counts as due
  }

  /// Backs up if [trigger] calls for it. Never throws; never runs two at once. Callers need not await it.
  Future<BackupResult> run(BackupTrigger trigger) {
    final running = _current;
    if (running != null) {
      if (trigger == BackupTrigger.afterImport) _importWaiting = true; // newer data: back it up next
      return Future.value(BackupResult.busy);
    }
    if (!due(trigger)) return Future.value(BackupResult.notDue);
    host.applyBackupEvent(const BackupStarted()); // synchronously, so a second call sees BackupRunning
    final f = _run().then((r) {
      if (r == BackupResult.written && trigger == BackupTrigger.manual) host.releaseAutoBackups();
      return r;
    });
    _current = f;
    f.whenComplete(() {
      _current = null;
      if (_importWaiting) {
        _importWaiting = false;
        unawaited(run(BackupTrigger.afterImport));
      }
    });
    return f;
  }

  /// Waits for the running backup, if any.
  Future<void> idle() async {
    while (_current != null) {
      await _current;
    }
  }

  Future<BackupResult> _run() async {
    final s = host.backupState;
    final dir = s.folder;
    if (dir == null) return BackupResult.notDue; // unreachable: started only with a folder
    final List<BackupFile> files;
    try {
      switch (await folder.check(dir.uri)) {
        case FolderAccess.permissionLost:
          host.applyBackupEvent(const BackupFailedEvent(BackupFailure.permissionLost));
          return BackupResult.failed;
        case FolderAccess.missing:
          host.applyBackupEvent(const BackupFailedEvent(BackupFailure.folderMissing));
          return BackupResult.failed;
        case FolderAccess.ok:
      }
      files = await folder.list(dir.uri);
    } catch (e) {
      debugPrint('Backup folder check failed: $e');
      host.applyBackupEvent(BackupFailedEvent(BackupFailure.folderMissing, _short(e)));
      return BackupResult.failed;
    }
    final ours = files.where((f) => backupNamePattern.hasMatch(f.name)).toList();
    // An empty app (a new start after a problem, or everything deleted) must not push good backups out.
    if (!host.hasPayments && (s.lastAt != null || ours.isNotEmpty)) {
      host.applyBackupEvent(const BackupSkipped());
      return BackupResult.skippedEmpty;
    }
    for (final stale in files.where((f) => partialNamePattern.hasMatch(f.name))) {
      await _tryDelete(stale);
    }
    final at = host.now();
    final names = files.map((f) => f.name).where((n) => !partialNamePattern.hasMatch(n)).toSet();
    var name = backupFileName(at);
    for (var n = 2; names.contains(name); n++) {
      name = backupFileName(at).replaceFirst(RegExp(r'\.json$'), '-$n.json'); // never replace a backup
    }
    final json = host.exportBackup();
    final bytes = Uint8List.fromList(utf8.encode(json));
    BackupFile? partial;
    final BackupFile written;
    try {
      partial = await folder.write(dir.uri, '$name.partial', bytes);
      final back = await folder.read(partial.uri);
      if (!listEquals(back, bytes)) throw const FormatException('the file read back differs from what was written');
      host.validateBackup(utf8.decode(back));
      written = await folder.rename(partial.uri, name);
    } catch (e) {
      debugPrint('Backup write failed: $e');
      if (partial != null) await _tryDelete(partial);
      host.applyBackupEvent(BackupFailedEvent(BackupFailure.writeFailed, _short(e)));
      return BackupResult.failed;
    }
    host.applyBackupEvent(BackupSucceeded(at));
    await _rotate(ours, written, backupPaymentCount(json) ?? 0);
    return BackupResult.written;
  }

  Future<void> _tryDelete(BackupFile f) async {
    try {
      await folder.delete(f.uri);
    } catch (e) {
      debugPrint('Could not delete ${f.name}: $e');
    }
  }

  /// Deletes the app's backups beyond the newest [keep] (names sort by time). Only names matching
  /// [backupNamePattern] are ever deleted. The newest older backup with more payments than [written]
  /// ([count]) is kept as well, so a few days of a nearly empty app cannot rotate the last full backup out.
  /// A failed delete or read is logged and left for the next run.
  Future<void> _rotate(List<BackupFile> older, BackupFile written, int count) async {
    final all = [...older.where((f) => f.name != written.name), written]..sort(_newestFirst);
    final extra = all.skip(keep).toList();
    if (extra.isEmpty) return;
    BackupFile? fuller;
    for (final f in all.where((f) => f != written)) {
      try {
        final n = backupPaymentCount(utf8.decode(await folder.read(f.uri)));
        if (n != null && n > count) {
          fuller = f;
          break;
        }
      } catch (e) {
        debugPrint('Could not read ${f.name}: $e');
      }
    }
    for (final old in extra) {
      if (!backupNamePattern.hasMatch(old.name) || identical(old, fuller)) continue;
      await _tryDelete(old);
    }
  }

  /// The app's backups in the folder, newest first, for "Restore from backup".
  Future<List<BackupFile>> listBackups() async {
    final dir = host.backupState.folder;
    if (dir == null) return const [];
    final files = await folder.list(dir.uri);
    return files.where((f) => f.name.startsWith('budget_backup_') && f.name.endsWith('.json')).toList()
      ..sort(_newestFirst);
  }

  /// Opens the folder picker and makes the chosen folder the backup folder; then backs up at once. Returns
  /// false when the owner cancelled.
  Future<bool> chooseFolder() async {
    final picked = await folder.pick();
    if (picked == null) return false;
    await idle(); // a folder cannot change while a backup runs: wait, so the choice really takes effect
    host.applyBackupEvent(BackupFolderChosen(picked));
    unawaited(run(BackupTrigger.manual));
    return true;
  }

  static String _short(Object e) {
    final line = '$e'.split('\n').first;
    return line.length > 100 ? '${line.substring(0, 100)}…' : line;
  }
}
