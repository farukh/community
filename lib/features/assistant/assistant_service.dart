import '../../core/preferences/water_notification_prefs.dart';
import '../../data/models/contact_model.dart';
import '../../data/models/shuttle_route_model.dart';
import '../../data/models/water_supply_model.dart';
import '../../data/repositories/contacts_repository.dart';
import '../../data/repositories/public_directory_cache.dart';
import '../../data/repositories/shuttle_repository.dart';
import '../../data/repositories/water_schedule_cache.dart';
import '../../data/repositories/water_supply_repository.dart';
import 'assistant_intent.dart';
import 'assistant_language.dart';

enum AssistantDestination { waterSupply, shuttle, contacts, waterPlant, prayer }

class AssistantAnswer {
  const AssistantAnswer(
    this.message, {
    this.destination,
    this.blockId,
    this.contacts = const [],
    this.savedAt,
    this.source,
  });
  final String message;
  final AssistantDestination? destination;
  final String? blockId;
  final List<CommunityContact> contacts;
  final DateTime? savedAt;
  final String? source;
}

/// Uses only public, read-only repository methods; no AI or external service.
/// An injected clock allows deterministic tests at month boundaries.
class ResidentAssistantService {
  ResidentAssistantService({
    WaterSupplyRepository? water,
    WaterScheduleCache? waterCache,
    WaterNotificationPrefs? prefs,
    ContactsRepository? contacts,
    PublicDirectoryCache? directoryCache,
    ShuttleRepository? shuttle,
    DateTime Function()? utcNow,
  }) : _water = water ?? WaterSupplyRepository(),
       _waterCache = waterCache ?? WaterScheduleCache(),
       _prefs = prefs ?? WaterNotificationPrefs(),
       _contacts = contacts ?? ContactsRepository(),
       _directoryCache = directoryCache ?? PublicDirectoryCache(),
       _shuttle = shuttle ?? ShuttleRepository(),
       _utcNow = utcNow ?? DateTime.now;

  final WaterSupplyRepository _water;
  final WaterScheduleCache _waterCache;
  final WaterNotificationPrefs _prefs;
  final ContactsRepository _contacts;
  final PublicDirectoryCache _directoryCache;
  final ShuttleRepository _shuttle;
  final DateTime Function() _utcNow;

  DateTime get _nowPkt => _utcNow().toUtc().add(const Duration(hours: 5));
  String _date(DateTime date, AssistantLanguage language) {
    if (!language.isRtl) return WaterMonthSchedule.formatFullDate(date);
    const months = ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون',
      'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Future<AssistantAnswer> answer(String text) async {
    final question = ResidentQuestion.parse(text);
    final language = AssistantLanguage.detect(text);
    try {
      return switch (question.intent) {
        ResidentIntent.waterSupply => await _waterAnswer(question, language),
        ResidentIntent.shuttle => await _shuttleAnswer(question, language),
        ResidentIntent.contact => await _contactAnswer(question.lookup, language),
        ResidentIntent.waterPlant => AssistantAnswer(
          language.pick(
          'Open Water Filtration for the published plant hours and support contacts.',
          'Water Filtration kholain; wahan plant ke auqaat aur rabtay ke numbers mil jayenge.',
          'واٹر فلٹریشن کھولیں؛ وہاں پلانٹ کے اوقات اور رابطہ نمبرز دستیاب ہیں۔',
        ),
          destination: AssistantDestination.waterPlant,
        ),
        ResidentIntent.prayer => AssistantAnswer(
          language.pick(
          'Open Namaz Timing to see the published prayer timetable.',
          'Namaz Timing kholain; wahan namaz ke auqaat dekh sakte hain.',
          'نماز کے اوقات دیکھنے کے لیے نماز ٹائمنگ کھولیں۔',
        ),
          destination: AssistantDestination.prayer,
        ),
        ResidentIntent.unknown => AssistantAnswer(
          language.pick(
          'I can help with water supply, shuttle schedules and community contacts. Try “When is my water supply?”, “Next shuttle?” or “Find a plumber”.',
          'Main pani ki supply, shuttle ke auqaat aur community contacts mein madad kar sakta hoon. Maslan, “Pani kab ayega?”, “Agli shuttle kab hai?” ya “Plumber ka number”.',
          'میں پانی کی فراہمی، شٹل کے اوقات اور کمیونٹی کے رابطہ نمبرز کے بارے میں مدد کر سکتا ہوں۔ مثلاً پوچھیں: پانی کب آئے گا؟ اگلی شٹل کب ہے؟ پلمبر کا نمبر؟',
        ),
        ),
      };
    } catch (_) {
      return AssistantAnswer(
        language.pick(
          'I could not verify that information right now. Try again when connected, or open the relevant service from Home.',
          'Filhal is maloomat ki tasdeeq nahi ho saki. Internet milne par dobara koshish karein ya Home se mutaliqa service kholain.',
          'اس وقت معلومات کی تصدیق نہیں ہو سکی۔ انٹرنیٹ دستیاب ہو تو دوبارہ کوشش کریں یا ہوم سے متعلقہ سروس کھولیں۔',
        ),
      );
    }
  }

  Future<(WaterSupplyMonth?, DateTime?)> _loadMonth(
    String society,
    DateTime day,
  ) async {
    final saved = await _waterCache.read(society, day.year, day.month);
    try {
      final live = await _water
          .fetchPublishedMonth(society, day.year, day.month)
          .timeout(const Duration(seconds: 6));
      if (live == null) return (saved?.month, saved?.updatedAt);
      if (live.societyId != society ||
          live.year != day.year ||
          live.month != day.month) {
        return (saved?.month, saved?.updatedAt);
      }
      if (!live.isPublished) {
        await _waterCache.clear(society, day.year, day.month);
        return (null, null);
      }
      await _waterCache.save(SavedWaterSchedule(live, _utcNow()));
      return (live, null);
    } catch (_) {
      return (saved?.month, saved?.updatedAt);
    }
  }

  Future<AssistantAnswer> _waterAnswer(ResidentQuestion question, AssistantLanguage language) async {
    const dest = AssistantDestination.waterSupply;
    String? blockId;
    if (question.explicitBlock) {
      // Never substitute a saved block for an ambiguous explicit request.
      if (question.society == null || question.block == null) {
        return AssistantAnswer(
          language.pick(
          'Please specify both the community and block, for example “Lilly Block A water supply”, or select a block in Water Supply.',
          'Community aur block dono batayein, maslan “Lilly Block A ka pani kab ayega?” Ya Water Supply mein block select karein.',
          'کمیونٹی اور بلاک دونوں بتائیں، مثلاً للی بلاک A کا پانی کب آئے گا؟ یا واٹر سپلائی میں بلاک منتخب کریں۔',
        ),
          destination: dest,
        );
      }
      blockId = WaterSupplyMonth.compositeBlockId(
        question.society!,
        question.block!,
      );
    } else {
      blockId = await _prefs.getDefaultBlockId();
    }
    final society = societyIdFromBlockId(blockId);
    if (blockId == null ||
        society == null ||
        !RegExp(r'^(LIL|OLE)-[A-E]$').hasMatch(blockId)) {
      return AssistantAnswer(
        language.pick(
          'Please choose your default block in Water Supply first, or ask for Lilly/Oleander and a block letter.',
          'Pehle Water Supply mein apna default block select karein, ya sawal mein Lilly/Oleander aur block ka letter batayein.',
          'پہلے واٹر سپلائی میں اپنا ڈیفالٹ بلاک منتخب کریں، یا سوال میں للی/اولینڈر اور بلاک کا حرف بتائیں۔',
        ),
        destination: dest,
      );
    }
    if (question.unsupportedDate) {
      return AssistantAnswer(
        language.pick(
          'I can check today, tomorrow or the next published supply day. For other dates, open the calendar.',
          'Main aaj, kal ya pani ki agli muqarrar tareekh bata sakta hoon. Doosri tareekhon ke liye calendar kholain.',
          'میں آج، کل یا پانی کی اگلی مقررہ تاریخ بتا سکتا ہوں۔ دوسری تاریخوں کے لیے کیلنڈر کھولیں۔',
        ),
        destination: dest,
        blockId: blockId,
      );
    }
    final now = _nowPkt;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(
      today.year,
      today.month,
      today.day + (question.dayOffset ?? 0),
    );
    final label = language.isRtl
        ? '${society == 'lilly' ? 'للی' : 'اولینڈر'} بلاک ${blockId.split('-').last}'
        : '${society == 'lilly' ? 'Lilly' : 'Oleander'} Block ${blockId.split('-').last}';
    final (calendar, savedAt) = await _loadMonth(society, day);
    if (calendar == null || !calendar.blocks.any((b) => b.id == blockId)) {
      return AssistantAnswer(
        language.pick(
          'I could not verify a published schedule for $label and ${waterMonthName(day.month)} ${day.year}. Please check Water Supply.',
          '$label ke liye ${waterMonthName(day.month)} ${day.year} ka schedule tasdeeq nahi ho saka. Water Supply check karein.',
          '$label کے لیے ${day.month}/${day.year} کے شیڈول کی تصدیق نہیں ہو سکی۔ واٹر سپلائی دیکھیں۔',
        ),
        destination: dest,
        blockId: blockId,
      );
    }
    final dates =
        calendar.activeBlocks.entries
            .where(
              (entry) =>
                  entry.key.year == day.year &&
                  entry.key.month == day.month &&
                  !entry.key.isBefore(day) &&
                  entry.value.contains(blockId),
            )
            .map((entry) => entry.key)
            .toList()
          ..sort();
    if (question.dayOffset != null) {
      final scheduled = calendar.activeBlocksOn(day).contains(blockId);
      return AssistantAnswer(
        language.pick(
          '$label: ${scheduled ? 'water supply is scheduled' : 'no supply is scheduled'} on ${_date(day, language)} (Pakistan time). This is the published calendar, not a live water-flow reading.',
          '$label: ${_date(day, language)} ko ${scheduled ? 'pani ki supply muqarrar hai' : 'pani ki supply muqarrar nahi hai'} (Pakistan time). Yeh calendar ke mutabiq hai, live supply ki tasdeeq nahi.',
          '$label: ${_date(day, language)} کو ${scheduled ? 'پانی کی فراہمی مقرر ہے' : 'پانی کی فراہمی مقرر نہیں ہے'} (پاکستانی وقت)۔ یہ کیلنڈر کے مطابق ہے، پانی کی موجودہ فراہمی کی تصدیق نہیں۔',
        ),
        destination: dest,
        blockId: blockId,
        savedAt: savedAt,
        source: language.pick('Water Supply calendar', 'Pani ka calendar', 'واٹر سپلائی کیلنڈر'),
      );
    }
    if (dates.isNotEmpty) {
      return AssistantAnswer(
        language.pick(
          '$label: next scheduled supply is ${_date(dates.first, language)} (Pakistan time). This is the published calendar, not a live water-flow reading.',
          '$label: pani ki agli muqarrar tareekh ${_date(dates.first, language)} hai (Pakistan time). Yeh calendar ke mutabiq hai, live supply ki tasdeeq nahi.',
          '$label: پانی کی اگلی مقررہ تاریخ ${_date(dates.first, language)} ہے (پاکستانی وقت)۔ یہ کیلنڈر کے مطابق ہے، پانی کی موجودہ فراہمی کی تصدیق نہیں۔',
        ),
        destination: dest,
        blockId: blockId,
        savedAt: savedAt,
        source: language.pick('Water Supply calendar', 'Pani ka calendar', 'واٹر سپلائی کیلنڈر'),
      );
    }
    // Only move forward once the current month has been checked.
    final next = DateTime(day.year, day.month + 1);
    final (nextCalendar, nextSavedAt) = await _loadMonth(society, next);
    final nextDates =
        nextCalendar?.activeBlocks.entries
            .where(
              (e) =>
                  e.key.year == next.year &&
                  e.key.month == next.month &&
                  e.value.contains(blockId),
            )
            .map((e) => e.key)
            .toList() ??
        <DateTime>[];
    nextDates.sort();
    return AssistantAnswer(
      nextDates.isNotEmpty
          ? language.pick(
          '$label: next listed supply is ${_date(nextDates.first, language)} (Pakistan time). Check the calendar for any changes.',
          '$label: pani ki agli darj tareekh ${_date(nextDates.first, language)} hai (Pakistan time). Tabdeeli ke liye calendar check karein.',
          '$label: پانی کی اگلی درج شدہ تاریخ ${_date(nextDates.first, language)} ہے (پاکستانی وقت)۔ کسی تبدیلی کے لیے کیلنڈر دیکھیں۔',
        )
          : language.pick(
          'No upcoming supply day could be verified for $label in the available calendars. Please check Water Supply.',
          'Maujood calendar mein $label ke liye pani ki agli tareekh tasdeeq nahi ho saki. Water Supply check karein.',
          'دستیاب کیلنڈرز میں $label کے لیے پانی کی اگلی تاریخ کی تصدیق نہیں ہو سکی۔ واٹر سپلائی دیکھیں۔',
        ),
      destination: dest,
      blockId: blockId,
      savedAt: savedAt ?? nextSavedAt,
      source: language.pick('Water Supply calendar', 'Pani ka calendar', 'واٹر سپلائی کیلنڈر'),
    );
  }

  Future<AssistantAnswer> _contactAnswer(String term, AssistantLanguage language) async {
    const dest = AssistantDestination.contacts;
    if (term == 'hospital') {
      return AssistantAnswer(
        language.pick(
          'Open Contacts → Hospitals for verified hospital information and directions.',
          'Tasdeeq shuda hospital ki maloomat aur raaste ke liye Contacts → Hospitals kholain.',
          'ہسپتالوں کی تصدیق شدہ معلومات اور راستے کے لیے روابط میں ہسپتال کھولیں۔',
        ),
        destination: dest,
      );
    }
    final saved = await _directoryCache.read(
      'contacts',
      CommunityContact.fromJson,
    );
    List<CommunityContact>? entries;
    DateTime? offline;
    try {
      entries = await _contacts.fetchContacts().timeout(
        const Duration(seconds: 6),
      );
      await _directoryCache.save(
        'contacts',
        _utcNow(),
        entries.map((c) => {'id': c.id, ...c.toRequestJson()}),
      );
    } catch (_) {
      entries = saved?.entries;
      offline = saved?.savedAt;
    }
    if (entries == null) {
      return AssistantAnswer(
        language.pick(
          'The directory is not available right now. Open Contacts to retry.',
          'Directory filhal dastiyab nahi. Contacts khol kar dobara koshish karein.',
          'رابطہ نمبرز اس وقت دستیاب نہیں۔ دوبارہ کوشش کے لیے روابط کھولیں۔',
        ),
        destination: dest,
      );
    }
    // Category display names may differ from API codes; don't require a live
    // categories request to answer from saved contacts.
    final savedCategories = await _directoryCache.read(
      'categories',
      ContactCategoryInfo.fromJson,
    );
    List<ContactCategoryInfo> categories = savedCategories?.entries ?? [];
    if (offline == null) {
      try {
        categories = await _contacts.fetchCategories().timeout(
          const Duration(seconds: 3),
        );
        await _directoryCache.save(
          'categories',
          _utcNow(),
          categories.map((c) => {'code': c.code, 'name': c.name}),
        );
      } catch (_) {}
    }
    final names = {for (final c in categories) c.code: c.name};
    final terms = ResidentQuestion.contactTerms(term);
    bool matches(CommunityContact c) {
      final haystack = ResidentQuestion.normalize(
        '${c.name} ${c.category} ${names[c.category] ?? ''} ${c.description ?? ''}',
      );
      return terms.any((t) => ResidentQuestion.contains(haystack, t));
    }

    final found = entries.where(matches).take(5).toList();
    return AssistantAnswer(
      found.isEmpty
          ? language.pick(
          'I could not find a matching contact for “$term” in the available directory. Try another service or browse Contacts.',
          'Directory mein “$term” ka koi rabta nahi mila. Doosri service talash karein ya Contacts dekhein.',
          'دستیاب فہرست میں “$term” کا کوئی متعلقہ رابطہ نہیں ملا۔ کوئی اور سروس تلاش کریں یا روابط دیکھیں۔',
        )
          : language.pick(
          'Here are matching directory listings. Use Call or WhatsApp if available.',
          'Yeh aapki talash se milte julte contacts hain. Agar number maujood ho to Call ya WhatsApp karein.',
          'یہ آپ کی تلاش سے ملتے جلتے رابطے ہیں۔ دستیاب نمبر پر کال یا واٹس ایپ کریں۔',
        ),
      destination: dest,
      contacts: found,
      savedAt: offline,
      source: language.pick('Community Contacts', 'Community contacts', 'کمیونٹی روابط'),
    );
  }

  Future<AssistantAnswer> _shuttleAnswer(ResidentQuestion question, AssistantLanguage language) async {
    const dest = AssistantDestination.shuttle;
    if (question.lookup == 'timetable-only') {
      return AssistantAnswer(
        language.pick(
          'Live shuttle location is not available. I can show the published timetable instead.',
          'Shuttle ki live location dastiyab nahi. Main aapko timetable dikha sakta hoon.',
          'شٹل کی موجودہ لوکیشن دستیاب نہیں۔ میں آپ کو شٹل کا مقررہ ٹائم ٹیبل دکھا سکتا ہوں۔',
        ),
        destination: dest,
      );
    }
    final saved = await _directoryCache.read(
      'assistant-shuttle',
      ShuttleRoute.fromJson,
    );
    List<ShuttleRoute>? routes;
    DateTime? offline;
    try {
      routes = await _shuttle.fetchRoutes().timeout(const Duration(seconds: 6));
      await _directoryCache.save(
        'assistant-shuttle',
        _utcNow(),
        routes.map(
          (r) => {
            'id': r.id,
            'origin': r.origin,
            'destination': r.destination,
            'departures': r.departures
                .map((d) => {'id': d.id, 'time': d.time24})
                .toList(),
          },
        ),
      );
    } catch (_) {
      routes = saved?.entries;
      offline = saved?.savedAt;
    }
    if (routes == null || routes.isEmpty) {
      return AssistantAnswer(
        language.pick(
          'I could not verify a shuttle timetable. Open Shuttle Service to check again.',
          'Shuttle ke timetable ki tasdeeq nahi ho saki. Shuttle Service khol kar dobara check karein.',
          'شٹل کے ٹائم ٹیبل کی تصدیق نہیں ہو سکی۔ شٹل سروس کھول کر دوبارہ دیکھیں۔',
        ),
        destination: dest,
      );
    }
    final lines = <String>[];
    for (final route in routes) {
      final s = ShuttleScheduleSnapshot.compute(route, _nowPkt);
      final next = s.nextDeparture;
      if (next != null)
        lines.add(
          '${route.directionLabel}: ${next.time} ${s.isTomorrow ? language.pick('tomorrow', 'kal', 'کل') : language.pick('today', 'aaj', 'آج')}',
        );
    }
    return AssistantAnswer(
      lines.isEmpty
          ? language.pick(
          'No departures are listed in the available timetable.',
          'Maujood timetable mein shuttle ki rawangi ka koi waqt darj nahi.',
          'دستیاب ٹائم ٹیبل میں شٹل کی روانگی کا کوئی وقت درج نہیں۔',
        )
          : language.pick(
          'Next scheduled departures (Pakistan time):\n\n${lines.join('\n')}\n\nThese are timetable times, not live vehicle positions.',
          'Shuttle ki agli rawangi (Pakistan time):\n\n${lines.join('\n')}\n\nYeh timetable ke auqaat hain, live location nahi.',
          'شٹل کی اگلی روانگی (پاکستانی وقت):\n\n${lines.join('\n')}\n\nیہ ٹائم ٹیبل کے اوقات ہیں، موجودہ لوکیشن نہیں۔',
        ),
      destination: dest,
      savedAt: offline,
      source: language.pick('Shuttle timetable', 'Shuttle timetable', 'شٹل ٹائم ٹیبل'),
    );
  }
}
