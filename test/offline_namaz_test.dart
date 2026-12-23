import 'dart:async';
import 'dart:convert';

import 'package:community/core/network/api_client.dart';
import 'package:community/data/models/prayer_time_model.dart';
import 'package:community/data/repositories/prayer_times_repository.dart';
import 'package:community/data/repositories/public_directory_cache.dart';
import 'package:community/features/namaztiming/prayer_times_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const rows = [
  {'id': 1, 'name': 'Fajr', 'time': '05:45', 'sortOrder': 1},
  {'id': 2, 'name': 'Dhuhr', 'time': '12:30', 'sortOrder': 2},
  {'id': 3, 'name': 'Asr', 'time': '15:45', 'sortOrder': 3},
  {'id': 4, 'name': 'Maghrib', 'time': '17:15', 'sortOrder': 4},
  {'id': 5, 'name': 'Isha', 'time': '19:00', 'sortOrder': 5},
  {'id': 6, 'name': 'Jummah', 'time': '13:30', 'sortOrder': 6},
];

PrayerTimesRepository repository(
  Future<http.Response> Function(http.Request) handler, {
  String host = 'https://staging.example',
}) => PrayerTimesRepository(
  client: ApiClient(client: MockClient(handler)),
  cache: PublicDirectoryCache(host: host),
);

http.Response jsonResponse(Object body) => http.Response(
    jsonEncode(body), 200, headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('offline cold relaunch displays cached timings before failed refresh', (t) async {
    t.view.physicalSize = const Size(1000, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final live = repository((_) async => jsonResponse(rows));
    await t.pumpWidget(MaterialApp(home: PrayerTimesScreen(repository: live)));
    await t.pumpAndSettle();
    expect(find.text('Community mosque timetable'), findsOneWidget);
    expect(find.textContaining('Last synced:'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    final pending = Completer<http.Response>();
    final offline = repository((_) => pending.future);
    await t.pumpWidget(MaterialApp(home: PrayerTimesScreen(repository: offline)));
    await t.pumpAndSettle();
    expect(find.text('Community mosque timetable'), findsOneWidget);
    expect(find.textContaining('Last synced:'), findsOneWidget);
    pending.completeError(http.ClientException('developer port 5162'));
    await t.pumpAndSettle();
    expect(find.textContaining('Last synced:'), findsOneWidget);
    expect(find.textContaining('5162'), findsNothing);
    expect(find.text('Fajr'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('cache isolates hosts, replaces only valid schedules, and clears on authoritative empty', () async {
    final original = repository((_) async => jsonResponse(rows));
    await original.refreshSettings();
    final isolated = repository((_) async => jsonResponse(rows), host: 'https://prod.example');
    expect(await isolated.readSavedSettings(), isNull);
    final bad = repository((_) async => jsonResponse([rows.first]));
    await expectLater(bad.refreshSettings(), throwsA(isA<ApiException>()));
    expect((await original.readSavedSettings())!.entries.length, 6);
    final changed = repository((_) async => jsonResponse([
      {...rows.first, 'time': '05:55'}, ...rows.skip(1),
    ]));
    await changed.refreshSettings();
    expect((await original.readSavedSettings())!.entries.first.time, '05:55');
    final empty = repository((_) async => jsonResponse([]));
    expect(await empty.refreshSettings(), isNull);
    expect(await original.readSavedSettings(), isNull);
  });

  test('cached recurring rows recompute Friday and Saturday in Pakistan time', () async {
    final live = repository((_) async => jsonResponse(rows));
    await live.refreshSettings();
    final saved = (await live.readSavedSettings())!.entries;
    final friday = PrayerDaySnapshot.pakistanNow(DateTime.utc(2026, 12, 24, 20));
    expect(friday.weekday, DateTime.friday);
    final friSnapshot = PrayerTimesRepository.buildSnapshot(saved, friday);
    expect(friSnapshot.prayers.map((p) => p.name), contains('Jummah'));
    expect(friSnapshot.prayers.map((p) => p.name), isNot(contains('Dhuhr')));
    final saturday = friday.add(const Duration(days: 1));
    final satSnapshot = PrayerTimesRepository.buildSnapshot(saved, saturday);
    expect(satSnapshot.prayers.map((p) => p.name), contains('Dhuhr'));
    expect(satSnapshot.prayers.map((p) => p.name), isNot(contains('Jummah')));
    expect(satSnapshot.prayers.every((p) => p.startTime.day == 26), isTrue);
  });

  testWidgets('offline with no history uses a resident-friendly error', (t) async {
    final offline = repository((_) async => throw http.ClientException('developer port 5162'));
    await t.pumpWidget(MaterialApp(home: PrayerTimesScreen(repository: offline)));
    await t.pumpAndSettle();
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.textContaining('5162'), findsNothing);
    expect(find.textContaining('Last synced:'), findsNothing);
  });
}
