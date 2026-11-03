import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'statement_parser.dart';

class PdfPasswordRequired implements Exception {
  final bool wrongPassword;
  PdfPasswordRequired(this.wrongPassword);
}

class _Job {
  final Uint8List bytes;
  final String? password;
  _Job(this.bytes, this.password);
}

/// Extracts positioned words from a PDF. Throws [PdfPasswordRequired].
List<PdfWord> extractWords(Uint8List bytes, {String? password}) {
  PdfDocument doc;
  try {
    doc = (password == null || password.isEmpty)
        ? PdfDocument(inputBytes: bytes)
        : PdfDocument(inputBytes: bytes, password: password);
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('password') || msg.contains('encrypt')) {
      throw PdfPasswordRequired(password != null && password.isNotEmpty);
    }
    rethrow;
  }
  try {
    final words = <PdfWord>[];
    final lines = PdfTextExtractor(doc).extractTextLines();
    for (final l in lines) {
      for (final w in l.wordCollection) {
        if (w.text.trim().isEmpty) continue;
        final b = w.bounds;
        words.add(PdfWord(l.pageIndex, b.left, b.top, b.right, b.bottom, w.text.trim()));
      }
    }
    return words;
  } finally {
    doc.dispose();
  }
}

ParseResult _run(_Job job) => parseStatementWords(extractWords(job.bytes, password: job.password));

/// Parses a statement PDF in a background isolate.
Future<ParseResult> parseStatementPdf(Uint8List bytes, {String? password}) async {
  try {
    return await compute(_run, _Job(bytes, password));
  } on PdfPasswordRequired {
    rethrow;
  }
}
