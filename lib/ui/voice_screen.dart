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
  final Map<VoiceDraft, Txn> saved = {};
  final Set<VoiceDraft> discarded = {};
  _Msg.user(this.text) : fromUser = true, drafts = const [];
  _Msg.bot(this.text, [this.drafts = const []]) : fromUser = false;
}

/// Chat-style screen: speak or type "spent 250 on groceries at DMart" and confirm.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key});
  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  final _speech = SpeechToText();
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
  bool _available = false;
  bool _listening = false;
  bool _initTried = false;
  String _partial = '';

  @override
  void dispose() {
    _speech.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      return;
    }
    if (!_initTried || !_available) {
      _initTried = true;
      try {
        _available = await _speech.initialize(
          onStatus: (st) {
            if (!mounted) return;
            if (st == 'done' || st == 'notListening') {
              setState(() => _listening = false);
            }
          },
          onError: (e) {
            if (!mounted) return;
            setState(() => _listening = false);
            if (e.errorMsg != 'error_no_match' && e.errorMsg != 'error_speech_timeout') {
              _bot('I could not hear that (${e.errorMsg}). Try again or type it.');
            } else {
              _bot("I didn't catch that – try again.");
            }
          },
        );
      } catch (_) {
        _available = false;
      }
      if (!_available) {
        _bot(
          'Voice input is not available on this phone (microphone permission denied or no speech service). '
          'You can still type here.',
        );
        return;
      }
    }
    setState(() {
      _listening = true;
      _partial = '';
    });
    await _speech.listen(
      onResult: (r) {
        if (!mounted) return;
        setState(() => _partial = r.recognizedWords);
        if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
          setState(() {
            _listening = false;
            _partial = '';
          });
          _handle(r.recognizedWords);
        }
      },
      listenOptions: SpeechListenOptions(
        partialResults: true,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        listenMode: ListenMode.dictation,
      ),
    );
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
    final drafts = parseSpoken(t, categorizer: s.categorizer);
    if (drafts.isEmpty) {
      _bot("I couldn't find an amount in that. Try something like \"spent 120 on lunch\".");
      return;
    }
    _bot(drafts.length == 1 ? 'Got it – check and save:' : 'I found ${drafts.length} transactions:', drafts);
  }

  /// Drafts whose save is in flight, so a double tap adds one transaction (PLAN.md A1-18).
  final _saving = <VoiceDraft>{};

  Future<void> _save(_Msg m, VoiceDraft d) async {
    if (m.saved.containsKey(d) || !_saving.add(d)) return;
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
      if (mounted) setState(() => m.saved[d] = t);
    } finally {
      _saving.remove(d);
    }
  }

  Future<void> _edit(_Msg m, VoiceDraft d) async {
    final ok = await Navigator.push<bool>(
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
    if (ok == true && mounted) {
      final s = context.read<AppState>();
      final last = s.txns.where((t) => t.source == TxnSource.manual).reduce((a, b) => a.id.compareTo(b.id) > 0 ? a : b);
      setState(() => m.saved[d] = last);
    }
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
                        _partial.isEmpty ? 'Listening…' : _partial,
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
                  _MicButton(listening: _listening, onPressed: _toggleMic),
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
            boxShadow: [
              BoxShadow(color: t.primary.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6)),
            ],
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
                  if (!m.discarded.contains(d)) _draftCard(m, d, s, t),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _draftCard(_Msg m, VoiceDraft d, AppState s, AppTokens t) {
    final saved = m.saved[d];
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
                  MoneyText(d.amount, credit: !d.isDebit, style: const TextStyle(fontSize: 17)),
                  const SizedBox(width: AppTokens.s1),
                ],
              ),
              const SizedBox(height: AppTokens.s3),
              Row(
                children: [
                  if (saved == null) ...[
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: t.textMid),
                      onPressed: () => setState(() => m.discarded.add(d)),
                      child: const Text('Discard'),
                    ),
                    TextButton(onPressed: () => _edit(m, d), child: const Text('Edit')),
                    const SizedBox(width: AppTokens.s2),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: SizedBox(
                          width: 112,
                          height: 44,
                          child: GradientButton(label: 'Save', onPressed: () => _save(m, d)),
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(width: AppTokens.s1),
                    Icon(Icons.check_circle, color: t.success, size: 20),
                    const SizedBox(width: AppTokens.s2),
                    Text('Saved', style: t.label.copyWith(color: t.success)),
                    const Spacer(),
                    TextButton(
                      onPressed: () async {
                        await s.deleteTxn(saved);
                        if (mounted) setState(() => m.saved.remove(d));
                      },
                      child: const Text('Undo'),
                    ),
                  ],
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
  final VoidCallback onPressed;
  const _MicButton({required this.listening, required this.onPressed});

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
                spreadRadius: listening ? 4 : 0,
                offset: const Offset(0, 4),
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
                child: Icon(listening ? Icons.stop_rounded : Icons.mic, color: on, size: 26),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
