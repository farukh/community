import 'package:community/data/models/community_service_model.dart';
import 'package:community/features/community_services/community_services_scope.dart';
import 'package:community/features/community_services/service_contact_card.dart';
import 'package:community/features/website/website_nav_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Gym visibility and admin-created sections affect navigation',
      (tester) async {
    var gymStatus = 'hidden';
    var officialStatus = 'hidden';
    await tester.pumpWidget(MaterialApp(
      home: CommunityServicesScope(
        load: () async => [
          CommunityServiceSection(key: 'gym', title: 'Gym', status: gymStatus),
          CommunityServiceSection(
            key: 'official_updates', title: 'Official Updates', status: officialStatus,
          ),
          const CommunityServiceSection(
            key: 'recycling',
            title: 'Recycling point',
            status: 'open',
          ),
        ],
        child: Scaffold(
          body: Builder(builder: (context) {
            return Column(children: [
              for (final link in websiteMoreLinks(context)) Text(link.label),
              TextButton(
                onPressed: () => CommunityServicesScope.refresh(context),
                child: const Text('Refresh details'),
              ),
            ]);
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Gym Timing'), findsNothing);
    expect(find.text('Recycling point'), findsOneWidget);
    expect(find.text('Official Updates'), findsNothing);
    gymStatus = 'temporarily_closed';
    officialStatus = 'open';
    await tester.tap(find.text('Refresh details'));
    await tester.pumpAndSettle();
    expect(find.text('Gym · Closed'), findsOneWidget);
    expect(find.text('Official Updates'), findsOneWidget);
    officialStatus = 'hidden';
    await tester.tap(find.text('Refresh details'));
    await tester.pumpAndSettle();
    expect(find.text('Official Updates'), findsNothing);
  });

  testWidgets('A closed service shows its notice instead of hours',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CommunityServicesScope(
        load: () async => const [
          CommunityServiceSection(
            key: 'recycling',
            title: 'Recycling point',
            status: 'temporarily_closed',
            notice: 'Closed for repairs',
            hours: '9am to 5pm',
            contacts: [
              CommunityServiceContact(
                id: 'synthetic',
                name: 'Office',
                phone: '051-0000000',
              ),
            ],
          ),
        ],
        child: const CommunitySectionScreen(sectionKey: 'recycling'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Closed for repairs'), findsOneWidget);
    expect(find.text('9am to 5pm'), findsNothing);
    expect(find.text('Call: 051-0000000'), findsOneWidget);
    expect(find.text('WhatsApp'), findsNothing);
  });
}
