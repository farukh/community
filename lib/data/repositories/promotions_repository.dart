import '../../core/network/api_client.dart';

const promotionBusinessCategory = 'BusinessContacts';

class PromotionPlacement {
  const PromotionPlacement({this.home, this.featuredContactId});

  final Map<String, dynamic>? home;
  final int? featuredContactId;
}

class PromotionsRepository {
  PromotionsRepository({ApiClient? api}) : _api = api ?? ApiClient();
  final ApiClient _api;
  static const _admin = '/api/admin/promotions';

  Future<PromotionPlacement> active() async {
    try {
      final data = await _api.get('/api/promotions/active');
      if (data is! Map<String, dynamic>) return const PromotionPlacement();
      final home = data['home'];
      final featured = data['featuredContactId'];
      return PromotionPlacement(
        home: home is Map<String, dynamic> ? home : null,
        featuredContactId: featured is int ? featured : null,
      );
    } on ApiException {
      // Older APIs and transient errors must not block resident information.
      return const PromotionPlacement();
    }
  }

  Future<List<Map<String, dynamic>>> bookings() async =>
      (await _api.get(_admin, auth: true) as List).cast<Map<String, dynamic>>();

  Future<void> create(Map<String, Object> fields) async {
    await _api.post(_admin, auth: true, body: fields);
  }

  Future<void> recordPayment(int id, Map<String, Object> fields) async {
    await _api.post('$_admin/$id/payments', auth: true, body: fields);
  }

  Future<void> setPaused(int id, bool paused) async {
    await _api.put('$_admin/$id/pause', auth: true, body: {'paused': paused});
  }

  Future<void> cancel(int id) async {
    await _api.post('$_admin/$id/cancel', auth: true);
  }

  void dispose() => _api.dispose();
}
