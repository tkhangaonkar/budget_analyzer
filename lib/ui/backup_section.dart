// More → Backup: the automatic backup folder, its status, "Back up now", the failure banner and restoring
// from the folder (owner request 2026-11-13, docs/wiki/persistence-and-backups.md).
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/backup.dart';
import 'theme.dart';

String _when(DateTime t) => DateFormat('d MMM y, HH:mm').format(t);

/// Opens the system folder picker and makes the choice the backup folder (a backup follows at once).
Future<void> chooseBackupFolder(BuildContext context, AppState s) async {
  try {
    await s.autoBackup.chooseFolder();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open the folder picker: $e')));
    }
  }
}

Future<void> _backUpNow(BuildContext context, AppState s) async {
  final r = await s.autoBackup.run(BackupTrigger.manual);
  if (!context.mounted) return;
  final msg = switch (r) {
    BackupResult.written => 'Backup saved to ${s.backupState.folder?.name ?? 'the folder'}',
    BackupResult.skippedEmpty => 'Nothing to back up: there are no payments, and the folder already has a backup',
    BackupResult.busy => 'A backup is already running',
    BackupResult.notDue => 'Backups are off while changes are not being saved',
    BackupResult.failed => null, // the banner says why
  };
  if (msg != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// The "Backup" section of More.
class BackupSection extends StatelessWidget {
  const BackupSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final b = s.backupState;
    final running = b is BackupRunning;
    final folder = b.folder;
    return GlassSection(
      title: 'Backup',
      children: [
        GlassListTile(
          icon: Icons.folder_outlined,
          title: folder == null ? 'Choose backup folder' : 'Backup folder',
          subtitle: folder == null ? 'For daily automatic backups, e.g. Downloads or a Drive folder' : folder.name,
          subtitleMaxLines: 4,
          enabled: !running,
          onTap: () => chooseBackupFolder(context, s),
        ),
        if (folder != null) ...[
          GlassListTile(
            icon: Icons.history,
            color: b is BackupFailed ? t.danger : t.success,
            title: switch (b) {
              BackupRunning() => 'Backing up…',
              BackupFailed() => 'Last backup failed',
              _ => 'Last backup',
            },
            subtitle: [
              b.lastAt == null ? 'None yet' : _when(b.lastAt!),
              'Daily and after each import; the newest ${AutoBackup.keep} are kept',
            ].join('\n'),
            subtitleMaxLines: 4,
          ),
          GlassListTile(
            icon: Icons.backup_outlined,
            color: t.accent,
            title: 'Back up now',
            enabled: !running && s.backupAllowed,
            onTap: () => _backUpNow(context, s),
          ),
        ],
      ],
    );
  }
}

/// Shown when the last automatic backup failed, until a backup works or another folder is chosen.
class BackupProblemBanner extends StatelessWidget {
  const BackupProblemBanner({super.key});

  static const permissionTitle = 'Backups stopped: no access to the backup folder';
  static const missingTitle = 'Backups stopped: the backup folder is gone';
  static const writeTitle = 'The last backup could not be saved';
  static const chooseAgain = 'Choose folder again';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final b = s.backupState;
    if (b is! BackupFailed) return const SizedBox.shrink();
    final t = AppTokens.of(context);
    final last = b.lastAt == null ? 'No backup has been saved yet.' : 'Last backup: ${_when(b.lastAt!)}.';
    final (title, detail) = switch (b.failure) {
      BackupFailure.permissionLost => (
        permissionTitle,
        'The app lost permission to write to "${b.folder.name}". $last',
      ),
      BackupFailure.folderMissing => (missingTitle, '"${b.folder.name}" could not be found. $last'),
      BackupFailure.writeFailed => (
        writeTitle,
        '${b.detail == null ? '' : '${b.detail}. '}It is tried again daily and after each import. $last',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s3, AppTokens.s4, AppTokens.s2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(icon: Icons.cloud_off_outlined, color: t.danger, size: 36),
                const SizedBox(width: AppTokens.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: t.title.copyWith(fontSize: 14)),
                      const SizedBox(height: AppTokens.s1),
                      Text(detail, style: t.caption.copyWith(color: t.textMid)),
                    ],
                  ),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                icon: const Icon(Icons.folder_open_outlined, size: 20),
                label: const Text(chooseAgain),
                onPressed: () => chooseBackupFolder(context, s),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Restore from backup": with a backup folder, offers its backups (newest first) and "Choose another file";
/// without one, opens the file picker. The chosen file goes through [AppState.restoreBackup] unchanged.
Future<void> restoreFromBackup(BuildContext context, AppState s) async {
  List<BackupFile> files = const [];
  if (s.backupState.folder != null) {
    try {
      files = await s.autoBackup.listBackups();
    } catch (e) {
      debugPrint('Could not list the backup folder: $e');
    }
  }
  if (!context.mounted) return;
  String? json;
  if (files.isNotEmpty) {
    final choice = await showGlassSheet<BackupFile?>(
      context: context,
      builder: (c) => _RestoreSheet(files: files, folder: s.backupState.folder?.name ?? ''),
    );
    if (choice == null || !context.mounted) return;
    if (choice.uri.isNotEmpty) {
      try {
        json = utf8.decode(await s.autoBackup.folder.read(choice.uri));
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not read ${choice.name}: $e')));
        }
        return;
      }
    }
  }
  if (json == null) {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
    if (picked.isEmpty) return;
    json = utf8.decode(await picked.first.xFile.readAsBytes());
  }
  try {
    await s.restoreBackup(json);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Backup restored')));
    }
  } on SaveFailure catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Not a valid backup: $e')));
    }
  }
}

/// "Choose another file" in the restore sheet.
const _otherFile = BackupFile('', '');

class _RestoreSheet extends StatelessWidget {
  final List<BackupFile> files;
  final String folder;
  const _RestoreSheet({required this.files, required this.folder});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: AppTokens.s1, bottom: AppTokens.s1),
          child: Text('Restore from backup', style: t.title.copyWith(fontSize: 20)),
        ),
        Padding(
          padding: const EdgeInsets.only(left: AppTokens.s1, bottom: AppTokens.s4),
          child: Text('Replaces all data in the app with the backup. From "$folder":', style: t.body),
        ),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final f in files)
                GlassListTile(
                  icon: Icons.description_outlined,
                  title: f.name,
                  subtitleMaxLines: 1,
                  onTap: () => Navigator.pop(context, f),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.s3),
        GlassCard(
          padding: EdgeInsets.zero,
          child: GlassListTile(
            icon: Icons.folder_open_outlined,
            color: t.accent,
            title: 'Choose another file',
            onTap: () => Navigator.pop(context, _otherFile),
          ),
        ),
      ],
    );
  }
}
