import 'dart:async';
import 'dart:convert';

import 'package:community/core/network/api_client.dart';
import 'package:community/data/models/water_supply_model.dart';
import 'package:community/data/repositories/water_schedule_cache.dart';
import 'package:community/data/repositories/water_supply_repository.dart';
import 'package:community/features/water/water_supply_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'the same month has a different cache key per host and society',
    () async {
      final date = DateTime(2026, 12, 18);
      final stage = WaterScheduleCache(host: 'https://staging.example');
      final prod = WaterScheduleCache(host: 'https://production.example');
      final month = WaterSupplyMonth(
        societyId: 'lilly',
        year: 2026,
        month: 12,
        isPublished: true,
        blocks: WaterBlock.canonicalForSociety('lilly'),
        activeBlocks: {
          date: {'LIL-D'},
        },
      );
      await stage.save(SavedWaterSchedule(month, date));

      final saved = await stage.read('lilly', 2026, 12);
      expect(saved?.month.activeBlocksOn(date), {'LIL-D'});
      expect(saved?.month.blocks[3].name, 'Lilly Block D');
      expect(await stage.read('oleander', 2026, 12), isNull);
      expect(await stage.read('lilly', 2027, 1), isNull);
      expect(await prod.read('lilly', 2026, 12), isNull);
    },
  );

  testWidgets(
    'a cold relaunch shows saved dates before a failed refresh and never borrows a month',
    (tester) async {
      Completer<http.Response>? pendingCalendar;
      var offline = false;
      Future<http.Response> handle(http.Request request) async {
        if (request.url.path.endsWith('/societies')) {
          throw http.ClientException('Water directory unavailable.');
        }
        if (offline) {
          final pending = pendingCalendar;
          if (pending != null) return pending.future;
          throw http.ClientException('Developer diagnostic: port 5162');
        }
        return _calendarResponse(request);
      }

      Future<void> runApp() async {
        final repository = WaterSupplyRepository(
          client: ApiClient(client: MockClient(handle)),
        );
        await tester.pumpWidget(_app(repository));
        await tester.pumpAndSettle();
      }

      await runApp();
      final day = _supplyDayNow('15');
      expect(_dayLabel(day), findsOneWidget);
      expect(find.text('Lilly Block D test metadata'), findsOneWidget);
      expect(find.textContaining('Last updated'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      offline = true;
      final pending = pendingCalendar = Completer<http.Response>();
      await runApp();
      expect(_dayLabel(day), findsOneWidget);
      expect(find.textContaining('Last updated'), findsOneWidget);
      expect(find.text('Lilly Block D test metadata'), findsOneWidget);
      pendingCalendar = null;
      pending.completeError(http.ClientException('port 5162'));
      await tester.pumpAndSettle();
      expect(_dayLabel(day), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Next month'));
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(_dayLabel(day), findsNothing);
      expect(find.textContaining('Last updated'), findsNothing);
      expect(find.text('Try Again'), findsOneWidget);
      expect(find.textContaining('5162'), findsNothing);
    },
  );

  testWidgets(
    'a legacy 404 preserves cached dates; explicit unpublish clears them',
    (tester) async {
      var published = true;
      var missingRoute = false;
      var offline = false;
      Future<http.Response> handle(http.Request request) async {
        if (request.url.path.endsWith('/societies') || offline) {
          throw http.ClientException('offline');
        }
        if (missingRoute) return http.Response('Not Found', 404);
        return _calendarResponse(request, published: published);
      }

      Future<void> runApp() async {
        final repository = WaterSupplyRepository(
          client: ApiClient(client: MockClient(handle)),
        );
        await tester.pumpWidget(_app(repository));
        await tester.pumpAndSettle();
      }

      await runApp();
      final day = _supplyDayNow('15');
      expect(_dayLabel(day), findsOneWidget);

      missingRoute = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Last updated'), findsOneWidget);
      expect(_dayLabel(day), findsOneWidget);

      // Re-create the screen still on the legacy 404 response so we also
      // confirm that the old data was kept in persistent storage.
      await tester.pumpWidget(const SizedBox.shrink());
      await runApp();
      expect(_dayLabel(day), findsOneWidget);

      missingRoute = false;
      published = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Coming soon'), findsOneWidget);
      expect(_dayLabel(day), findsNothing);

      offline = true;
      await tester.pumpWidget(const SizedBox.shrink());
      await runApp();
      expect(_dayLabel(day), findsNothing);
      expect(find.textContaining('Last updated'), findsNothing);
      expect(find.text('Try Again'), findsOneWidget);
    },
  );
  testWidgets('opens and refreshes Water Supply only when its tab is active', (
    tester,
  ) async {
    var calendarRequests = 0;
    var supplyDay = 15;
    final repository = WaterSupplyRepository(
      client: ApiClient(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/societies')) {
            throw http.ClientException('directory unavailable');
          }
          calendarRequests++;
          return _calendarResponse(request, supplyDay: supplyDay);
        }),
      ),
    );

    await tester.pumpWidget(_app(repository, active: false));
    await tester.pumpAndSettle();
    expect(calendarRequests, 0);
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    expect(_dayLabel(_supplyDayNow('15')), findsOneWidget);
    expect(calendarRequests, 1);

    supplyDay = 16;
    await tester.pumpWidget(_app(repository, active: false));
    await tester.pumpAndSettle();
    expect(calendarRequests, 1);
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    expect(_dayLabel(_supplyDayNow('15')), findsNothing);
    expect(_dayLabel(_supplyDayNow('16')), findsOneWidget);
    expect(calendarRequests, 2);
  });
}

Widget _app(WaterSupplyRepository repository, {bool active = true}) =>
    MaterialApp(
      home: WaterSupplyScreen(
        initialBlockId: 'LIL-D',
        isActive: active,
        repository: repository,
        refreshReminders: () async {},
      ),
    );

Finder _dayLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

String _supplyDayNow(String day) {
  final now = DateTime.now();
  final today = now.day.toString() == day ? ', today' : '';
  return '${waterMonthName(now.month)} $day, ${now.year}$today. '
      'Water supply available';
}

http.Response _calendarResponse(
  http.Request request, {
  bool published = true,
  int supplyDay = 15,
}) {
  final query = request.url.queryParameters;
  final year = int.parse(query['year']!);
  final month = int.parse(query['month']!);
  final date = '$year-${month.toString().padLeft(2, '0')}-$supplyDay';
  return http.Response(
    jsonEncode({
      'societyId': query['societyId'],
      'societyName': 'Lilly',
      'year': year,
      'month': month,
      'isPublished': published,
      'blocks': [
        {
          'id': 'LIL-D',
          'name': 'Lilly Block D test metadata',
          'societyId': 'lilly',
          'letter': 'D',
        },
      ],
      'days': [
        if (published)
          {
            'date': date,
            'activeBlockIds': ['LIL-D'],
          },
      ],
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}
