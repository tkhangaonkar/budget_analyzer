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
  state.lastImportDebug = result.debugLines;
  if (result.rows.isEmpty) {
    final show = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('No transactions found'),
        content: Text(
          result!.debugLines.length <= 3
              ? 'No text could be read from this PDF. It is probably a scanned image or photo – '
                    'please download the statement PDF directly from the bank / UPI app.'
              : 'The app could read the PDF but could not recognise the transaction table.\n\n'
                    'Tap "Show what was read" and send a screenshot of it (hide personal details) '
                    'so the reader can be fixed for this format.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('OK')),
          if (result.debugLines.length > 3)
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Show what was read')),
        ],
      ),
    );
    if (show == true && context.mounted) {
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ImportDebugScreen(lines: result!.debugLines)));
    }
    return;
  }
  final summary = await state.importParsed(result);
  if (!context.mounted) return;
  final df = DateFormat('d MMM yyyy');
  final review = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.check_circle, color: Colors.green, size: 40),
      title: Text(
        summary.added == 0 && summary.merged > 0
            ? '${summary.merged} payments matched'
            : '${summary.added} payments imported',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Account: ${summary.account}'),
          if (summary.from != null) Text('Period: ${df.format(summary.from!)} – ${df.format(summary.to!)}'),
          if (summary.merged > 0)
            Text(
              '${summary.merged} matched payments already in your bank statement – '
              '${summary.isUpiApp ? 'their notes were added to them' : 'combined with the UPI app entries'} '
              '(not counted twice)',
            ),
          if (summary.duplicates > 0) Text('${summary.duplicates} already imported earlier (skipped)'),
          if (summary.uncategorized > 0) ...[
            const SizedBox(height: 8),
            Text(
              '${summary.uncategorized} payments had no note or known merchant. '
              'Categorize them once and the app will remember those payees.',
            ),
          ],
          for (final w in summary.warnings) ...[
            const SizedBox(height: 8),
            Text('⚠ $w', style: TextStyle(color: Theme.of(c).colorScheme.error)),
          ],
        ],
      ),
      actions: [
        if (summary.uncategorized > 0)
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Categorize now')),
        FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Done')),
      ],
    ),
  );
  if (review == true && context.mounted) {
    HomeShellState.maybeOf(context)?.openTransactions(uncategorizedOnly: true);
  }
}

Future<T> _withProgress<T>(BuildContext context, Future<T> f) async {
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 20),
              Expanded(child: Text('Reading statement…')),
            ],
          ),
        ),
      ),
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
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: const Text('PDF is password protected'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wrong) Text('Wrong password, try again.', style: TextStyle(color: Theme.of(c).colorScheme.error)),
            const Text(
              'SBI statements are usually locked with the last 5 digits of your registered mobile '
              'number followed by your date of birth (DDMMYY).',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctl,
              autofocus: true,
              obscureText: obscure,
              decoration: InputDecoration(
                labelText: 'Password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setS(() => obscure = !obscure),
                ),
              ),
              onSubmitted: (v) => Navigator.pop(c, v),
            ),
            const SizedBox(height: 8),
            const Text(
              'The password is only used to open the file and is never saved.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Open')),
        ],
      ),
    ),
  );
}

/// Shows the raw lines the reader extracted, to troubleshoot unknown formats.
class ImportDebugScreen extends StatelessWidget {
  final List<String> lines;
  const ImportDebugScreen({super.key, required this.lines});
  @override
  Widget build(BuildContext context) {
    final mono = Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace', fontSize: 11);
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
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'This is the text the app found in your PDF, line by line (page, x/y position: text). '
                'It contains your personal details – blur names, account numbers and phone numbers before '
                'sharing a screenshot.',
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(l, style: mono),
            ),
        ],
      ),
    );
  }
}
