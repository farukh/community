import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/dashboard/screens/admin_promotions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository extends PromotionsRepository {
  final changes = <(String, bool)>[];

  @override
  Future<List<Map<String, dynamic>>> bookings() async => [];

  @override
  Future<List<Map<String, dynamic>>> categories() async => [
    for (var i = 0; i < 20; i++)
      {
        'code': 'c$i',
        'name': 'Neighborhood service category $i',
        'allowed': i != 0,
        'canEnable': i != 0,
      },
  ];

  @override
  Future<void> setCategory(String code, bool allowed) async {
    changes.add((code, allowed));
  }
}

void main() {
  testWidgets(
    'promotion category sheet scrolls and closes at 320px and large text',
    (tester) async {
      final repository = _Repository();
      addTearDown(repository.dispose);
      tester.view.physicalSize = const Size(320, 580);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.8)),
            child: child!,
          ),
          home: AdminPromotionsScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      final open = find.text('Promotion categories');
      await tester.scrollUntilVisible(open.hitTestable(), 140);
      await tester.tap(open.hitTestable());
      await tester.pumpAndSettle();

      final close = find.byTooltip('Close promotion categories');
      expect(close.hitTestable(), findsOneWidget);
      final essential = find.byKey(const ValueKey('promotion-category-c0'));
      expect(tester.widget<SwitchListTile>(essential).onChanged, isNull);

      final scrollable = find.descendant(
        of: find.byKey(const ValueKey('promotion-categories-list')),
        matching: find.byType(Scrollable),
      );
      final last = find.byKey(const ValueKey('promotion-category-c19'));
      await tester.scrollUntilVisible(
        last.hitTestable(),
        180,
        maxScrolls: 40,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(close.hitTestable(), findsOneWidget);
      expect(last.hitTestable(), findsOneWidget);
      await tester.tap(last.hitTestable());
      await tester.pumpAndSettle();
      expect(repository.changes, [('c19', false)]);
      expect(tester.takeException(), isNull);

      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(close, findsNothing);
      expect(open, findsOneWidget);
    },
  );
}
