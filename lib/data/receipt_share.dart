// The phone side of "share a receipt" (docs/wiki/capture-without-pdf.md, feature 2): a thin MethodChannel to
// MainActivity.kt, the offline OCR, and the controller that runs the state machine in lib/logic/share_flow.dart.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../logic/receipt_parser.dart';
import '../logic/share_flow.dart';
import '../ui/txn_edit_screen.dart';

abstract class ShareHost {
  /// What was shared into the app, once (a cold start, or a share that arrived while no Dart listener ran).
  /// Null when nothing is pending or the phone side is missing.
  Future<ShareRequest?> take();

  /// Deletes copies of shared pictures left in the app's cache (a crash or kill before they were read).
  /// Keeps the one still waiting to be taken.
  Future<void> sweep();

  /// Called when something is shared while the app is already running; the listener then calls [take].
  set onShare(void Function()? f);
}

class ChannelShareHost implements ShareHost {
  static const _ch = MethodChannel('budget_analyzer/share');

  @override
  Future<ShareRequest?> take() async {
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('take');
      if (m == null) return null;
      final path = m['path'], text = m['text'];
      if (m['kind'] == 'image' && path is String && path.isNotEmpty) return SharedImage(path);
      if (m['kind'] == 'text' && text is String) return SharedText(text);
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> sweep() async {
    try {
      await _ch.invokeMethod<void>('sweep');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  @override
  set onShare(void Function()? f) {
    _ch.setMethodCallHandler(f == null ? null : (call) async => call.method == 'share' ? f() : null);
  }
}

/// Tests replace this with a fake.
ShareHost shareHost = ChannelShareHost();

/// Recognised text of a picture. The real one is ML Kit's Latin recogniser with the model bundled in the APK.
abstract class ReceiptTextReader {
  Future<String> read(String imagePath);
}

class MlKitTextReader implements ReceiptTextReader {
  @override
  Future<String> read(String imagePath) async {
    // `google_mlkit_text_recognition` uses `com.google.mlkit:text-recognition` (bundled model), not the
    // `play-services-mlkit-*` variant that downloads its model at run time.
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final r = await recognizer.processImage(InputImage.fromFilePath(imagePath));
      return r.text;
    } finally {
      await recognizer.close();
    }
  }
}

/// Tests replace this with a fake.
ReceiptTextReader receiptTextReader = MlKitTextReader();

/// Opens the add screen, prefilled, for a receipt shared into the app. The route goes onto the app's Navigator,
/// which [LockGate] covers while the app is locked, so nothing shows before unlock. Never saves by itself.
class ReceiptShareController {
  final ShareHost host;
  final ReceiptTextReader reader;
  final GlobalKey<NavigatorState> navigator;
  ReceiptShareController(this.host, this.reader, this.navigator);

  ShareState _state = const ShareIdle();
  ShareState get state => _state;
  int _nextId = 0;
  Route<void>? _progress;

  Future<void> start() async {
    host.onShare = _fetch;
    await host.sweep();
    await _fetch();
  }

  Future<void> _fetch() async {
    final req = await host.take();
    if (req != null) _send(ShareArrived(++_nextId, req));
  }

  /// The one place [_state] changes.
  void _send(ShareEvent e) {
    final step = _state.next(e);
    final was = _state;
    _state = step.state;
    if (was is ShareReading && step.state is! ShareReading) _closeProgress();
    switch (step.action) {
      case ShareAction.read:
        if (step.state case ShareReading(:final id, :final request)) {
          _showProgress();
          unawaited(_read(id, request));
        }
      case ShareAction.openAdd:
        if (step.state case ShareConfirming(:final result)) unawaited(_openAdd(result));
      case ShareAction.showFailure:
        if (step.state case ShareFailed(:final result)) unawaited(_showFailure(result));
      case ShareAction.none:
        break;
    }
  }

  Future<void> _read(int id, ShareRequest request) async {
    try {
      final text = switch (request) {
        SharedText(:final text) => text,
        SharedImage(:final path) => await reader.read(path),
      };
      _send(ReadFinished(id, parseReceipt(text)));
    } catch (_) {
      _send(ReadCrashed(id));
    } finally {
      // A newer share may reuse this path: leave the file to the read that owns it now.
      final newer = switch (_state) {
        ShareReading(id: final cur, request: SharedImage(path: final p)) =>
          cur != id && p == (request is SharedImage ? request.path : null),
        _ => false,
      };
      if (!newer && request is SharedImage) {
        final path = request.path;
        try {
          await File(path).delete(); // the cached copy of the owner's receipt does not stay on disk
        } catch (_) {}
      }
    }
  }

  NavigatorState? get _nav => navigator.currentState;

  void _showProgress() {
    final nav = _nav;
    if (nav == null || _progress != null) return;
    final route = DialogRoute<void>(
      context: nav.context,
      barrierDismissible: false,
      builder: (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())),
    );
    _progress = route;
    unawaited(nav.push(route));
  }

  void _closeProgress() {
    final route = _progress;
    _progress = null;
    if (route != null && route.isActive) _nav?.removeRoute(route);
  }

  Future<void> _openAdd(ReceiptResult r) async {
    final nav = _nav;
    if (nav == null) return _send(const ShareClosed());
    final (amount, payee, date, ref) = switch (r) {
      ReceiptRead() => (r.amount, r.payee, r.date, r.upiRef),
      ReceiptAmountOnly() => (r.amount, null, r.date, r.upiRef),
      ReceiptUnreadable() => (null, null, null, null),
    };
    await nav.push(
      MaterialPageRoute<void>(
        builder: (_) => TxnEditScreen(
          amount: amount,
          isDebit: true,
          payee: payee,
          date: date,
          note: ref == null ? null : 'UPI ref $ref',
        ),
      ),
    );
    _send(const ShareClosed());
  }

  Future<void> _showFailure(ReceiptUnreadable r) async {
    final nav = _nav;
    if (nav == null) return _send(const ShareClosed());
    final addByHand = await showDialog<bool>(
      context: nav.context,
      builder: (ctx) => AlertDialog(
        title: const Text('Could not read the receipt'),
        content: Text(shareFailureText(r.problem)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Close')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add by hand')),
        ],
      ),
    );
    _send(const ShareClosed());
    if (addByHand == true) {
      await navigator.currentState?.push(MaterialPageRoute<void>(builder: (_) => const TxnEditScreen()));
    }
  }
}
