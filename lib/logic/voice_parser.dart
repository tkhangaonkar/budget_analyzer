import 'categorizer.dart';

/// A transaction understood from a spoken / typed sentence.
class VoiceDraft {
  double amount;
  bool isDebit;
  String payee;
  String? note;
  DateTime date;
  String? category;
  VoiceDraft({
    required this.amount,
    required this.isDebit,
    required this.payee,
    required this.note,
    required this.date,
    required this.category,
  });
  @override
  String toString() =>
      '${isDebit ? '-' : '+'}$amount $payee note=$note cat=$category ${date.toIso8601String().substring(0, 10)}';
}

const _units = {
  'zero': 0,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
  'a': 1,
  'an': 1,
};
const _scales = {'hundred': 100, 'thousand': 1000, 'k': 1000, 'lakh': 100000, 'lakhs': 100000, 'lac': 100000};

/// "two hundred fifty" -> "250", "2.5k" -> "2500", "1 lakh" -> "100000".
String _wordsToNumbers(String s) {
  // 2.5k / 2k / 1.2 lakh
  s = s.replaceAllMapped(RegExp(r'(\d+(?:\.\d+)?)\s*(k|thousand|lakhs?|lac)\b'), (m) {
    final v = double.parse(m.group(1)!) * _scales[m.group(2)!]!;
    return v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
  });
  final tokens = s.split(' ');
  final out = <String>[];
  var i = 0;
  while (i < tokens.length) {
    final t = tokens[i];
    final isNumWord = _units.containsKey(t) && !(t == 'a' || t == 'an');
    if (!isNumWord) {
      out.add(t);
      i++;
      continue;
    }
    var total = 0, current = 0;
    var j = i;
    while (j < tokens.length) {
      final w = tokens[j];
      if (_units.containsKey(w) && !(w == 'a' || w == 'an')) {
        final v = _units[w]!;
        if (v >= 20 && v % 10 == 0 && current > 0 && current < 100 && !(current >= 20 && current % 10 == 0)) {
          // "one fifty" = 150, "twelve fifty" = 1250: a tens word after a small number means hundreds
          current = current * 100 + v;
        } else {
          current += v;
        }
      } else if (_scales.containsKey(w)) {
        final sc = _scales[w]!;
        if (sc == 100) {
          current = (current == 0 ? 1 : current) * 100;
        } else {
          total += (current == 0 ? 1 : current) * sc;
          current = 0;
        }
      } else if (w == 'and' && j + 1 < tokens.length && _units.containsKey(tokens[j + 1]) && j > i) {
        // "two hundred and fifty"
      } else {
        break;
      }
      j++;
    }
    out.add('${total + current}');
    i = j;
  }
  return out.join(' ');
}

final _numberRe = RegExp(r'(?<![\d.])(\d{1,3}(?:,\d{2,3})+|\d+)(?:\.(\d{1,2}))?(?![\d])');
final _currencyBeforeRe = RegExp(r'(?:₹|\brs\.?|\binr|\brupees?)\s*$');
final _currencyAfterRe = RegExp(r'^\s*(?:₹|rs\b\.?|inr\b|rupees?\b|bucks\b|/-)');
final _moneyWordBeforeRe = RegExp(r'\b(?:for|of|costs?|worth|paid|spent|was|is)\s+$');

/// Words that may follow an amount without making it a count ("2 shirts" is a count).
const _notCountWords = {
  'for', 'on', 'at', 'to', 'from', 'in', 'by', 'via', 'using', 'with', 'and', 'also', 'plus', 'then', //
  'only', 'cash', 'upi', 'gpay', 'phonepe', 'paytm', 'pop', 'back', 'refund', 'salary', 'each', 'total',
  'spent', 'paid', 'received', 'yesterday', 'today', 'tonight', 'ago', 'last', 'this',
};

/// The money amount among the numbers of one part: a number with a currency word wins, then one
/// after "for"/"paid"/…, then the last one. Counts ("2 shirts") are used only when nothing else is
/// left, and then the largest is taken.
({double value, int start, int end, bool count})? _pickAmount(String part) {
  final cands = <({double value, int start, int end, int score, bool count})>[];
  for (final n in _numberRe.allMatches(part)) {
    final before = part.substring(0, n.start), after = part.substring(n.end);
    final value = double.parse('${n.group(1)!.replaceAll(',', '')}.${n.group(2) ?? '0'}');
    final cb = _currencyBeforeRe.firstMatch(before), ca = _currencyAfterRe.firstMatch(after);
    final next = RegExp(r'^\s+([a-z]+)\b').firstMatch(after)?.group(1);
    final currency = cb != null || ca != null;
    // part of a word ("30th", "4g", "qr60"): not an amount
    if (!currency && (RegExp(r'[a-z]$').hasMatch(before) || RegExp(r'^[a-z]').hasMatch(after))) continue;
    final count = !currency && next != null && !_notCountWords.contains(next);
    final score = currency ? 2 : (_moneyWordBeforeRe.hasMatch(before) ? 1 : 0);
    final start = cb == null ? n.start : n.start - cb.group(0)!.length;
    final end = ca == null ? n.end : n.end + ca.group(0)!.length;
    cands.add((value: value, start: start, end: end, score: score, count: count));
  }
  if (cands.isEmpty) return null;
  final money = cands.where((c) => !c.count).toList();
  if (money.isEmpty) {
    final c = cands.reduce((a, b) => b.value > a.value ? b : a);
    return (value: c.value, start: c.start, end: c.end, count: true);
  }
  final best = money.reduce((a, b) => b.score > a.score || (b.score == a.score && a.score == 0) ? b : a);
  return (value: best.value, start: best.start, end: best.end, count: false);
}

// "got"/"get" mean money in only next to a money-in word: "got 200 from Tejas", "got paid 5000",
// "got 500 interest".
// "got vegetables 200" is spending.
final _creditRe = RegExp(
  r'\b(received|receive|(?:got|get)(?=(?:\s+\S+){0,3}?\s+(?:from|salary|back|refund\w*|paid|bonus|interest|reimburs\w*|cashback|dividend|credited|returned|stipend|pension)\b)|credited|salary|refund(ed)?|cashback|paid back|returned|gave me|sent me|income|earned|deposit(ed)?)\b',
);
const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};
const _weekdays = {'monday': 1, 'tuesday': 2, 'wednesday': 3, 'thursday': 4, 'friday': 5, 'saturday': 6, 'sunday': 7};

/// Words that end a payee / note phrase.
final _stop = RegExp(
  r'\b(for|on|at|to|from|yesterday|today|tonight|this|last|day|using|via|by|with|and|in|of|rupees?|rs|₹|\d+(st|nd|rd|th)?)\b',
);

(DateTime, String) _extractDate(String s, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  if (RegExp(r'\bday before yesterday\b').hasMatch(s)) {
    return (today.subtract(const Duration(days: 2)), s.replaceFirst(RegExp(r'\bday before yesterday\b'), ' '));
  }
  if (RegExp(r'\byesterday\b').hasMatch(s)) {
    return (today.subtract(const Duration(days: 1)), s.replaceFirst(RegExp(r'\byesterday\b'), ' '));
  }
  if (RegExp(r'\b(today|tonight|this morning|this evening|now)\b').hasMatch(s)) {
    return (today, s.replaceFirst(RegExp(r'\b(today|tonight|this morning|this evening|now)\b'), ' '));
  }
  final ago = RegExp(r'\b(\d+) days? ago\b').firstMatch(s);
  if (ago != null) {
    return (today.subtract(Duration(days: int.parse(ago.group(1)!))), s.replaceFirst(ago.group(0)!, ' '));
  }
  final wd = RegExp(r'\b(?:on |last )?(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b').firstMatch(s);
  if (wd != null) {
    final target = _weekdays[wd.group(1)!]!;
    var diff = (today.weekday - target) % 7;
    if (diff == 0) diff = 7;
    return (today.subtract(Duration(days: diff)), s.replaceFirst(wd.group(0)!, ' '));
  }
  // "on 5th", "on 5th november", "5 nov", "november 5". A bare "on 3" is not a date ("on 3 movie tickets"):
  // it needs an ordinal or a month word.
  final dm = RegExp(
    r'\b(?:on (?:the )?)?(\d{1,2})(st|nd|rd|th)?(?: of)?(?: (jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*)?\b(?=(?: |$))',
  ).allMatches(s).where((m) => m.group(2) != null || m.group(3) != null).firstOrNull;
  if (dm != null) {
    final dt = _pastDay(today, dm.group(3) == null ? null : _months[dm.group(3)!], int.parse(dm.group(1)!));
    if (dt != null) return (dt, s.replaceFirst(dm.group(0)!, ' '));
  }
  final md = RegExp(r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* (\d{1,2})(?:st|nd|rd|th)?\b')
      .firstMatch(s);
  if (md != null) {
    final dt = _pastDay(today, _months[md.group(1)!], int.parse(md.group(2)!));
    if (dt != null) return (dt, s.replaceFirst(md.group(0)!, ' '));
  }
  return (today, s);
}

/// The latest date on or before [today] with day [d] (in [month] when given) that exists:
/// "on 30th" said on 3 March is 30 January, not "30 February" (which DateTime turns into 2 March).
DateTime? _pastDay(DateTime today, int? month, int d) {
  if (d < 1 || d > 31) return null;
  for (var k = 0; k <= 12; k++) {
    final dt = month == null ? DateTime(today.year, today.month - k, d) : DateTime(today.year - k, month, d);
    if (dt.day != d) continue; // no such day in that month
    if (!dt.isAfter(today)) return dt;
    if (month != null && k >= 4) break; // e.g. 29 February: stop after a few years
  }
  return null;
}

String _phraseAfter(String s, String keyword) {
  final m = RegExp('\\b$keyword (.+)').firstMatch(s);
  if (m == null) return '';
  final rest = m.group(1)!;
  final stop = _stop.firstMatch(rest);
  final p = (stop == null ? rest : rest.substring(0, stop.start)).trim();
  return p.split(' ').take(5).join(' ');
}

String _cap(String s) => s
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) => w.length <= 3 && w == w.toUpperCase() ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

const _filler = {
  'i',
  'spent',
  'spend',
  'paid',
  'pay',
  'gave',
  'give',
  'bought',
  'buy',
  'purchased',
  'for',
  'on',
  'at',
  'to',
  'from',
  'the',
  'a',
  'an',
  'my',
  'some',
  'rupees',
  'rupee',
  'rs',
  'and',
  'add',
  'expense',
  'of',
  'got',
  'get',
  'received',
  'me',
  'just',
  'today',
  'it',
  'was',
  'cost',
  'costs',
  'worth',
  'in',
  'cash',
  'by',
  'using',
  'via',
  'upi',
  'gpay',
  'phonepe',
  'paytm',
  'pop',
  'with',
  'had',
  'have',
  'did',
  'bucks',
  'ok',
  'please',
  'also',
  'then',
};

final _pairRe = RegExp(r'([a-z][a-z ]*?)\s+((?:₹|rs\.? ?)?\d+(?:\.\d{1,2})?(?: ?(?:rs|rupees?|bucks))?)(?=\s|$)');

final _monthWordRe = RegExp(
  r'^(jan(uary)?|feb(ruary)?|mar(ch)?|apr(il)?|may|june?|july?|aug(ust)?|sep(t|tember)?|oct(ober)?|nov(ember)?|dec(ember)?)$',
);

/// "tea 20 coffee 30" (no "and"): a run of `<words> <amount>` pairs, each naming something, is one payment
/// per pair. "bought 2 shirts for 1500" is not split: "bought" alone names nothing.
List<String> _splitPairs(String piece) {
  final t = piece.trim();
  final pairs = <String>[];
  var pos = 0;
  for (final m in _pairRe.allMatches(t)) {
    if (m.start != pos && t.substring(pos, m.start).trim().isNotEmpty) return [piece];
    final words = m.group(1)!.split(' ').where((w) => w.isNotEmpty);
    // "feb 30" left over from an impossible date names nothing either
    bool naming(String w) => !_filler.contains(w) && !_monthWordRe.hasMatch(w);
    if (!words.any(naming)) return [piece];
    pairs.add(m.group(0)!.trim());
    pos = m.end;
  }
  if (pairs.length < 2 || t.substring(pos).trim().isNotEmpty) return [piece];
  return pairs;
}

/// Parses one or more transactions from a sentence.
List<VoiceDraft> parseSpoken(String input, {DateTime? now, Categorizer? categorizer}) {
  now ??= DateTime.now();
  var s = ' ${input.toLowerCase()} '
      .replaceAll(RegExp(r'[!?;]'), ' ')
      .replaceAll(RegExp(r'(?<=\d),(?=\d)'), ',')
      .replaceAll(RegExp(r'(?<!\d)[.,](?!\d)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  s = _wordsToNumbers(s);
  final (date, rest0) = _extractDate(s, now);
  final rest = rest0.replaceAll(RegExp(r'\s+'), ' ').trim();

  // Split "40 for tea and 100 for snacks" into parts that each carry an amount.
  final parts = <String>[];
  final pieces = [for (final p in rest.split(RegExp(r'\b(?:and|also|plus|then)\b|,(?!\d)'))) ..._splitPairs(p)];
  var buf = '';
  for (final p in pieces) {
    // a piece with only a count ("bought 2 shirts") belongs with the next one
    bool hasMoney(String x) => _pickAmount(' $x ')?.count == false;
    if (hasMoney(p) && hasMoney(buf)) {
      parts.add(buf);
      buf = p;
    } else {
      buf = '$buf and $p';
    }
  }
  parts.add(buf);

  final globalCredit = _creditRe.hasMatch(rest);
  final out = <VoiceDraft>[];
  for (final raw in parts) {
    final part = ' ${raw.trim()} ';
    final m = _pickAmount(part);
    if (m == null) continue;
    final amount = m.value;
    if (amount <= 0) continue;
    final text = part.replaceRange(m.start, m.end, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final isCredit = _creditRe.hasMatch(part) || (globalCredit && parts.length == 1);

    var payee = _phraseAfter(text, isCredit ? 'from' : 'at');
    if (payee.isEmpty) payee = _phraseAfter(text, isCredit ? 'from' : 'to');
    var note = _phraseAfter(text, 'for');
    if (note.isEmpty) note = _phraseAfter(text, 'on');
    if (note.isEmpty) {
      // "petrol 500", "tea 40": remaining meaningful words
      final words = text.split(' ').where((w) => w.isNotEmpty && !_filler.contains(w) && !RegExp(r'^\d').hasMatch(w));
      final payeeWords = payee.split(' ').toSet();
      note = words.where((w) => !payeeWords.contains(w) && !_creditRe.hasMatch(w)).take(3).join(' ');
    }
    if (isCredit && note.isEmpty && RegExp(r'\bsalary\b').hasMatch(part)) note = 'salary';
    if (isCredit && RegExp(r'\bsalary\b').hasMatch(part) && payee.isEmpty) payee = 'Salary';

    String? category;
    final c = categorizer;
    if (c != null) {
      for (final w in [...note.split(' '), ...text.split(' ')]) {
        if (w.length < 2 || _filler.contains(w)) continue;
        category = c.categoryForNote(w) ?? c.categoryForMerchant(w);
        if (category != null) break;
      }
      category ??= payee.isEmpty ? null : c.categoryForMerchant(payee);
    }
    out.add(
      VoiceDraft(
        amount: amount,
        isDebit: !isCredit,
        payee: payee.isEmpty ? (note.isEmpty ? 'Cash' : _cap(note)) : _cap(payee),
        note: note.isEmpty ? null : note,
        date: date,
        category: category,
      ),
    );
  }
  return out;
}
