import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';

class SavedDirectoryList<T> {
  const SavedDirectoryList(this.entries, this.savedAt);
  final List<T> entries;
  final DateTime savedAt;
}

/// Stores only the public resident directory, separately by API host and list.
/// A successful empty list replaces prior contents; a failed fetch never writes.
class PublicDirectoryCache {
  PublicDirectoryCache({String? host}) : _host = host ?? ApiClient.baseUrl;

  final String _host;

  String _key(String list) => 'public-directory:v1:$_host:$list';

  Future<SavedDirectoryList<T>?> read<T>(
    String list,
    T Function(Map<String, dynamic>) decode,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(list));
      if (raw == null) return null;
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      return SavedDirectoryList(
        (saved['entries'] as List)
            .map((item) => decode(item as Map<String, dynamic>))
            .toList(growable: false),
        DateTime.parse(saved['savedAt'] as String).toLocal(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(
    String list,
    DateTime savedAt,
    Iterable<Map<String, dynamic>> entries,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(list),
        jsonEncode({
          'entries': entries.toList(growable: false),
          'savedAt': savedAt.toUtc().toIso8601String(),
        }),
      );
    } catch (_) {
      // Storage is optional; live data remains usable even if this fails.
    }
  }
}
