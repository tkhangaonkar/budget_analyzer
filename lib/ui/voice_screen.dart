import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/app_state.dart';
import '../logic/analytics.dart';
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
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Add by voice')),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _msgs.length,
              itemBuilder: (c, i) => _bubble(_msgs[i], theme),
            ),
          ),
          if (_listening)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                _partial.isEmpty ? 'Listening…' : _partial,
                style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _handle,
                      decoration: InputDecoration(
                        hintText: 'e.g. lunch 120 at Punjabi mess',
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        suffixIcon: IconButton(icon: const Icon(Icons.send), onPressed: () => _handle(_input.text)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FloatingActionButton(
                    heroTag: 'mic',
                    onPressed: _toggleMic,
                    backgroundColor: _listening ? theme.colorScheme.error : theme.colorScheme.primary,
                    foregroundColor: _listening ? theme.colorScheme.onError : theme.colorScheme.onPrimary,
                    child: Icon(_listening ? Icons.stop : Icons.mic),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(_Msg m, ThemeData theme) {
    final s = context.watch<AppState>();
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 320),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: m.fromUser ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(m.text, style: TextStyle(color: m.fromUser ? theme.colorScheme.onPrimary : null)),
    );
    if (m.fromUser) return Align(alignment: Alignment.centerRight, child: bubble);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bubble,
        for (final d in m.drafts)
          if (!m.discarded.contains(d)) _draftCard(m, d, s, theme),
      ],
    );
  }

  Widget _draftCard(_Msg m, VoiceDraft d, AppState s, ThemeData theme) {
    final saved = m.saved[d];
    final cat = d.category == null ? null : s.cat(d.category!);
    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      margin: const EdgeInsets.only(bottom: 8),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    cat?.iconData ?? Icons.help_outline,
                    color: cat == null ? theme.colorScheme.outline : AppTokens.of(context).catColor(cat),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.payee, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          [
                            cat?.name ?? 'Category: automatic',
                            if (d.note != null) '“${d.note}”',
                            DateFormat('d MMM').format(d.date),
                          ].join(' · '),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${d.isDebit ? '-' : '+'}${money(d.amount)}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: d.isDebit ? null : const Color(0xFF1E9E5A),
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (saved == null) ...[
                    TextButton(onPressed: () => setState(() => m.discarded.add(d)), child: const Text('Discard')),
                    TextButton(onPressed: () => _edit(m, d), child: const Text('Edit')),
                    FilledButton.tonal(onPressed: () => _save(m, d), child: const Text('Save')),
                  ] else ...[
                    const Icon(Icons.check_circle, color: Color(0xFF1E9E5A), size: 18),
                    const SizedBox(width: 4),
                    const Text('Saved'),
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
