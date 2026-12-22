/// Select the script/language locally; no question text leaves the device.
/// Urdu script takes precedence in a mixed-script query. Roman Urdu uses
/// common conversational words rather than English service names alone.
enum AssistantLanguage {
  english,
  romanUrdu,
  urdu;

  static AssistantLanguage detect(String text) {
    if (RegExp(r'[\u0621-\u063a\u0641-\u064a\u0671-\u06d3]').hasMatch(text)) {
      return urdu;
    }
    final tokens = text.toLowerCase().split(RegExp(r'[^a-z]+')).toSet();
    const romanWords = {
      'pani', 'paani', 'kab', 'kahan', 'kidhar', 'kaise', 'kaisay',
      'kese', 'kesay', 'ka', 'ki', 'kay', 'ke', 'ko', 'mein', 'main',
      'mai', 'me', 'chahiye', 'chahye', 'chahiy', 'batao', 'batain', 'bataye',
      'hai', 'hay', 'hain', 'haan', 'nahi', 'nai', 'aaj', 'aj', 'kal',
      'ayega', 'aayega', 'aega', 'ayga', 'ata', 'aata', 'agla', 'agli',
      'kya', 'kon', 'kaun', 'wala', 'wali', 'nalka', 'barhai',
    };
    // "me" and "main" occur in English too; don't use them alone.
    final evidence = tokens.intersection(romanWords)..removeAll({'me', 'main'});
    return evidence.isNotEmpty ? romanUrdu : english;
  }

  bool get isRtl => this == urdu;

  String pick(String english, String romanUrdu, String urdu) => switch (this) {
    AssistantLanguage.english => english,
    AssistantLanguage.romanUrdu => romanUrdu,
    AssistantLanguage.urdu => urdu,
  };
}
