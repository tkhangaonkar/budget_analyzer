import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/app_state.dart';
import '../logic/categorizer.dart';
import '../models/models.dart';
import 'import_flow.dart';
import 'txn_edit_screen.dart';
import 'txn_sheet.dart';
import 'voice_screen.dart';
import 'theme.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  Future<void> _shareFile(BuildContext context, String name, String content) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsString(content);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], subject: name));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: const Text('Import statement PDF'),
            subtitle: const Text('Bank or UPI app statements – any table format'),
            onTap: () => importStatement(context),
          ),
          ListTile(
            leading: const Icon(Icons.mic),
            title: const Text('Add by voice'),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const VoiceScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.edit_note),
            title: const Text('Add transaction manually'),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TxnEditScreen())),
          ),
          if (s.lastImportDebug.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.bug_report_outlined),
              title: const Text('What was read from the last PDF'),
              subtitle: Text(s.lastImportDebug.first),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => ImportDebugScreen(lines: s.lastImportDebug)),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.account_balance),
            title: const Text('Accounts'),
            subtitle: Text(s.accounts.isEmpty ? 'None yet' : s.accounts.join(', ')),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _AccountsPage())),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.sell_outlined),
            title: const Text('Note tags'),
            subtitle: Text(
              s.unknownNotes.isEmpty
                  ? 'Which UPI note goes to which category'
                  : '${s.unknownNotes.length} unknown note(s) to map',
            ),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TagsPage())),
          ),
          ListTile(
            leading: const Icon(Icons.rule),
            title: const Text('Remembered payees'),
            subtitle: Text('${s.payeeRules.length} payee rule(s)'),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _RulesPage())),
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Add a category'),
            onTap: () => _addCategory(context, s),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.table_view),
            title: const Text('Export to CSV (Excel)'),
            enabled: s.txns.isNotEmpty,
            onTap: () => _shareFile(context, 'expenses_$today.csv', s.toCsv()),
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Back up data'),
            subtitle: const Text('Save a backup file to Drive / WhatsApp / Files'),
            onTap: () => _shareFile(context, 'budget_backup_$today.json', s.exportBackup()),
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Restore from backup'),
            onTap: () async {
              final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
              if (files.isEmpty) return;
              try {
                await s.restoreBackup(utf8.decode(await files.first.xFile.readAsBytes()));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Backup restored')));
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Not a valid backup: $e')));
                }
              }
            },
          ),
          const Divider(),
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint),
            title: const Text('App lock'),
            subtitle: const Text('Ask for fingerprint / screen lock when opening'),
            value: s.appLock,
            onChanged: (v) => s.setAppLock(v),
          ),
          ListTile(
            leading: Icon(Icons.delete_forever, color: Theme.of(context).colorScheme.error),
            title: const Text('Delete all transactions'),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Delete all data?'),
                  content: const Text('Transactions and remembered payees are removed. Budgets and tags are kept.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                  ],
                ),
              );
              if (ok == true) await s.clearAll();
            },
          ),
          const Divider(),
          const ListTile(
            leading: Icon(Icons.privacy_tip_outlined),
            title: Text('Private by design'),
            subtitle: Text(
              'Everything stays on this phone – no account, no servers, and the app itself has no '
              'internet permission. Voice input uses your phone\'s speech recognition service.',
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _addCategory(BuildContext context, AppState s) async {
  final ctl = TextEditingController();
  var color = AppTokens.categoryPalette.first;
  var icon = 'category';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: const Text('New category'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final col in AppTokens.categoryPalette)
                    GestureDetector(
                      onTap: () => setS(() => color = col),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: Color(col),
                        child: color == col ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final e in categoryIcons.entries)
                    IconButton(
                      isSelected: icon == e.key,
                      icon: Icon(e.value, color: icon == e.key ? Color(color) : null),
                      onPressed: () => setS(() => icon = e.key),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
        ],
      ),
    ),
  );
  if (ok == true && ctl.text.trim().isNotEmpty) await s.addCategory(ctl.text.trim(), color, icon);
}

class TagsPage extends StatelessWidget {
  const TagsPage({super.key});

  Future<void> _addTag(BuildContext context, AppState s, [String? tag]) async {
    final ctl = TextEditingController(text: tag);
    final t =
        tag ??
        await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('New tag'),
            content: TextField(
              controller: ctl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Note you type in UPI', hintText: 'e.g. milk'),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Next')),
            ],
          ),
        );
    if (t == null || t.trim().isEmpty || !context.mounted) return;
    final cat = await pickCategory(context, s);
    if (cat == null || cat.isEmpty) return;
    var key = t.trim().toLowerCase();
    if (key.length > 4) key = key.substring(0, 4); // SBI keeps 4 chars
    await s.setTag(key, cat);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final theme = Theme.of(context);
    final unknown = s.unknownNotes;
    final byCat = <String, List<String>>{};
    s.tags.forEach((tag, cat) => byCat.putIfAbsent(cat, () => []).add(tag));
    return Scaffold(
      appBar: AppBar(title: const Text('Note tags')),
      floatingActionButton: FloatingActionButton(onPressed: () => _addTag(context, s), child: const Icon(Icons.add)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Card(
            elevation: 0,
            color: theme.colorScheme.primaryContainer,
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'SBI shows only the first 4 letters of your UPI note in the statement '
                '(e.g. "grocery" → "groc", "juice" → "juic"). Use short tags whose first 4 letters are '
                'different from each other, e.g. groc · food · fuel · rent · medi · shop · bill · auto.',
              ),
            ),
          ),
          if (unknown.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Notes found but not mapped', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final e in unknown.entries)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text('${e.key} (${e.value})'),
                    onPressed: () => _addTag(context, s, e.key),
                  ),
              ],
            ),
          ],
          if (s.userTags.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Your tags', style: theme.textTheme.titleSmall),
            for (final e in s.userTags.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(s.cat(e.value).iconData, color: AppTokens.of(context).catColor(s.cat(e.value))),
                title: Text(e.key),
                subtitle: Text(s.cat(e.value).name),
                trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => s.setTag(e.key, null)),
              ),
          ],
          const SizedBox(height: 16),
          Text('Built-in tags', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final e in byCat.entries)
            if (defaultTags.containsValue(e.key))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(s.cat(e.key).iconData, size: 18, color: AppTokens.of(context).catColor(s.cat(e.key))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${s.cat(e.key).name}: ',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            TextSpan(text: e.value.join(', ')),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _RulesPage extends StatelessWidget {
  const _RulesPage();
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final names = <String, String>{for (final t in s.txns) t.payeeKey: t.payee};
    return Scaffold(
      appBar: AppBar(title: const Text('Remembered payees')),
      body: s.payeeRules.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'When you change a payment\'s category with "Remember" on, the payee shows up here.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              children: [
                for (final e in s.payeeRules.entries)
                  ListTile(
                    leading: Icon(
                      s.cat(e.value.category).iconData,
                      color: AppTokens.of(context).catColor(s.cat(e.value.category)),
                    ),
                    title: Text(names[e.key] ?? e.key.split(':').last),
                    subtitle: Text(
                      [
                        s.cat(e.value.category).name,
                        if (e.value.kind == TxnKind.transfer) 'own transfer',
                        e.key.startsWith('upi:') ? e.key.substring(4) : '',
                      ].where((x) => x.isNotEmpty).join(' · '),
                    ),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => s.removeRule(e.key)),
                  ),
              ],
            ),
    );
  }
}

class _AccountsPage extends StatelessWidget {
  const _AccountsPage();
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      body: ListView(
        children: [
          for (final a in s.accounts)
            ListTile(
              leading: const Icon(Icons.account_balance),
              title: Text(a),
              subtitle: Text('${s.txns.where((t) => t.account == a).length} transactions'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text('Remove $a?'),
                      content: const Text('All transactions of this account will be deleted.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
                      ],
                    ),
                  );
                  if (ok == true) await s.deleteAccount(a);
                },
              ),
            ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Import statements from more banks and the dashboard combines them. '
              'Use the bank icon on the dashboard to look at one account at a time.',
            ),
          ),
        ],
      ),
    );
  }
}
