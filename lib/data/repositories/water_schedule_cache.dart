import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';
import '../models/water_supply_model.dart';

class SavedWaterSchedule {
  const SavedWaterSchedule(this.month, this.updatedAt);

  final WaterSupplyMonth month;
  final DateTime updatedAt;
}

/// Stores public resident calendars only, never draft data. Both the API host
/// and the exact society/month are part of the key to isolate environments.
class WaterScheduleCache {
  WaterScheduleCache({String? host}) : _host = host ?? ApiClient.baseUrl;

  final String _host;

  String _key(String societyId, int year, int month) =>
      'water_calendar_v1_${Uri.encodeComponent(_host)}_'
      '${Uri.encodeComponent(societyId)}_${year}_$month';

  Future<SavedWaterSchedule?> read(
    String societyId,
    int year,
    int month,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(societyId, year, month));
      if (raw == null) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final schedule = WaterSupplyMonth.fromJson(
        decoded['calendar'] as Map<String, dynamic>,
      );
      if (!schedule.isPublished ||
          schedule.societyId != societyId ||
          schedule.year != year ||
          schedule.month != month) {
        return null;
      }
      return SavedWaterSchedule(
        schedule,
        DateTime.parse(decoded['updatedAt'] as String),
      );
    } catch (_) {
      return null; // The network path still works if storage is unavailable.
    }
  }

  Future<void> save(SavedWaterSchedule snapshot) async {
    final month = snapshot.month;
    if (!month.isPublished) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(month.societyId, month.year, month.month),
        jsonEncode({
          'updatedAt': snapshot.updatedAt.toUtc().toIso8601String(),
          'calendar': {
            ...month.toSaveRequestJson(),
            'societyName': month.societyName,
            'isPublished': true,
            'blocks': [
              for (final block in month.blocks)
                {
                  'id': block.id,
                  'name': block.name,
                  'societyId': block.societyId,
                  'letter': block.letter,
                },
            ],
          },
        }),
      );
    } catch (_) {
      // A storage failure must not prevent the live schedule from loading.
    }
  }

  Future<void> clear(String societyId, int year, int month) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(societyId, year, month));
    } catch (_) {
      // The authoritative response still takes effect for this view.
    }
  }
}
