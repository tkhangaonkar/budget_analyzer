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

final _upiRe = RegExp(r'UPI\s*/\s*(DR|CR)\s*/\s*(\d+)\s*/(.*)$', caseSensitive: false);

// IFSC-style bank code ("YESB", "HDFC", "SBIN").
final _bankCodeRe = RegExp(r'^[A-Z]{4}$');

// The trailing branch/terminal info SBI appends after the UPI string.
final _tailRe = RegExp(r'\s*\d{9,}\s*AT\s*\d+.*$', caseSensitive: false);

/// Index of the bank-code segment in `payee/bank/vpa/note`: the first bank-code-looking segment after
/// the payee, so extra segments after the note ("RENT/OCT1/x") are ignored. The payee may itself contain
/// "/" ("M/S SHARMA STORES", "RAM/SITA"): when the segment after a candidate is also a bank code, it
/// cannot be the VPA, so the candidate was part of the payee and the next one is the bank.
int _bankIndex(List<String> segs) {
  final n = segs.length;
  var i = 1;
  while (i < n && !_bankCodeRe.hasMatch(segs[i])) {
    i++;
  }
  if (i >= n) return 1;
  while (i + 2 < n && _bankCodeRe.hasMatch(segs[i + 1])) {
    i++;
  }
  return i;
}

NarrationInfo parseNarration(String narration) {
  final text = narration.replaceAll(RegExp(r'\s+'), ' ').trim();
  final m = _upiRe.firstMatch(text);
  if (m != null && '/'.allMatches(m.group(3)!).length >= 2) {
    final segs = m.group(3)!.replaceFirst(_tailRe, '').split('/').map((e) => e.trim()).toList();
    final b = _bankIndex(segs);
    String seg(int i) => i < segs.length ? segs[i] : '';
    var payee = segs.sublist(0, b).join('/').trim();
    final bank = seg(b);
    final upiId = seg(b + 1);
    // Some banks put more slash-separated segments; the note is the first one.
    final rawNote = seg(b + 2);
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
      .map(
        (w) => (w.length <= 2 || RegExp(r'^[A-Z](/[A-Z])+$').hasMatch(w)) && w == w.toUpperCase()
            ? w
            : w[0].toUpperCase() + w.substring(1).toLowerCase(),
      )
      .join(' ');
}
