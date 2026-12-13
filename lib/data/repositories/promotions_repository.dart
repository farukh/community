import '../../core/network/api_client.dart';

const promotionBusinessCategory = 'BusinessContacts';

class PromotionPlacement {
  const PromotionPlacement({
    this.home,
    this.featuredContactId,
    this.homeSponsors = const [],
    this.featuredContactIds = const [],
  });
  final List<Map<String, dynamic>> homeSponsors;
  final List<int> featuredContactIds;
  List<Map<String, dynamic>> get sponsors =>
      homeSponsors.isNotEmpty ? homeSponsors : [if (home != null) home!];
  Set<int> get featured => {
    ...featuredContactIds,
    if (featuredContactId != null) featuredContactId!,
  };

  final Map<String, dynamic>? home;
  final int? featuredContactId;
}

class PromotionsRepository {
  PromotionsRepository({ApiClient? api}) : _api = api ?? ApiClient();
  final ApiClient _api;
  static const _admin = '/api/admin/promotions';

  Future<PromotionPlacement> active() async {
    try {
      dynamic data;
      try {
        data = await _api.get('/api/promotions/active-v11');
      } on ApiException catch (error) {
        if (!error.isNotFound) rethrow;
        data = await _api.get('/api/promotions/active');
      }
      if (data is! Map<String, dynamic>) return const PromotionPlacement();
      final home = data['home'];
      final featured = data['featuredContactId'];
      return PromotionPlacement(
        home: home is Map<String, dynamic> ? home : null,
        homeSponsors: (data['homeSponsors'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList(),
        featuredContactIds: (data['featuredContactIds'] as List? ?? const [])
            .whereType<int>()
            .toList(),
        featuredContactId: featured is int ? featured : null,
      );
    } on ApiException {
      // Older APIs and transient errors must not block resident information.
      return const PromotionPlacement();
    }
  }

  Future<List<Map<String, dynamic>>> bookings() async =>
      (await _api.get(_admin, auth: true) as List).cast<Map<String, dynamic>>();

  Future<List<Map<String, dynamic>>> categories() async =>
      (await _api.get('$_admin/categories', auth: true) as List)
          .cast<Map<String, dynamic>>();

  Future<void> setCategory(String code, bool allowed) async {
    await _api.put(
      '$_admin/categories/${Uri.encodeComponent(code)}',
      auth: true,
      body: {'allowed': allowed},
    );
  }

  Future<void> create(Map<String, Object> fields) async {
    await _api.post(_admin, auth: true, body: fields);
  }

  Future<void> edit(int id, Map<String, Object> fields) async {
    await _api.put('$_admin/$id', auth: true, body: fields);
  }

  Future<void> recordPayment(int id, Map<String, Object> fields) async {
    await _api.post('$_admin/$id/payments', auth: true, body: fields);
  }

  Future<void> setPaused(int id, bool paused) async {
    await _api.put('$_admin/$id/pause', auth: true, body: {'paused': paused});
  }

  Future<void> cancel(int id, {required bool paymentAcknowledged}) async {
    await _api.post(
      '$_admin/$id/cancel?paymentAcknowledged=$paymentAcknowledged',
      auth: true,
    );
  }

  void dispose() => _api.dispose();
}
