import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/app_state.dart';
import '../logic/voice_parser.dart';
import '../models/models.dart';
import 'txn_edit_screen.dart';
import 'theme.dart';

class _Msg {
  final bool fromUser;
  final String text;
  final List<VoiceDraft> drafts;
  _Msg.user(this.text) : fromUser = true, drafts = const [];
  _Msg.bot(this.text, [this.drafts = const []]) : fromUser = false;
}

/// Where one voice draft is (state machine audit #5, 2026-11-13). Every draft has exactly one of these in
/// `_VoiceScreenState._drafts`, changed only by `_VoiceScreenState._setDraft`.
sealed class DraftState {
  const DraftState();
}

/// Not saved yet: Discard, Edit and Save are offered.
class DraftPending extends DraftState {
  const DraftPending();
}

/// A save (or the edit screen) is running: the buttons are disabled, so a discard or a second save
/// cannot race it.
class DraftSaving extends DraftState {
  const DraftSaving();
}

/// Saved as [txn]: Undo deletes exactly that payment.
class DraftSaved extends DraftState {
  final Txn txn;
  const DraftSaved(this.txn);
}

/// Hidden by Discard. Only a pending draft can be discarded, so nothing was saved for it.
class DraftDiscarded extends DraftState {
  const DraftDiscarded();
}

/// The mic (state machine audit #6, 2026-11-13). Changed only by `_VoiceScreenState._setMic`.
enum MicState { uninitialised, initialising, unavailable, ready, listening, stopping }

/// The speech recogniser the mic uses. The app uses the phone's ([SpeechInput.device]); tests pass a fake.
abstract class SpeechInput {
  factory SpeechInput.device() = _DeviceSpeech;

  /// Starts the service; false when there is no microphone permission or no speech service.
  /// [onStatus] gets the service's status names ("listening", "notListening", "done").
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String errorMsg) onError,
  });
  Future<void> listen({required void Function(String words, bool isFinal) onResult});
  Future<void> stop();
  Future<void> cancel();
}

class _DeviceSpeech implements SpeechInput {
  final _speech = SpeechToText();

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(String errorMsg) onError,
  }) => _speech.initialize(onStatus: onStatus, onError: (e) => onError(e.errorMsg));

  @override
  Future<void> listen({required void Function(String words, bool isFinal) onResult}) => _speech.listen(
    onResult: (r) => onResult(r.recognizedWords, r.finalResult),
    listenOptions: SpeechListenOptions(
      partialResults: true,
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
      listenMode: ListenMode.dictation,
    ),
  );

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() => _speech.cancel();
}

/// Chat-style screen: speak or type "spent 250 on groceries at DMart" and confirm.
class VoiceScreen extends StatefulWidget {
  /// The recogniser; null uses the phone's. Tests pass a fake.
  final SpeechInput? speech;
  const VoiceScreen({super.key, this.speech});

  /// How long a Stop may wait for the service to say it is done before the mic is ready again.
  static const stopTimeout = Duration(seconds: 3);

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  late final SpeechInput _speech = widget.speech ?? SpeechInput.device();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <_Msg>[
    _Msg.bot(
      'Tell me what you spent or received. For example:\n'
      '• "Spent 250 on groceries at DMart yesterday"\n'
      '• "Tea 20 and auto 60"\n'
      '• "Got 5000 salary"\n'
      'Tap the mic and speak, or type below.',
    ),
  ];
  MicState _mic = MicState.uninitialised;
  Timer? _stopTimer;
  String _partial = '';

  /// Every draft's state, by identity (two drafts can have the same text).
  final _drafts = Map<VoiceDraft, DraftState>.identity();

  @override
  void dispose() {
    _stopTimer?.cancel();
    _speech.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The one place [_mic] changes.
  void _setMic(MicState next) {
    if (!mounted || next == _mic) return;
    _stopTimer?.cancel();
    if (next == MicState.stopping) {
      // Some speech services never report "done" after a stop; do not stay in Stopping for ever.
      _stopTimer = Timer(VoiceScreen.stopTimeout, () {
        if (_mic == MicState.stopping) _setMic(MicState.ready);
      });
    }
    setState(() {
      _mic = next;
      if (next != MicState.listening && next != MicState.stopping) _partial = '';
    });
  }

  bool get _listening => _mic == MicState.listening || _mic == MicState.stopping;

  Future<void> _toggleMic() async {
    switch (_mic) {
      case MicState.initialising || MicState.stopping:
        return; // already on its way; a second tap does nothing
      case MicState.listening:
        _setMic(MicState.stopping);
        try {
          await _speech.stop();
        } catch (_) {
          _setMic(MicState.ready);
        }
      case MicState.uninitialised || MicState.unavailable:
        _setMic(MicState.initialising);
        var ok = false;
        try {
          ok = await _speech.initialize(onStatus: _onStatus, onError: _onError);
        } catch (_) {
          ok = false;
        }
        if (!mounted) return;
        if (!ok) {
          _setMic(MicState.unavailable);
          _bot(
            'Voice input is not available on this phone (microphone permission denied or no speech service). '
            'You can still type here.',
          );
          return;
        }
        _setMic(MicState.ready);
        await _listen();
      case MicState.ready:
        await _listen();
    }
  }

  /// The current listening session. Each listen gets a new number; its final words are handled once, even
  /// when they arrive after Stop, "notListening" or "done" (Android sends those statuses before the final
  /// result, review fix 2026-11-13). Results of an older session are ignored.
  int _session = 0;
  int _handledSession = 0;

  Future<void> _listen() async {
    final session = ++_session;
    _setMic(MicState.listening);
    try {
      await _speech.listen(onResult: (words, isFinal) => _onResult(session, words, isFinal));
    } catch (e) {
      if (!mounted) return;
      _setMic(MicState.ready);
      _bot('I could not start listening ($e). Try again or type it.');
    }
  }

  void _onStatus(String st) {
    if (!mounted) return;
    if ((st == 'done' || st == 'notListening') && _listening) _setMic(MicState.ready);
  }

  void _onError(String msg) {
    if (!mounted) return;
    _setMic(MicState.ready);
    if (msg != 'error_no_match' && msg != 'error_speech_timeout') {
      _bot('I could not hear that ($msg). Try again or type it.');
    } else {
      _bot("I didn't catch that – try again.");
    }
  }

  void _onResult(int session, String words, bool isFinal) {
    if (!mounted || session != _session || session == _handledSession) return;
    if (_listening) setState(() => _partial = words);
    if (isFinal && words.trim().isNotEmpty) {
      _handledSession = session;
      if (_listening) _setMic(MicState.ready);
      _handle(words);
    }
  }

  void _bot(String text, [List<VoiceDraft> drafts = const []]) {
    setState(() => _msgs.add(_Msg.bot(text, drafts)));
    _scrollDown();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 200,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _handle(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    setState(() => _msgs.add(_Msg.user(t)));
    _input.clear();
    final s = context.read<AppState>();
    final drafts = parseSpoken(t, now: s.clock(), categorizer: s.categorizer);
    if (drafts.isEmpty) {
      _bot("I couldn't find an amount in that. Try something like \"spent 120 on lunch\".");
      return;
    }
    _bot(drafts.length == 1 ? 'Got it – check and save:' : 'I found ${drafts.length} transactions:', drafts);
  }

  DraftState _draft(VoiceDraft d) => _drafts[d] ?? const DraftPending();

  /// The one place a draft's state changes. Only these moves are allowed: pending → saving | discarded,
  /// saving → saved | pending (failed, or the edit screen was left), saved → pending (Undo).
  bool _setDraft(VoiceDraft d, DraftState next) {
    final ok = switch ((_draft(d), next)) {
      (DraftPending(), DraftSaving() || DraftDiscarded()) => true,
      (DraftSaving(), DraftSaved() || DraftPending()) => true,
      (DraftSaved(), DraftPending()) => true,
      _ => false,
    };
    if (ok && mounted) setState(() => _drafts[d] = next);
    return ok && mounted;
  }

  Future<void> _save(VoiceDraft d) async {
    if (!_setDraft(d, const DraftSaving())) return; // a double tap adds one transaction (PLAN.md A1-18)
    final s = context.read<AppState>();
    try {
      final t = await s.addManual(
        date: d.date,
        amount: d.amount,
        isDebit: d.isDebit,
        payee: d.payee,
        note: d.note,
        category: d.category,
      );
      _setDraft(d, DraftSaved(t));
    } catch (e) {
      _setDraft(d, const DraftPending());
      if (mounted) _bot('Could not save that: $e');
    }
  }

  Future<void> _edit(VoiceDraft d) async {
    if (!_setDraft(d, const DraftSaving())) return;
    // The edit screen pops the payment it saved, so the draft links that one (not the newest manual one).
    final saved = await Navigator.push<Txn>(
      context,
      MaterialPageRoute(
        builder: (_) => TxnEditScreen(
          amount: d.amount,
          isDebit: d.isDebit,
          payee: d.payee,
          note: d.note,
          date: d.date,
          category: d.category,
        ),
      ),
    );
    if (!mounted) return;
    _setDraft(d, saved == null ? const DraftPending() : DraftSaved(saved));
  }

  Future<void> _undo(VoiceDraft d, Txn saved) async {
    await context.read<AppState>().deleteTxn(saved);
    if (!mounted) return;
    final now = _draft(d);
    if (now is DraftSaved && identical(now.txn, saved)) _setDraft(d, const DraftPending());
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Add by voice')),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s2, AppTokens.s4, AppTokens.s4),
              itemCount: _msgs.length,
              itemBuilder: (c, i) => _message(_msgs[i], s, t),
            ),
          ),
          if (_listening)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, 0, AppTokens.s4, AppTokens.s2),
              child: GlassPill(
                child: Row(
                  children: [
                    Icon(Icons.graphic_eq, color: t.primary),
                    const SizedBox(width: AppTokens.s2),
                    Expanded(
                      child: Text(
                        _partial.isNotEmpty ? _partial : (_mic == MicState.stopping ? 'Stopping…' : 'Listening…'),
                        style: t.body.copyWith(fontStyle: FontStyle.italic, color: t.textHi),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s1, AppTokens.s4, AppTokens.s3),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _handle,
                      decoration: InputDecoration(
                        hintText: 'e.g. lunch 120 at Punjabi mess',
                        suffixIcon: IconButton(
                          tooltip: 'Send',
                          icon: Icon(Icons.send_rounded, color: t.primary),
                          onPressed: () => _handle(_input.text),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.s3),
                  _MicButton(
                    listening: _listening,
                    busy: _mic == MicState.initialising || _mic == MicState.stopping,
                    onPressed: _toggleMic,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(_Msg m, AppState s, AppTokens t) {
    const tail = Radius.circular(6), round = Radius.circular(AppTokens.rMd);
    if (m.fromUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          margin: const EdgeInsets.only(top: AppTokens.s2, bottom: AppTokens.s2, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4, vertical: AppTokens.s3),
          decoration: BoxDecoration(
            gradient: t.primaryGradient,
            borderRadius: const BorderRadius.only(
              topLeft: round,
              topRight: round,
              bottomLeft: round,
              bottomRight: tail,
            ),
          ),
          child: Text(m.text, style: t.body.copyWith(color: Theme.of(context).colorScheme.onPrimary)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: Icons.auto_awesome, color: t.primary, size: 30),
          const SizedBox(width: AppTokens.s2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  constraints: const BoxConstraints(maxWidth: 320),
                  padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4, vertical: AppTokens.s3),
                  decoration: BoxDecoration(
                    color: t.surfaceRaised,
                    border: Border.all(color: t.border),
                    borderRadius: const BorderRadius.only(
                      topLeft: tail,
                      topRight: round,
                      bottomLeft: round,
                      bottomRight: round,
                    ),
                  ),
                  child: Text(m.text, style: t.body.copyWith(color: t.textHi)),
                ),
                for (final d in m.drafts)
                  if (_draft(d) is! DraftDiscarded) _draftCard(d, s, t),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _draftCard(VoiceDraft d, AppState s, AppTokens t) {
    final state = _draft(d);
    final saved = state is DraftSaved ? state.txn : null;
    final busy = state is DraftSaving;
    final scale = MediaQuery.textScalerOf(context);
    final cat = d.category == null ? null : s.cat(d.category!);
    return Padding(
      padding: const EdgeInsets.only(top: AppTokens.s2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: GlassCard(
          padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s3, AppTokens.s3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconBadge(
                    icon: cat?.iconData ?? Icons.help_outline,
                    color: cat == null ? t.textLo : t.catColor(cat),
                    size: 40,
                  ),
                  const SizedBox(width: AppTokens.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.payee, style: t.title, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(
                          [
                            cat?.name ?? 'Category: automatic',
                            if (d.note != null) '“${d.note}”',
                            DateFormat('d MMM').format(d.date),
                          ].join(' · '),
                          style: t.caption,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppTokens.s2),
                  // Large text sizes shrink the amount rather than overflow the card (review fix, 2026-11-13).
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: MoneyText(d.amount, credit: !d.isDebit, style: const TextStyle(fontSize: 17)),
                    ),
                  ),
                  const SizedBox(width: AppTokens.s1),
                ],
              ),
              const SizedBox(height: AppTokens.s3),
              if (saved == null)
                // Discard and Edit on the left, Save on the right; at large text sizes Save moves to its own
                // line instead of overflowing (review fix, 2026-11-13).
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: AppTokens.s2,
                  children: [
                    Wrap(
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: t.textMid),
                          onPressed: busy ? null : () => _setDraft(d, const DraftDiscarded()),
                          child: const Text('Discard'),
                        ),
                        TextButton(onPressed: busy ? null : () => _edit(d), child: const Text('Edit')),
                      ],
                    ),
                    SizedBox(
                      width: scale.scale(84) + 28,
                      height: scale.scale(16) + 28,
                      child: GradientButton(
                        label: busy ? 'Saving…' : 'Save',
                        glow: false,
                        onPressed: busy ? null : () => _save(d),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    const SizedBox(width: AppTokens.s1),
                    Icon(Icons.check_circle, color: t.success, size: 20),
                    const SizedBox(width: AppTokens.s2),
                    Expanded(
                      child: Text('Saved', style: t.label.copyWith(color: t.success)),
                    ),
                    TextButton(onPressed: () => _undo(d, saved), child: const Text('Undo')),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The round gradient mic button. While listening it turns red with a stronger glow and shows a stop icon.
class _MicButton extends StatelessWidget {
  final bool listening;

  /// Starting up or stopping: taps are ignored by the screen, and the button says so.
  final bool busy;
  final VoidCallback onPressed;
  const _MicButton({required this.listening, required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final on = Theme.of(context).colorScheme.onPrimary;
    final glow = listening ? t.danger : t.primary;
    final label = listening ? 'Stop listening' : 'Speak';
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        // The InkWell below is excluded, so the tap action is given here (TalkBack, review F1).
        onTap: onPressed,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: listening
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [t.danger, Color.lerp(t.danger, t.gradient.last, 0.45) ?? t.danger],
                  )
                : t.primaryGradient,
            border: Border.all(color: on.withValues(alpha: 0.18)),
            boxShadow: [
              BoxShadow(
                color: glow.withValues(alpha: listening ? 0.6 : 0.45),
                blurRadius: listening ? 28 : 20,
                spreadRadius: listening ? 4 : 1,
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox.square(
                dimension: 56,
                child: busy
                    ? Center(
                        child: SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: on),
                        ),
                      )
                    : Icon(listening ? Icons.stop_rounded : Icons.mic, color: on, size: 26),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
