import 'package:flutter/material.dart';

import 'import_flow.dart';
import 'txn_edit_screen.dart';
import 'voice_screen.dart';

Future<void> showAddMenu(BuildContext context) async {
  final choice = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.picture_as_pdf)),
            title: const Text('Import statement PDF'),
            subtitle: const Text('Bank (SBI…) or UPI app (POP, PhonePe…) statement'),
            onTap: () => Navigator.pop(c, 0),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.mic)),
            title: const Text('Add by voice'),
            subtitle: const Text('"Spent 250 on groceries at DMart"'),
            onTap: () => Navigator.pop(c, 1),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.edit_note)),
            title: const Text('Add manually'),
            subtitle: const Text('Cash or anything not in a statement'),
            onTap: () => Navigator.pop(c, 2),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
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
