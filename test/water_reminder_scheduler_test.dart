import 'package:community/core/notifications/local_notification_service.dart';
import 'package:community/core/notifications/notification_ids.dart';
import 'package:community/core/notifications/water_supply_notification_scheduler.dart';
import 'package:community/core/preferences/water_notification_prefs.dart';
import 'package:community/data/models/water_reminder_settings.dart';
import 'package:community/data/models/water_supply_model.dart';
import 'package:community/data/repositories/water_supply_repository.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class _Calendar extends WaterSupplyRepository {
  _Calendar(
    this.days, {
    this.offline = false,
    this.settingsOffline = false,
    this.settings = WaterReminderSettings.defaults,
  });

  final Map<DateTime, Set<String>> days;
  final bool offline;
  final bool settingsOffline;
  final WaterReminderSettings settings;

  @override
  Future<WaterReminderSettings> fetchReminderSettings() async {
    if (settingsOffline) throw StateError('settings network unavailable');
    return settings;
  }

  @override
  Future<WaterSupplyMonth?> fetchPublishedMonth(
    String societyId,
    int year,
    int month,
  ) async {
    expect(societyId, 'lilly');
    if (offline) throw StateError('network unavailable');
    return WaterSupplyMonth(
      societyId: societyId,
      year: year,
      month: month,
      isPublished: true,
      blocks: const [],
      activeBlocks: days,
    );
  }
}

class _LocalReminders implements LocalNotificationService {
  _LocalReminders(this.pending);
  final List<PendingNotificationRequest> pending;
  final scheduled = <({DateTime when, String? payload, String body})>[];
  final cancelled = <int>[];

  @override
  bool get isInitialized => true;

  @override
  Future<bool> areNotificationsEnabled() async => true;

  @override
  Future<List<PendingNotificationRequest>> pendingReminders() async => pending;

  @override
  Future<void> cancel(int id) async => cancelled.add(id);

  @override
  tz.TZDateTime atLocalDateTime({
    required DateTime date,
    required int hour,
    required int minute,
  }) => tz.TZDateTime(tz.local, date.year, date.month, date.day, hour, minute);

  @override
  Future<void> zonedSchedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime when,
    String? payload,
    AndroidScheduleMode androidScheduleMode =
        AndroidScheduleMode.inexactAllowWhileIdle,
  }) async {
    expect(androidScheduleMode, AndroidScheduleMode.inexactAllowWhileIdle);
    scheduled.add((when: when, payload: payload, body: body));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Karachi'));
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  PendingNotificationRequest request(int id, String? payload) =>
      PendingNotificationRequest(id, 'test', null, payload);

  test('no selection schedules generic water reminders', () async {
    final native = _LocalReminders([]);
    await WaterSupplyNotificationScheduler(
      repository: _Calendar({}, settingsOffline: true),
      notifications: native,
    ).refresh();
    expect(native.scheduled, hasLength(16));
    expect(
      native.scheduled.first.body,
      'Water supply kab ani hay? Check in App…',
    );
  });

  test(
    'custom generic reminder survives restart with settings offline',
    () async {
      const settings = WaterReminderSettings(
        dayBeforeMinutes: 1200,
        dayBeforeMessage: 'Tomorrow',
        supplyDayMinutes: 420,
        supplyDayMessage: 'Today',
        noDefaultBlockMinutes: 645,
        noDefaultBlockMessage: 'Check your water calendar',
      );
      final online = _LocalReminders([]);
      final offline = _LocalReminders([]);
      await WaterSupplyNotificationScheduler(
        repository: _Calendar({}, settings: settings),
        notifications: online,
      ).refresh();
      await WaterSupplyNotificationScheduler(
        repository: _Calendar({}, settingsOffline: true),
        notifications: offline,
      ).refresh();

      expect(offline.scheduled, hasLength(16));
      for (final entry in offline.scheduled) {
        expect(entry.body, 'Check your water calendar');
        expect(entry.when.hour, 10);
        expect(entry.when.minute, 45);
        final payload = NotificationIds.parsePayload(entry.payload);
        expect(payload?['kind'], NotificationIds.kindGeneral);
        expect(payload?['route'], NotificationIds.payloadWaterSupply);
        expect(payload?.containsKey('blockId'), isFalse);
      }
      expect(offline.scheduled.first, online.scheduled.first);
      expect(
        offline.scheduled[1].when.difference(offline.scheduled.first.when),
        const Duration(days: 2),
      );
    },
  );

  test('legacy API and cached JSON retain the original generic defaults', () {
    final legacy = WaterReminderSettings.defaults.toJson()
      ..remove('noDefaultBlockMinutes')
      ..remove('noDefaultBlockMessage');
    final settings = WaterReminderSettings.fromJson(legacy);
    expect(settings.noDefaultBlockMinutes, 600);
    expect(
      settings.noDefaultBlockMessage,
      'Water supply kab ani hay? Check in App…',
    );
    expect(
      () => WaterReminderSettings.fromJson({
        ...legacy,
        'noDefaultBlockMinutes': 600,
      }),
      throwsFormatException,
    );
  });

  test(
    'published default gets exactly the day-before and supply-day alarms',
    () async {
      final prefs = WaterNotificationPrefs();
      await prefs.setDefaultBlock(blockId: 'LIL-D', blockName: 'Lilly Block D');
      final now = tz.TZDateTime.now(tz.local);
      final date = DateTime(now.year, now.month, now.day + 3);
      final native = _LocalReminders([
        request(
          123,
          NotificationIds.payload(kind: NotificationIds.kindGeneral),
        ),
        request(456, '{"route":"community"}'),
      ]);
      await WaterSupplyNotificationScheduler(
        repository: _Calendar({
          date: {'LIL-D'},
          DateTime(date.year, date.month, date.day + 1): {'LIL-A'},
        }),
        prefs: prefs,
        notifications: native,
      ).refresh();
      expect(native.scheduled, hasLength(2));
      final before = native.scheduled.first;
      final same = native.scheduled.last;
      expect(
        before.when,
        tz.TZDateTime(tz.local, date.year, date.month, date.day - 1, 20),
      );
      expect(
        same.when,
        tz.TZDateTime(tz.local, date.year, date.month, date.day, 7),
      );
      expect(NotificationIds.parsePayload(before.payload)?['blockId'], 'LIL-D');
      expect(NotificationIds.parsePayload(same.payload)?['blockId'], 'LIL-D');
      expect(native.cancelled, [123]);
    },
  );

  test('custom times and block text survive a settings outage', () async {
    final prefs = WaterNotificationPrefs();
    await prefs.setDefaultBlock(blockId: 'LIL-D', blockName: 'Lilly Block D');
    final now = tz.TZDateTime.now(tz.local);
    final date = DateTime(now.year, now.month, now.day + 3);
    final days = {
      date: {'LIL-D'},
    };
    final online = _LocalReminders([]);
    final offline = _LocalReminders([]);
    const settings = WaterReminderSettings(
      dayBeforeMinutes: 19 * 60 + 45,
      dayBeforeMessage: 'Check water tomorrow: {block}',
      supplyDayMinutes: 8 * 60 + 15,
      supplyDayMessage: 'Water today: {block}',
    );
    await WaterSupplyNotificationScheduler(
      repository: _Calendar(days, settings: settings),
      prefs: prefs,
      notifications: online,
    ).refresh();
    await WaterSupplyNotificationScheduler(
      repository: _Calendar(days, settingsOffline: true),
      prefs: prefs,
      notifications: offline,
    ).refresh();
    expect(online.scheduled.map((entry) => entry.body), [
      'Check water tomorrow: Lilly Block D',
      'Water today: Lilly Block D',
    ]);
    expect(online.scheduled.first.when.hour, 19);
    expect(online.scheduled.first.when.minute, 45);
    expect(online.scheduled.last.when.hour, 8);
    expect(online.scheduled.last.when.minute, 15);
    expect(offline.scheduled, online.scheduled);
  });

  test(
    'default with no published dates does not fall back to generic alarms',
    () async {
      final prefs = WaterNotificationPrefs();
      await prefs.setDefaultBlock(blockId: 'LIL-D', blockName: 'Lilly Block D');
      final native = _LocalReminders([]);
      await WaterSupplyNotificationScheduler(
        repository: _Calendar({}),
        prefs: prefs,
        notifications: native,
      ).refresh();
      expect(native.scheduled, isEmpty);
    },
  );

  test(
    'an outage retains the chosen block queue but cancels superseded alarms',
    () async {
      final prefs = WaterNotificationPrefs();
      await prefs.setDefaultBlock(blockId: 'LIL-D', blockName: 'Lilly Block D');
      final native = _LocalReminders([
        request(
          123,
          NotificationIds.payload(
            kind: NotificationIds.kindDayBefore,
            blockId: 'LIL-D',
          ),
        ),
        request(
          456,
          NotificationIds.payload(
            kind: NotificationIds.kindDayBefore,
            blockId: 'LIL-A',
          ),
        ),
      ]);
      await WaterSupplyNotificationScheduler(
        repository: _Calendar({}, offline: true),
        prefs: prefs,
        notifications: native,
      ).refresh();
      expect(native.scheduled, isEmpty);
      expect(native.cancelled, [456]);
    },
  );
}
