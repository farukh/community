/// A deterministic, local intent router. It never transmits the user's text.
/// Deliberately limited to supported resident questions, not a general LLM.
enum ResidentIntent {
  waterSupply,
  shuttle,
  contact,
  waterPlant,
  prayer,
  unknown,
}

class ResidentQuestion {
  const ResidentQuestion(
    this.intent, {
    this.lookup = '',
    this.society,
    this.block,
    this.explicitBlock = false,
    this.dayOffset,
    this.unsupportedDate = false,
  });

  final ResidentIntent intent;
  final String lookup;
  final String? society;
  final String? block;
  final bool explicitBlock;
  final int? dayOffset;
  final bool unsupportedDate;

  static final _aliases = <String, List<String>>{
    'plumber': ['plumber', 'plumbers', 'plumbing', 'nalka', 'nalka wala', 'پلمبر', 'نلکا'],
    'electrician': ['electrician', 'electricians', 'bijli wala', 'الیکٹریشن'],
    'carpenter': [
      'carpenter',
      'carpenters',
      'woodwork',
      'barhai',
      'barhai wala',
      'بڑھئی',
    ],
    'maintenance': ['maintenance', 'maintenance office', 'مینٹیننس'],
    'security': ['security', 'guard', 'سیکیورٹی'],
    'emergency': ['emergency', 'ambulance', 'ایمرجنسی', 'ایمبولینس'],
    'hospital': ['hospital', 'hospitals', 'doctor', 'ہسپتال', 'ڈاکٹر'],
  };

  static String normalize(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06ff]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static bool contains(String value, String term) =>
      ' $value '.contains(' ${normalize(term)} ');

  static List<String> contactTerms(String lookup) =>
      _aliases[lookup] ?? [lookup];

  static ResidentQuestion parse(String raw) {
    final q = normalize(raw);
    bool has(List<String> words) => words.any((word) => contains(q, word));
    if (q.isEmpty) return const ResidentQuestion(ResidentIntent.unknown);
    final water = has(['water', 'pani', 'paani', 'پانی', 'supply']);
    final shuttle = has(['shuttle', 'bus', 'شٹل', 'بس']);
    final plant = has(['filtration', 'filter plant', 'water plant', 'فلٹر']);
    final prayer = has(['namaz', 'prayer', 'نماز', 'اذان']);
    final knownContacts = _aliases.entries.where((e) => has(e.value)).toList();
    final contactRequest = has([
      'contact',
      'number',
      'phone',
      'call',
      'whatsapp',
      'find',
      'directory',
      'business',
      'رابطہ',
      'نمبر',
      'فون',
    ]);
    // A request for a service provider takes priority over similar service words.
    if (knownContacts.length == 1 &&
        (contactRequest || (!shuttle && !water && !prayer && !plant))) {
      return ResidentQuestion(
        ResidentIntent.contact,
        lookup: knownContacts.single.key,
      );
    }
    if (knownContacts.length > 1 ||
        [water || plant, shuttle, prayer].where((v) => v).length > 1) {
      return const ResidentQuestion(ResidentIntent.unknown);
    }
    if (plant) return const ResidentQuestion(ResidentIntent.waterPlant);
    if (prayer) return const ResidentQuestion(ResidentIntent.prayer);
    if (shuttle) {
      // The existing data is a timetable, not a tracking service.
      if (has(['live', 'tracking', 'location', 'where', 'kahan', 'kidhar', 'کہاں', 'لوکیشن', 'مقام'])) {
        return const ResidentQuestion(
          ResidentIntent.shuttle,
          lookup: 'timetable-only',
        );
      }
      return const ResidentQuestion(ResidentIntent.shuttle);
    }
    if (water && !contactRequest) {
      final society = has(['lilly', 'lily', 'lil', 'للی'])
          ? 'lilly'
          : has(['oleander', 'ole', 'اولینڈر'])
          ? 'oleander'
          : null;
      const blockLetters = {
        'a':'A', 'b':'B', 'c':'C', 'd':'D', 'e':'E',
        'اے':'A', 'بی':'B', 'سی':'C', 'ڈی':'D', 'ای':'E',
      };
      final blocks = RegExp(r'(?:block|sector|بلاک|سیکٹر)\s+(a|b|c|d|e|اے|بی|سی|ڈی|ای)(?=\s|$)')
          .allMatches(q)
          .map((m) => blockLetters[m.group(1)]!)
          .toSet();
      final mentionsBlock = has([
        'block',
        'sector',
        'بلاک',
        'سیکٹر',
        'lilly',
        'lily',
        'lil',
        'oleander',
        'ole',
        'للی',
        'اولینڈر',
      ]);
      final tomorrow = has(['tomorrow', 'kal', 'کل']);
      final today = has(['today', 'aaj', 'آج']);
      final unsupported =
          has([
            'yesterday',
            'last',
            'next week',
            'next month',
            'last week',
            'last month',
            'tha',
            'thi',
            'aya tha',
            'آیا تھا',
            'parson',
            'پرسوں',
          ]) ||
          RegExp(r'\b\d{1,4}\b').hasMatch(q) ||
          (today && tomorrow);
      final ambiguousSocieties =
          has(['lilly', 'lily', 'lil', 'للی']) &&
          has(['oleander', 'ole', 'اولینڈر']);
      return ResidentQuestion(
        ResidentIntent.waterSupply,
        society: ambiguousSocieties ? null : society,
        block: blocks.length == 1 ? blocks.single : null,
        explicitBlock: mentionsBlock,
        dayOffset: tomorrow
            ? 1
            : today
            ? 0
            : null,
        unsupportedDate: unsupported,
      );
    }
    // Dynamic categories: only a contact request with a non-empty search term.
    if (contactRequest) {
      const filler = {
        'find',
        'me',
        'a',
        'an',
        'the',
        'i',
        'need',
        'want',
        'please',
        'show',
        'contact',
        'contacts',
        'number',
        'phone',
        'call',
        'whatsapp',
        'for',
        'of',
        'is',
        'what',
        'who',
        'business',
        'directory',
        'ka',
        'ki',
        'koi',
        'chahiye',
        'chahye',
        'batao',
        'do',
        'رابطہ',
        'نمبر',
        'فون',
        'کا',
        'کی',
        'کے',
        'کوئی',
        'چاہیے',
        'بتائیں',
        'بتاؤ',
      };
      final terms = q
          .split(' ')
          .where((word) => !filler.contains(word))
          .join(' ');
      if (terms.isNotEmpty)
        return ResidentQuestion(ResidentIntent.contact, lookup: terms);
    }
    return const ResidentQuestion(ResidentIntent.unknown);
  }
}
