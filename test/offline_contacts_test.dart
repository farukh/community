import 'dart:async';

import 'package:community/core/network/api_client.dart';
import 'package:community/data/models/contact_model.dart';
import 'package:community/data/models/hospital_model.dart';
import 'package:community/data/repositories/contacts_repository.dart';
import 'package:community/data/repositories/hospitals_repository.dart';
import 'package:community/data/repositories/promotions_repository.dart';
import 'package:community/data/repositories/public_directory_cache.dart';
import 'package:community/features/contacts/contacts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const contact = CommunityContact(
  id: 1,
  category: ContactCategory.emergency,
  name: 'Emergency Desk',
  phoneNumber: '051-1234567',
);
const shop = CommunityContact(
  id: 2,
  category: 'custom-1',
  name: 'Test Carpenter',
  phoneNumber: '0300-1234567',
);
const hospital = Hospital(
  id: 1,
  name: 'Test Hospital',
  address: 'Test Road',
  latitude: 33,
  longitude: 73,
  receptionNumber: '051-7654321',
);
const group = ContactCategoryInfo(code: 'custom-1', name: 'Carpenters');

class _Contacts extends ContactsRepository {
  List<CommunityContact> contacts = [contact, shop];
  bool fail = false;
  Completer<List<CommunityContact>>? pending;

  @override
  Future<List<CommunityContact>> fetchContacts({String? category}) async {
    if (pending != null) return pending!.future;
    if (fail) throw const ApiException('Development port 5162');
    return contacts;
  }

  @override
  Future<List<ContactCategoryInfo>> fetchCategories() async {
    if (fail) throw const ApiException('Offline');
    return [group];
  }
}

class _Hospitals extends HospitalsRepository {
  bool fail = false;

  @override
  Future<List<Hospital>> fetchHospitals() async {
    if (fail) throw const ApiException('Offline');
    return [hospital];
  }
}

class _Promotions extends PromotionsRepository {
  @override
  Future<PromotionPlacement> active() async =>
      const PromotionPlacement(featuredContactId: 2);
}

Future<void> _open(WidgetTester t, _Contacts contacts, _Hospitals hospitals) =>
    t.pumpWidget(
      MaterialApp(
        home: ContactsScreen(
          contactsRepository: contacts,
          hospitalsRepository: hospitals,
          promotionsRepository: _Promotions(),
        ),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'cold offline relaunch uses saved numbers and category, not ad badges',
    (t) async {
      t.view.physicalSize = const Size(1000, 1250);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await _open(t, _Contacts(), _Hospitals());
      await t.pumpAndSettle();
      expect(find.text('Sponsored'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());

      final wait = Completer<List<CommunityContact>>();
      await _open(
        t,
        _Contacts()
          ..fail = true
          ..pending = wait,
        _Hospitals()..fail = true,
      );
      await t.pumpAndSettle();
      expect(
        find.widgetWithText(OutlinedButton, 'Call: 051-1234567'),
        findsOneWidget,
      );
      expect(find.text('Test Hospital'), findsOneWidget);
      expect(find.text('Call Reception: 051-7654321'), findsOneWidget);
      expect(find.text('Carpenters'), findsOneWidget);
      expect(find.text('Test Carpenter'), findsOneWidget);
      expect(find.textContaining('Last synced:'), findsOneWidget);
      expect(find.text('Sponsored'), findsNothing);

      wait.completeError(const ApiException('Development port 5162'));
      await t.pumpAndSettle();
      expect(find.text('Emergency Desk'), findsOneWidget);
      expect(find.textContaining('5162'), findsNothing);
    },
  );

  testWidgets('live emergency numbers survive failed hospital fetch', (
    t,
  ) async {
    await _open(t, _Contacts(), _Hospitals()..fail = true);
    await t.pumpAndSettle();
    expect(find.text('Emergency Desk'), findsOneWidget);
    expect(find.textContaining('Could not refresh all'), findsOneWidget);
  });

  testWidgets('successful empty contacts clears old numbers before next run', (
    t,
  ) async {
    await _open(t, _Contacts(), _Hospitals());
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox.shrink());
    await _open(t, _Contacts()..contacts = [], _Hospitals());
    await t.pumpAndSettle();
    expect(find.text('Emergency Desk'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    await _open(t, _Contacts()..fail = true, _Hospitals()..fail = true);
    await t.pumpAndSettle();
    expect(find.text('Emergency Desk'), findsNothing);
    expect(find.text('Test Hospital'), findsOneWidget);
  });

  testWidgets('first offline visit uses plain Retry', (t) async {
    await _open(t, _Contacts()..fail = true, _Hospitals()..fail = true);
    await t.pumpAndSettle();
    expect(
      find.textContaining('Could not load contact numbers'),
      findsOneWidget,
    );
    expect(find.textContaining('5162'), findsNothing);
    expect(find.text('Try Again'), findsOneWidget);
  });

  test('public directory storage is scoped to the API host', () async {
    final a = PublicDirectoryCache(host: 'https://snhub.example');
    final b = PublicDirectoryCache(host: 'https://nhub.example');
    await a.save('contacts', DateTime.now(), [
      {'id': contact.id, ...contact.toRequestJson()},
    ]);
    expect(await b.read('contacts', CommunityContact.fromJson), isNull);
    expect(
      (await a.read(
        'contacts',
        CommunityContact.fromJson,
      ))?.entries.single.name,
      contact.name,
    );
  });
}
