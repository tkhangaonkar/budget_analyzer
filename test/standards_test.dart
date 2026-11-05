// Architectural guard (docs/PLAN.md C3, CODING_STANDARDS.md). No extra dependencies: plain text scans of lib/.
//
// 1. Outside lib/ui/theme.dart, no raw colours (any `Color(...)` or `Color.from*(...)` constructor, `Colors.*`
//    other than `Colors.transparent`) and no `FontWeight.*`: use AppTokens, the ColorScheme and the token text
//    styles. `Color.lerp` and other static helpers are allowed.
// 2. Everywhere in lib/, a chart callback (`getTitlesWidget`, `touchCallback`, `getTooltipItem`) must not index a
//    list directly (`xs[i]`, `xs.elementAt(i)`); it goes through `safeIndex` (docs/wiki/grey-screen-in-release.md).
//    A tear-off such as `getTitlesWidget: _title` is resolved to its declaration in the same file and checked;
//    one that cannot be resolved there is reported.
// Comments are removed by a small lexer that understands strings (raw, triple-quoted, interpolated), so neither
// `'http://x'` nor `/* Colors.red */` fools the scan.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files not yet migrated to tokens (rule 1 only). Each work package removes its files:
/// WP7 dashboard_screen.dart and common.dart; WP8 transactions_screen.dart; WP9 insights_screen.dart;
/// WP10 voice_screen.dart, more_screen.dart and import_flow.dart. lib/models/models.dart (`SpendCategory.col`)
/// belongs to the persistence lane; WP7 replaces `col` in screens with `AppTokens.categoryColor` and then drops it.
/// The list must end empty.
const notYetMigrated = {
  'lib/models/models.dart',
  'lib/ui/common.dart',
  'lib/ui/dashboard_screen.dart',
  'lib/ui/import_flow.dart',
  'lib/ui/insights_screen.dart',
  'lib/ui/more_screen.dart',
  'lib/ui/transactions_screen.dart',
  'lib/ui/voice_screen.dart',
};

class _Code {
  var depth = 0; // open braces inside a `${...}` interpolation
}

class _Str {
  final String quote;
  final bool raw;
  _Str(this.quote, this.raw);
}

bool _identChar(String c) => RegExp(r'[A-Za-z0-9_$]').hasMatch(c);

/// [src] with `//` and (nested) `/* */` comments replaced by spaces; strings and line breaks are kept,
/// so line numbers stay the same.
String stripComments(String src) {
  final out = StringBuffer();
  final stack = <Object>[_Code()];
  var i = 0;
  while (i < src.length) {
    final top = stack.last;
    final c = src[i];
    if (top is _Code) {
      if (src.startsWith('//', i)) {
        while (i < src.length && src[i] != '\n') {
          i++;
        }
        continue;
      }
      if (src.startsWith('/*', i)) {
        var nest = 0;
        while (i < src.length) {
          if (src.startsWith('/*', i)) {
            nest++;
            i += 2;
          } else if (src.startsWith('*/', i)) {
            nest--;
            i += 2;
            if (nest == 0) break;
          } else {
            if (src[i] == '\n') out.write('\n');
            i++;
          }
        }
        out.write(' ');
        continue;
      }
      final raw = c == 'r' && (i == 0 || !_identChar(src[i - 1])) && i + 1 < src.length && "'\"".contains(src[i + 1]);
      final q = raw ? i + 1 : i;
      if (q < src.length && "'\"".contains(src[q])) {
        final quote = src.startsWith(src[q] * 3, q) ? src[q] * 3 : src[q];
        out.write(src.substring(i, q + quote.length));
        i = q + quote.length;
        stack.add(_Str(quote, raw));
        continue;
      }
      if (stack.length > 1) {
        if (c == '{') top.depth++;
        if (c == '}') {
          if (top.depth == 0) {
            stack.removeLast(); // end of `${...}`, back in the string
          } else {
            top.depth--;
          }
        }
      }
      out.write(c);
      i++;
    } else if (top is _Str) {
      if (!top.raw && c == '\\' && i + 1 < src.length) {
        out.write(src.substring(i, i + 2));
        i += 2;
      } else if (!top.raw && src.startsWith(r'${', i)) {
        out.write(r'${');
        i += 2;
        stack.add(_Code());
      } else if (src.startsWith(top.quote, i)) {
        out.write(top.quote);
        i += top.quote.length;
        stack.removeLast();
      } else {
        out.write(c);
        i++;
      }
    }
  }
  return out.toString();
}

final _rawStyle = RegExp(r'\bColor\s*\(|\bColor\.from\w*\s*\(|\bColors\.(?!transparent\b)\w|\bFontWeight\.');

/// Lines of [src] that use raw colours or font weights, ignoring comments.
List<String> rawStyleViolations(String src) => [
  for (final (i, line) in stripComments(src).split('\n').indexed)
    if (_rawStyle.hasMatch(line)) '${i + 1}: ${line.trim()}',
];

final _callback = RegExp(r'\b(getTitlesWidget|touchCallback|getTooltipItem)\s*:');
final _indexing = RegExp(r'[\w)\]]\s*\[|\.elementAt\s*\(');

/// The end of the expression that starts at [i]: the comma, `;` or unmatched closing bracket at depth 0.
int _exprEnd(String src, int i) {
  var depth = 0;
  for (; i < src.length; i++) {
    final c = src[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') {
      if (depth == 0) return i;
      depth--;
    }
    if ((c == ',' || c == ';') && depth == 0) return i;
  }
  return i;
}

/// The body of the function declared as [name] in [src] (`name(...) => ...;` or `name(...) { ... }`), or null.
String? _declaration(String src, String name) {
  for (final m in RegExp('\\b${RegExp.escape(name)}\\s*\\(').allMatches(src)) {
    var i = m.end, depth = 1;
    while (i < src.length && depth > 0) {
      if (src[i] == '(') depth++;
      if (src[i] == ')') depth--;
      i++;
    }
    final rest = src.substring(i);
    final head = RegExp(r'^\s*(async\s*)?(=>|\{)').firstMatch(rest);
    if (head == null) continue; // a call, not a declaration
    final start = i + head.end;
    if (head.group(2) == '=>') return src.substring(start, _exprEnd(src, start));
    var d = 1, j = start;
    while (j < src.length && d > 0) {
      if (src[j] == '{') d++;
      if (src[j] == '}') d--;
      j++;
    }
    return src.substring(start, j);
  }
  return null;
}

/// Chart callbacks in [src] that index a list without `safeIndex`, or tear-offs that cannot be checked.
List<String> unguardedChartIndexing(String src) {
  final code = stripComments(src);
  final out = <String>[];
  for (final m in _callback.allMatches(code)) {
    final expr = code.substring(m.end, _exprEnd(code, m.end)).trim();
    final where = '${m.group(1)}: ${expr.split('\n').first.trim()}';
    String? body = expr;
    if (RegExp(r'^[A-Za-z_$][\w$]*$').hasMatch(expr)) {
      body = _declaration(code, expr);
    } else if (RegExp(r'^[\w$.]+$').hasMatch(expr)) {
      body = null; // `other.title`: declared elsewhere
    }
    if (body == null) {
      out.add('$where (tear-off not declared in this file; use a closure or a local function)');
    } else if (_indexing.hasMatch(body)) {
      out.add(where);
    }
  }
  return out;
}

void main() {
  final files =
      Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  String rel(File f) => f.path.replaceAll(r'\', '/');

  test('no raw colours or font weights outside theme.dart (except files not yet migrated)', () {
    final problems = <String>[];
    for (final f in files) {
      final p = rel(f);
      if (p == 'lib/ui/theme.dart' || notYetMigrated.contains(p)) continue;
      for (final v in rawStyleViolations(f.readAsStringSync())) {
        problems.add('$p:$v');
      }
    }
    expect(problems, isEmpty, reason: 'Use AppTokens / text styles from lib/ui/theme.dart');
  });

  test('the not-yet-migrated list has no stale entries', () {
    for (final p in notYetMigrated) {
      final f = File(p);
      expect(f.existsSync(), isTrue, reason: '$p no longer exists: remove it from notYetMigrated');
      expect(
        rawStyleViolations(f.readAsStringSync()),
        isNotEmpty,
        reason: '$p is clean now: remove it from notYetMigrated',
      );
    }
  });

  test('chart callbacks index lists only through safeIndex', () {
    final problems = <String>[];
    for (final f in files) {
      for (final v in unguardedChartIndexing(f.readAsStringSync())) {
        problems.add('${rel(f)}: $v');
      }
    }
    expect(problems, isEmpty);
  });

  test('the scanners catch what they should', () {
    expect(rawStyleViolations('final c = Color(0xFF000000);'), hasLength(1));
    expect(rawStyleViolations('color: Colors.red,'), hasLength(1));
    expect(rawStyleViolations('style: TextStyle(fontWeight: FontWeight.bold)'), hasLength(1));
    expect(rawStyleViolations('color: Colors.transparent,'), isEmpty);
    expect(rawStyleViolations('// Colors.red in a comment'), isEmpty);

    expect(unguardedChartIndexing('getTitlesWidget: (v, meta) => Text(months[v.toInt()].short),'), hasLength(1));
    expect(unguardedChartIndexing('touchCallback: (e, r) { final x = list[r.i]; },'), hasLength(1));
    expect(
      unguardedChartIndexing('getTitlesWidget: (v, meta) => Text(safeIndex(months, v.toInt())?.short ?? ""),'),
      isEmpty,
    );
    expect(unguardedChartIndexing('getTooltipItem: (g, gi, rod, ri) => item(rod.toY),\nother: xs[0],'), isEmpty);
  });

  test('the colour scanner is not bypassed by other constructors, spacing or "//" in strings', () {
    for (final s in [
      'final c = Color(4278190080);',
      'final c = Color.fromARGB(255, 0, 0, 0);',
      'final c = Color.fromRGBO(0, 0, 0, 1);',
      'final c = Color( 0xFF000000);',
      'final c = Color.from(alpha: 1, red: 0, green: 0, blue: 0);',
      "final u = 'http://x'; final c = Colors.red;",
      'final u = "a//b"; final w = FontWeight.w300;',
      "final u = '\${a ? 'x//' : 'y'}'; final c = Colors.red;",
    ]) {
      expect(rawStyleViolations(s), hasLength(1), reason: s);
    }
    for (final s in [
      '/* Colors.red */ final x = 1;',
      '/* outer /* nested */ Colors.red */',
      "final s = r'\\'; // Colors.red",
      'final c = Color.lerp(a, b, 0.5);',
      'final scheme = ColorScheme.fromSeed(seedColor: t.primary);',
    ]) {
      expect(rawStyleViolations(s), isEmpty, reason: s);
    }
    // Line numbers survive a multi-line comment.
    expect(rawStyleViolations('/*\n\n*/\nColors.red'), ['4: Colors.red']);
  });

  test('the chart scanner covers elementAt and tear-offs', () {
    expect(unguardedChartIndexing('getTitlesWidget: (v, m) => Text(names.elementAt(v.toInt())),'), hasLength(1));
    const torn = '''
      Widget _title(double v, TitleMeta m) => Text(months[v.toInt()].short);
      final s = SideTitles(getTitlesWidget: _title, showTitles: true);
    ''';
    expect(unguardedChartIndexing(torn), hasLength(1));
    const tornBlock = '''
      void _touch(FlTouchEvent e, PieTouchResponse? r) {
        final x = names.elementAt(r!.touchedSection!.touchedSectionIndex);
      }
      final d = PieTouchData(touchCallback: _touch);
    ''';
    expect(unguardedChartIndexing(tornBlock), hasLength(1));
    const tornSafe = '''
      Widget _title(double v, TitleMeta m) => Text(safeIndex(months, v.toInt())?.short ?? '');
      final s = SideTitles(getTitlesWidget: _title);
    ''';
    expect(unguardedChartIndexing(tornSafe), isEmpty);
    // A tear-off whose body cannot be found (another file, a method of another object) is reported.
    expect(unguardedChartIndexing('final s = SideTitles(getTitlesWidget: other.title);'), hasLength(1));
  });
}
