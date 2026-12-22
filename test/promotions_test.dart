import 'dart:async';

import 'package:community/core/network/api_client.dart';
import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/promotions/home_sponsor.dart';
import 'package:community/features/dashboard/screens/admin_home_sponsor_stats_dialog.dart';
import 'package:community/features/home/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('only a visible live Home card counts; action taps are separate', (
    tester,
  ) async {
    final requests = <String>[];
    final repository = PromotionsRepository(
      api: ApiClient(client: MockClient((request) async {
        if (request.method == 'POST') {
          expect(request.url.path, '/api/promotions/901/home-events');
          requests.add(request.body);
          return http.Response('', 204);
        }
        return http.Response(
          '{"homeSponsors":[{"name":"Local Bakery","bookingId":901,'
          '"phoneNumber":"+923001234567"}]}',
          200,
        );
      })),
    );
    final scroll = ScrollController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(
        controller: scroll,
        child: Column(children: [
          const SizedBox(height: 900),
          HomeSponsor(repository: repository),
          const SizedBox(height: 600),
        ]),
      )),
    ));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(requests, isEmpty);
    scroll.jumpTo(720);
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(requests, ['{"kind":"impression"}']);
    await tester.tap(find.text('Call +923001234567'));
    await tester.pumpAndSettle();
    expect(requests, ['{"kind":"impression"}', '{"kind":"call"}']);
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose();
    repository.dispose();
  });

  testWidgets('admin Home stats shows counts without implying unique reach', (
    tester,
  ) async {
    final repository = _SponsorStatsRepository();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AdminHomeSponsorStatsDialog(
        repository: repository, bookingId: 901, business: 'Local Bakery',
        bookingStart: DateTime(2026, 12, 19), bookingEnd: DateTime(2027, 1, 18),
        todayOverride: DateTime(2026, 12, 22),
      )),
    ));
    await tester.pumpAndSettle();
    expect(repository.selected, 901);
    expect(find.text('Campaign: 2026-12-19 to 2027-01-18 (PKT)'), findsOneWidget);
    expect(find.text('Report: 2026-12-19 to 2026-12-22 (PKT)'), findsOneWidget);
    expect(find.text('Ad views: 12'), findsOneWidget);
    expect(find.text('Call button taps: 2'), findsOneWidget);
    expect(find.text('WhatsApp button taps: 1'), findsOneWidget);
    expect(find.textContaining('Views are not unique people'), findsOneWidget);
    expect(find.text('Change dates'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('future campaign does not request report and expired campaign ends at booking end', (tester) async {
    final repo = _SponsorStatsRepository();
    Future<void> show(DateTime start, DateTime end) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AdminHomeSponsorStatsDialog(
        key: ValueKey(start), repository: repo, bookingId: 901, business: 'Local Bakery',
        bookingStart: start, bookingEnd: end, todayOverride: DateTime(2026, 12, 22),
      ))));
      await tester.pumpAndSettle();
    }
    await show(DateTime(2026, 12, 24), DateTime(2027, 1, 24));
    expect(repo.selected, isNull);
    expect(find.textContaining('This campaign has not started'), findsOneWidget);
    await show(DateTime(2026, 11, 10), DateTime(2026, 11, 30));
    expect(repo.selected, 901);
    expect(find.text('Report: 2026-11-10 to 2026-11-30 (PKT)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });

  testWidgets('shared sponsors rotate, arrows reset the timer, and pause works', (
    tester,
  ) async {
    final repository = PromotionsRepository(
      api: ApiClient(client: MockClient((_) async => http.Response(
        '{"homeSponsors":[{"name":"Local Bakery"},{"name":"Valley Grocer"}]}',
        200,
      ))),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: HomeSponsor(repository: repository)),
    ));
    await tester.pumpAndSettle();
    String shown() => find.text('Local Bakery').evaluate().isNotEmpty
        ? 'Local Bakery' : 'Valley Grocer';
    final first = shown();
    await tester.pump(const Duration(seconds: 5));
    expect(shown(), isNot(first));

    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byTooltip('Previous sponsor'));
    await tester.pump();
    expect(shown(), first);
    await tester.pump(const Duration(seconds: 4));
    expect(shown(), first);
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), isNot(first));

    await tester.tap(find.byTooltip('Pause rotation'));
    await tester.pump();
    final paused = shown();
    await tester.pump(const Duration(seconds: 10));
    expect(shown(), paused);
    await tester.tap(find.byTooltip('Next sponsor'));
    await tester.pump();
    expect(shown(), isNot(paused));
    expect(find.byTooltip('Resume rotation'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('a visiting card uses the larger slot and pauses while enlarged', (
    tester,
  ) async {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGNs9z3NwMAAAAflAaHunDkwAAAAAElFTkSuQmCC';
    final repository = PromotionsRepository(
      api: ApiClient(client: MockClient((_) async => http.Response(
        '{"homeSponsors":['
        '{"name":"Local Bakery","homeImage":"$png","showVisitingCard":true},'
        '{"name":"Valley Grocer","homeImage":"$png","showVisitingCard":true}]}',
        200,
      ))),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(
        width: 320, child: HomeSponsor(repository: repository),
      ))),
    ));
    await tester.pumpAndSettle();
    final banner = find.byTooltip('Tap to enlarge');
    expect(tester.getSize(banner).height, 104);
    expect(tester.getSize(banner).width, greaterThan(300));
    await tester.tap(banner);
    await tester.pumpAndSettle();
    final name = find.text('Local Bakery').evaluate().isNotEmpty
        ? 'Local Bakery' : 'Valley Grocer';
    await tester.pump(const Duration(seconds: 10));
    expect(find.text(name), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    bool sameCard() => tester.widgetList<Image>(find.byType(Image)).any(
      (image) => image.semanticLabel == 'Visiting card for $name',
    );
    expect(sameCard(), isTrue);
    await tester.pump(const Duration(seconds: 5));
    expect(sameCard(), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets(
    'last eligible Home card survives an offline cold start briefly',
    (tester) async {
      var now = DateTime.utc(2026, 12, 15, 18, 59, 58);
      final expires = now.add(const Duration(seconds: 2));
      final failedRefresh = Completer<http.Response>();
      var online = true;
      final repository = PromotionsRepository(
        now: () => now,
        api: ApiClient(
          client: MockClient((_) async {
            if (!online) return failedRefresh.future;
            return http.Response(
              '{"homeSponsors":[{"name":"Valley Grocer"}],'
              '"homeSponsorsExpiresAtUtc":"${expires.toIso8601String()}"}',
              200,
            );
          }),
        ),
      );
      Widget app() => MaterialApp(
        home: Scaffold(body: HomeSponsor(repository: repository)),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Valley Grocer'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      online = false;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      // The saved card appears even while the network request is pending.
      expect(find.text('Valley Grocer'), findsOneWidget);
      failedRefresh.complete(http.Response('', 503));
      await tester.pumpAndSettle();
      expect(find.text('Valley Grocer'), findsOneWidget);

      now = expires;
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Valley Grocer'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Sponsored'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      repository.dispose();
    },
  );

  testWidgets('a successful empty Home refresh clears the offline card', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 15, 18, 5);
    final expires = now.add(const Duration(minutes: 15));
    var response = 0;
    final repository = PromotionsRepository(
      now: () => now,
      api: ApiClient(
        client: MockClient(
          (_) async => switch (response) {
            0 => http.Response(
              '{"homeSponsors":[{"name":"Valley Grocer"}],'
              '"homeSponsorsExpiresAtUtc":"${expires.toIso8601String()}"}',
              200,
            ),
            1 => http.Response('{"homeSponsors":[]}', 200),
            _ => http.Response('', 503),
          },
        ),
      ),
    );
    Widget app({bool isActive = true}) => MaterialApp(
      home: Scaffold(
        body: HomeSponsor(repository: repository, isActive: isActive),
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Valley Grocer'), findsOneWidget);

    await tester.pumpWidget(app(isActive: false));
    response = 1;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    response = 2;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('a legacy live sponsor is not reused offline', (tester) async {
    var online = true;
    final repository = PromotionsRepository(
      api: ApiClient(
        client: MockClient((request) async {
          if (!online) return http.Response('', 503);
          if (request.url.path.endsWith('active-v11')) {
            return http.Response('', 404);
          }
          return http.Response('{"home":{"name":"Legacy shop"}}', 200);
        }),
      ),
    );
    Widget app() => MaterialApp(
      home: Scaffold(body: HomeSponsor(repository: repository)),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Legacy shop'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    online = false;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('the light Home header requests dark Android status icons', (
    tester,
  ) async {
    final repository = PromotionsRepository(
      api: ApiClient(client: MockClient((_) async => http.Response('{}', 200))),
    );
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(promotionsRepository: repository)),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .map((region) => region.value.statusBarIconBrightness),
      contains(Brightness.dark),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('paid Home placement is labelled Sponsored', (tester) async {
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.url.path, '/api/promotions/active-v11');
        expect(request.headers.containsKey('Authorization'), isFalse);
        return http.Response(
          '{"home":{"name":"Valley Pharmacy","phoneNumber":"03000000000"},'
          '"featuredContactId":1}',
          200,
        );
      }),
    );
    final repository = PromotionsRepository(api: api);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomeSponsor(repository: repository)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Valley Pharmacy'), findsOneWidget);
    expect(find.text('Sponsored'), findsOneWidget);
    expect(find.text('Call 03000000000'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('mobile Home shows sponsor category before the service cards', (
    tester,
  ) async {
    final repository = PromotionsRepository(
      api: ApiClient(
        client: MockClient(
          (_) async => http.Response(
            '{"homeSponsors":[{"name":"Valley Services","categoryName":"Plumbers"}]}',
            200,
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(promotionsRepository: repository)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sponsored'), findsOneWidget);
    expect(find.text('Plumbers'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Plumbers')).dy,
      lessThan(tester.getTopLeft(find.text('Water Plant Timing')).dy),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('reduced motion keeps shared sponsors manual', (
    tester,
  ) async {
    final repository = PromotionsRepository(
      api: ApiClient(
        client: MockClient(
          (_) async => http.Response(
            '{"homeSponsors":[{"name":"First shop","whatsAppNumber":"+923001234567"},{"name":"Second shop","whatsAppNumber":"+923001234568"}]}',
            200,
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(body: HomeSponsor(repository: repository)),
      ),
    );
    await tester.pumpAndSettle();
    final wasFirst = find.text('First shop').evaluate().isNotEmpty;
    expect(find.text('WhatsApp'), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
    expect(find.text(wasFirst ? 'First shop' : 'Second shop'), findsOneWidget);
    await tester.tap(find.byTooltip('Next sponsor'));
    await tester.pumpAndSettle();
    expect(find.text(wasFirst ? 'Second shop' : 'First shop'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets('older API leaves Home free of an empty sponsor card', (
    tester,
  ) async {
    final repository = PromotionsRepository(
      api: ApiClient(client: MockClient((_) async => http.Response('', 404))),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomeSponsor(repository: repository)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });
}

class _SponsorStatsRepository extends PromotionsRepository {
  int? selected;

  @override
  Future<Map<String, dynamic>> homeStats(
    int id, String from, String through,
  ) async {
    selected = id;
    return {'impressions': 12, 'callTaps': 2, 'whatsAppTaps': 1};
  }
}
