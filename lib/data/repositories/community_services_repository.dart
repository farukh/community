import '../../core/network/api_client.dart';
import '../models/community_service_model.dart';

class CommunityServicesRepository {
  CommunityServicesRepository({ApiClient? api}) : _api = api ?? ApiClient();

  static const _path = '/api/community-services';
  final ApiClient _api;

  List<CommunityServiceSection> _sections(dynamic data) => (data as List)
      .cast<Map<String, dynamic>>()
      .map(CommunityServiceSection.fromJson)
      .toList(growable: false);

  Future<List<CommunityServiceSection>> fetchSections() async =>
      _sections(await _api.get(_path));

  void dispose() => _api.dispose();

  Future<
    ({
      List<CommunityServiceSection> sections,
      List<CommunityServiceContact> contacts,
      Map<String, String> promotionCategories,
    })
  >
  fetchAdmin() async {
    final data =
        await _api.get('$_path/admin', auth: true) as Map<String, dynamic>;
    return (
      sections: _sections(data['sections']),
      promotionCategories: {
        for (final item
            in (data['promotionCategories'] as List)
                .cast<Map<String, dynamic>>())
          item['code'] as String: item['name'] as String,
      },
      contacts: (data['contacts'] as List)
          .cast<Map<String, dynamic>>()
          .map(CommunityServiceContact.fromJson)
          .toList(growable: false),
    );
  }

  Future<void> saveSection(String key, Map<String, dynamic> input) async =>
      _api.put('$_path/admin/sections/$key', auth: true, body: input);

  Future<void> saveContact(String? id, Map<String, dynamic> input) async {
    if (id == null) {
      await _api.post('$_path/admin/contacts', auth: true, body: input);
    } else {
      await _api.put('$_path/admin/contacts/$id', auth: true, body: input);
    }
  }
}
