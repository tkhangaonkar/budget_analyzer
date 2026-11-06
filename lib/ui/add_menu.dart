import 'package:flutter/material.dart';

import 'import_flow.dart';
import 'theme.dart';
import 'txn_edit_screen.dart';
import 'voice_screen.dart';

/// "Add": a glass sheet with three large rows (import a PDF, speak or type, add by hand).
Future<void> showAddMenu(BuildContext context) async {
  final choice = await showGlassSheet<int>(
    context: context,
    builder: (c) {
      final t = AppTokens.of(c);
      Widget option(int i, IconData icon, Color color, String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.s3),
        child: GlassCard(
          padding: EdgeInsets.zero,
          child: GlassListTile(
            icon: icon,
            color: color,
            badgeSize: 44,
            title: title,
            subtitle: subtitle,
            onTap: () => Navigator.pop(c, i),
          ),
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: AppTokens.s1, bottom: AppTokens.s4),
            child: Text('Add payments', style: t.title.copyWith(fontSize: 20)),
          ),
          option(
            0,
            Icons.picture_as_pdf_outlined,
            t.primary,
            'Import statement PDF',
            'Bank (SBI…) or UPI app (POP, PhonePe…) statement',
          ),
          option(1, Icons.mic_none, t.accent, 'Add by voice', '"Spent 250 on groceries at DMart"'),
          option(2, Icons.edit_note, t.success, 'Add manually', 'Cash or anything not in a statement'),
        ],
      );
    },
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case 0:
      await importStatement(context);
    case 1:
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const VoiceScreen()));
    case 2:
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TxnEditScreen()));
  }
}
