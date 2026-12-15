import 'package:community/core/network/api_client.dart';
import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/home/home_screen.dart';
import 'package:community/features/website/web_home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final web in [false, true]) {
    testWidgets(
      '${web ? 'website' : 'app'} Home supports large text on a narrow screen',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final promotions = PromotionsRepository(
          api: ApiClient(
            client: MockClient((_) async => http.Response('{}', 200)),
          ),
        );
        addTearDown(promotions.dispose);
        final navigated = <int>[];
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.8)),
              child: child!,
            ),
            home: web
                ? Scaffold(
                    body: WebHomePage(
                      promotionsRepository: promotions,
                      onNavigateToTab: navigated.add,
                    ),
                  )
                : HomeScreen(
                    promotionsRepository: promotions,
                    onNavigateToTab: navigated.add,
                  ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Water Supply'), findsOneWidget);
        expect(find.text('Emergency Contacts'), findsOneWidget);
        await tester.tap(find.text('Water Supply'));
        expect(navigated, [2]);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
