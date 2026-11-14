// More → "Bank SMS alerts": the switch, what is read, and the state of Android's SMS permission
// (docs/wiki/capture-without-pdf.md, feature 3).
import 'package:flutter/material.dart';

import '../data/sms_host.dart';
import '../logic/missing_money.dart';
import 'theme.dart';

class SmsSection extends StatefulWidget {
  /// Shown after the section, only when the section shows (so non-Android runs keep their spacing).
  final Widget gap;
  const SmsSection({super.key, required this.gap});
  @override
  State<SmsSection> createState() => _SmsSectionState();
}

class _SmsSectionState extends State<SmsSection> with WidgetsBindingObserver {
  SmsStatus? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The owner comes back from the permission dialog or Android settings: show the new state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await smsHost.status();
    if (mounted) setState(() => _status = s);
  }

  Future<void> _setEnabled(bool v) async {
    await smsHost.setEnabled(v);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final st = _status;
    if (st == null) return const SizedBox.shrink(); // no phone side (not Android)
    final t = AppTokens.of(context);
    final phase = smsPhase(enabled: st.enabled, permissionGranted: st.permissionGranted);
    return Column(
      children: [
        GlassSection(
          title: 'Bank SMS alerts',
          children: [
            GlassListTile(
              icon: Icons.sms_outlined,
              color: t.accent,
              title: 'Flag missing money from SBI SMS',
              subtitle:
                  'Compares the balance in each new SBI alert with what this app expects. No alert is shown while the app is '
                  'closed; the flag appears the next time you open the app or come back to it.',
              subtitleMaxLines: 6,
              onTap: () => _setEnabled(!st.enabled),
              trailing: Switch(value: st.enabled, onChanged: _setEnabled),
            ),
            const GlassListTile(
              icon: Icons.privacy_tip_outlined,
              title: 'What is read',
              subtitle:
                  'Only new messages from SBI sender names, as they arrive. Only the amount, balance and time are '
                  'kept, never the message text. Old messages are not read, and nothing leaves your phone.',
              subtitleMaxLines: 8,
            ),
            GlassListTile(
              icon: st.permissionGranted ? Icons.check_circle_outline : Icons.settings_outlined,
              color: st.permissionGranted ? t.success : (phase == SmsPhase.needsPermission ? t.danger : null),
              title: st.permissionGranted ? 'SMS permission: allowed' : 'SMS permission: not allowed',
              subtitle: switch (phase) {
                SmsPhase.needsPermission =>
                  'Tap here, then allow SMS for Budget Analyzer in the Permissions list. If SMS is greyed out, go back '
                      'to App info, tap the three-dot menu at the top right, choose "Allow restricted settings", then '
                      'try again.',
                SmsPhase.active =>
                  st.postAllowed
                      ? 'Working. The app only receives new messages as they arrive.'
                      : 'Allow notifications for this app in Android settings to be told when money is missing.',
                SmsPhase.off =>
                  st.permissionGranted
                      ? 'Allowed, but the SMS alerts are switched off.'
                      : 'Asked once, when you switch this on.',
              },
              subtitleMaxLines: 8,
              onTap: smsHost.openAppSettings,
            ),
          ],
        ),
        widget.gap,
      ],
    );
  }
}
