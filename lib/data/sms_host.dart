// The phone side of the SBI SMS flag: a thin MethodChannel to MainActivity.kt
// (docs/wiki/capture-without-pdf.md, feature 3). The Kotlin receiver checks the sender, keeps the text of SBI
// money alerts in an app-private queue file, and Dart drains (reads and deletes) it.
import 'package:flutter/services.dart';

class SmsStatus {
  /// The owner's switch in More (kept on the phone, off by default).
  final bool enabled;

  /// Android's RECEIVE_SMS permission is granted.
  final bool permissionGranted;

  /// Our own notification can be shown (Android 13+ needs a permission).
  final bool postAllowed;
  const SmsStatus({required this.enabled, required this.permissionGranted, required this.postAllowed});
}

/// One queued alert: when it arrived and its text. The text is parsed once and dropped.
class RawSms {
  final DateTime at;
  final String body;
  const RawSms(this.at, this.body);
}

abstract class SmsHost {
  /// Null when the phone side is missing (not Android, or a test).
  Future<SmsStatus?> status();

  /// Switching on asks Android for the permission.
  Future<void> setEnabled(bool value);

  /// Android's settings page for this app, where a refused permission can be allowed.
  Future<void> openAppSettings();

  /// Returns the queued alerts and deletes them from the phone.
  Future<List<RawSms>> drain();

  /// Shows our notification for a flag; tapping it opens [flagKey]. One notification per key.
  Future<void> notifyFlag({required String flagKey, required String title, required String text});

  /// Removes the notification for [flagKey] (the payment was added or dismissed).
  Future<void> cancelFlag(String flagKey);

  /// The key of the flag whose notification started the app, once (a cold start).
  Future<String?> takeFlagRequest();

  /// An alert was queued while the app is running.
  set onArrived(void Function()? f);

  /// A flag notification was tapped while the app is running.
  set onFlagTapped(void Function()? f);
}

class ChannelSmsHost implements SmsHost {
  static const _ch = MethodChannel('budget_analyzer/sms');
  void Function()? _arrived, _tapped;

  Future<T?> _call<T>(String m, [Object? args]) async {
    try {
      return await _ch.invokeMethod<T>(m, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<SmsStatus?> status() async {
    final m = await _call<Map<Object?, Object?>>('status');
    if (m == null) return null;
    return SmsStatus(
      enabled: m['enabled'] == true,
      permissionGranted: m['permissionGranted'] == true,
      postAllowed: m['postAllowed'] == true,
    );
  }

  @override
  Future<void> setEnabled(bool value) => _call<void>('setEnabled', {'value': value});
  @override
  Future<void> openAppSettings() => _call<void>('openAppSettings');

  @override
  Future<List<RawSms>> drain() async {
    final l = await _call<List<Object?>>('drain');
    if (l == null) return [];
    return [
      for (final e in l)
        if (e is Map && e['at'] is int && e['body'] is String)
          RawSms(DateTime.fromMillisecondsSinceEpoch(e['at'] as int), e['body'] as String),
    ];
  }

  @override
  Future<void> notifyFlag({required String flagKey, required String title, required String text}) =>
      _call<void>('notifyFlag', {'key': flagKey, 'title': title, 'text': text});
  @override
  Future<void> cancelFlag(String flagKey) => _call<void>('cancelFlag', {'key': flagKey});
  @override
  Future<String?> takeFlagRequest() => _call<String>('takeFlagRequest');

  void _install() {
    _ch.setMethodCallHandler(
      _arrived == null && _tapped == null
          ? null
          : (call) async {
              if (call.method == 'arrived') _arrived?.call();
              if (call.method == 'flagTapped') _tapped?.call();
              return null;
            },
    );
  }

  @override
  set onArrived(void Function()? f) {
    _arrived = f;
    _install();
  }

  @override
  set onFlagTapped(void Function()? f) {
    _tapped = f;
    _install();
  }
}

/// Tests replace this with a fake.
SmsHost smsHost = ChannelSmsHost();
