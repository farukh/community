import '../../core/network/api_client.dart';

const officialNoticeCategories = [
  'Maintenance', 'Safety', 'Utilities', 'Community Events', 'General',
];

class OfficialNotice {
  OfficialNotice.fromJson(Map<String, dynamic> json)
      : id = json['id'] as String,
        title = json['title'] as String,
        category = json['category'] as String,
        source = json['source'] as String,
        body = json['body'] as String,
        publishedAt = DateTime.tryParse(json['publishedAt'] as String? ?? ''),
        expiresAt = DateTime.tryParse(json['expiresAt'] as String? ?? '');

  final String id, title, category, source, body;
  final DateTime? publishedAt, expiresAt;

  String get publishedDate {
    final date = publishedAt?.toUtc().add(const Duration(hours: 5));
    return date == null ? '' : '${date.toIso8601String().split('T').first} PKT';
  }

  bool get expired => expiresAt?.isAfter(DateTime.now()) == false;
}

class OfficialUpdatesRepository {
  OfficialUpdatesRepository({ApiClient? api}) : _api = api ?? ApiClient();
  final ApiClient _api;
  static const _path = '/api/official-updates';

  Future<List<OfficialNotice>> fetch({bool admin = false}) async =>
      (await _api.get(admin ? '$_path/admin' : _path, auth: admin) as List)
          .cast<Map<String, dynamic>>().map(OfficialNotice.fromJson).toList();

  Future<void> save(String? id, Map<String, dynamic> input) async {
    if (id == null) {
      await _api.post('$_path/admin', auth: true, body: input);
    } else {
      await _api.put('$_path/admin/$id', auth: true, body: input);
    }
  }

  void dispose() => _api.dispose();
}
