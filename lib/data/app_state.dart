import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:path_provider/path_provider.dart';

import '../logic/analytics.dart';
import '../logic/categorizer.dart';
import '../logic/missing_money.dart';
import '../logic/sms_parser.dart';
import '../models/models.dart';
import 'backup.dart';
import '../parser/narration.dart';
import '../parser/statement_parser.dart';

class ImportSummary {
  final int added;
  final int duplicates;
  final int merged; // matched with the same payment from another statement
  final DateTime? from, to;
  final int uncategorized;
  final List<String> warnings;
  final String account;
  final bool isUpiApp;
  ImportSummary(
    this.added,
    this.duplicates,
    this.from,
    this.to,
    this.uncategorized,
    this.warnings,
    this.account, {
    this.merged = 0,
    this.isUpiApp = false,
  });
}

/// How [AppState.load] ended (state machine audit 2026-11-13, item 2). Set once, by `AppState._finishLoad`.
/// Whether a load notice is still on screen is a separate flag ([AppState.showLoadNotice]); dismissing it never
/// changes the outcome, and onboarding is decided from the outcome, not from the notice.
enum LoadOutcome {
  /// [AppState.load] has not finished.
  loading,

  /// The data file was read, or there was none and no last good copy either (a new install).
  ok,

  /// There was no data file, but its last good copy (`.bak`) was read.
  recoveredMissing,

  /// The data file could not be read and was kept aside; its last good copy (`.bak`) was read.
  recoveredDamaged,

  /// Neither the data file nor its last good copy could be read. Both were kept aside and the app started
  /// empty. Saving works.
  startedEmpty,

  /// A file that could not be read could not be moved aside either, or the data folder could not be opened.
  /// Saving is off for this run, so nothing overwrites the file; the app says so until it is restarted.
  readOnly;

  bool get recovered => this == recoveredMissing || this == recoveredDamaged;

  /// Changes are written to the data file.
  bool get saves => this != readOnly;
}

/// A change was made in memory but could not be written to the data file. [message] says why, in words.
class SaveFailure implements Exception {
  final String message;
  const SaveFailure(this.message);
  @override
  String toString() => message;
}

/// Normalised VPA local part ("paytmqr60vb6k@ptys" -> "paytmqr60vb6k").
String? _vpaLocal(String? v) {
  if (v == null) return null;
  final t = v.toLowerCase().replaceAll(RegExp(r'[\s…·]|\.{2,}'), '');
  final local = t.split('@').first;
  return local.length < 4 ? null : local;
}

/// Words too common in shop names to show two payments went to the same payee.
const _genericNameTokens = {
  'the',
  'and',
  'store',
  'stores',
  'shop',
  'pvt',
  'ltd',
  'private',
  'limited',
  'llp',
  'general',
  'enterprise',
  'enterprises',
  'traders',
  'trading',
  'services',
  'service',
  'india',
  'mart',
  'retail',
  'centre',
  'center',
  'agency',
  'agencies',
  'upi',
  'payment',
  'payments',
  'bank',
  'shri',
  'shree',
  'sri',
  'new',
  'kirana',
};

Set<String> _nameTokens(String s) =>
    s.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length >= 3 && !_genericNameTokens.contains(w)).toSet();

class _Snapshot {
  final List<Txn> txns;
  final List<SpendCategory> cats;
  final Map<String, String> tags;
  final Map<String, PayeeRule> rules;
  final Map<String, double> budgets;
  final bool lock;
  final bool onboarded;
  final ThemeMode theme;
  final Map<String, String> catNames;
  final Set<String> hiddenCats;
  _Snapshot({
    required this.txns,
    required this.cats,
    required this.tags,
    required this.rules,
    required this.budgets,
    required this.lock,
    required this.onboarded,
    required this.theme,
    required this.catNames,
    required this.hiddenCats,
  });
}

/// All app data, persisted as a single JSON file on the device.
class AppState extends ChangeNotifier implements BackupHost {
  /// [backupFolder] replaces the phone's folder access (SAF) in tests.
  AppState({this._backupFolder});
  final BackupFolder? _backupFolder;

  /// Automatic backups to the folder chosen in More ([backupState]).
  late final AutoBackup autoBackup = AutoBackup(this, _backupFolder ?? SafBackupFolder());

  /// Automatic backups: the folder, the last backup and the last failure. Saved as `backup` in the data file
  /// (not in backups: a folder grant belongs to this phone). Changed only by [applyBackupEvent].
  @override
  BackupState backupState = const BackupNotConfigured();
  final List<Txn> txns = [];

  /// The SBI alert SMS judged so far, oldest first, at most [smsMemoryLimit]: parsed fields only, never the
  /// text. They are the anchors for "missing money" ([judgeSms]). Saved as `sms` in the data file, not in
  /// backups: they describe this phone's SMS stream, and a restore keeps them.
  final List<SmsRecord> smsLog = [];
  final List<SpendCategory> customCategories = [];
  final Map<String, String> userTags = {}; // tag -> category (overrides defaults)
  final Map<String, PayeeRule> payeeRules = {};
  final Map<String, double> budgets = {}; // category id or '__total' -> monthly limit
  bool appLock = false;

  /// Names the owner gave built-in categories (id -> name), saved as `catNames`. Built-in categories are
  /// never written to the data file themselves; only these overrides are.
  final Map<String, String> builtinNames = {};

  /// Built-in categories hidden from the category pickers, saved as `hiddenCats`. Payments already in a
  /// hidden category keep showing it.
  final Set<String> hiddenCategories = {};

  /// Built-in categories that cannot be hidden: Other is where deleted categories' payments go by
  /// default, and Uncategorized is "needs a category" (it cannot be renamed either).
  static const fixedCategories = {uncategorized, 'other'};

  /// Today's date and time for features that read the clock, such as voice drafts' "yesterday". Tests and
  /// screenshots set a fixed clock so their results do not change from day to day. Not saved.
  DateTime Function() clock = DateTime.now;

  /// The first-run welcome screen was finished or skipped. Saved as `onboarded`; a data file without
  /// the key comes from a build before the welcome screen, so its owner is not new.
  bool onboarded = false;

  /// Dark, light or follow the system (More → Appearance). Saved as `theme` ("dark", "light", "system");
  /// a file without the key, or with an unknown value, is dark, the app's default (docs/PLAN.md B1).
  ThemeMode themeMode = ThemeMode.dark;

  /// How loading the data file ended ([LoadOutcome]); [loadDetail] says what happened, in words.
  LoadOutcome loadOutcome = LoadOutcome.loading;
  String? loadDetail;
  bool _loadNoticeDismissed = false;

  /// Why the last write of the data file failed; null once a write succeeds. Shown as a banner.
  String? saveError;

  bool get loaded => loadOutcome != LoadOutcome.loading;

  /// The start-up notice (data recovered, or started empty) is showing: it stays until dismissed.
  bool get showLoadNotice =>
      (loadOutcome.recovered || loadOutcome == LoadOutcome.startedEmpty) && !_loadNoticeDismissed;

  /// Why changes are not being saved this run (read-only start), or null when they are.
  String? get notSavingReason => loadOutcome.saves ? null : (loadDetail ?? 'the data file could not be opened');

  /// The first-run welcome screen shows: a healthy start with no data and the welcome not finished yet. A
  /// start-up problem never leads there, so dismissing its notice cannot either.
  bool get showWelcome => loadOutcome == LoadOutcome.ok && !onboarded && txns.isEmpty;

  /// The account the screens show, or null for all accounts. Always one of [accounts]: a selection whose
  /// payments are all gone (deleted, cleared, merged, moved, replaced by a restore) reads as all accounts and
  /// is dropped at the next change (state machine audit 2026-11-13, item 1).
  String? get selectedAccount =>
      _selectedAccount != null && txns.any((t) => t.account == _selectedAccount) ? _selectedAccount : null;
  String? _selectedAccount;
  List<String> lastImportDebug = const []; // what the reader saw in the last PDF (not saved)

  File? _file;

  /// Renames a file; tests replace it to make moving a bad data file aside fail. Not saved.
  @visibleForTesting
  Future<File> Function(File f, String path) renameFile = (f, path) => f.rename(path);

  // ---------- derived ----------
  /// Every category: the built-in ones (with the owner's names) and the custom ones, hidden ones included.
  List<SpendCategory> get categories => [
    for (final c in defaultCategories)
      switch (builtinNames[c.id]) {
        final String name => SpendCategory.builtin(c.id, name, c.icon),
        null => c,
      },
    ...customCategories,
  ];

  /// The categories offered in pickers: [categories] without the hidden ones.
  List<SpendCategory> get pickableCategories => categories.where((c) => !hiddenCategories.contains(c.id)).toList();

  static bool isBuiltinCategory(String id) => defaultCategories.any((c) => c.id == id);
  bool isCustomCategory(String id) => customCategories.any((c) => c.id == id);
  Map<String, SpendCategory> get categoryById => {for (final c in categories) c.id: c};
  SpendCategory cat(String id) => categoryById[id] ?? defaultCategories.last;
  Map<String, String> get tags => {...defaultTags, ...userTags};
  Categorizer get categorizer => Categorizer(tags: tags, payeeRules: payeeRules);

  List<String> get accounts => (txns.map((t) => t.account).toSet().toList()..sort());

  List<Txn> get visibleTxns {
    final a = selectedAccount; // read once: the getter scans the payments
    return a == null ? txns : txns.where((t) => t.account == a).toList();
  }

  List<Month> get months {
    final s = visibleTxns.map((t) => Month.of(t.date)).toSet().toList()..sort();
    return s;
  }

  MonthSummary summary(Month m) => MonthSummary.build(m, visibleTxns);

  /// Newest date first. Stable: payments of one day keep their statement order (oldest first), which
  /// `latestBalances` uses to find a day's closing balance. `List.sort` alone is not stable.
  void _sortTxns() {
    final pos = Map<Txn, int>.identity();
    for (final (i, t) in txns.indexed) {
      pos[t] = i;
    }
    txns.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : (pos[a] ?? 0).compareTo(pos[b] ?? 0);
    });
  }

  // ---------- persistence ----------
  /// Loads the data file. Never throws. A file that cannot be read is moved aside to
  /// `budget_data.corrupt-<ts>.json` and the last good copy (`budget_data.json.bak`) is loaded instead. If the
  /// `.bak` is unreadable too it is moved aside to `budget_data.bak-corrupt-<ts>.json`, so no later save can
  /// overwrite either. If a file cannot be moved aside, saving is switched off. [loadOutcome] says which.
  Future<void> load({File? file}) async {
    try {
      final f = file ?? File('${(await getApplicationDocumentsDirectory()).path}/budget_data.json');
      final bak = File('${f.path}.bak');
      String? keptIn; // where the unreadable data file was moved
      if (await f.exists()) {
        try {
          _applyFile(jsonDecode(await f.readAsString()));
          return _finishLoad(LoadOutcome.ok, null, f);
        } catch (e) {
          debugPrint('Failed to load data: $e');
          final aside = await _moveAside(f, 'corrupt');
          if (aside == null) {
            return _finishLoad(
              LoadOutcome.readOnly,
              'your saved data could not be read (${_short(e)}) and could not be moved aside, so it was left as it is',
            );
          }
          keptIn = aside.uri.pathSegments.last;
        }
      }
      if (!await bak.exists()) {
        if (keptIn == null) return _finishLoad(LoadOutcome.ok, null, f); // a new install
        return _finishLoad(
          LoadOutcome.startedEmpty,
          'Your saved data could not be read, so it was kept in $keptIn, and the app started empty. '
          'Restore a backup from More.',
          f,
        );
      }
      try {
        _applyFile(jsonDecode(await bak.readAsString()));
        return keptIn == null
            ? _finishLoad(
                LoadOutcome.recoveredMissing,
                'Your data file was not there, so the last good copy was loaded.',
                f,
              )
            : _finishLoad(
                LoadOutcome.recoveredDamaged,
                'Your saved data could not be read, so it was kept in $keptIn. Restored from the last good copy.',
                f,
              );
      } catch (e) {
        debugPrint('Failed to load .bak: $e');
        final aside = await _moveAside(bak, 'bak-corrupt');
        if (aside == null) {
          return _finishLoad(
            LoadOutcome.readOnly,
            'the last good copy of your data could not be read (${_short(e)}) and could not be moved aside, '
            'so it was left as it is',
          );
        }
        return _finishLoad(
          LoadOutcome.startedEmpty,
          '${keptIn == null ? 'Your data file was not there' : 'Your saved data could not be read (kept in $keptIn)'}'
          ', and the last good copy could not be read either (kept in ${aside.uri.pathSegments.last}). '
          'The app started empty; restore a backup from More.',
          f,
        );
      }
    } catch (e) {
      debugPrint('No data file: $e');
      _finishLoad(LoadOutcome.readOnly, 'your data could not be opened (${_short(e)})');
    }
  }

  /// Applies a data file: its data and, unlike a restored backup, its `backup` setting.
  void _applyFile(Object? j) {
    _apply(_decode(j));
    backupState = BackupState.fromJson(j is Map ? j['backup'] : null);
    smsLog
      ..clear()
      ..addAll(_smsLogFromJson(j is Map ? j['sms'] : null));
  }

  /// The saved `sms` list. Files from before this feature have none; an entry that is malformed is skipped,
  /// never rejected, so a damaged `sms` can not stop the rest of the file from loading.
  static List<SmsRecord> _smsLogFromJson(Object? v) {
    if (v is! List) return [];
    final out = [for (final e in v) ?SmsRecord.fromJson(e)];
    return out.length > smsMemoryLimit ? out.sublist(out.length - smsMemoryLimit) : out;
  }

  /// Judges one parsed SMS against the payments and earlier SMS, stores what must be kept and saves. Returns the
  /// verdict; a flag is shown by the caller. A duplicate or stale SMS changes nothing.
  Future<SmsVerdict> recordSms(SmsRead sms, DateTime at) async {
    final v = judgeSms(sms: sms, at: at, txns: txns, history: smsLog);
    final rec = switch (v) {
      SmsNoAnchor(:final record) => record,
      SmsConsistent(:final record) => record,
      SmsMissing(:final record) => record,
      SmsDuplicate() || SmsStale() => null,
    };
    if (rec == null) return v;
    smsLog.add(rec);
    if (smsLog.length > smsMemoryLimit) smsLog.removeRange(0, smsLog.length - smsMemoryLimit);
    await save();
    return v;
  }

  /// The one place a flag's state changes ([SmsFlagState.next]). Saves when it changed.
  Future<void> applySmsFlagEvent(String key, SmsFlagEvent e) async {
    final i = smsLog.indexWhere((r) => r.key == key);
    final flag = i < 0 ? null : smsLog[i].flag;
    if (flag == null) return;
    final next = flag.state.next(e);
    if (next == flag.state) return;
    smsLog[i] = smsLog[i].withFlag(flag.withState(next));
    await save();
  }

  /// Flags still waiting for the owner, newest first. One whose payment has since appeared in the app (the
  /// owner added it, or a statement brought it) is not shown: the same match the judge uses.
  List<SmsRecord> get openSmsFlags => [
    for (final r in smsLog.reversed)
      if (r.flag?.state == SmsFlagState.open && !_flagResolved(r)) r,
  ];

  bool _flagResolved(SmsRecord r) {
    final f = r.flag;
    if (f == null || !f.equalsSmsAmount) return false;
    final sms = SmsRead(isDebit: r.isDebit, amount: r.amount, balance: r.balance);
    // Payments already counted for any SMS (this one included) do not resolve it.
    final claimed = {for (final o in smsLog) ?o.matchedTxnId};
    return findRecordedPayment(sms, r.at, txns, claimed, notBefore: r.at) != null;
  }

  /// The one place [backupState] changes (see [BackupState.next]). Saves when the saved part changed.
  @override
  void applyBackupEvent(BackupEvent e) {
    final before = backupState;
    final after = before.next(e);
    if (identical(before, after)) return;
    backupState = after;
    if (jsonEncode(before.toJson()) != jsonEncode(after.toJson())) {
      save();
    } else {
      notifyListeners();
    }
  }

  @override
  bool get backupAllowed => loaded && loadOutcome.saves;
  @override
  bool get hasPayments => txns.isNotEmpty;

  /// After a [LoadOutcome.startedEmpty] start, automatic backups wait until a restore or "Back up now".
  bool _autoBackupsReleased = false;
  @override
  bool get autoBackupsHeld => loadOutcome == LoadOutcome.startedEmpty && !_autoBackupsReleased;
  @override
  void releaseAutoBackups() => _autoBackupsReleased = true;
  @override
  void validateBackup(String json) => _decode(jsonDecode(json));
  @override
  DateTime now() => clock();

  /// The one place [loadOutcome] changes. Saving goes to [file] unless the outcome is read-only.
  void _finishLoad(LoadOutcome outcome, String? detail, [File? file]) {
    loadOutcome = outcome;
    loadDetail = detail;
    _loadNoticeDismissed = false;
    _file = outcome.saves ? file : null;
    // The owner had data before: an empty start after a problem is not a first run.
    if (outcome == LoadOutcome.startedEmpty) onboarded = true;
    notifyListeners();
  }

  /// Renames [f] to `budget_data.<tag>-<ts>.json`; null if that fails (the caller then switches saving off,
  /// so the file is never overwritten).
  Future<File?> _moveAside(File f, String tag) async {
    final ts = DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
    final dir = f.parent.path;
    final name = f.uri.pathSegments.last.replaceFirst(RegExp(r'\.json(\.bak)?$'), '');
    try {
      return await renameFile(f, '$dir/$name.$tag-$ts.json');
    } catch (e) {
      debugPrint('Could not move the bad data file aside: $e');
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
    'v': 1,
    'txns': txns.map((t) => t.toJson()).toList(),
    'cats': customCategories.map((c) => c.toJson()).toList(),
    'tags': userTags,
    'rules': payeeRules.map((k, v) => MapEntry(k, v.toJson())),
    'budgets': budgets,
    'lock': appLock,
    'onboarded': onboarded,
    'theme': themeMode.name,
    'catNames': builtinNames,
    'hiddenCats': hiddenCategories.toList()..sort(),
    'backup': ?backupState.toJson(),
    'sms': ?(smsLog.isEmpty ? null : [for (final r in smsLog) r.toJson()]),
  };

  /// Replaces all data with [j]. Throws [FormatException] and changes nothing if [j] is not valid.
  void fromJson(Map<String, dynamic> j) => _apply(_decode(j));

  /// Parses a whole data file into a fresh snapshot, so a bad field cannot leave half-replaced state.
  static _Snapshot _decode(Object? j) {
    if (j is! Map<String, dynamic>) throw const FormatException('Not a Budget Analyzer backup (not a JSON object).');
    if (j['v'] is! int || j['txns'] is! List) {
      throw const FormatException('Not a Budget Analyzer backup (no "v" and "txns").');
    }
    try {
      return _Snapshot(
        txns: (j['txns'] as List).map((e) => Txn.fromJson(e as Map<String, dynamic>)).toList(),
        cats: (j['cats'] as List? ?? []).map((e) => SpendCategory.fromJson(e as Map<String, dynamic>)).toList(),
        tags: {for (final e in (j['tags'] as Map? ?? {}).entries) e.key as String: e.value as String},
        rules: {
          for (final e in (j['rules'] as Map? ?? {}).entries)
            e.key as String: PayeeRule.fromJson(e.value as Map<String, dynamic>),
        },
        budgets: {for (final e in (j['budgets'] as Map? ?? {}).entries) e.key as String: (e.value as num).toDouble()},
        lock: j['lock'] as bool? ?? false,
        onboarded: j['onboarded'] as bool? ?? true,
        theme: themeModeFromJson(j['theme']),
        catNames: _catNamesFromJson(j['catNames']),
        hiddenCats: _hiddenCatsFromJson(j['hiddenCats']),
      );
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Damaged backup: $e');
    }
  }

  void _apply(_Snapshot d) {
    txns
      ..clear()
      ..addAll(d.txns);
    customCategories
      ..clear()
      ..addAll(d.cats);
    userTags
      ..clear()
      ..addAll(d.tags);
    payeeRules
      ..clear()
      ..addAll(d.rules);
    budgets
      ..clear()
      ..addAll(d.budgets);
    appLock = d.lock;
    onboarded = d.onboarded;
    themeMode = d.theme;
    builtinNames
      ..clear()
      ..addAll(d.catNames);
    hiddenCategories
      ..clear()
      ..addAll(d.hiddenCats);
  }

  /// The saved `catNames`: names for built-in categories. Files from before 2026-11-06 have none; entries
  /// that are not a string name for a known built-in category are skipped, not rejected.
  static Map<String, String> _catNamesFromJson(Object? v) => {
    if (v is Map)
      for (final e in v.entries)
        if (e.key is String && isBuiltinCategory(e.key as String) && e.key != uncategorized)
          if (e.value case final String name when name.trim().isNotEmpty) e.key as String: name.trim(),
  };

  /// The saved `hiddenCats`: hidden built-in categories. Unknown ids, Other and Uncategorized are skipped.
  static Set<String> _hiddenCatsFromJson(Object? v) => {
    if (v is List)
      for (final id in v)
        if (id is String && isBuiltinCategory(id) && !fixedCategories.contains(id)) id,
  };

  /// The saved `theme` value as a [ThemeMode]: "light" and "system" as named, anything else dark.
  static ThemeMode themeModeFromJson(Object? v) => switch (v) {
    'light' => ThemeMode.light,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };

  Future<void>? _saving; // the last queued write; null when idle

  /// Writes the data file and tells listeners. Never fails: a failed write is kept in [saveError] (a banner
  /// shows it) and a read-only start shows its own banner. Steps that must know whether their change was
  /// saved use [_persist].
  Future<void> save() => _persist().catchError((Object _) {});

  /// Writes the data file. Saves run one after another, so two quick saves cannot interleave; the previous
  /// file is kept as `budget_data.json.bak`. Throws [SaveFailure] when the write fails or saving is off.
  Future<void> _persist() {
    if (_selectedAccount != null && selectedAccount == null) _selectedAccount = null; // its payments are gone
    notifyListeners();
    final f = _file;
    if (f == null) {
      // Read-only start: say so. Before load() (tests that keep data in memory) there is nothing to write to.
      final reason = notSavingReason;
      return loaded && reason != null
          ? Future.error(SaveFailure('Changes are not being saved: $reason.'))
          : Future.value();
    }
    final String json;
    try {
      json = jsonEncode(toJson());
    } catch (e) {
      _setSaveError(_short(e));
      return Future.error(SaveFailure(_short(e)));
    }
    final prev = _saving;
    final done = (prev == null ? _write(f, json) : prev.then((_) => _write(f, json))).then(
      (_) => _setSaveError(null),
      onError: (Object e) {
        debugPrint('Save failed: $e');
        _setSaveError(_short(e));
        throw SaveFailure(_short(e));
      },
    );
    late final Future<void> tail;
    tail = done.catchError((Object _) {}).whenComplete(() {
      if (identical(_saving, tail)) _saving = null;
    });
    _saving = tail;
    return done;
  }

  /// [e] in a few words for a banner: the OS reason for file errors, the first line otherwise.
  static String _short(Object e) {
    if (e is FileSystemException) return e.osError?.message ?? e.message;
    if (e is FormatException) return 'not valid data';
    final line = '$e'.split('\n').first;
    return line.length > 100 ? '${line.substring(0, 100)}…' : line;
  }

  void _setSaveError(String? e) {
    if (saveError == e) return;
    saveError = e;
    notifyListeners();
  }

  static Future<void> _write(File f, String json) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    if (await f.exists()) await f.copy('${f.path}.bak');
    await tmp.rename(f.path);
  }

  /// A backup: the data file without this phone's `backup` folder setting.
  @override
  String exportBackup() => const JsonEncoder.withIndent(' ').convert(
    toJson()
      ..remove('backup')
      ..remove('sms'),
  );

  /// Replaces all data with a backup. Throws [FormatException] (and keeps the current data) if
  /// [json] is not a valid Budget Analyzer backup, and [SaveFailure] if the backup was loaded but could not
  /// be saved (a failed write, or saving is off after a read-only start).
  Future<void> restoreBackup(String json) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const FormatException('Not a Budget Analyzer backup (not JSON).');
    }
    _apply(_decode(decoded));
    releaseAutoBackups(); // restored data is worth backing up
    try {
      await _persist();
    } on SaveFailure catch (e) {
      throw SaveFailure('The backup is shown for now but could not be saved. $e');
    }
  }

  // ---------- import ----------
  NarrationInfo infoFor(ParsedRow row) {
    final base = parseNarration(row.narration);
    if (row.payee == null && row.upiId == null && row.note == null) return base;
    final note = row.note == null || isDefaultNote(row.note!) ? base.note : row.note!.toLowerCase();
    return NarrationInfo(
      payee: row.payee != null ? titleCase(row.payee!) : base.payee,
      upiId: row.upiId ?? base.upiId,
      upiRef: base.upiRef ?? row.ref,
      note: note,
      rawNote: row.note ?? base.rawNote,
      isUpi: true,
    );
  }

  NarrationInfo infoOf(Txn t) => NarrationInfo(payee: t.payee, upiId: t.upiId, note: t.note, isUpi: t.upiId != null);

  /// Finds the same payment already imported from a different kind of statement.
  Txn? _findMatch(Txn incoming, Set<Txn> used) {
    Txn? best;
    var bestScore = 0;
    for (final t in txns) {
      if (used.contains(t) || t.source == TxnSource.manual) continue;
      if (t.source == incoming.source) continue; // bank<->app only
      if (t.seenIn.contains(incoming.account)) continue;
      if (t.isDebit != incoming.isDebit || (t.amount - incoming.amount).abs() > 0.009) continue;
      final days = t.date.difference(incoming.date).inHours.abs() / 24;
      if (days > 1.5) continue;
      var score = days < 0.5 ? 1 : 0;
      final a = _vpaLocal(t.upiId), b = _vpaLocal(incoming.upiId);
      if (a != null && b != null) {
        if (a.startsWith(b) || b.startsWith(a)) {
          score += 3;
        } else {
          score -= 2; // different payee ids
        }
      }
      if (_nameTokens(t.payee).intersection(_nameTokens(incoming.payee)).isNotEmpty) score += 2;
      if (score > bestScore) {
        bestScore = score;
        best = t;
      }
    }
    return bestScore >= 2 ? best : null;
  }

  Future<ImportSummary> importParsed(ParseResult r) async {
    final account = r.accountLabel;
    final isApp = r.kind == SourceKind.upiApp;
    final source = isApp ? TxnSource.app : TxnSource.bank;
    final existing = {
      for (final t in txns) ...[t.id, ...t.aliases],
    };
    final c = categorizer;
    var added = 0, dup = 0, unc = 0, merged = 0;
    final seenInFile = <String, int>{};
    final usedMatches = <Txn>{};
    // statement positions continue after every stored one
    var seq = txns.fold(-1, (m, t) => (t.seq ?? -1) > m ? t.seq ?? -1 : m) + 1;
    var twoSided = 0;
    // A row with both a debit and a credit (a reversal printed on one line) becomes two payments, so the
    // credit is not lost; the summary says so (state machine audit 2026-11-13, parser item).
    final sides = [
      for (final row in r.rows)
        if (row.debit > 0 && row.credit > 0) ...[
          (row, true, row.debit),
          (row, false, row.credit),
        ] else
          (row, row.debit > 0, row.debit > 0 ? row.debit : row.credit),
    ];
    for (final row in r.rows) {
      if (row.debit > 0 && row.credit > 0) twoSided++;
    }
    for (final (row, isDebit, amount) in sides) {
      final rowSeq = seq++;
      final info = infoFor(row);
      var id = [
        account,
        row.date.toIso8601String().substring(0, 10),
        amount.toStringAsFixed(2),
        isDebit ? 'D' : 'C',
        row.balance?.toStringAsFixed(2) ?? '',
        info.upiRef ?? info.upiId ?? row.narration.hashCode.toString(),
      ].join('|');
      // Identical rows inside one statement are legit (two ₹10 teas without balance column).
      final n = seenInFile[id] = (seenInFile[id] ?? 0) + 1;
      if (n > 1) id = '$id#$n';
      if (existing.contains(id)) {
        dup++;
        continue;
      }
      final (category, kind) = c.classify(info: info, narration: row.narration, isDebit: isDebit);
      final t = Txn(
        id: id,
        date: row.date,
        amount: amount,
        isDebit: isDebit,
        balance: row.balance,
        narration: row.narration,
        payee: info.payee,
        payeeKey: info.payeeKey,
        upiId: info.upiId,
        note: info.note,
        account: account,
        category: category,
        kind: kind,
        source: source,
        seq: rowSeq,
      );
      existing.add(id);
      final match = _findMatch(t, usedMatches);
      if (match != null) {
        usedMatches.add(match);
        _merge(match, t);
        merged++;
        continue;
      }
      if (category == uncategorized && isDebit) unc++;
      txns.add(t);
      added++;
    }
    _sortTxns();
    // A statement that brought payments finishes the welcome (the welcome screen's Import marks it no sooner).
    if (added + merged > 0) onboarded = true;
    final warnings = [
      ...r.warnings,
      if (twoSided > 0)
        '$twoSided ${twoSided == 1 ? 'row has' : 'rows have'} both a debit and a credit; '
            'each side was added as its own payment.',
    ];
    try {
      await _persist();
      // A saved import is worth a backup at once (owner request 2026-11-13). Runs in the background.
      if (added + merged > 0) unawaited(autoBackup.run(BackupTrigger.afterImport));
    } on SaveFailure catch (e) {
      warnings.add('These payments are shown but could not be saved. $e');
    }
    final dates = r.rows.map((e) => e.date).toList()..sort();
    return ImportSummary(
      added,
      dup,
      dates.isEmpty ? null : dates.first,
      dates.isEmpty ? null : dates.last,
      unc,
      warnings,
      account,
      merged: merged,
      isUpiApp: isApp,
    );
  }

  /// Combines a bank row and a UPI-app row of the same payment:
  /// amounts/balance/account from the bank, the full note and name from the app.
  void _merge(Txn existing, Txn incoming) {
    final bank = existing.source == TxnSource.bank ? existing : incoming;
    final app = identical(bank, existing) ? incoming : existing;
    existing.aliases.add(incoming.id);
    existing.seenIn.add(incoming.account);
    if (!identical(bank, existing)) {
      // the app row was imported first: it becomes the bank transaction
      existing.aliases.add(existing.id);
      existing
        ..id = bank.id
        ..account = bank.account
        ..balance = bank.balance
        ..seq = bank.seq
        ..narration = bank.narration
        ..source = TxnSource.bank
        ..payeeKey = bank.payeeKey;
      if (!existing.edited) existing.date = bank.date;
    }
    if (!existing.edited) {
      if (app.note != null) existing.note = app.note; // full "coffee" beats SBI's "coff"
      if (app.payee.length > existing.payee.length || existing.payee.toLowerCase().startsWith('upi')) {
        existing.payee = app.payee;
      }
      if ((app.upiId?.length ?? 0) > (existing.upiId?.length ?? 0)) existing.upiId = app.upiId;
    }
    _autoClassify(existing, categorizer);
  }

  /// Gives [t] the categorizer's category and kind, except what the user pinned ([TxnPin]). The one place
  /// automatic categorisation writes to a payment.
  void _autoClassify(Txn t, Categorizer c) {
    if (t.pin.categoryPinned) return;
    final (cat, kind) = c.classify(info: infoOf(t), narration: t.narration, isDebit: t.isDebit);
    t.category = cat;
    if (!t.pin.kindPinned) t.kind = kind;
  }

  /// Adds a transaction typed or spoken by the user.
  Future<Txn> addManual({
    required DateTime date,
    required double amount,
    required bool isDebit,
    required String payee,
    String? note,
    String? category,
    TxnKind? kind,
    String account = 'Cash',
  }) async {
    final info = NarrationInfo(payee: payee.trim().isEmpty ? 'Cash' : payee.trim(), note: note?.trim().toLowerCase());
    final (autoCat, autoKind) = categorizer.classify(info: info, narration: '$payee ${note ?? ''}', isDebit: isDebit);
    final t = Txn(
      id: 'manual|${DateTime.now().microsecondsSinceEpoch}',
      date: date,
      amount: amount,
      isDebit: isDebit,
      balance: null,
      narration: [payee, note].whereType<String>().where((x) => x.trim().isNotEmpty).join(' · '),
      payee: info.payee,
      payeeKey: info.payeeKey,
      upiId: null,
      note: (note?.trim().isEmpty ?? true) ? null : note!.trim(),
      account: account,
      category: category ?? autoCat,
      kind: kind ?? autoKind,
      // An explicit category pins it and the kind; an explicit kind alone (e.g. "own transfer") pins the kind.
      pin: category != null ? TxnPin.categoryAndKind : (kind != null ? TxnPin.kind : TxnPin.none),
      source: TxnSource.manual,
    );
    txns.add(t);
    _sortTxns();
    await save();
    return t;
  }

  /// Edits the basic fields of any transaction.
  Future<void> updateTxn(
    Txn t, {
    required DateTime date,
    required double amount,
    required bool isDebit,
    required String payee,
    String? note,
    required String category,
    required TxnKind kind,
    String? account,
  }) async {
    final newPayee = payee.trim().isEmpty ? t.payee : payee.trim();
    final newNote = (note?.trim().isEmpty ?? true) ? null : note!.trim();
    final newKind = fitKind(isDebit, kind);
    final changedBasics =
        t.date != date || t.amount != amount || t.isDebit != isDebit || t.payee != newPayee || t.note != newNote;
    final pickedCategory = category != t.category, pickedKind = newKind != fitKind(isDebit, t.kind);
    t
      ..date = date
      ..amount = amount
      ..isDebit = isDebit
      ..payee = newPayee
      ..note = newNote
      ..edited = t.edited || changedBasics;
    if (account != null && t.source == TxnSource.manual && account != t.account) {
      // A typed payment is seen only in its own account; keep the two in step.
      t
        ..account = account
        ..seenIn.clear()
        ..seenIn.add(account);
    }
    if (pickedCategory) {
      t.pin = TxnPin.categoryAndKind;
    } else if (pickedKind && !t.pin.kindPinned) {
      t.pin = TxnPin.kind;
    }
    t
      ..category = category
      ..kind = newKind;
    _autoClassify(t, categorizer);
    _sortTxns();
    await save();
  }

  // ---------- edits ----------
  /// Re-runs automatic categorisation for every transaction the user hasn't set by hand.
  void _reclassify({String? onlyPayeeKey}) {
    final c = categorizer;
    for (final t in txns) {
      if (onlyPayeeKey != null && t.payeeKey != onlyPayeeKey) continue;
      _autoClassify(t, c);
    }
  }

  Future<int> setCategory(Txn t, String category, {TxnKind? kind, bool applyToPayee = false}) async {
    if (applyToPayee) {
      final k = kind ?? (t.kind == TxnKind.transfer ? TxnKind.transfer : null);
      payeeRules[t.payeeKey] = PayeeRule(category, k);
      final before = txns.where((x) => x.payeeKey == t.payeeKey && !x.pin.categoryPinned).length;
      _reclassify(onlyPayeeKey: t.payeeKey);
      // the one the user tapped should reflect the choice even if a note overrides
      t.category = category;
      if (kind != null) t.kind = kind;
      t.pin = TxnPin.categoryAndKind;
      await save();
      return before;
    }
    t.category = category;
    if (kind != null) t.kind = kind;
    t.pin = TxnPin.categoryAndKind;
    await save();
    return 1;
  }

  Future<void> setKind(Txn t, TxnKind kind, {bool applyToPayee = false}) async {
    t.kind = kind;
    if (!t.pin.kindPinned) t.pin = TxnPin.kind;
    if (applyToPayee) {
      payeeRules[t.payeeKey] = PayeeRule(t.category, kind);
      for (final x in txns.where((x) => x.payeeKey == t.payeeKey && !x.pin.kindPinned)) {
        if (kind == TxnKind.transfer || x.isDebit == t.isDebit) x.kind = kind;
      }
    }
    await save();
  }

  Future<void> resetTxn(Txn t) async {
    t.pin = TxnPin.none;
    _reclassify(onlyPayeeKey: t.payeeKey);
    await save();
  }

  Future<void> deleteTxn(Txn t) async {
    txns.remove(t);
    await save();
  }

  Future<void> deleteAccount(String account) async {
    txns.removeWhere((t) => t.account == account);
    await save(); // drops the account filter with the account's last payment
  }

  Future<void> setTag(String tag, String? category) async {
    final k = tag.trim().toLowerCase();
    if (k.isEmpty) return;
    if (category == null) {
      userTags.remove(k);
    } else {
      userTags[k] = category;
    }
    _reclassify();
    await save();
  }

  Future<void> removeRule(String payeeKey) async {
    payeeRules.remove(payeeKey);
    _reclassify(onlyPayeeKey: payeeKey);
    await save();
  }

  Future<void> setBudget(String key, double? amount) async {
    if (amount == null || !amount.isFinite || amount <= 0) {
      budgets.remove(key); // "NaN"/"Infinity" would make jsonEncode throw inside save()
    } else {
      budgets[key] = amount;
    }
    await save();
  }

  Future<SpendCategory> addCategory(String name, int color, String icon) async {
    final id = 'c_${DateTime.now().millisecondsSinceEpoch}';
    final c = SpendCategory(id, name, color, icon);
    customCategories.add(c);
    await save();
    return c;
  }

  /// How many payments are in category [id].
  int paymentCount(String id) => txns.where((t) => t.category == id).length;

  /// Changes a category. A custom category takes [name], [color] and [icon]. A built-in one only takes a
  /// [name] (its colour and icon are theme tokens); its default name, or an empty one, clears the override.
  /// Uncategorized cannot be changed.
  Future<void> updateCategory(String id, {required String name, int? color, String? icon}) async {
    final n = name.trim();
    final i = customCategories.indexWhere((c) => c.id == id);
    if (i >= 0) {
      final old = customCategories[i];
      customCategories[i] = SpendCategory(id, n.isEmpty ? old.name : n, color ?? old.color, icon ?? old.icon);
    } else {
      final builtin = defaultCategories.where((c) => c.id == id).firstOrNull;
      if (builtin == null || id == uncategorized) return;
      if (n.isEmpty || n == builtin.name) {
        builtinNames.remove(id);
      } else {
        builtinNames[id] = n;
      }
    }
    await save();
  }

  /// Hides a built-in category from the pickers, or shows it again. Other and Uncategorized are never
  /// hidden; custom categories are deleted instead.
  Future<void> setCategoryHidden(String id, bool hidden) async {
    if (!isBuiltinCategory(id) || fixedCategories.contains(id)) return;
    if (hidden) {
      hiddenCategories.add(id);
    } else {
      hiddenCategories.remove(id);
    }
    await save();
  }

  /// Deletes custom category [id]. Its payments, remembered payees, note tags and budget move to [moveTo]
  /// (Other by default); a budget is added to [moveTo]'s. When [moveTo] is Uncategorized the payments move
  /// but the budget, payee rules and tags are dropped. Returns how many payments moved. Built-in categories cannot be deleted.
  ///
  /// If the change cannot be saved ([SaveFailure]) it is undone, so what the app shows matches the data file
  /// and the delete can be tried again (state machine audit 2026-11-13, item 6).
  Future<int> deleteCategory(String id, {String moveTo = 'other'}) async {
    if (!isCustomCategory(id)) throw ArgumentError.value(id, 'id', 'not a custom category');
    if (moveTo == id || !categoryById.containsKey(moveTo)) throw ArgumentError.value(moveTo, 'moveTo');
    final movedTxns = txns.where((t) => t.category == id).toList();
    final rulesBefore = Map.of(payeeRules), tagsBefore = Map.of(userTags), budgetsBefore = Map.of(budgets);
    final catsBefore = List.of(customCategories);
    for (final t in movedTxns) {
      t.category = moveTo;
    }
    if (moveTo == uncategorized) {
      // A rule or tag pointing at Uncategorized would pin future payments there and skip the merchant
      // keywords, so they are dropped instead (review fix, 2026-11-06).
      payeeRules.removeWhere((_, r) => r.category == id);
      userTags.removeWhere((_, c) => c == id);
    } else {
      payeeRules.updateAll((_, r) => r.category == id ? PayeeRule(moveTo, r.kind) : r);
      userTags.updateAll((_, c) => c == id ? moveTo : c);
    }
    final limit = budgets.remove(id);
    if (limit != null && moveTo != uncategorized) budgets[moveTo] = (budgets[moveTo] ?? 0) + limit;
    customCategories.removeWhere((c) => c.id == id);
    try {
      await _persist();
    } on SaveFailure {
      for (final t in movedTxns) {
        t.category = id;
      }
      payeeRules
        ..clear()
        ..addAll(rulesBefore);
      userTags
        ..clear()
        ..addAll(tagsBefore);
      budgets
        ..clear()
        ..addAll(budgetsBefore);
      customCategories
        ..clear()
        ..addAll(catsBefore);
      notifyListeners();
      rethrow;
    }
    return movedTxns.length;
  }

  Future<void> setOnboarded() async {
    onboarded = true;
    await save();
  }

  /// Hides the start-up notice for this run. [loadOutcome] stays as it was: a read-only start keeps its
  /// banner, and the welcome screen does not come back.
  void dismissLoadNotice() {
    _loadNoticeDismissed = true;
    notifyListeners();
  }

  /// Records what the reader saw in the last PDF (not saved) and tells listeners, so More shows its row.
  void setImportDebug(List<String> lines) {
    lastImportDebug = lines;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    await save();
  }

  Future<void> setAppLock(bool v) async {
    appLock = v;
    await save();
  }

  /// Shows one account's payments, or all (null). An account with no payments selects all.
  void selectAccount(String? a) {
    _selectedAccount = a != null && txns.any((t) => t.account == a) ? a : null;
    notifyListeners();
  }

  Future<void> clearAll() async {
    txns.clear();
    payeeRules.clear();
    smsLog.clear();
    await save();
  }

  /// Notes seen in transactions that don't map to any category yet.
  Map<String, int> get unknownNotes {
    final c = categorizer;
    final out = <String, int>{};
    for (final t in txns) {
      final n = t.note;
      if (n == null) continue;
      if (c.categoryForNote(n) == null) out[n] = (out[n] ?? 0) + 1;
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  String toCsv() {
    final b = StringBuffer('Date,Account,Payee,UPI ID,Note,SpendCategory,Type,Debit,Credit,Balance,Details\n');
    String q(String? s) => '"${(s ?? '').replaceAll('"', '""')}"';
    for (final t in [...txns]..sort((a, b) => a.date.compareTo(b.date))) {
      b.writeln(
        [
          t.date.toIso8601String().substring(0, 10),
          q(t.account),
          q(t.payee),
          q(t.upiId),
          q(t.note),
          q(cat(t.category).name),
          t.kind.name,
          t.isDebit ? t.amount.toStringAsFixed(2) : '',
          t.isDebit ? '' : t.amount.toStringAsFixed(2),
          t.balance?.toStringAsFixed(2) ?? '',
          q(t.narration),
        ].join(','),
      );
    }
    return b.toString();
  }
}
