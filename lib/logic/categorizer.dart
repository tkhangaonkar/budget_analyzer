import '../models/models.dart';
import '../parser/narration.dart';

/// Built-in note tags. SBI cuts UPI notes to ~4 characters, so tags are
/// matched on their first 4 letters ("grocery" -> "groc").
const defaultTags = <String, String>{
  // food
  'food': 'food', 'lunc': 'food', 'dinn': 'food', 'brea': 'food', 'bf': 'food', 'snac': 'food',
  'coff': 'food', 'tea': 'food', 'chai': 'food', 'juic': 'food', 'meal': 'food', 'hote': 'food',
  'rest': 'food', 'cafe': 'food', 'swig': 'food', 'zoma': 'food', 'pizz': 'food', 'bisc': 'food',
  'cake': 'food', 'swee': 'food', 'wate': 'food', 'milk': 'groceries',
  // groceries
  'groc': 'groceries', 'gro': 'groceries', 'vege': 'groceries', 'veg': 'groceries', 'frui': 'groceries',
  'kira': 'groceries', 'ration': 'groceries', 'rati': 'groceries', 'mart': 'groceries', 'dmar': 'groceries',
  'blin': 'groceries', 'zept': 'groceries', 'egg': 'groceries',
  // transport
  'auto': 'transport', 'cab': 'transport', 'taxi': 'transport', 'bus': 'transport', 'trai': 'transport',
  'trav': 'transport', 'uber': 'transport', 'ola': 'transport', 'rapi': 'transport', 'metr': 'transport',
  'park': 'transport', 'toll': 'transport', 'flig': 'transport', 'tick': 'transport',
  // fuel
  'fuel': 'fuel', 'petr': 'fuel', 'dies': 'fuel', 'pet': 'fuel', 'cng': 'fuel',
  // shopping
  'shop': 'shopping', 'clot': 'shopping', 'dres': 'shopping', 'shoe': 'shopping', 'amaz': 'shopping',
  'flip': 'shopping', 'myn': 'shopping', 'myntr': 'shopping', 'mynt': 'shopping', 'elec': 'bills',
  // bills
  'bill': 'bills', 'rech': 'bills', 'mobi': 'bills', 'wifi': 'bills', 'inte': 'bills', 'curr': 'bills',
  'ligh': 'bills', 'gas': 'bills', 'cyli': 'bills', 'dth': 'bills', 'jio': 'bills', 'airt': 'bills',
  // rent & home
  'rent': 'rent', 'home': 'rent', 'room': 'rent', 'main': 'rent', 'maid': 'rent', 'hous': 'rent',
  // health
  'medi': 'health', 'doct': 'health', 'hosp': 'health', 'phar': 'health', 'tabl': 'health', 'clin': 'health',
  'gym': 'health', 'test': 'health', 'lab': 'health',
  // entertainment
  'movi': 'entertainment', 'film': 'entertainment', 'ente': 'entertainment', 'netf': 'entertainment',
  'game': 'entertainment', 'part': 'entertainment', 'trip': 'entertainment', 'outi': 'entertainment',
  'subs': 'entertainment', 'spot': 'entertainment', 'prim': 'entertainment', 'hots': 'entertainment',
  // education
  'educ': 'education', 'book': 'education', 'fees': 'education', 'fee': 'education', 'cour': 'education',
  'scho': 'education', 'coll': 'education', 'exam': 'education', 'stat': 'education', 'xero': 'education',
  'prin': 'education',
  // emi
  'emi': 'emi', 'loan': 'emi', 'cred': 'emi', 'card': 'emi',
  // savings
  'sip': 'invest', 'inve': 'invest', 'mf': 'invest', 'save': 'invest', 'savi': 'invest', 'stoc': 'invest',
  'gold': 'invest', 'fd': 'invest', 'rd': 'invest', 'lic': 'invest', 'insu': 'invest',
  // family / friends
  'mom': 'family', 'dad': 'family', 'fami': 'family', 'frie': 'family', 'gift': 'family',
  'lend': 'family', 'retu': 'family', 'spli': 'family', 'brot': 'family', 'sist': 'family',
  // personal
  'salo': 'personal', 'hair': 'personal', 'cut': 'personal', 'parl': 'personal', 'laun': 'personal',
  'iron': 'personal', 'cosm': 'personal',
  // income
  'sala': 'salary', 'sal': 'salary', 'stip': 'salary', 'bonu': 'salary', 'inco': 'salary',
};

/// Merchant / VPA keywords used when there is no note.
const merchantKeywords = <String, String>{
  'swiggy': 'food',
  'zomato': 'food',
  'eatsure': 'food',
  'dominos': 'food',
  'mcdonald': 'food',
  'kfc': 'food',
  'cafe': 'food',
  'hotel': 'food',
  'restaurant': 'food',
  'bakery': 'food',
  'tea': 'food',
  'juice': 'food',
  'dhaba': 'food',
  'canteen': 'food',
  'chai': 'food',
  'chaipoint': 'food',
  'chaayos': 'food',
  'bigbasket': 'groceries',
  'blinkit': 'groceries',
  'zepto': 'groceries',
  'dmart': 'groceries',
  'grofers': 'groceries',
  'jiomart': 'groceries',
  'kirana': 'groceries',
  'reliance retail': 'groceries',
  'general store': 'groceries',
  'provision': 'groceries',
  'supermarket': 'groceries',
  'instamart': 'groceries',
  'uber': 'transport',
  'olacabs': 'transport',
  'olamoney': 'transport',
  'ola': 'transport',
  'rapido': 'transport',
  'irctc': 'transport',
  'redbus': 'transport',
  'metro': 'transport',
  'fastag': 'transport',
  'ksrtc': 'transport',
  'petrol': 'fuel',
  'hpcl': 'fuel',
  'bpcl': 'fuel',
  'iocl': 'fuel',
  'indian oil': 'fuel',
  'fuel': 'fuel',
  'filling station': 'fuel',
  'service station': 'fuel',
  'amazon': 'shopping',
  'flipkart': 'shopping',
  'myntra': 'shopping',
  'ajio': 'shopping',
  'meesho': 'shopping',
  'nykaa': 'personal',
  'decathlon': 'shopping',
  'trends': 'shopping',
  'airtel': 'bills',
  'jio': 'bills',
  'vodafone': 'bills',
  'vi': 'bills',
  'bsnl': 'bills',
  'electricity': 'bills',
  'hescom': 'bills',
  'bescom': 'bills',
  'tata power': 'bills',
  'mahavitaran': 'bills',
  'bharat gas': 'bills',
  'indane': 'bills',
  'broadband': 'bills',
  'tatasky': 'bills',
  'tata play': 'bills',
  'netflix': 'entertainment',
  'spotify': 'entertainment',
  'hotstar': 'entertainment',
  'primevideo': 'entertainment',
  'bookmyshow': 'entertainment',
  'pvr': 'entertainment',
  'inox': 'entertainment',
  'youtube': 'entertainment',
  'apollo': 'health',
  'pharmacy': 'health',
  'medical': 'health',
  'hospital': 'health',
  'clinic': 'health',
  'pharmeasy': 'health',
  '1mg': 'health',
  'netmeds': 'health',
  'diagnostic': 'health',
  'zerodha': 'invest',
  'groww': 'invest',
  'upstox': 'invest',
  'indmoney': 'invest',
  'coin': 'invest',
  'mutual fund': 'invest',
  'lic': 'invest',
  'nps': 'invest',
  'salon': 'personal',
  'parlour': 'personal',
  'urbanclap': 'personal',
  'urban company': 'personal',
  'school': 'education',
  'college': 'education',
  'academy': 'education',
  'udemy': 'education',
};

/// Short brand keywords that are distinctive enough to match anywhere ("myjio@sbi", "PVRINOX").
const _shortBrandsAnywhere = {'jio', 'pvr', 'inox'};

/// Short brand keywords that may start a joined word ("uberindia@axis") but not end one ("tubers").
/// Not "ola": it starts names ("Olakkal", "Olafsson"); "olacabs" and "olamoney" are listed in full.
const _shortBrandsPrefix = {'uber'};

/// Keywords of 4 letters or fewer ("vi", "lic", "tea") must be whole words, or "Ravi" is Bills and
/// "Public" is Investments; a few brands are exempt above. Longer keywords may sit inside a VPA
/// ("paytm-swiggyinstamart@paytm").
final _merchantPatterns = [
  for (final e in merchantKeywords.entries)
    (
      RegExp(switch (e.key) {
        final k when k.length > 4 || _shortBrandsAnywhere.contains(k) => RegExp.escape(k),
        final k when _shortBrandsPrefix.contains(k) => '(?<![a-z0-9])${RegExp.escape(k)}',
        final k => '(?<![a-z0-9])${RegExp.escape(k)}(?![a-z0-9])',
      }),
      e.value,
    ),
];

/// Bank charge words, but not inside "RECHARGE" or "COFFEE".
final _chargesRe = RegExp(r'(?<!RE)CHARGE|CHRG|\bFEES?\b|GST|SMS ALERT|\bAMC\b|PENAL');

/// A remembered kind, if it fits the direction: debits are expense or transfer,
/// credits are income, refund or transfer.
TxnKind? _kindFor(TxnKind? ruleKind, bool isDebit) => switch (ruleKind) {
  null => null,
  TxnKind.transfer => TxnKind.transfer,
  TxnKind.expense => isDebit ? TxnKind.expense : TxnKind.income,
  TxnKind.income || TxnKind.refund => isDebit ? TxnKind.expense : ruleKind,
};

class Categorizer {
  final Map<String, String> tags; // note tag -> category id (user + defaults)
  final Map<String, PayeeRule> payeeRules;

  Categorizer({required this.tags, required this.payeeRules});

  /// Look up a note tag: exact, then first-4-letters, then prefix of a tag.
  String? categoryForNote(String? note) {
    if (note == null) return null;
    final n = note.toLowerCase().trim();
    if (n.isEmpty) return null;
    if (tags.containsKey(n)) return tags[n];
    final n4 = n.length > 4 ? n.substring(0, 4) : n;
    if (tags.containsKey(n4)) return tags[n4];
    // user typed a long tag ("grocery") which the bank cut to "groc"
    // Both sides need 4+ letters, or "pet food" -> fuel ("pet") and "sales" -> salary ("sal").
    for (final e in tags.entries) {
      if ((n.length >= 4 && e.key.startsWith(n)) || (e.key.length >= 4 && n.startsWith(e.key))) return e.value;
    }
    return null;
  }

  String? categoryForMerchant(String text) {
    final t = text.toLowerCase();
    for (final (re, cat) in _merchantPatterns) {
      if (re.hasMatch(t)) return cat;
    }
    return null;
  }

  /// Returns (category, kind).
  (String, TxnKind) classify({required NarrationInfo info, required String narration, required bool isDebit}) {
    final rule = payeeRules[info.payeeKey];
    var kind = isDebit ? TxnKind.expense : TxnKind.income;
    final upper = narration.toUpperCase();
    if (!isDebit && RegExp(r'\bREV\b|REVERSAL|REFUND|RFND|CASHBACK').hasMatch(upper)) kind = TxnKind.refund;

    // 1. A note the user typed wins (it describes *this* payment).
    final byNote = categoryForNote(info.note);
    if (byNote != null) {
      if (rule?.kind == TxnKind.transfer) return (byNote, TxnKind.transfer);
      if (!isDebit && byNote != 'salary' && kind == TxnKind.income) {
        // e.g. a friend paying back their share of "food"
        return (byNote, TxnKind.refund);
      }
      return (byNote, kind);
    }
    // 2. Remembered payee decision.
    // The rule's kind applies only when it fits the direction: a "refund" learnt from a friend
    // paying back must not turn later payments *to* that friend into refunds.
    if (rule != null) return (rule.category, _kindFor(rule.kind, isDebit) ?? kind);
    // 3. Non-UPI narration keywords.
    if (RegExp(r'ATM|CASH WDL|CSH WDL|ATW|NFS').hasMatch(upper) && isDebit) return ('cash', kind);
    if (_chargesRe.hasMatch(upper) && isDebit) return ('charges', kind);
    if (RegExp(r'INTEREST|INT\.?\s*PD|INT CREDIT|CREDIT INTEREST').hasMatch(upper) && !isDebit) return ('salary', kind);
    if (RegExp(r'SALARY|SAL\b|PAYROLL').hasMatch(upper) && !isDebit) return ('salary', kind);
    if (RegExp(r'\bEMI\b|LOAN|NACH|ACH D').hasMatch(upper) && isDebit) return ('emi', kind);
    // 4. Merchant keywords in payee / VPA.
    final byMerchant = categoryForMerchant('${info.payee} ${info.upiId ?? ''}');
    if (byMerchant != null) return (byMerchant, kind);
    return (isDebit ? uncategorized : 'salary', kind);
  }
}
