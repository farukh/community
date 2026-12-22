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
  String _date(DateTime date) => WaterMonthSchedule.formatFullDate(date);

  Future<AssistantAnswer> answer(String text) async {
    final question = ResidentQuestion.parse(text);
    try {
      return switch (question.intent) {
        ResidentIntent.waterSupply => await _waterAnswer(question),
        ResidentIntent.shuttle => await _shuttleAnswer(question),
        ResidentIntent.contact => await _contactAnswer(question.lookup),
        ResidentIntent.waterPlant => const AssistantAnswer(
          'Open Water Filtration for the published plant hours and support contacts.',
          destination: AssistantDestination.waterPlant,
        ),
        ResidentIntent.prayer => const AssistantAnswer(
          'Open Namaz Timing to see the published prayer timetable.',
          destination: AssistantDestination.prayer,
        ),
        ResidentIntent.unknown => const AssistantAnswer(
          'I can help with water supply, shuttle schedules and community contacts. Try “When is my water supply?”, “Next shuttle?” or “Find a plumber”.',
        ),
      };
    } catch (_) {
      return const AssistantAnswer(
        'I could not verify that information right now. Try again when connected, or open the relevant service from Home.',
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

  Future<AssistantAnswer> _waterAnswer(ResidentQuestion question) async {
    const dest = AssistantDestination.waterSupply;
    String? blockId;
    if (question.explicitBlock) {
      // Never substitute a saved block for an ambiguous explicit request.
      if (question.society == null || question.block == null) {
        return const AssistantAnswer(
          'Please specify both the community and block, for example “Lilly Block A water supply”, or select a block in Water Supply.',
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
      return const AssistantAnswer(
        'Please choose your default block in Water Supply first, or ask for Lilly/Oleander and a block letter.',
        destination: dest,
      );
    }
    if (question.unsupportedDate) {
      return AssistantAnswer(
        'I can check today, tomorrow or the next published supply day. For other dates, open the calendar.',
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
    final label =
        '${society == 'lilly' ? 'Lilly' : 'Oleander'} Block ${blockId.split('-').last}';
    final (calendar, savedAt) = await _loadMonth(society, day);
    if (calendar == null || !calendar.blocks.any((b) => b.id == blockId)) {
      return AssistantAnswer(
        'I could not verify a published schedule for $label and ${waterMonthName(day.month)} ${day.year}. Please check Water Supply.',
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
        '$label: ${scheduled ? 'water supply is scheduled' : 'no supply is scheduled'} on ${_date(day)} (Pakistan time). This is the published calendar, not a live water-flow reading.',
        destination: dest,
        blockId: blockId,
        savedAt: savedAt,
        source: 'Water Supply calendar',
      );
    }
    if (dates.isNotEmpty) {
      return AssistantAnswer(
        '$label: next scheduled supply is ${_date(dates.first)} (Pakistan time). This is the published calendar, not a live water-flow reading.',
        destination: dest,
        blockId: blockId,
        savedAt: savedAt,
        source: 'Water Supply calendar',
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
          ? '$label: next listed supply is ${_date(nextDates.first)} (Pakistan time). Check the calendar for any changes.'
          : 'No upcoming supply day could be verified for $label in the available calendars. Please check Water Supply.',
      destination: dest,
      blockId: blockId,
      savedAt: savedAt ?? nextSavedAt,
      source: 'Water Supply calendar',
    );
  }

  Future<AssistantAnswer> _contactAnswer(String term) async {
    const dest = AssistantDestination.contacts;
    if (term == 'hospital') {
      return const AssistantAnswer(
        'Open Contacts → Hospitals for verified hospital information and directions.',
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
      return const AssistantAnswer(
        'The directory is not available right now. Open Contacts to retry.',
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
          ? 'I could not find a matching contact for “$term” in the available directory. Try another service or browse Contacts.'
          : 'Here are matching directory listings. Use Call or WhatsApp if available.',
      destination: dest,
      contacts: found,
      savedAt: offline,
      source: 'Community Contacts',
    );
  }

  Future<AssistantAnswer> _shuttleAnswer(ResidentQuestion question) async {
    const dest = AssistantDestination.shuttle;
    if (question.lookup == 'timetable-only') {
      return const AssistantAnswer(
        'Live shuttle location is not available. I can show the published timetable instead.',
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
      return const AssistantAnswer(
        'I could not verify a shuttle timetable. Open Shuttle Service to check again.',
        destination: dest,
      );
    }
    final lines = <String>[];
    for (final route in routes) {
      final s = ShuttleScheduleSnapshot.compute(route, _nowPkt);
      final next = s.nextDeparture;
      if (next != null)
        lines.add(
          '${route.directionLabel}: ${next.time}${s.isTomorrow ? ' tomorrow' : ' today'}',
        );
    }
    return AssistantAnswer(
      lines.isEmpty
          ? 'No departures are listed in the available timetable.'
          : 'Next scheduled departures (Pakistan time):\n\n${lines.join('\n')}\n\nThese are timetable times, not live vehicle positions.',
      destination: dest,
      savedAt: offline,
      source: 'Shuttle timetable',
    );
  }
}
