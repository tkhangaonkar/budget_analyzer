// The share -> read -> confirm flow (docs/wiki/capture-without-pdf.md, feature 2) as an explicit state machine.
// Pure Dart. `ShareState.next` is the one transition; the controller (lib/data/receipt_share.dart) only runs
// the action each step names. Nothing is saved here: the owner confirms on the add screen.
import 'receipt_parser.dart';

/// What another app shared: a screenshot (a copy in the app's cache, [path]) or text.
sealed class ShareRequest {
  const ShareRequest();
}

class SharedImage extends ShareRequest {
  final String path;
  const SharedImage(this.path);
}

class SharedText extends ShareRequest {
  final String text;
  const SharedText(this.text);
}

sealed class ShareState {
  const ShareState();

  /// A share that arrives in any state starts a new read (the old read's result is then stale and ignored,
  /// matched by [ShareReading.id]).
  ShareStep next(ShareEvent e) => switch ((this, e)) {
    (_, ShareArrived(:final id, :final request)) => ShareStep(ShareReading(id, request), ShareAction.read),
    (ShareReading(id: final cur), ReadFinished(:final id, :final result)) when cur == id => switch (result) {
      ReceiptUnreadable() => ShareStep(ShareFailed(result), ShareAction.showFailure),
      ReceiptRead() || ReceiptAmountOnly() => ShareStep(ShareConfirming(result), ShareAction.openAdd),
    },
    (ShareReading(id: final cur), ReadCrashed(:final id)) when cur == id => const ShareStep(
      ShareFailed(ReceiptUnreadable(ReceiptProblem.ocrFailed)),
      ShareAction.showFailure,
    ),
    (ShareConfirming() || ShareFailed(), ShareClosed()) => const ShareStep(ShareIdle(), ShareAction.none),
    _ => ShareStep(this, ShareAction.none),
  };
}

class ShareIdle extends ShareState {
  const ShareIdle();
}

/// The OCR (or text parse) of [request] runs.
class ShareReading extends ShareState {
  final int id;
  final ShareRequest request;
  const ShareReading(this.id, this.request);
}

/// The add screen is open, prefilled from [result].
class ShareConfirming extends ShareState {
  final ReceiptResult result;
  const ShareConfirming(this.result);
}

/// The receipt could not be read; [result] says why.
class ShareFailed extends ShareState {
  final ReceiptUnreadable result;
  const ShareFailed(this.result);
}

sealed class ShareEvent {
  const ShareEvent();
}

class ShareArrived extends ShareEvent {
  final int id;
  final ShareRequest request;
  const ShareArrived(this.id, this.request);
}

class ReadFinished extends ShareEvent {
  final int id;
  final ReceiptResult result;
  const ReadFinished(this.id, this.result);
}

/// The OCR threw.
class ReadCrashed extends ShareEvent {
  final int id;
  const ReadCrashed(this.id);
}

/// The add screen or the failure message was closed.
class ShareClosed extends ShareEvent {
  const ShareClosed();
}

enum ShareAction { read, openAdd, showFailure, none }

class ShareStep {
  final ShareState state;
  final ShareAction action;
  const ShareStep(this.state, this.action);
}

/// Why a receipt failed, in words for the owner.
String shareFailureText(ReceiptProblem p) => switch (p) {
  ReceiptProblem.noText => 'No text was found in that picture.',
  ReceiptProblem.noAmount => 'Could not find the amount in that receipt.',
  ReceiptProblem.paymentFailed => 'That receipt says the payment failed, so nothing was added.',
  ReceiptProblem.ocrFailed => 'Could not read that picture on this phone.',
};
