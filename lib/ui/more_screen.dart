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

  Future<void> _restore(BuildContext context, AppState s) async {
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
  }

  Future<void> _deleteAll(BuildContext context, AppState s) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete all data?',
      message: 'Transactions and remembered payees are removed. Budgets and tags are kept.',
      action: 'Delete',
    );
    if (ok) await s.clearAll();
  }

  void _push(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final today = DateTime.now().toIso8601String().substring(0, 10);
    // The floating nav bar sits over the bottom of the list (the shell uses extendBody).
    final bottom = MediaQuery.paddingOf(context).bottom + AppTokens.s6;
    const gap = SizedBox(height: AppTokens.s6);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, bottom),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s1, AppTokens.s2, AppTokens.s1, AppTokens.s6),
              child: Semantics(header: true, child: Text('More', style: t.title.copyWith(fontSize: 26))),
            ),
            GlassSection(
              title: 'Add payments',
              children: [
                GlassListTile(
                  icon: Icons.picture_as_pdf_outlined,
                  title: 'Import statement PDF',
                  subtitle: 'Bank or UPI app statements – any table format',
                  onTap: () => importStatement(context),
                ),
                GlassListTile(
                  icon: Icons.mic_none,
                  color: t.accent,
                  title: 'Add by voice',
                  subtitle: 'Speak or type, then check and save',
                  onTap: () => _push(context, const VoiceScreen()),
                ),
                GlassListTile(
                  icon: Icons.edit_note,
                  color: t.success,
                  title: 'Add transaction manually',
                  onTap: () => _push(context, const TxnEditScreen()),
                ),
                if (s.lastImportDebug.isNotEmpty)
                  GlassListTile(
                    icon: Icons.bug_report_outlined,
                    color: t.warn,
                    title: 'What was read from the last PDF',
                    subtitle: s.lastImportDebug.first,
                    subtitleMaxLines: 1,
                    onTap: () => _push(context, ImportDebugScreen(lines: s.lastImportDebug)),
                  ),
              ],
            ),
            gap,
            GlassSection(
              title: 'Organise',
              children: [
                GlassListTile(
                  icon: Icons.account_balance_outlined,
                  title: 'Accounts',
                  subtitle: s.accounts.isEmpty ? 'None yet' : s.accounts.join(', '),
                  subtitleMaxLines: 1,
                  onTap: () => _push(context, const _AccountsPage()),
                ),
                GlassListTile(
                  icon: Icons.sell_outlined,
                  color: t.accent,
                  title: 'Note tags',
                  subtitle: s.unknownNotes.isEmpty
                      ? 'Which UPI note goes to which category'
                      : '${s.unknownNotes.length} unknown note(s) to map',
                  onTap: () => _push(context, const TagsPage()),
                ),
                GlassListTile(
                  icon: Icons.rule,
                  title: 'Remembered payees',
                  subtitle: '${s.payeeRules.length} payee rule(s)',
                  onTap: () => _push(context, const _RulesPage()),
                ),
                GlassListTile(
                  icon: Icons.category_outlined,
                  color: t.success,
                  title: 'Add a category',
                  onTap: () => _addCategory(context, s),
                ),
              ],
            ),
            gap,
            GlassSection(
              title: 'Appearance',
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GlassListTile(
                      icon: Icons.contrast,
                      title: 'Theme',
                      subtitle: switch (s.themeMode) {
                        ThemeMode.light => 'Light',
                        ThemeMode.system => 'Same as the phone',
                        ThemeMode.dark => 'Dark',
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppTokens.s4, 0, AppTokens.s4, AppTokens.s4),
                      child: SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.dark,
                            icon: Icon(Icons.dark_mode_outlined),
                            label: Text('Dark'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            icon: Icon(Icons.light_mode_outlined),
                            label: Text('Light'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.system,
                            icon: Icon(Icons.brightness_auto_outlined),
                            label: Text('System'),
                          ),
                        ],
                        selected: {s.themeMode},
                        onSelectionChanged: (v) => s.setThemeMode(v.first),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            gap,
            GlassSection(
              title: 'Your data',
              children: [
                GlassListTile(
                  icon: Icons.table_view_outlined,
                  title: 'Export to CSV (Excel)',
                  enabled: s.txns.isNotEmpty,
                  onTap: () => _shareFile(context, 'expenses_$today.csv', s.toCsv()),
                ),
                GlassListTile(
                  icon: Icons.backup_outlined,
                  color: t.accent,
                  title: 'Back up data',
                  subtitle: 'Save a backup file to Drive / WhatsApp / Files',
                  onTap: () => _shareFile(context, 'budget_backup_$today.json', s.exportBackup()),
                ),
                GlassListTile(
                  icon: Icons.restore,
                  color: t.success,
                  title: 'Restore from backup',
                  onTap: () => _restore(context, s),
                ),
              ],
            ),
            gap,
            GlassSection(
              title: 'Security',
              children: [
                GlassListTile(
                  icon: Icons.fingerprint,
                  title: 'App lock',
                  subtitle: 'Ask for fingerprint / screen lock when opening',
                  onTap: () => s.setAppLock(!s.appLock),
                  trailing: Switch(value: s.appLock, onChanged: (v) => s.setAppLock(v)),
                ),
                GlassListTile(
                  icon: Icons.delete_forever_outlined,
                  danger: true,
                  title: 'Delete all transactions',
                  onTap: () => _deleteAll(context, s),
                ),
              ],
            ),
            gap,
            GlassCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBadge(icon: Icons.privacy_tip_outlined, color: t.success, size: 36),
                  const SizedBox(width: AppTokens.s4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Private by design', style: t.title),
                        const SizedBox(height: AppTokens.s1),
                        Text(
                          'Everything stays on this phone – no account, no servers, and the app itself has no '
                          'internet permission. Voice input uses your phone\'s speech recognition service.',
                          style: t.body,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks before a destructive action; true when the user confirms. The action button is red.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) {
      final t = AppTokens.of(c);
      return AlertDialog(
        icon: IconBadge(icon: Icons.delete_outline, color: t.danger, size: 52),
        title: Text(title),
        content: Text(message, style: t.body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: t.danger),
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      );
    },
  );
  return ok ?? false;
}

Future<void> _addCategory(BuildContext context, AppState s) async {
  final ctl = TextEditingController();
  var color = AppTokens.categoryPalette.first;
  var icon = 'category';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) {
        final t = AppTokens.of(c);
        return AlertDialog(
          title: const Text('New category'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctl,
                  autofocus: true,
                  decoration: const InputDecoration(hintText: 'Name'),
                ),
                const SizedBox(height: AppTokens.s4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final col in AppTokens.categoryPalette)
                      Semantics(
                        button: true,
                        selected: color == col,
                        label: 'Colour',
                        child: GestureDetector(
                          onTap: () => setS(() => color = col),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: t.categoryColor(col),
                              border: Border.all(
                                color: color == col ? t.textHi : t.border,
                                width: color == col ? 2.5 : 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppTokens.s4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final e in categoryIcons.entries)
                      IconButton(
                        isSelected: icon == e.key,
                        icon: Icon(e.value, color: icon == e.key ? t.categoryColor(color) : t.textMid),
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
        );
      },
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
    final t = AppTokens.of(context);
    final unknown = s.unknownNotes;
    final byCat = <String, List<String>>{};
    s.tags.forEach((tag, cat) => byCat.putIfAbsent(cat, () => []).add(tag));
    const gap = SizedBox(height: AppTokens.s6);
    return Scaffold(
      appBar: AppBar(title: const Text('Note tags')),
      floatingActionButton: GradientIconButton(
        icon: Icons.add,
        tooltip: 'Add tag',
        onPressed: () => _addTag(context, s),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.s4,
          AppTokens.s2,
          AppTokens.s4,
          MediaQuery.paddingOf(context).bottom + 96,
        ),
        children: [
          GlassCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(icon: Icons.lightbulb_outline, color: t.warn, size: 36),
                const SizedBox(width: AppTokens.s3),
                Expanded(
                  child: Text(
                    'SBI shows only the first 4 letters of your UPI note in the statement '
                    '(e.g. "grocery" → "groc", "juice" → "juic"). Use short tags whose first 4 letters are '
                    'different from each other, e.g. groc · food · fuel · rent · medi · shop · bill · auto.',
                    style: t.body,
                  ),
                ),
              ],
            ),
          ),
          if (unknown.isNotEmpty) ...[
            gap,
            const _Label('Notes found but not mapped'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in unknown.entries)
                  ActionChip(
                    avatar: Icon(Icons.add, size: 16, color: t.primary),
                    label: Text('${e.key} (${e.value})'),
                    onPressed: () => _addTag(context, s, e.key),
                  ),
              ],
            ),
          ],
          if (s.userTags.isNotEmpty) ...[
            gap,
            GlassSection(
              title: 'Your tags',
              children: [
                for (final e in s.userTags.entries)
                  GlassListTile(
                    icon: s.cat(e.value).iconData,
                    color: t.catColor(s.cat(e.value)),
                    title: e.key,
                    subtitle: s.cat(e.value).name,
                    trailing: IconButton(
                      tooltip: 'Delete',
                      icon: Icon(Icons.delete_outline, color: t.textMid),
                      onPressed: () => s.setTag(e.key, null),
                    ),
                  ),
              ],
            ),
          ],
          gap,
          GlassSection(
            title: 'Built-in tags',
            children: [
              for (final e in byCat.entries)
                if (defaultTags.containsValue(e.key))
                  GlassListTile(
                    icon: s.cat(e.key).iconData,
                    color: t.catColor(s.cat(e.key)),
                    title: s.cat(e.key).name,
                    subtitle: e.value.join(', '),
                    subtitleMaxLines: 4,
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppTokens.s1, 0, AppTokens.s1, AppTokens.s2),
      child: Text(text.toUpperCase(), style: t.caption.copyWith(letterSpacing: 1.1)),
    );
  }
}

class _RulesPage extends StatelessWidget {
  const _RulesPage();
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final names = <String, String>{for (final x in s.txns) x.payeeKey: x.payee};
    return Scaffold(
      appBar: AppBar(title: const Text('Remembered payees')),
      body: s.payeeRules.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconBadge(icon: Icons.rule, color: t.primary, size: 64),
                    const SizedBox(height: AppTokens.s4),
                    Text(
                      'When you change a payment\'s category with "Remember" on, the payee shows up here.',
                      textAlign: TextAlign.center,
                      style: t.body,
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(
                AppTokens.s4,
                AppTokens.s2,
                AppTokens.s4,
                MediaQuery.paddingOf(context).bottom + AppTokens.s6,
              ),
              children: [
                GlassSection(
                  title: '${s.payeeRules.length} payee rule(s)',
                  children: [
                    for (final e in s.payeeRules.entries)
                      GlassListTile(
                        icon: s.cat(e.value.category).iconData,
                        color: t.catColor(s.cat(e.value.category)),
                        title: names[e.key] ?? e.key.split(':').last,
                        subtitle: [
                          s.cat(e.value.category).name,
                          if (e.value.kind == TxnKind.transfer) 'own transfer',
                          e.key.startsWith('upi:') ? e.key.substring(4) : '',
                        ].where((x) => x.isNotEmpty).join(' · '),
                        trailing: IconButton(
                          tooltip: 'Delete',
                          icon: Icon(Icons.delete_outline, color: t.textMid),
                          onPressed: () => s.removeRule(e.key),
                        ),
                      ),
                  ],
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
    final t = AppTokens.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.s4,
          AppTokens.s2,
          AppTokens.s4,
          MediaQuery.paddingOf(context).bottom + AppTokens.s6,
        ),
        children: [
          if (s.accounts.isNotEmpty) ...[
            GlassSection(
              children: [
                for (final a in s.accounts)
                  GlassListTile(
                    icon: Icons.account_balance_outlined,
                    title: a,
                    subtitle: '${s.txns.where((x) => x.account == a).length} transactions',
                    trailing: IconButton(
                      tooltip: 'Remove',
                      icon: Icon(Icons.delete_outline, color: t.textMid),
                      onPressed: () async {
                        final ok = await confirmDestructive(
                          context,
                          title: 'Remove $a?',
                          message: 'All transactions of this account will be deleted.',
                          action: 'Remove',
                        );
                        if (ok) await s.deleteAccount(a);
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppTokens.s4),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s1),
            child: Text(
              'Import statements from more banks and the dashboard combines them. '
              'Use the bank icon on the dashboard to look at one account at a time.',
              style: t.body,
            ),
          ),
        ],
      ),
    );
  }
}
