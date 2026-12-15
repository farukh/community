import '../../core/network/api_client.dart';
import '../models/water_reminder_settings.dart';
import '../models/water_supply_model.dart';

class WaterSupplyRepository {
  WaterSupplyRepository({ApiClient? client}) : _api = client ?? ApiClient();

  final ApiClient _api;

  /// Built-in societies when the host has not deployed `/societies` yet.
  static const List<WaterSupplySociety> fallbackSocieties = [
    WaterSupplySociety(id: 'oleander', name: 'Oleander'),
    WaterSupplySociety(id: 'lilly', name: 'Lilly'),
  ];

  Future<List<WaterSupplySociety>> fetchSocieties() async {
    try {
      final decoded = await _api.get('/api/water-supply/societies');
      if (decoded is! List) {
        throw const ApiException('The API returned invalid water societies.');
      }
      final items = decoded
          .map((e) =>
              WaterSupplySociety.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (items.isEmpty) return fallbackSocieties;
      return items;
    } on ApiException catch (e) {
      // Production Somee host may not have the societies migration yet.
      if (e.isNotFound) return fallbackSocieties;
      rethrow;
    }
  }

  Future<List<WaterBlock>> fetchBlocks({String? societyId}) async {
    final query = societyId == null || societyId.isEmpty
        ? ''
        : '?societyId=${Uri.encodeQueryComponent(societyId)}';
    try {
      final decoded = await _api.get('/api/water-supply/blocks$query');
      if (decoded is! List) {
        throw const ApiException('The API returned invalid water blocks.');
      }
      var blocks = decoded
          .map((e) => WaterBlock.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      // Legacy hosts return A–E with no societyId; treat them as Lilly.
      blocks = blocks.map(_normalizeLegacyBlock).toList();

      if (societyId != null && societyId.isNotEmpty) {
        final sid = societyId.toLowerCase();
        final scoped = blocks
            .where((b) =>
                b.societyId.isEmpty || b.societyId.toLowerCase() == sid)
            .toList();
        final societyAware = scoped
            .where((b) => b.societyId.toLowerCase() == sid)
            .toList();
        // Always expose A–E (including D) for the selected society.
        if (societyAware.isNotEmpty) {
          return WaterBlock.ensureComplete(sid, societyAware);
        }
        // Legacy unscoped blocks belong to Lilly; Oleander uses its own IDs.
        if (sid == 'lilly') {
          return WaterBlock.ensureComplete(sid, scoped);
        }
        return WaterBlock.canonicalForSociety(sid);
      }

      return blocks;
    } on ApiException catch (e) {
      if (e.isNotFound && societyId != null && societyId.isNotEmpty) {
        return WaterBlock.canonicalForSociety(societyId);
      }
      rethrow;
    }
  }

  Future<WaterReminderSettings> fetchReminderSettings() async {
    final decoded = await _api.get('/api/water-supply/reminder-settings');
    return WaterReminderSettings.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  Future<void> saveReminderSettings(WaterReminderSettings settings) async {
    await _api.put(
      '/api/admin/water-supply/reminder-settings',
      auth: true,
      body: settings.toJson(),
    );
  }

  /// Published month for residents, or null when nothing is published yet.
  Future<WaterSupplyMonth?> fetchPublishedMonth(
    String societyId,
    int year,
    int month,
  ) async {
    try {
      final decoded = await _api.get(
        '/api/water-supply/month?societyId=${Uri.encodeQueryComponent(societyId)}'
        '&year=$year&month=$month',
      );
      return _monthFromJson(decoded, societyId);
    } on ApiException catch (e) {
      if (e.isNotFound) return null;
      rethrow;
    }
  }

  /// Admin view including drafts, or null when the month has no schedule yet.
  Future<WaterSupplyMonth?> fetchAdminMonth(
    String societyId,
    int year,
    int month,
  ) async {
    try {
      final decoded = await _api.get(
        '/api/admin/water-supply?societyId=${Uri.encodeQueryComponent(societyId)}'
        '&year=$year&month=$month',
        auth: true,
      );
      return _monthFromJson(decoded, societyId);
    } on ApiException catch (e) {
      if (e is! SessionExpiredException && e.isNotFound) return null;
      rethrow;
    }
  }

  Future<void> saveDraft(WaterSupplyMonth month) => _api.put(
        '/api/admin/water-supply?societyId=${Uri.encodeQueryComponent(month.societyId)}'
        '&year=${month.year}&month=${month.month}',
        auth: true,
        body: month.toSaveRequestJson(),
      );

  Future<void> publish(String societyId, int year, int month) => _api.post(
        '/api/admin/water-supply/publish',
        auth: true,
        body: {'societyId': societyId, 'year': year, 'month': month},
      );

  Future<void> unpublish(String societyId, int year, int month) => _api.post(
        '/api/admin/water-supply/unpublish',
        auth: true,
        body: {'societyId': societyId, 'year': year, 'month': month},
      );

  WaterSupplyMonth _monthFromJson(dynamic decoded, String societyId) {
    final month = WaterSupplyMonth.fromJson(
      Map<String, dynamic>.from(decoded as Map),
    );
    final sid =
        month.societyId.isNotEmpty ? month.societyId : societyId;
    final normalizedBlocks = WaterBlock.ensureComplete(
      sid,
      month.blocks.map(_normalizeLegacyBlock),
    );
    final remappedDays = <DateTime, Set<String>>{};
    for (final entry in month.activeBlocks.entries) {
      remappedDays[entry.key] = {
        for (final id in entry.value)
          WaterSupplyMonth.compositeBlockId(sid, id),
      };
    }
    return WaterSupplyMonth(
      societyId: sid,
      societyName: month.societyName,
      year: month.year,
      month: month.month,
      isPublished: month.isPublished,
      blocks: normalizedBlocks,
      activeBlocks: remappedDays,
    );
  }

  static WaterBlock _normalizeLegacyBlock(WaterBlock block) {
    final migratedId = migrateLegacyBlockId(block.id) ?? block.id;
    final society = block.societyId.isNotEmpty
        ? block.societyId
        : (societyIdFromBlockId(migratedId) ?? '');
    final letter = block.letter.isNotEmpty
        ? block.letter
        : (migratedId.contains('-')
            ? migratedId.split('-').last
            : migratedId);
    return WaterBlock(
      id: migratedId,
      name: block.name,
      societyId: society,
      letter: letter,
    );
  }
}
