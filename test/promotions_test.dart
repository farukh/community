import 'package:community/core/network/api_client.dart';
import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/promotions/home_sponsor.dart';
import 'package:community/features/home/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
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

  testWidgets('shared Home sponsors change with arrows and no timed slide', (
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
