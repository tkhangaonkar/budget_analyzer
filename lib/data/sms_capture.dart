// Takes the SBI alerts the phone side queued, judges them, and tells the owner about missing money
// (docs/wiki/capture-without-pdf.md, feature 3). Never saves a payment: a tap opens the add screen prefilled and
// only the owner's Save adds it.
import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/missing_money.dart';
import '../logic/sms_parser.dart';
import '../ui/txn_edit_screen.dart';
import 'app_state.dart';
import 'sms_host.dart';

class SmsCaptureController with WidgetsBindingObserver {
  final SmsHost host;
  final AppState state;
  final GlobalKey<NavigatorState> navigator;
  SmsCaptureController(this.host, this.state, this.navigator);

  Future<void> _running = Future.value();

  Future<void> start() async {
    host.onArrived = () => unawaited(drain());
    host.onFlagTapped = () => unawaited(_openRequested());
    WidgetsBinding.instance.addObserver(this);
    await drain();
    // The add screen stays open until the owner closes it, so start() does not wait for it.
    unawaited(_openRequested());
  }

  void dispose() {
    host.onArrived = null;
    host.onFlagTapped = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(drain());
  }

  /// Reads the queue and judges each alert, oldest first. Runs one at a time, so two triggers never judge the
  /// same alert twice. Leaves the queue alone while saving is off (a read-only start would lose the alerts).
  Future<void> drain() {
    final next = _running.then((_) => _drain());
    _running = next.catchError((Object _) {});
    return next;
  }

  Future<void> _drain() async {
    if (!state.loaded || !state.loadOutcome.saves) return;
    final raw = await host.drain();
    final batch = [...raw]..sort((a, b) => a.at.compareTo(b.at));
    final now = state.clock();
    for (final m in batch) {
      if (now.difference(m.at) > smsQueueMaxAge) continue; // too old to compare against anything
      // Only the parsed fields go on; the text is not kept past this loop.
      final parsed = parseSbiSms(m.body);
      if (parsed is! SmsRead) continue;
      final verdict = await state.recordSms(parsed, m.at);
      if (verdict is SmsMissing) {
        await host.notifyFlag(
          flagKey: verdict.record.key,
          title: flagTitle(verdict.flag),
          text: flagDetail(verdict.record),
        );
      }
    }
  }

  Future<void> _openRequested() async {
    final key = await host.takeFlagRequest();
    if (key != null) await openFlag(key);
  }

  /// Opens the add screen for the flag [key], prefilled. Saved only by the owner's Save.
  Future<void> openFlag(String key) async {
    final rec = state.smsLog.where((r) => r.key == key).firstOrNull;
    final flag = rec?.flag;
    if (rec == null || flag == null || flag.state != SmsFlagState.open) return;
    final nav = navigator.currentState;
    if (nav == null) {
      // The first frame has not built the Navigator yet.
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(openFlag(key)));
      return;
    }
    final saved = await nav.push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => TxnEditScreen(
          amount: flag.missingAmount,
          isDebit: flag.missingIsDebit,
          date: rec.at,
          note: 'From an SBI SMS alert',
          account: rec.account,
        ),
      ),
    );
    if (saved != null) await resolve(key, SmsFlagEvent.added);
  }

  /// The owner added the payment or dismissed the flag: the card and the notification go away.
  Future<void> resolve(String key, SmsFlagEvent e) async {
    await state.applySmsFlagEvent(key, e);
    await host.cancelFlag(key);
  }
}

/// Set by `main()`; the Dashboard card dismisses through it. Null in tests that do not start one.
SmsCaptureController? smsCapture;
