import 'package:community/data/models/contact_model.dart';
import 'package:community/data/repositories/contacts_repository.dart';
import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/dashboard/screens/admin_promotions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Bookings extends PromotionsRepository {
  _Bookings({required this.paid});
  final bool paid;
  Map<String, Object>? editFields;
  bool? confirmedPaidCancellation;
  final date = DateTime.now()
      .toUtc()
      .add(const Duration(days: 15))
      .toIso8601String()
      .substring(0, 10);

  @override
  Future<List<Map<String, dynamic>>> bookings() async => [
    {
      'id': 1,
      'contactId': 10,
      'businessName': 'Example shop',
      'package': 'Both',
      'sharedHome': true,
      'status': 'Scheduled',
      'paymentStatus': paid ? 'Paid' : 'Unpaid',
      'amountBilled': 500,
      'amountReceived': paid ? 500 : 0,
      'balanceDue': paid ? 0 : 500,
      'startsOn': date,
      'endsOn': date,
      'payments': [],
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> categories() async => [
    {'code': 'BusinessContacts', 'name': 'Business Contacts', 'allowed': true},
  ];

  @override
  Future<void> edit(int id, Map<String, Object> fields) async {
    expect(id, 1);
    editFields = fields;
  }

  @override
  Future<void> cancel(int id, {required bool paymentAcknowledged}) async {
    expect(id, 1);
    confirmedPaidCancellation = paymentAcknowledged;
  }
}

class _Contacts extends ContactsRepository {
  @override
  Future<List<CommunityContact>> fetchContacts({String? category}) async =>
      const [
        CommunityContact(
          id: 10,
          category: 'BusinessContacts',
          name: 'Example shop',
        ),
      ];
}

void main() {
  Future<void> openBooking(WidgetTester tester, _Bookings repository) async {
    await tester.binding.setSurfaceSize(const Size(900, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AdminPromotionsScreen(
          repository: repository,
          contactsRepository: _Contacts(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#1 · Example shop'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'unpaid booking edit reuses its prefilled details and saves by ID',
    (tester) async {
      final repository = _Bookings(paid: false);
      await openBooking(tester, repository);
      await tester.tap(find.text('Edit booking'));
      await tester.pumpAndSettle();
      expect(find.text('Edit promotion booking'), findsOneWidget);
      expect(find.text('500.00'), findsOneWidget);
      expect(find.text('Shared Home'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '625');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repository.editFields?['contactId'], 10);
      expect(repository.editFields?['package'], 3);
      expect(repository.editFields?['sharedHome'], true);
      expect(repository.editFields?['amountBilled'], 625);
    },
  );

  testWidgets(
    'paid cancellation explicitly confirms there is no automatic refund',
    (tester) async {
      final repository = _Bookings(paid: true);
      await openBooking(tester, repository);
      expect(find.text('Edit booking'), findsNothing);
      await tester.tap(find.text('Cancel booking'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No refund is issued'), findsOneWidget);
      expect(repository.confirmedPaidCancellation, isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel booking'));
      await tester.pumpAndSettle();
      expect(repository.confirmedPaidCancellation, true);
    },
  );
}
