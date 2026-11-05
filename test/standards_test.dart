// Architectural guard (docs/PLAN.md C3, CODING_STANDARDS.md). No extra dependencies: plain text scans of lib/ui.
//
// 1. Outside lib/ui/theme.dart, no raw colours (`Color(0x`, `Colors.*` other than `Colors.transparent`) and no
//    `FontWeight.*`: use AppTokens, the ColorScheme and the token text styles.
// 2. Everywhere in lib/ui, a chart callback (`getTitlesWidget`, `touchCallback`, `getTooltipItem`) must not index
//    a list directly; it goes through `safeIndex` (see docs/wiki/grey-screen-in-release.md).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files not yet migrated to tokens (rule 1 only). Each redesign work package removes its files:
/// WP7 dashboard_screen.dart and common.dart; WP8 transactions_screen.dart; WP9 insights_screen.dart;
/// WP10 voice_screen.dart, more_screen.dart and import_flow.dart. The list must end empty.
const notYetMigrated = {
  'lib/ui/common.dart',
  'lib/ui/dashboard_screen.dart',
  'lib/ui/import_flow.dart',
  'lib/ui/insights_screen.dart',
  'lib/ui/more_screen.dart',
  'lib/ui/transactions_screen.dart',
  'lib/ui/voice_screen.dart',
};

final _rawStyle = RegExp(r'Color\(0x|Colors\.(?!transparent\b)\w|FontWeight\.');

/// Lines of [src] that use raw colours or font weights, ignoring `//` comments.
List<String> rawStyleViolations(String src) => [
  for (final (i, line) in src.split('\n').indexed)
    if (_rawStyle.hasMatch(line.split('//').first)) '${i + 1}: ${line.trim()}',
];

final _callback = RegExp(r'\b(getTitlesWidget|touchCallback|getTooltipItem)\s*:');
final _indexing = RegExp(r'[\w)\]]\s*\[');

/// The text of each chart callback in [src]: from the name to the comma or bracket that closes the argument.
List<String> chartCallbacks(String src) {
  final out = <String>[];
  for (final m in _callback.allMatches(src)) {
    var depth = 0;
    var i = m.end;
    for (; i < src.length; i++) {
      final c = src[i];
      if (c == '(' || c == '[' || c == '{') depth++;
      if (c == ')' || c == ']' || c == '}') {
        if (depth == 0) break;
        depth--;
      }
      if (c == ',' && depth == 0) break;
    }
    out.add(src.substring(m.start, i));
  }
  return out;
}

/// Chart callbacks in [src] that index a list without `safeIndex`.
List<String> unguardedChartIndexing(String src) => [
  for (final body in chartCallbacks(src))
    if (_indexing.hasMatch(body.replaceAll(RegExp(r'//[^\n]*'), ''))) body.split('\n').first.trim(),
];

void main() {
  final files =
      Directory('lib/ui').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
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
}
