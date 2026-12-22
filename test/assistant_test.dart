import 'package:community/features/assistant/assistant_intent.dart';
import 'package:community/features/assistant/assistant_language.dart';
import 'package:community/features/assistant/assistant_service.dart';
import 'package:community/features/assistant/assistant_screen.dart';
import 'package:community/data/models/water_supply_model.dart';
import 'package:community/data/repositories/water_supply_repository.dart';
import 'package:community/data/repositories/water_schedule_cache.dart';
import 'package:community/data/repositories/contacts_repository.dart';
import 'package:community/data/repositories/public_directory_cache.dart';
import 'package:community/data/repositories/shuttle_repository.dart';
import 'package:community/data/models/contact_model.dart';
import 'package:community/data/models/shuttle_route_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Water extends WaterSupplyRepository {
  bool offline = false;
  bool unpublished = false;
  int calls = 0;
  @override
  Future<WaterSupplyMonth?> fetchPublishedMonth(
    String societyId,
    int year,
    int month,
  ) async {
    calls++;
    if (offline) throw Exception('offline');
    return WaterSupplyMonth(
      societyId: societyId,
      year: year,
      month: month,
      isPublished: !unpublished,
      blocks: WaterBlock.canonicalForSociety(societyId),
      activeBlocks: {
        DateTime(2026, 12, 23): {'LIL-A'},
        DateTime(2027, 1, 1): {'LIL-A'},
      },
    );
  }
}

class _Contacts extends ContactsRepository {
  bool offline = false;
  bool empty = false;
  @override
  Future<List<CommunityContact>> fetchContacts({String? category}) async {
    if (offline) throw Exception('offline');
    return empty
        ? []
        : const [
            CommunityContact(
              id: 7,
              category: 'trade',
              name: 'Local repair shop',
              phoneNumber: '03001234567',
            ),
            CommunityContact(id: 8, category: 'other', name: 'Grocery'),
          ];
  }

  @override
  Future<List<ContactCategoryInfo>> fetchCategories() async {
    if (offline) throw Exception('offline');
    return const [ContactCategoryInfo(code: 'trade', name: 'Plumber')];
  }
}

class _Shuttle extends ShuttleRepository {
  bool offline = false;
  @override
  Future<List<ShuttleRoute>> fetchRoutes() async {
    if (offline) throw Exception('offline');
    return const [
      ShuttleRoute(
        id: 'a',
        origin: 'Lilly',
        destination: 'Gate',
        departures: [
          ShuttleDeparture(id: 1, time24: '07:00'),
          ShuttleDeparture(id: 2, time24: '23:30'),
        ],
      ),
    ];
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('recognizes local language and bounded intents', () {
    expect(
      ResidentQuestion.parse('Pani kab ayega?').intent,
      ResidentIntent.waterSupply,
    );
    expect(
      ResidentQuestion.parse('پانی کب آئے گا').intent,
      ResidentIntent.waterSupply,
    );
    expect(
      ResidentQuestion.parse('Agla shuttle kab hai').intent,
      ResidentIntent.shuttle,
    );
    expect(ResidentQuestion.parse('plumber ka number').lookup, 'plumber');
    expect(ResidentQuestion.parse('find baker').lookup, 'baker');
    expect(
      ResidentQuestion.parse('who won the match').intent,
      ResidentIntent.unknown,
    );
    expect(ResidentQuestion.parse('water next week').unsupportedDate, isTrue);
    expect(ResidentQuestion.parse('where is shuttle').lookup, 'timetable-only');
  });

  test('detects English, Roman Urdu and mixed Urdu script', () {
    expect(AssistantLanguage.detect('Find me a plumber'), AssistantLanguage.english);
    expect(AssistantLanguage.detect('Next shuttle to Main Gate'), AssistantLanguage.english);
    expect(AssistantLanguage.detect('Paani kab aayega?'), AssistantLanguage.romanUrdu);
    expect(AssistantLanguage.detect('Plumber ka number'), AssistantLanguage.romanUrdu);
    expect(AssistantLanguage.detect('Lilly بلاک اے کا پانی'), AssistantLanguage.urdu);
    expect(ResidentQuestion.parse('للی بلاک اے کا پانی').block, 'A');
    expect(ResidentQuestion.parse('شٹل کہاں ہے').lookup, 'timetable-only');
  });

  test('all response paths match language, preserving verified facts', () async {
    SharedPreferences.setMockInitialValues({'water_default_block_id': 'LIL-A'});
    final service = ResidentAssistantService(
      water: _Water(),
      waterCache: WaterScheduleCache(host: 'test-localized'),
      contacts: _Contacts(),
      shuttle: _Shuttle(),
      directoryCache: PublicDirectoryCache(host: 'test-localized'),
      utcNow: () => DateTime.utc(2026, 12, 22, 20),
    );
    final roman = await service.answer('Pani aaj ayega?');
    expect(roman.message, contains('pani ki supply muqarrar hai'));
    expect(roman.message, contains('December 23, 2026'));
    expect(roman.blockId, 'LIL-A');
    final urdu = await service.answer('للی بلاک اے کا پانی آج آئے گا؟');
    expect(urdu.message, contains('پانی کی فراہمی مقرر ہے'));
    expect(urdu.message, contains('23 دسمبر 2026'));
    expect(urdu.blockId, 'LIL-A');
    expect((await service.answer('پلمبر کا نمبر')).contacts.single.id, 7);
    expect((await service.answer('پلمبر کا نمبر')).message, contains('رابطے'));
    expect((await service.answer('plumber ka number')).message, contains('talash'));
    expect((await service.answer('اگلی شٹل کب ہے؟')).message, contains('شٹل کی اگلی روانگی'));
    expect((await service.answer('Shuttle kahan hai?')).message, contains('live location dastiyab nahi'));
    expect((await service.answer('نماز کا وقت')).message, contains('نماز'));
    expect((await service.answer('فلٹر پلانٹ')).message, contains('فلٹریشن'));
    expect((await service.answer('Mera naam kya hai?')).message, contains('Main pani'));
    expect((await service.answer('آج موسم کیسا ہے؟')).message, contains('میں پانی'));
  });

  test('no default means no network request or guessed block', () async {
    final repo = _Water();
    final service = ResidentAssistantService(water: repo);
    final ans = await service.answer('When is my water supply?');
    expect(ans.message, contains('default block'));
    expect(repo.calls, 0);
  });

  test('water uses PKT and authoritative data; offline retains cache; unpublish clears', () async {
    SharedPreferences.setMockInitialValues({'water_default_block_id': 'LIL-A'});
    final repo = _Water();
    final service = ResidentAssistantService(
      water: repo,
      waterCache: WaterScheduleCache(host: 'test'),
      utcNow: () => DateTime.utc(2026, 12, 22, 20),
    );
    final fresh = await service.answer('water today');
    expect(fresh.message, contains('December 23, 2026'));
    expect(fresh.message, contains('water supply is scheduled'));
    expect(fresh.savedAt, isNull);
    expect(
      (await service.answer('water Block B')).message,
      contains('specify both'),
    );
    repo.offline = true;
    final offline = await service.answer('water today');
    expect(offline.savedAt, isNotNull);
    expect(offline.message, contains('December 23'));
    repo.offline = false;
    repo.unpublished = true;
    expect(
      (await service.answer('water today')).message,
      contains('could not verify'),
    );
    repo.offline = true;
    expect((await service.answer('water today')).savedAt, isNull);
  });

  test(
    'next day across Pakistan month boundary looks up the correct month',
    () async {
      final service = ResidentAssistantService(
        water: _Water(),
        waterCache: WaterScheduleCache(host: 'test'),
        utcNow: () => DateTime.utc(2026, 12, 30, 20),
      );
      final a = await service.answer('Lilly Block A water tomorrow');
      expect(a.message, contains('January 1, 2027'));
    },
  );

  test(
    'directory uses dynamic category names and respects empty response',
    () async {
      final repo = _Contacts();
      final service = ResidentAssistantService(
        contacts: repo,
        directoryCache: PublicDirectoryCache(host: 'test'),
      );
      expect((await service.answer('Find a plumber')).contacts.single.id, 7);
      repo.offline = true;
      final saved = await service.answer('plumber ka number');
      expect(saved.contacts.single.id, 7);
      expect(saved.savedAt, isNotNull);
      repo.offline = false;
      repo.empty = true;
      expect((await service.answer('plumber')).contacts, isEmpty);
      repo.offline = true;
      expect((await service.answer('plumber')).contacts, isEmpty);
    },
  );

  test('shuttle uses PKT and never claims live position', () async {
    final repo = _Shuttle();
    final service = ResidentAssistantService(
      shuttle: repo,
      directoryCache: PublicDirectoryCache(host: 'test'),
      utcNow: () => DateTime.utc(2026, 12, 22, 18),
    );
    expect(
      (await service.answer('Next shuttle')).message,
      contains('11:30 PM today'),
    );
    expect(
      (await service.answer('Where is shuttle?')).message,
      contains('Live shuttle location is not available'),
    );
    repo.offline = true;
    expect((await service.answer('Next shuttle')).savedAt, isNotNull);
  });

  testWidgets('unknown question and quick chip are usable on phone', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AskNeighborHubScreen(
          service: ResidentAssistantService(water: _Water()),
        ),
      ),
    );
    await tester.enterText(
      find.byType(TextField),
      'What is the capital of Japan?',
    );
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    expect(find.textContaining('I can help with water supply'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.byKey(const ValueKey('assistant-answer-card')), findsOneWidget);
    final emphasized = tester.widget<SelectableText>(find.byKey(const ValueKey('assistant-answer-text')));
    expect(emphasized.style!.fontSize, 18);
    await tester.tap(find.text('When is my water supply?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('choose your default block'), findsOneWidget);
    expect(find.text('Open Water Supply'), findsOneWidget);
  });

  testWidgets('Urdu submission clears field and uses RTL answer', (tester) async {
    await tester.pumpWidget(MaterialApp(home: AskNeighborHubScreen(
      service: ResidentAssistantService(water: _Water()),
    )));
    await tester.enterText(find.byType(TextField), 'پانی کب آئے گا؟');
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    final answer = tester.widget<SelectableText>(find.byKey(const ValueKey('assistant-answer-text')));
    expect(answer.textDirection, TextDirection.rtl);
    expect(answer.data, contains('ڈیفالٹ بلاک'));
  });

  test('explicit staging and production entry gate', () {
    expect(
      askNeighborHubEnabled,
      const String.fromEnvironment('NEIGHBORHUB_ENV') == 'staging' ||
          const String.fromEnvironment('NEIGHBORHUB_ENV') == 'production',
    );
  });
}
