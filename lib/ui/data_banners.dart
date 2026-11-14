// Start-up and saving banners for the Dashboard and More (state machine audit 2026-11-13, item 2).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/backup.dart';
import '../data/sms_capture.dart';
import '../data/sms_host.dart';
import '../logic/missing_money.dart';
import 'backup_section.dart';
import 'theme.dart';

/// The start-up notice: the data file was missing or damaged and the last good copy was loaded, or nothing
/// could be read and the app started empty ([AppState.showLoadNotice]). It stays until dismissed; dismissing
/// it changes nothing else.
class LoadProblemBanner extends StatelessWidget {
  const LoadProblemBanner({super.key});

  static const recoveredTitle = 'Your data file was damaged — restored from the last good copy';
  static const missingTitle = 'Your data file was missing — restored from the last good copy';
  static const failedTitle = 'Your saved data could not be read';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.showLoadNotice) return const SizedBox.shrink();
    final t = AppTokens.of(context);
    final (title, color) = switch (s.loadOutcome) {
      LoadOutcome.recoveredDamaged => (recoveredTitle, t.warn),
      LoadOutcome.recoveredMissing => (missingTitle, t.warn),
      _ => (failedTitle, t.danger),
    };
    return _Banner(
      icon: Icons.warning_amber_rounded,
      color: color,
      title: title,
      detail: s.loadDetail,
      onDismiss: s.dismissLoadNotice,
    );
  }
}

/// Shown while changes are not reaching the data file: after a read-only start ([AppState.notSavingReason]),
/// for the rest of the run, or after a failed write ([AppState.saveError]) until a later write works. It has
/// no close button: the problem is still there.
class SaveProblemBanner extends StatelessWidget {
  const SaveProblemBanner({super.key});

  static const notSavingTitle = 'Changes are not being saved';
  static const saveFailedTitle = 'Your last change could not be saved';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final (title, detail) = switch ((s.notSavingReason, s.saveError)) {
      (final String reason, _) => (notSavingTitle, '${_capitalised(reason)}. Restart the app to try again.'),
      (null, final String error) => (
        saveFailedTitle,
        '${SaveProblemBanner._capitalised(error)}. Your change stays in the app until you close it; the next change tries to save again.',
      ),
      (null, null) => (null, null),
    };
    if (title == null) return const SizedBox.shrink();
    return _Banner(icon: Icons.save_outlined, color: t.danger, title: title, detail: detail);
  }

  static String _capitalised(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

/// Both banners, each followed by [gap] when it shows, for the top of a screen's list.
List<Widget> dataBanners(AppState s, {required Widget gap}) => [
  if (s.notSavingReason != null || s.saveError != null) ...[const SaveProblemBanner(), gap],
  if (s.showLoadNotice) ...[const LoadProblemBanner(), gap],
  if (s.backupState is BackupFailed) ...[const BackupProblemBanner(), gap],
  for (final r in s.openSmsFlags.take(3)) ...[SmsFlagBanner(record: r), gap],
];

/// "Possible missing payment of Rs X": the balance in an SBI alert SMS is not what the app expects. Tapping it
/// opens the add screen prefilled; the close button dismisses the flag. Nothing is added without Save.
class SmsFlagBanner extends StatelessWidget {
  final SmsRecord record;
  const SmsFlagBanner({super.key, required this.record});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final flag = record.flag;
    if (flag == null) return const SizedBox.shrink();
    return _Banner(
      icon: Icons.sms_outlined,
      color: t.warn,
      title: flagTitle(flag),
      detail: flagDetail(record),
      onTap: () => unawaited(smsCapture?.openFlag(record.key) ?? Future<void>.value()),
      onDismiss: () {
        final s = context.read<AppState>();
        unawaited(s.applySmsFlagEvent(record.key, SmsFlagEvent.dismissed));
        unawaited(smsHost.cancelFlag(record.key));
      },
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? detail;
  final VoidCallback? onDismiss;
  final VoidCallback? onTap;
  const _Banner({
    required this.icon,
    required this.color,
    required this.title,
    this.detail,
    this.onDismiss,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Semantics(
      liveRegion: true,
      child: GlassCard(
        onTap: onTap,
        padding: EdgeInsets.fromLTRB(
          AppTokens.s4,
          AppTokens.s3,
          onDismiss == null ? AppTokens.s4 : AppTokens.s1,
          AppTokens.s3,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBadge(icon: icon, color: color, size: 36),
            const SizedBox(width: AppTokens.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.title.copyWith(fontSize: 14)),
                  if (detail != null) ...[
                    const SizedBox(height: AppTokens.s1),
                    Text(detail!, style: t.caption.copyWith(color: t.textMid)),
                  ],
                ],
              ),
            ),
            if (onDismiss != null)
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                color: t.textMid,
                tooltip: 'Dismiss',
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}
