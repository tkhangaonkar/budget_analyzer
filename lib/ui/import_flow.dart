import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../main.dart';
import '../parser/pdf_reader.dart';
import '../parser/statement_parser.dart';
import 'theme.dart';

Future<Uint8List?> _pickPdf() async {
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
  if (files.isEmpty) return null;
  return files.first.xFile.readAsBytes();
}

/// Lets the user choose a statement PDF and returns its bytes, or null when cancelled. Tests replace it.
@visibleForTesting
Future<Uint8List?> Function() pickStatementPdf = _pickPdf;

Future<void> importStatement(BuildContext context) async {
  final state = context.read<AppState>();
  // The shell outlives the screen that started the import: the empty Dashboard is replaced as soon as the
  // first payments arrive, so the summary is shown from the shell when [context] is gone (review F2).
  final shell = HomeShellState.maybeOf(context);
  final bytes = await pickStatementPdf();
  if (bytes == null || !context.mounted) return;

  String? password;
  ParseResult? result;
  while (result == null) {
    try {
      result = await _withProgress(context, parseStatementPdf(bytes, password: password));
    } on PdfPasswordRequired catch (e) {
      if (!context.mounted) return;
      password = await _askPassword(context, e.wrongPassword);
      if (password == null) return;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not read this PDF: $e')));
      }
      return;
    }
    if (!context.mounted) return;
  }
  state.setImportDebug(result.debugLines);
  if (result.rows.isEmpty) {
    final readable = result.debugLines.length > 3;
    final show = await showGlassSheet<bool>(
      context: context,
      builder: (c) => _NoRowsSheet(readable: readable),
    );
    if (show == true && context.mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => ImportDebugScreen(lines: result!.debugLines)),
      );
    }
    return;
  }
  final summary = await state.importParsed(result);
  final Future<bool?> sheet;
  if (context.mounted) {
    sheet = showGlassSheet<bool>(
      context: context,
      builder: (c) => ImportSummarySheet(summary: summary),
    );
  } else if (shell != null && shell.mounted) {
    sheet = showGlassSheet<bool>(
      context: shell.context,
      builder: (c) => ImportSummarySheet(summary: summary),
    );
  } else {
    return;
  }
  final review = await sheet;
  if (review != true) return;
  if (shell != null && shell.mounted) {
    shell.openTransactions(uncategorizedOnly: true);
  } else if (context.mounted) {
    HomeShellState.maybeOf(context)?.openTransactions(uncategorizedOnly: true);
  }
}

class _NoRowsSheet extends StatelessWidget {
  final bool readable;
  const _NoRowsSheet({required this.readable});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(
          icon: Icons.search_off,
          color: t.warn,
          title: 'No transactions found',
          subtitle: readable
              ? 'The app could read the PDF but could not recognise the transaction table.\n\n'
                    'Tap "Show what was read" and send a screenshot of it (hide personal details) '
                    'so the reader can be fixed for this format.'
              : 'No text could be read from this PDF. It is probably a scanned image or photo – '
                    'please download the statement PDF directly from the bank / UPI app.',
        ),
        const SizedBox(height: AppTokens.s6),
        if (readable) ...[
          GradientButton(label: 'Show what was read', onPressed: () => Navigator.pop(context, true)),
          const SizedBox(height: AppTokens.s2),
        ],
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('OK')),
      ],
    );
  }
}

/// What an import did: payments added or matched, the account and period, and any warnings. Pops true
/// for "Categorize now" and false for "Done".
class ImportSummarySheet extends StatelessWidget {
  final ImportSummary summary;
  const ImportSummarySheet({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final df = DateFormat('d MMM yyyy');
    final from = summary.from, to = summary.to;
    final categorize = summary.uncategorized > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(
          icon: Icons.check_rounded,
          color: t.success,
          title: summary.added == 0 && summary.merged > 0
              ? '${summary.merged} payments matched'
              : '${summary.added} payments imported',
        ),
        const SizedBox(height: AppTokens.s6),
        GlassSection(
          children: [
            GlassListTile(
              icon: Icons.account_balance_outlined,
              title: summary.account,
              subtitle: from != null && to != null ? '${df.format(from)} – ${df.format(to)}' : 'Account',
            ),
            if (summary.merged > 0)
              GlassListTile(
                icon: Icons.merge_type,
                color: t.accent,
                title: '${summary.merged} matched',
                subtitle:
                    'Already in your bank statement – '
                    '${summary.isUpiApp ? 'their notes were added to them' : 'combined with the UPI app entries'} '
                    '(not counted twice)',
                subtitleMaxLines: 3,
              ),
            if (summary.duplicates > 0)
              GlassListTile(
                icon: Icons.content_copy_outlined,
                color: t.textMid,
                title: '${summary.duplicates} already imported',
                subtitle: 'Imported earlier, so skipped',
              ),
            if (categorize)
              GlassListTile(
                icon: Icons.help_outline,
                color: t.warn,
                title: '${summary.uncategorized} need a category',
                subtitle: 'No note or known merchant. Categorize them once and the app will remember those payees.',
                subtitleMaxLines: 3,
              ),
          ],
        ),
        for (final w in summary.warnings) ...[
          const SizedBox(height: AppTokens.s3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: t.danger),
              const SizedBox(width: AppTokens.s2),
              Expanded(
                child: Text(w, style: t.body.copyWith(color: t.danger)),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppTokens.s6),
        if (categorize) ...[
          GradientButton(
            label: 'Categorize now',
            icon: Icons.category_outlined,
            onPressed: () => Navigator.pop(context, true),
          ),
          const SizedBox(height: AppTokens.s2),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Done')),
        ] else
          GradientButton(label: 'Done', onPressed: () => Navigator.pop(context, false)),
      ],
    );
  }
}

Future<T> _withProgress<T>(BuildContext context, Future<T> f) async {
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) {
        final t = AppTokens.of(c);
        return PopScope(
          canPop: false,
          child: Dialog(
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.s6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)),
                  const SizedBox(width: AppTokens.s4),
                  Flexible(child: Text('Reading statement…', style: t.title)),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  try {
    return await f;
  } finally {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

Future<String?> _askPassword(BuildContext context, bool wrong) {
  final ctl = TextEditingController();
  var obscure = true;
  return showGlassSheet<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) {
        final t = AppTokens.of(c);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(
              icon: Icons.lock_outline,
              title: 'PDF is password protected',
              subtitle:
                  'SBI statements are usually locked with the last 5 digits of your registered mobile '
                  'number followed by your date of birth (DDMMYY).',
            ),
            const SizedBox(height: AppTokens.s6),
            if (wrong)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.s2, left: AppTokens.s2),
                child: Text('Wrong password, try again.', style: t.label.copyWith(color: t.danger)),
              ),
            TextField(
              controller: ctl,
              autofocus: true,
              obscureText: obscure,
              decoration: InputDecoration(
                hintText: 'Password',
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                  tooltip: obscure ? 'Show password' : 'Hide password',
                  icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setS(() => obscure = !obscure),
                ),
              ),
              onSubmitted: (v) => Navigator.pop(c, v),
            ),
            const SizedBox(height: AppTokens.s2),
            Row(
              children: [
                Icon(Icons.shield_outlined, size: 14, color: t.textLo),
                const SizedBox(width: AppTokens.s1),
                Expanded(
                  child: Text('The password is only used to open the file and is never saved.', style: t.caption),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.s6),
            GradientButton(label: 'Open', icon: Icons.lock_open, onPressed: () => Navigator.pop(c, ctl.text)),
            const SizedBox(height: AppTokens.s2),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          ],
        );
      },
    ),
  );
}

/// Shows the raw lines the reader extracted, to troubleshoot unknown formats.
class ImportDebugScreen extends StatelessWidget {
  final List<String> lines;
  const ImportDebugScreen({super.key, required this.lines});
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final mono = t.caption.copyWith(fontFamily: 'monospace', fontSize: 11, height: 1.45, color: t.textMid);
    return Scaffold(
      appBar: AppBar(
        title: const Text('What was read'),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: lines.join('\n')));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
            },
          ),
        ],
      ),
      // Built lazily: a statement can have thousands of lines (review, 2026-11-06). Item 0 is the privacy
      // note; the lines follow as one glass card made of slices (rounded and bordered at its ends).
      body: ListView.builder(
        padding: EdgeInsets.fromLTRB(
          AppTokens.s4,
          AppTokens.s2,
          AppTokens.s4,
          MediaQuery.paddingOf(context).bottom + AppTokens.s6,
        ),
        itemCount: lines.length + 1,
        itemBuilder: (c, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s3),
              child: GlassCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconBadge(icon: Icons.privacy_tip_outlined, color: t.warn, size: 36),
                    const SizedBox(width: AppTokens.s3),
                    Expanded(
                      child: Text(
                        'This is the text the app found in your PDF, line by line (page, x/y position: text). '
                        'It contains your personal details – blur names, account numbers and phone numbers '
                        'before sharing a screenshot.',
                        style: t.body,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          final first = i == 1, last = i == lines.length;
          const r = Radius.circular(AppTokens.rMd);
          final side = BorderSide(color: t.border);
          return DecoratedBox(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.vertical(top: first ? r : Radius.zero, bottom: last ? r : Radius.zero),
              border: Border(
                left: side,
                right: side,
                top: first ? side : BorderSide.none,
                bottom: last ? side : BorderSide.none,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppTokens.s4,
                first ? AppTokens.s4 : 0,
                AppTokens.s4,
                last ? AppTokens.s4 : 0,
              ),
              child: Text(lines[i - 1], style: mono),
            ),
          );
        },
      ),
    );
  }
}
