// Synthetic positioned words for parser tests (no PDF needed).
import 'package:budget_analyzer/parser/statement_parser.dart';

const _charW = 5.0, _space = 2.5, _h = 10.0, _lineGap = 14.0;

/// Lays out [rows] as a table: each row is a list of cells, cell i starts at x = [xs][i].
/// A cell's words are separated by one normal space; an empty cell draws nothing.
List<PdfWord> layout(List<double> xs, List<List<String>> rows, {double top = 60}) {
  final out = <PdfWord>[];
  for (var r = 0; r < rows.length; r++) {
    final y = top + r * _lineGap;
    for (var c = 0; c < rows[r].length; c++) {
      var x = xs[c];
      for (final w in rows[r][c].split(' ').where((w) => w.isNotEmpty)) {
        final right = x + w.length * _charW;
        out.add(PdfWord(0, x, y, right, y + _h, w));
        x = right + _space;
      }
    }
  }
  return out;
}
