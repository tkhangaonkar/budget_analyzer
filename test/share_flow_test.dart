// The share -> read -> confirm flow (lib/logic/share_flow.dart, lib/data/receipt_share.dart). Synthetic text only.
import 'dart:async';
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/data/receipt_share.dart';
import 'package:budget_analyzer/logic/receipt_parser.dart';
import 'package:budget_analyzer/logic/share_flow.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:budget_analyzer/ui/txn_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const _read = ReceiptRead(amount: 250, payee: 'Demo Chai Wala');

void main() {
  group('ShareState.next', () {
    const text = SharedText('x');
    test('a share starts a read from any state', () {
      for (final s in <ShareState>[
        const ShareIdle(),
        const ShareReading(1, text),
        const ShareConfirming(_read),
        const ShareFailed(ReceiptUnreadable(ReceiptProblem.noAmount)),
      ]) {
        final step = s.next(const ShareArrived(2, text));
        expect(step.action, ShareAction.read);
        expect((step.state as ShareReading).id, 2);
      }
    });
    test('a readable result opens the add screen', () {
      final step = const ShareReading(1, text).next(const ReadFinished(1, _read));
      expect(step.action, ShareAction.openAdd);
      expect(step.state, isA<ShareConfirming>());
    });
    test('an unreadable result shows the failure', () {
      final step = const ShareReading(1, text).next(const ReadFinished(1, ReceiptUnreadable(ReceiptProblem.noText)));
      expect(step.action, ShareAction.showFailure);
      expect(step.state, isA<ShareFailed>());
    });
    test('a crashed read is an ocrFailed failure', () {
      final step = const ShareReading(1, text).next(const ReadCrashed(1));
      expect(step.action, ShareAction.showFailure);
      expect(((step.state as ShareFailed).result).problem, ReceiptProblem.ocrFailed);
    });
    test('a stale result (older id) changes nothing', () {
      const s = ShareReading(2, text);
      final step = s.next(const ReadFinished(1, _read));
      expect(step.action, ShareAction.none);
      expect(step.state, same(s));
    });
    test('a result with no read running changes nothing', () {
      final step = const ShareIdle().next(const ReadFinished(1, _read));
      expect(step.action, ShareAction.none);
      expect(step.state, isA<ShareIdle>());
    });
    test('closing returns to idle', () {
      expect(const ShareConfirming(_read).next(const ShareClosed()).state, isA<ShareIdle>());
      expect(
        const ShareFailed(ReceiptUnreadable(ReceiptProblem.noAmount)).next(const ShareClosed()).state,
        isA<ShareIdle>(),
      );
    });
  });

  group('ReceiptShareController', () {
    late _FakeShareHost host;
    late _FakeReader reader;
    late GlobalKey<NavigatorState> key;

    Future<ReceiptShareController> boot(WidgetTester tester) async {
      host = _FakeShareHost();
      reader = _FakeReader();
      key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppState(),
          child: MaterialApp(navigatorKey: key, theme: buildTheme(Brightness.light), home: const SizedBox()),
        ),
      );
      return ReceiptShareController(host, reader, key);
    }

    testWidgets('cold start text share opens the add screen prefilled and saves nothing', (tester) async {
      final c = await boot(tester);
      host.pending = const SharedText('Paid ₹250.00 to Test Chai Wala via POP UPI');
      await c.start();
      await tester.pumpAndSettle();
      expect(find.byType(TxnEditScreen), findsOneWidget);
      expect(find.text('250'), findsOneWidget);
      expect(find.text('Test Chai Wala'), findsOneWidget);
      expect(c.state, isA<ShareConfirming>());
      key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(c.state, isA<ShareIdle>());
    });

    testWidgets('a share while the app is open is read through the pushed listener', (tester) async {
      final c = await boot(tester);
      await c.start();
      expect(c.state, isA<ShareIdle>());
      reader.text = 'Payment successful\n₹1,250\nPaid to\nASHA KIRANA STORE\nUPI Ref No: 612345678901';
      host.pending = const SharedImage('/cache/shared.jpg');
      host.onShare0!();
      await tester.pumpAndSettle();
      expect(reader.paths, ['/cache/shared.jpg']);
      expect(find.byType(TxnEditScreen), findsOneWidget);
      expect(find.text('1250'), findsOneWidget);
      expect(find.text('ASHA KIRANA STORE'), findsOneWidget);
    });

    testWidgets('an unreadable receipt shows a message, with a way to add by hand', (tester) async {
      final c = await boot(tester);
      reader.text = 'just a photo of a cat';
      host.pending = const SharedImage('/cache/cat.jpg');
      await c.start();
      await tester.pumpAndSettle();
      expect(find.text('Could not read the receipt'), findsOneWidget);
      expect(find.byType(TxnEditScreen), findsNothing);
      await tester.tap(find.text('Add by hand'));
      await tester.pumpAndSettle();
      expect(find.byType(TxnEditScreen), findsOneWidget);
      expect(c.state, isA<ShareIdle>());
    });

    testWidgets('finishing an older read never deletes the newer share\'s picture', (tester) async {
      final c = await boot(tester);
      reader.hold = true;
      reader.text = 'Paid ₹10.00 to Test Chai Wala';
      final dir = Directory.systemTemp.createTempSync('share_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/shared_receipt')..writeAsBytesSync([1]);
      host.pending = SharedImage(file.path); // A
      await c.start();
      host.pending = SharedImage(file.path); // B, same path, while A is reading
      host.onShare0!();
      await tester.pump();
      await tester.runAsync(() async {
        reader.release(); // A finishes
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(file.existsSync(), isTrue);
      await tester.runAsync(() async {
        reader.release(); // B finishes: its own picture goes
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(file.existsSync(), isFalse);
    });

    testWidgets('start sweeps leftover pictures before taking a share', (tester) async {
      final c = await boot(tester);
      host.pending = const SharedText('Paid ₹250.00 to Test Chai Wala');
      host.events.clear();
      await c.start();
      expect(host.sweeps, 1);
      expect(host.events.first, 'sweep');
    });

    testWidgets('an OCR crash is reported as a failure, not thrown', (tester) async {
      final c = await boot(tester);
      reader.throwOnRead = true;
      host.pending = const SharedImage('/cache/x.jpg');
      await c.start();
      await tester.pumpAndSettle();
      expect(find.text('Could not read that picture on this phone.'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(c.state, isA<ShareIdle>());
    });
  });

  // Kotlin is not compiled by tool/check.sh, so the contract with MainActivity.kt is guarded at source level.
  group('manifest and Kotlin contract', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final kotlin = File('android/app/src/main/kotlin/com/tkhangaonkar/budget_analyzer/MainActivity.kt')
        .readAsStringSync();
    test('MainActivity takes image and text shares', () {
      expect(manifest, contains('android.intent.action.SEND'));
      expect(manifest, contains('android:mimeType="image/*"'));
      expect(manifest, contains('android:mimeType="text/plain"'));
      expect(manifest, contains('android:launchMode="singleTask"'));
    });
    test('channel name and methods match the Dart side', () {
      expect(kotlin, contains('"budget_analyzer/share"'));
      expect(kotlin, contains('"take" ->'));
      expect(kotlin, contains('invokeMethod("share", null)'));
      expect(kotlin, contains('"sweep" ->'));
    });
    test('the release manifest removes the internet permissions ML Kit brings in', () {
      final release = File('android/app/src/release/AndroidManifest.xml').readAsStringSync();
      expect(release, contains('android.permission.INTERNET" tools:node="remove"'));
      expect(release, isNot(contains('ACCESS_NETWORK_STATE" tools:node'))); // kept: ML Kit may read network state
      expect(manifest, isNot(contains('android.permission.INTERNET')));
    });
  });
}

class _FakeShareHost implements ShareHost {
  ShareRequest? pending;
  void Function()? onShare0;
  @override
  Future<ShareRequest?> take() async {
    final p = pending;
    pending = null;
    return p;
  }

  @override
  set onShare(void Function()? f) => onShare0 = f;

  int sweeps = 0;
  final events = <String>[];
  @override
  Future<void> sweep() async {
    sweeps++;
    events.add('sweep');
  }
}

class _FakeReader implements ReceiptTextReader {
  String text = '';
  bool throwOnRead = false;
  final paths = <String>[];

  /// When set, every read waits for [release] (reads finish in the order they began).
  bool hold = false;
  final _gates = <Completer<void>>[];
  void release() => _gates.removeAt(0).complete();
  @override
  Future<String> read(String imagePath) async {
    paths.add(imagePath);
    if (hold) {
      final g = Completer<void>();
      _gates.add(g);
      await g.future;
    }
    if (throwOnRead) throw StateError('ocr');
    return text;
  }
}
