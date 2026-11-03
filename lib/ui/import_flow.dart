import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../main.dart';
import '../parser/pdf_reader.dart';
import '../parser/statement_parser.dart';

Future<void> importStatement(BuildContext context) async {
  final state = context.read<AppState>();
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
  if (files.isEmpty || !context.mounted) return;
  final Uint8List bytes = await files.first.xFile.readAsBytes();
  if (!context.mounted) return;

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
  if (result.rows.isEmpty) {
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('No transactions found'),
        content: const Text(
          'This PDF does not look like a bank statement table. Make sure you exported the statement PDF '
          '(not a screenshot / scanned image).',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
    return;
  }
  final summary = await state.importParsed(result);
  if (!context.mounted) return;
  final df = DateFormat('d MMM yyyy');
  final review = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.check_circle, color: Colors.green, size: 40),
      title: Text('${summary.added} payments imported'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Account: ${summary.account}'),
          if (summary.from != null) Text('Period: ${df.format(summary.from!)} – ${df.format(summary.to!)}'),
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
    context.findAncestorStateOfType<HomeShellState>()?.openTransactions(uncategorizedOnly: true);
  }
}

Future<T> _withProgress<T>(BuildContext context, Future<T> f) async {
  showDialog(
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
