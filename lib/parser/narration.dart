/// Parses the "Details"/narration text of a bank transaction.
///
/// SBI UPI narrations look like:
///   WDL TFR UPI/DR/664447357452/SHUKRIYA /YESB/paytmqr60v/coff 0097690162095 AT 15454 INDUSTRIAL ESTATE KAKATI
///   DEP TFR UPI/CR/820992265294/TEJAS S /HDFC/8073733616/Paym 0097732162091 AT 15454 ...
/// i.e. `UPI/<DR|CR>/<ref>/<payee name>/<bank code>/<upi id (truncated)>/<note (truncated to ~4 chars)>`
class NarrationInfo {
  final String payee; // display name of the counterparty
  final String? upiId; // (possibly truncated) VPA / handle
  final String? upiRef;
  final String? bankCode;
  final String? note; // user note, null when bank default / absent
  final String? rawNote;
  final bool isUpi;

  const NarrationInfo({
    required this.payee,
    this.upiId,
    this.upiRef,
    this.bankCode,
    this.note,
    this.rawNote,
    this.isUpi = false,
  });

  /// Stable key used to remember category rules for a payee.
  String get payeeKey {
    // Bank statements cut the UPI id to ~10 characters ("paytmqr60v"), apps show it
    // in full ("paytmqr60vb6k@ptys"): key on the first 10 chars of the local part
    // so rules learned from either source apply to both.
    var id = upiId?.trim().toLowerCase().replaceAll(RegExp(r'[\s…·]|\.{2,}'), '').split('@').first;
    if (id != null && id.length > 10) id = id.substring(0, 10);
    if (id != null && id.length >= 4 && !_genericHandles.contains(id)) {
      return 'upi:$id';
    }
    return 'name:${payee.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';
  }
}

// Handles that are shared by many merchants – don't key rules on them alone.
const _genericHandles = {'upi', 'paytm', 'ybl', 'okaxis', 'oksbi', 'okhdfcbank'};

/// Notes that banks/apps fill in automatically when the user typed nothing.
final _defaultNotes = <RegExp>[
  RegExp(r'^up?i?$', caseSensitive: false),
  RegExp(r'^pay(m|me|men|ment)?$', caseSensitive: false),
  RegExp(r'^pay ?(to|t)?$', caseSensitive: false),
  RegExp(r'^(na|n/a|nil|null|none|-|sent|paid|send|tran|trf|collect)$', caseSensitive: false),
  RegExp(r'^\d+$'),
  RegExp(
    r'^(pay(ment)? to|paid (to|via|using)|sent (to|via|using)|payment (from|for)|upi (payment|transaction))\b',
    caseSensitive: false,
  ),
];

bool isDefaultNote(String note) {
  final n = note.trim();
  if (n.isEmpty) return true;
  return _defaultNotes.any((r) => r.hasMatch(n));
}

final _upiRe = RegExp(r'UPI\s*/\s*(DR|CR)\s*/\s*(\d+)\s*/([^/]*)/([^/]*)/([^/]*)/?(.*)$', caseSensitive: false);

// The trailing branch/terminal info SBI appends after the UPI string.
final _tailRe = RegExp(r'\s*\d{9,}\s*AT\s*\d+.*$', caseSensitive: false);

NarrationInfo parseNarration(String narration) {
  final text = narration.replaceAll(RegExp(r'\s+'), ' ').trim();
  final m = _upiRe.firstMatch(text);
  if (m != null) {
    var payee = m.group(3)!.trim();
    final bank = m.group(4)!.trim();
    final upiId = m.group(5)!.trim();
    var rest = m.group(6) ?? '';
    rest = rest.replaceFirst(_tailRe, '').trim();
    // Some banks put more slash-separated segments; the note is the first one.
    final rawNote = rest.split('/').first.trim();
    final note = isDefaultNote(rawNote) ? null : rawNote.toLowerCase();
    if (payee.isEmpty) payee = upiId.isNotEmpty ? upiId : 'UPI';
    return NarrationInfo(
      payee: titleCase(payee),
      upiId: upiId.isEmpty ? null : upiId,
      upiRef: m.group(2),
      bankCode: bank.isEmpty ? null : bank,
      note: note,
      rawNote: rawNote.isEmpty ? null : rawNote,
      isUpi: true,
    );
  }
  // Non-UPI: strip the common SBI prefixes and the branch tail.
  var cleaned = text
      .replaceFirst(_tailRe, '')
      .replaceFirst(RegExp(r'^(WDL|DEP)\s+TFR\s*', caseSensitive: false), '')
      .trim();
  if (cleaned.isEmpty) cleaned = text;
  if (cleaned.length > 40) cleaned = cleaned.substring(0, 40).trim();
  return NarrationInfo(payee: cleaned.isEmpty ? 'Unknown' : cleaned);
}

String titleCase(String s) {
  return s
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w.length <= 2 && w == w.toUpperCase() ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}
