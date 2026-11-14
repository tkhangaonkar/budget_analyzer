// The POP nudge's decisions (docs/wiki/capture-without-pdf.md, feature 1). Pure Dart.
//
// The Kotlin NotificationListenerService (android/.../NudgeListenerService.kt) runs without the Flutter
// engine, so it carries a three-line copy of [NudgeState.next] in NudgeWindow.kt. test/nudge_test.dart keeps
// the constants in step. Nothing from a foreign notification is read: only that one arrived, and when.

/// POP UPI's Android package id, from third-party store listings (appgoblin, appwisp, similarweb: "POP: Pay,
/// Earn & Shop", POPtech Growth Pvt. Ltd.). Not confirmed on a device. The owner can override it in More.
const popPackage = 'com.popclub.android';

/// POP often posts several notifications for one payment; at most one nudge per window.
const nudgeWindow = Duration(minutes: 2);

/// Our nudge removes itself after this long: a payment that was not added by then is not "just now".
const nudgeStaleAfter = Duration(minutes: 15);

sealed class NudgeState {
  const NudgeState();

  /// The one transition. A notification inside the window of the last posted nudge changes nothing.
  NudgeStep next(NudgeEvent e) => switch ((this, e)) {
    (NudgeIdle(), PopNotificationSeen(:final at)) => NudgeStep(NudgePosted(at), NudgeAction.post),
    (NudgePosted(at: final last), PopNotificationSeen(:final at)) =>
      // `at < last` means the clock moved back: treat it as a new payment rather than stay quiet for hours.
      at.isBefore(last) || at.difference(last) >= nudgeWindow
          ? NudgeStep(NudgePosted(at), NudgeAction.post)
          : NudgeStep(this, NudgeAction.ignore),
  };
}

/// No nudge posted yet (or since the app data was cleared).
class NudgeIdle extends NudgeState {
  const NudgeIdle();
}

/// The last nudge was posted at [at].
class NudgePosted extends NudgeState {
  final DateTime at;
  const NudgePosted(this.at);
}

sealed class NudgeEvent {
  const NudgeEvent();
}

/// A notification from POP's package arrived at [at]. Its text is never read.
class PopNotificationSeen extends NudgeEvent {
  final DateTime at;
  const PopNotificationSeen(this.at);
}

enum NudgeAction { post, ignore }

class NudgeStep {
  final NudgeState state;
  final NudgeAction action;
  const NudgeStep(this.state, this.action);
}

bool isNudgeStale(DateTime postedAt, DateTime now) => now.difference(postedAt) >= nudgeStaleAfter;

/// What the More screen shows: the switch, and whether Android has granted notification access.
enum NudgePhase { off, needsAccess, active }

NudgePhase nudgePhase({required bool enabled, required bool accessGranted}) => switch ((enabled, accessGranted)) {
  (false, _) => NudgePhase.off,
  (true, false) => NudgePhase.needsAccess,
  (true, true) => NudgePhase.active,
};
