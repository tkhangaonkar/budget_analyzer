// The phone side of the POP nudge: a thin MethodChannel to MainActivity.kt (docs/wiki/capture-without-pdf.md).
import 'package:flutter/services.dart';

class NudgeStatus {
  final bool enabled;
  final bool accessGranted;
  final bool postAllowed;
  final String package;
  final String defaultPackage;
  const NudgeStatus({
    required this.enabled,
    required this.accessGranted,
    required this.postAllowed,
    required this.package,
    required this.defaultPackage,
  });
}

abstract class NudgeHost {
  /// Null when the phone side is missing (not Android, or a test).
  Future<NudgeStatus?> status();
  Future<void> setEnabled(bool value);

  /// An empty [value] goes back to the default package.
  Future<void> setPackage(String value);
  Future<void> openAccessSettings();

  /// True once after the nudge was tapped (a cold start).
  Future<bool> takeLaunchRequest();

  /// Called when the nudge is tapped while the app is already running.
  set onQuickAdd(void Function()? f);
}

class ChannelNudgeHost implements NudgeHost {
  static const _ch = MethodChannel('budget_analyzer/nudge');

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
  Future<NudgeStatus?> status() async {
    final m = await _call<Map<Object?, Object?>>('status');
    if (m == null) return null;
    return NudgeStatus(
      enabled: m['enabled'] == true,
      accessGranted: m['accessGranted'] == true,
      postAllowed: m['postAllowed'] == true,
      package: m['package'] is String ? m['package'] as String : '',
      defaultPackage: m['defaultPackage'] is String ? m['defaultPackage'] as String : '',
    );
  }

  @override
  Future<void> setEnabled(bool value) => _call<void>('setEnabled', {'value': value});
  @override
  Future<void> setPackage(String value) => _call<void>('setPackage', {'value': value});
  @override
  Future<void> openAccessSettings() => _call<void>('openAccessSettings');
  @override
  Future<bool> takeLaunchRequest() async => await _call<bool>('takeLaunchRequest') ?? false;

  @override
  set onQuickAdd(void Function()? f) {
    _ch.setMethodCallHandler(f == null ? null : (call) async => call.method == 'quickAdd' ? f() : null);
  }
}

/// Tests replace this with a fake.
NudgeHost nudgeHost = ChannelNudgeHost();
