import 'package:community/data/models/contact_model.dart';
import 'package:community/data/models/hospital_model.dart';
import 'package:community/data/repositories/contacts_repository.dart';
import 'package:community/data/repositories/hospitals_repository.dart';
import 'package:community/features/contacts/contacts_screen.dart';
import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/features/dashboard/screens/admin_contacts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Contacts extends ContactsRepository {
  final categories = <ContactCategoryInfo>[
    const ContactCategoryInfo(code: 'Security', name: 'Security'),
    const ContactCategoryInfo(
      code: 'BusinessContacts',
      name: 'Business Contacts',
    ),
  ];
  final contacts = <CommunityContact>[
    const CommunityContact(
      id: 1,
      category: 'Security',
      name: 'Security Desk',
      phoneNumber: '0300 0000000',
    ),
  ];

  @override
  Future<List<ContactCategoryInfo>> fetchCategories() async => [...categories];

  @override
  Future<List<CommunityContact>> fetchContacts({String? category}) async => [
    ...contacts,
  ];

  @override
  Future<ContactCategoryInfo> createCategory(String name) async {
    final category = ContactCategoryInfo(code: 'custom-1', name: name);
    categories.add(category);
    return category;
  }

  @override
  Future<CommunityContact> create(CommunityContact contact) async {
    contacts.add(contact);
    return contact;
  }
}

class _Hospitals extends HospitalsRepository {
  @override
  Future<List<Hospital>> fetchHospitals() async => [];
}

class _Promotions extends PromotionsRepository {
  @override
  Future<PromotionPlacement> active() async =>
      const PromotionPlacement(featuredContactId: 20);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('emergency calls stay readable and numbers can be copied', (
    tester,
  ) async {
    final contacts = _Contacts();
    contacts.contacts.add(
      const CommunityContact(
        id: 2,
        category: ContactCategory.emergency,
        name: 'QRF',
        phoneNumber: '051-1234567',
        secondaryNumber: '051-7654321',
      ),
    );
    final promotions = _Promotions();
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsScreen(
          contactsRepository: contacts,
          hospitalsRepository: _Hospitals(),
          promotionsRepository: promotions,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final call = find.widgetWithText(OutlinedButton, 'Call: 051-1234567');
    expect(call, findsOneWidget);
    expect(find.text('Call alternate: 051-7654321'), findsOneWidget);
    expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department_outlined), findsNothing);
    final style = tester.widget<OutlinedButton>(call).style!;
    final foreground = style.foregroundColor!.resolve({})!.computeLuminance();
    final background = style.backgroundColor!.resolve({})!.computeLuminance();
    expect((background + 0.05) / (foreground + 0.05), greaterThan(7));
    expect(tester.getSize(call).height, greaterThanOrEqualTo(48));

    final copy = find.byTooltip('Copy 051-7654321');
    expect(tester.getSize(copy).height, greaterThanOrEqualTo(48));
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, '051-7654321');
    expect(find.text('Number copied.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    promotions.dispose();
  });

  testWidgets('ordinary contacts expose alternate call and WhatsApp actions', (
    tester,
  ) async {
    final contacts = _Contacts();
    contacts.contacts[0] = const CommunityContact(
      id: 1,
      category: 'Security',
      name: 'Security Desk',
      phoneNumber: '0300 0000000',
      secondaryNumber: '051-1111111',
      secondaryNumberLabel: 'night desk',
      whatsAppNumber: '+923001234567',
    );
    final promotions = _Promotions();
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsScreen(
          contactsRepository: contacts,
          hospitalsRepository: _Hospitals(),
          promotionsRepository: promotions,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Call: 0300 0000000'), findsOneWidget);
    expect(find.text('Call night desk: 051-1111111'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Sponsored'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    promotions.dispose();
  });

  testWidgets('only business directory placement is marked and ranked first', (
    tester,
  ) async {
    final contacts = _Contacts();
    contacts.contacts.addAll(const [
      CommunityContact(
        id: 21,
        category: 'BusinessContacts',
        name: 'Ordinary shop',
      ),
      CommunityContact(
        id: 20,
        category: 'BusinessContacts',
        name: 'Sponsor shop',
      ),
    ]);
    final promotions = _Promotions();
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsScreen(
          contactsRepository: contacts,
          hospitalsRepository: _Hospitals(),
          promotionsRepository: promotions,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsOneWidget);
    expect(find.text('Sponsor shop'), findsOneWidget);
    expect(find.text('Security Desk'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Sponsor shop')).dy,
      lessThan(tester.getTopLeft(find.text('Ordinary shop')).dy),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    promotions.dispose();
  });

  testWidgets(
    'admin adds a category and contact; residents see both old and new entries',
    (tester) async {
      final repository = _Contacts();
      await tester.pumpWidget(
        MaterialApp(home: AdminContactsScreen(repository: repository)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Business Contacts'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Add category'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Local Shops');
      await tester.tap(find.widgetWithText(FilledButton, 'Add category'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final add = find.byTooltip('Add contact to Local Shops');
      await tester.scrollUntilVisible(add, 150);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text('Local Shops'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Example Shop',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number (optional)'),
        '0300 0000001',
      );
      final save = find.text('Save Contact');
      await tester.scrollUntilVisible(
        save,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.contacts.last.category, 'custom-1');

      await tester.pumpWidget(
        MaterialApp(
          home: ContactsScreen(
            contactsRepository: repository,
            hospitalsRepository: _Hospitals(),
            promotionsRepository: _Promotions(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Security and Safety'), findsOneWidget);
      expect(find.text('Local Shops'), findsOneWidget);
      expect(find.text('Example Shop'), findsOneWidget);
      expect(find.text('Business Contacts'), findsNothing);
    },
  );
}
