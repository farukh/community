import 'package:community/core/network/api_client.dart';
import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/promotions/campaign_features.dart';
import 'package:community/features/more/more_screen.dart';
import 'package:community/features/promotions/home_sponsor.dart';
import 'package:community/features/promotions/sponsor_preview_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  test('preview token stays in URL fragment and feature is staging-only', () {
    final code = List.filled(43, 'a').join();
    final uri = Uri.parse(sponsorPreviewLink(code));
    expect(uri.host, 'snhub.runasp.net');
    expect(uri.query, isEmpty);
    expect(uri.fragment, 'preview=$code');
    expect(validSponsorPreviewCode(code), isTrue);
    expect(validSponsorPreviewCode('abc'), isFalse);
    expect(previewCodeFromFragment(uri.fragment), campaignFeaturesEnabled ? code : null);
  });

  testWidgets('private renderer makes no requests, no call action, no impressions', (tester) async {
    final requests = <String>[];
    final repo = PromotionsRepository(api: ApiClient(client: MockClient((request) async {
      requests.add(request.url.path);
      return http.Response('', 500);
    })));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 320, child: HomeSponsor(repository: repo,
        previewBusiness: const {'name':'Valley Shop','campaignOffer':'New Year 20% off',
          'phoneNumber':'+923001234567','whatsAppNumber':'+923001234567'})),
    ))));
    await tester.pump();
    expect(find.text('Sponsored · Private preview'), findsOneWidget);
    expect(find.text('Call +923001234567'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Call +923001234567')).onPressed, isNull);
    expect(find.text('WhatsApp'), findsNothing);
    expect(find.text('Local Deals'), campaignFeaturesEnabled ? findsOneWidget : findsNothing);
    if (campaignFeaturesEnabled) {
      await tester.tap(find.text('Valley Shop').last);
      await tester.pumpAndSettle();
      expect(find.text('Private preview — not a published offer.'), findsOneWidget);
      expect(find.text('Call'), findsNothing);
      expect(find.text('WhatsApp'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
    await tester.pump(const Duration(seconds: 35));
    expect(requests, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });

  testWidgets('native preview code is in More, not on web', (tester) async {
    PackageInfo.setMockInitialValues(appName: 'NeighborHub', packageName: 'com.neighborhub1.app',
      version: '1.0.0', buildNumber: '35', buildSignature: '');
    await tester.pumpWidget(const MaterialApp(home: MoreScreen()));
    final codeEntry = find.text('Enter sponsor preview code');
    if (campaignFeaturesEnabled && !kIsWeb) {
      await tester.scrollUntilVisible(codeEntry, 250);
      await tester.tap(codeEntry);
      await tester.pumpAndSettle();
      expect(find.text('Private sponsor preview'), findsOneWidget);
      expect(find.text('Preview code'), findsOneWidget);
    } else {
      await tester.scrollUntilVisible(find.byType(AppBuildLabel), 250);
      expect(codeEntry, findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home-only banner copy never populates separately paid Local Deals', (tester) async {
    final repo = PromotionsRepository(api: ApiClient(client: MockClient((request) async {
      expect(request.url.path, '/api/promotions/active-v11');
      return http.Response('{"homeSponsors":[{"name":"Valley Shop","campaignOffer":"New Year 20% off"}]}', 200);
    })));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomeSponsor(repository: repo))));
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsOneWidget);
    expect(find.text('Local Deals'), findsNothing);
    expect(find.text('New Year 20% off'), campaignFeaturesEnabled ? findsOneWidget : findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });

  testWidgets('trial is labelled, display-only, excludes Deals and expires without a stale cache', (tester) async {
    var now = DateTime.utc(2026, 12, 26, 5);
    final trialEnd = now.add(const Duration(seconds: 10));
    final requests = <String>[];
    final repo = PromotionsRepository(now: () => now, api: ApiClient(client: MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      expect(request.url.queryParameters['includeTrial'], campaignFeaturesEnabled ? 'true' : null);
      return http.Response('{"homeSponsors":[{"name":"Trial business","phoneNumber":"+923001234567",'
        '"campaignOffer":"Sample 20% off","trialEndsAtUtc":"${trialEnd.toIso8601String()}"}],'
        '"homeSponsorsExpiresAtUtc":"2026-12-26T05:15:00.000Z"}', 200);
    })));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomeSponsor(repository: repo))));
    await tester.pumpAndSettle();
    expect(find.text('Trial · Display only'), campaignFeaturesEnabled ? findsOneWidget : findsNothing);
    expect(find.text('Trial business'), campaignFeaturesEnabled ? findsOneWidget : findsNothing);
    expect(find.text('Local Deals'), findsNothing);
    if (campaignFeaturesEnabled) {
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Call +923001234567')).onPressed, isNull);
      expect(find.text('WhatsApp'), findsNothing);
      expect(await repo.readCachedHomeSponsors(), isNull);
      now = trialEnd;
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Trial business'), findsNothing);
    }
    expect(requests.every((item) => item == 'GET /api/promotions/active-v11'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });

  testWidgets('trial disappears on failed live refresh and is never persisted with paid cache', (tester) async {
    if (!campaignFeaturesEnabled) return;
    var online = true;
    var now = DateTime.utc(2026, 12, 26, 5);
    final repo = PromotionsRepository(now: () => now, api: ApiClient(client: MockClient((request) async {
      return online
        ? http.Response('{"homeSponsors":[{"name":"Trial business","trialEndsAtUtc":"2026-12-26T05:10:00.000Z"},'
            '{"name":"Paid business","campaignOffer":"Paid deal"}],'
            '"localDeals":[{"contactId":6,"name":"Independent Deal","campaignOffer":"Separate paid offer",'
            '"offerStartsOn":"2026-12-26","offerEndsOn":"2026-12-26"}],'
            '"homeSponsorsExpiresAtUtc":"2026-12-26T05:15:00.000Z"}', 200)
        : http.Response('', 500);
    })));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomeSponsor(repository: repo))));
    await tester.pumpAndSettle();
    final cached = await repo.readCachedHomeSponsors();
    expect(cached!.sponsors.single['name'], 'Paid business');
    expect(cached.deals, isEmpty);
    expect(find.text('Local Deals'), findsOneWidget);
    expect(find.text('Separate paid offer'), findsOneWidget);
    online = false;
    now = now.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Trial business'), findsNothing);
    expect(find.text('Paid business'), findsWidgets);
    expect(find.text('Paid deal'), findsOneWidget);
    expect(find.text('Local Deals'), findsNothing);
    expect(find.text('Separate paid offer'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });

  testWidgets('standalone paid Deal appears without a Home sponsor and expires with an open dialog', (tester) async {
    var now = DateTime.utc(2026, 12, 26, 18, 59, 40);
    final paths = <String>[];
    final repo = PromotionsRepository(now: () => now, api: ApiClient(client: MockClient((request) async {
      paths.add('${request.method} ${request.url.path}');
      expect(request.url.queryParameters['includeDeals'], campaignFeaturesEnabled ? 'true' : null);
      return http.Response('{"homeSponsors":[],'
        '"localDeals":[{"contactId":5,"name":"Deal only shop","campaignOffer":"One day sale",'
        '"phoneNumber":"+923001234567","offerStartsOn":"2026-12-26","offerEndsOn":"2026-12-26"}],'
        '"homeSponsorsExpiresAtUtc":"2026-12-26T19:00:00.000Z"}', 200);
    })));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomeSponsor(repository: repo))));
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsNothing);
    expect(find.text('Local Deals'), campaignFeaturesEnabled ? findsOneWidget : findsNothing);
    expect(find.text('One day sale'), campaignFeaturesEnabled ? findsOneWidget : findsNothing);
    expect(await repo.readCachedHomeSponsors(), isNull);
    if (campaignFeaturesEnabled) {
      await tester.tap(find.text('Deal only shop'));
      await tester.pumpAndSettle();
      expect(find.text('Call'), findsOneWidget);
      now = now.add(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(find.text('Deal no longer available'), findsOneWidget);
      expect(find.text('Call'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Local Deals'), findsNothing);
    }
    expect(paths.every((path) => path == 'GET /api/promotions/active-v11'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });

  testWidgets('staging preview expires/revalidates and cannot cache or report', (tester) async {
    if (!campaignFeaturesEnabled) return;
    final requests = <String>[];
    final code = List.filled(43, 'x').join();
    var active = true;
    final now = DateTime.utc(2026, 12, 24, 16);
    final repo = PromotionsRepository(now: () => now, api: ApiClient(client: MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      expect(request.url.query, isEmpty);
      expect(request.body, '{"token":"$code"}');
      return active
        ? http.Response('{"business":{"name":"Holiday bakery"},"expiresAtUtc":"2026-12-25T16:00:00Z"}', 200)
        : http.Response('', 404);
    })));
    await tester.pumpWidget(MaterialApp(home: SponsorPreviewScreen(initialCode: code, repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Holiday bakery'), findsOneWidget);
    expect(find.text('Water Supply'), findsOneWidget);
    active = false;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Holiday bakery'), findsNothing);
    expect(find.textContaining('Preview unavailable'), findsOneWidget);
    expect(requests, ['POST /api/promotions/private-preview', 'POST /api/promotions/private-preview']);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });
}
