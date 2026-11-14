// More → "Payment reminder": the POP nudge switch, the step to Android's notification access screen, and
// the state of that access (docs/wiki/capture-without-pdf.md, feature 1).
import 'package:flutter/material.dart';

import '../data/nudge_host.dart';
import '../logic/nudge.dart';
import 'theme.dart';

class NudgeSection extends StatefulWidget {
  /// Shown after the section, only when the section shows (so non-Android runs keep their spacing).
  final Widget gap;
  const NudgeSection({super.key, required this.gap});
  @override
  State<NudgeSection> createState() => _NudgeSectionState();
}

class _NudgeSectionState extends State<NudgeSection> with WidgetsBindingObserver {
  NudgeStatus? _status;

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

  // The owner comes back from the system screen: show the new access state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await nudgeHost.status();
    if (mounted) setState(() => _status = s);
  }

  Future<void> _setEnabled(bool v) async {
    await nudgeHost.setEnabled(v);
    // First time on without access: send the owner straight to the system screen.
    if (v && _status?.accessGranted == false) await nudgeHost.openAccessSettings();
    await _refresh();
  }

  Future<void> _editPackage() async {
    final st = _status;
    if (st == null) return;
    final ctl = TextEditingController(text: st.package == st.defaultPackage ? '' : st.package);
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('POP app id'),
        content: TextField(
          controller: ctl,
          autocorrect: false,
          decoration: InputDecoration(hintText: st.defaultPackage, helperText: 'Leave empty for the default'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    ctl.dispose();
    if (v == null) return;
    await nudgeHost.setPackage(v);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final st = _status;
    if (st == null) return const SizedBox.shrink(); // no phone side (not Android)
    final t = AppTokens.of(context);
    final phase = nudgePhase(enabled: st.enabled, accessGranted: st.accessGranted);
    return Column(
      children: [
        GlassSection(
          title: 'Payment reminder',
          children: [
            GlassListTile(
              icon: Icons.notifications_active_outlined,
              color: t.accent,
              title: 'Remind me after a POP payment',
              subtitle:
                  'When POP shows a notification, this app shows "Looks like you just paid – tap to add". '
                  'It only notices that a POP notification arrived; it never reads or keeps what it says.',
              subtitleMaxLines: 5,
              onTap: () => _setEnabled(!st.enabled),
              trailing: Switch(value: st.enabled, onChanged: _setEnabled),
            ),
            GlassListTile(
              icon: st.accessGranted ? Icons.check_circle_outline : Icons.settings_outlined,
              color: st.accessGranted ? t.success : (phase == NudgePhase.needsAccess ? t.danger : null),
              title: st.accessGranted ? 'Notification access: allowed' : 'Notification access: not allowed',
              subtitle: switch (phase) {
                NudgePhase.needsAccess => 'Tap here, then switch on Budget Analyzer in the list that opens.',
                NudgePhase.active =>
                  st.postAllowed ? 'Working.' : 'Allow notifications for this app in Android settings.',
                NudgePhase.off =>
                  st.accessGranted
                      ? 'Allowed, but the reminder is switched off.'
                      : 'Needed once, when you switch the reminder on.',
              },
              subtitleMaxLines: 3,
              onTap: nudgeHost.openAccessSettings,
            ),
            GlassListTile(
              icon: Icons.apps_outlined,
              title: 'POP app id',
              subtitle: st.package == st.defaultPackage ? '${st.package} (default)' : st.package,
              onTap: _editPackage,
            ),
          ],
        ),
        widget.gap,
      ],
    );
  }
}
