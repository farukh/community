import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/dashboard/screens/admin_promotions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Bookings extends PromotionsRepository {
  static Map<String, dynamic> booking(
    int id,
    String name,
    String status,
    String payment,
    String start,
    String end,
  ) => {
    'id': id,
    'contactId': id,
    'businessName': name,
    'package': 'Featured',
    'status': status,
    'paymentStatus': payment,
    'amountBilled': 500,
    'amountReceived': payment == 'Paid' ? 500 : 0,
    'balanceDue': 0,
    'startsOn': start,
    'endsOn': end,
    'payments': [],
  };

  @override
  Future<List<Map<String, dynamic>>> bookings() async => [
    booking(1, 'Valley Bakery', 'Active', 'Paid', '2026-12-10', '2026-12-25'),
    booking(
      2,
      'Valley Garden',
      'Cancelled',
      'Void',
      '2026-12-15',
      '2026-12-26',
    ),
    booking(
      3,
      'Valley Plumber',
      'Awaiting payment',
      'Unpaid',
      '2026-12-12',
      '2027-01-04',
    ),
  ];
}

void main() {
  testWidgets(
    'colored text badges, status filtering and chronological sorting',
    (tester) async {
      final repo = _Bookings();
      addTearDown(repo.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: AdminPromotionsScreen(repository: repo)),
      );
      await tester.pumpAndSettle();

      final active = find.text('#1 · Valley Bakery');
      final cancelled = find.text('#2 · Valley Garden');
      final unpaid = find.text('#3 · Valley Plumber');
      expect(
        tester.getTopLeft(cancelled).dy,
        lessThan(tester.getTopLeft(active).dy),
      );
      final activeBadge = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('promotion-badge-Active')),
      );
      final cancelledBadge = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('promotion-badge-Cancelled')),
      );
      expect(
        (activeBadge.decoration as BoxDecoration).color,
        const Color(0xFFD9F5E5),
      );
      expect(
        (cancelledBadge.decoration as BoxDecoration).color,
        const Color(0xFFFDE3E3),
      );
      expect(
        find.byKey(const ValueKey('promotion-badge-Paid')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('promotion-date-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Earliest start').last);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(active).dy,
        lessThan(tester.getTopLeft(unpaid).dy),
      );

      await tester.tap(find.byKey(const ValueKey('promotion-status-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelled').last);
      await tester.pumpAndSettle();
      expect(cancelled, findsOneWidget);
      expect(active, findsNothing);
      expect(unpaid, findsNothing);

      await tester.tap(find.byKey(const ValueKey('promotion-status-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paused').last);
      await tester.pumpAndSettle();
      expect(find.text('No bookings match this status.'), findsOneWidget);
    },
  );
}
