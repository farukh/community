import 'package:community/data/models/contact_model.dart';
import 'package:community/data/repositories/contacts_repository.dart';
import 'package:community/features/dashboard/screens/admin_contacts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _category = 'A very long community services category';
const _name = 'A very long resident-facing maintenance contact name';

class _Contacts extends ContactsRepository {
  var deleteCalls = 0;
  var createCategoryCalls = 0;

  @override
  Future<List<ContactCategoryInfo>> fetchCategories() async => const [
    ContactCategoryInfo(code: 'local', name: _category),
  ];

  @override
  Future<List<CommunityContact>> fetchContacts({
    String? category,
  }) async => const [
    CommunityContact(
      id: 1,
      category: 'local',
      name: _name,
      phoneNumber: '051-1234567',
      description: 'Call the desk for general enquiries during office hours.',
    ),
  ];

  @override
  Future<void> delete(int id) async {
    deleteCalls++;
  }

  @override
  Future<ContactCategoryInfo> createCategory(String name) async {
    createCategoryCalls++;
    return ContactCategoryInfo(code: 'test', name: name);
  }
}

void main() {
  testWidgets(
    'narrow admin keeps add, edit, delete, and dialog close on screen',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Contacts();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.8)),
            child: child!,
          ),
          home: AdminContactsScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      final category = find.text('Add category');
      await tester.scrollUntilVisible(category.hitTestable(), 140);
      await tester.tap(category.hitTestable());
      await tester.pumpAndSettle();
      final close = find.byTooltip('Close add category');
      expect(tester.getRect(close).right, lessThanOrEqualTo(320));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(repository.createCategoryCalls, 0);

      final add = find.byTooltip('Add contact to $_category');
      await tester.scrollUntilVisible(add.hitTestable(), 125);
      expect(tester.getRect(add).right, lessThanOrEqualTo(320));
      final edit = find.byTooltip('Edit $_name');
      await tester.scrollUntilVisible(edit.hitTestable(), 125);
      expect(tester.getRect(edit).right, lessThanOrEqualTo(320));
      final delete = find.byTooltip('Delete $_name');
      expect(delete.hitTestable(), findsOneWidget);
      expect(tester.getRect(delete).right, lessThanOrEqualTo(320));
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Delete'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(repository.deleteCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
