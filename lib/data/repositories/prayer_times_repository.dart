import '../../core/network/api_client.dart';
import '../models/prayer_time_model.dart';
import 'public_directory_cache.dart';

class PrayerTimesRepository {
  PrayerTimesRepository({ApiClient? client, PublicDirectoryCache? cache})
      : _api = client ?? ApiClient(),
        _cache = cache ?? PublicDirectoryCache();

  final ApiClient _api;
  final PublicDirectoryCache _cache;
  // This API publishes one recurring community mosque timetable, not dates.
  // Cache raw settings, never a computed Friday/weekday snapshot.
  static const _cacheKey = 'community-mosque-prayer-times:v1';

  Future<SavedDirectoryList<PrayerTimeSetting>?> readSavedSettings() async {
    final saved = await _cache.read(_cacheKey, PrayerTimeSetting.fromJson);
    if (saved == null || !_validSettings(saved.entries)) return null;
    return saved;
  }

  Future<SavedDirectoryList<PrayerTimeSetting>?> refreshSettings() async {
    final settings = await fetchSettings();
    final syncedAt = DateTime.now();
    if (settings.isEmpty) {
      // A successful empty response supersedes any archived timetable.
      await _cache.save(_cacheKey, syncedAt, const []);
      return null;
    }
    if (!_validSettings(settings)) {
      throw const ApiException('The prayer timetable is incomplete.');
    }
    await _cache.save(_cacheKey, syncedAt, settings.map((s) => {
      'id': s.id, 'name': s.name, 'time': s.time, 'sortOrder': s.sortOrder,
    }));
    return SavedDirectoryList(settings, syncedAt);
  }

  static bool _validSettings(List<PrayerTimeSetting> settings) {
    final byName = {for (final s in settings) s.name: s.time};
    if (settings.length != 6 || byName.length != 6) return false;
    for (final name in [..._dailyTypes.keys, 'Jummah']) {
      final time = byName[name];
      if (time == null ||
          !RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(time)) {
        return false;
      }
    }
    int minutes(String name) => apiTimeToMinutes(byName[name]!);
    for (final midday in ['Dhuhr', 'Jummah']) {
      final times = ['Fajr', midday, 'Asr', 'Maghrib', 'Isha']
          .map(minutes).toList();
      for (var i = 1; i < times.length; i++) {
        if (times[i] <= times[i-1]) return false;
      }
    }
    return true;
  }

  static const Map<String, String> _arabicNames = {
    'Fajr': 'الفجر',
    'Dhuhr': 'الظهر',
    'Asr': 'العصر',
    'Maghrib': 'المغرب',
    'Isha': 'العشاء',
    'Jummah': 'الجمعة',
  };

  static const Map<String, PrayerType> _dailyTypes = {
    'Fajr': PrayerType.fajr,
    'Dhuhr': PrayerType.dhuhr,
    'Asr': PrayerType.asr,
    'Maghrib': PrayerType.maghrib,
    'Isha': PrayerType.isha,
  };

  Future<List<PrayerTimeSetting>> fetchSettings() async {
    final decoded = await _api.get('/api/prayer-times');
    if (decoded is! List) {
      throw const ApiException('The API returned invalid prayer times.');
    }
    return decoded
        .map((e) => PrayerTimeSetting.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  Future<List<PrayerTimeSetting>> saveSettings(
      List<PrayerTimeSetting> settings) async {
    final decoded = await _api.put(
      '/api/admin/prayer-times',
      auth: true,
      body: {
        'prayers': [
          for (final s in settings) {'id': s.id, 'time': s.time},
        ],
      },
    );
    return (decoded as List)
        .map((e) => PrayerTimeSetting.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<PrayerDaySnapshot> loadSchedule({DateTime? now}) async {
    final clock = now ?? PrayerDaySnapshot.pakistanNow();
    return buildSnapshot(await fetchSettings(), clock);
  }

  /// Builds today's five daily prayers. On Fridays the Dhuhr row shows Jummah.
  static PrayerDaySnapshot buildSnapshot(
      List<PrayerTimeSetting> settings, DateTime now) {
    final byName = {for (final s in settings) s.name: s};
    final isFriday = now.weekday == DateTime.friday;

    final prayers = <PrayerTime>[];
    for (final entry in _dailyTypes.entries) {
      var setting = byName[entry.key];
      if (entry.value == PrayerType.dhuhr && isFriday && byName['Jummah'] != null) {
        setting = byName['Jummah'];
      }
      if (setting == null) {
        throw ApiException('${entry.key} time is missing.');
      }
      final minutes = apiTimeToMinutes(setting.time);
      prayers.add(PrayerTime(
        type: entry.value,
        name: setting.name,
        arabicName: _arabicNames[setting.name] ?? '',
        startTime: now.isUtc
            ? DateTime.utc(now.year, now.month, now.day, minutes ~/ 60, minutes % 60)
            : DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60),
      ));
    }

    return PrayerDaySnapshot.compute(prayers: prayers, now: now);
  }
}
