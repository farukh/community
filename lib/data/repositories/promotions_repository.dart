import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';
import '../../features/promotions/campaign_features.dart';

const promotionBusinessCategory = 'BusinessContacts';

bool isPromotionTrial(Map<String, dynamic> row) => row['trialEndsAtUtc'] != null;

DateTime? promotionTrialExpiry(Map<String, dynamic> row) {
  final value = row['trialEndsAtUtc'];
  if (value is! String) return null;
  final parsed = DateTime.tryParse(value);
  return parsed != null && parsed.isUtc ? parsed : null;
}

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
      homeSponsors.isNotEmpty ? homeSponsors : [?home];
  Set<int> get featured => {...featuredContactIds, ?featuredContactId};

  final Map<String, dynamic>? home;
  final int? featuredContactId;
}

/// A successful Home response (possibly empty). A missing expiry means the
/// server did not authorize storing or using this placement offline.
class HomeSponsorSnapshot {
  const HomeSponsorSnapshot(this.sponsors, this.expiresAt, {this.deals = const []});

  final List<Map<String, dynamic>> sponsors;
  final DateTime? expiresAt;
  // Deals are live-only, never written to Home's offline cache.
  final List<Map<String, dynamic>> deals;

  bool freshAt(DateTime now) => expiresAt != null && expiresAt!.isAfter(now);
  HomeSponsorSnapshot get paidOnly => HomeSponsorSnapshot(
    sponsors.where((row) => !isPromotionTrial(row)).toList(), expiresAt);
  HomeSponsorSnapshot get withoutTrial => HomeSponsorSnapshot(
    sponsors.where((row) => !isPromotionTrial(row)).toList(), expiresAt, deals: deals);
}

class PromotionsRepository {
  PromotionsRepository({ApiClient? api, DateTime Function()? now})
    : _api = api ?? ApiClient(),
      now = now ?? DateTime.now;

  final DateTime Function() now;
  String get _homeCacheKey => 'activeHomeSponsors:v1:${ApiClient.baseUrl}';
  final ApiClient _api;
  static const _admin = '/api/admin/promotions';

  Future<PromotionPlacement> active() async {
    try {
      final data = await _activeData();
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

  Future<dynamic> _activeData({bool includeCreative = false}) async {
    try {
      return await _api.get(
        '/api/promotions/active-v11${includeCreative ? (campaignFeaturesEnabled ? '?includeCreative=true&includeTrial=true&includeDeals=true' : '?includeCreative=true') : ''}',
      );
    } on ApiException catch (error) {
      if (!error.isNotFound) rethrow;
      return await _api.get('/api/promotions/active');
    }
  }

  /// Keep a transport failure distinct from the server affirming no sponsor.
  Future<HomeSponsorSnapshot> fetchHomeSponsors() async {
    final data = await _activeData(includeCreative: true);
    if (data is! Map<String, dynamic> ||
        (!data.containsKey('homeSponsors') && !data.containsKey('home'))) {
      throw const FormatException('Invalid Home sponsor response');
    }

    final list = data.containsKey('homeSponsors')
        ? data['homeSponsors']
        : [?data['home']];
    final sponsors = _parseHomeSponsors(list).where((row) => !isPromotionTrial(row) ||
        (campaignFeaturesEnabled && row['bookingId'] == null &&
            promotionTrialExpiry(row)?.isAfter(now()) == true)).toList();
    final expiry = _parseExpiry(data['homeSponsorsExpiresAtUtc']);
    final today = now().toUtc().add(const Duration(hours: 5)).toIso8601String().substring(0,10);
    final deals = campaignFeaturesEnabled && data['localDeals'] is List
        ? _parseHomeSponsors(data['localDeals']).where((row) =>
            !isPromotionTrial(row) && row['bookingId'] == null &&
            row['campaignOffer'] is String && (row['campaignOffer'] as String).trim().isNotEmpty &&
            row['offerStartsOn'] is String && row['offerEndsOn'] is String &&
            (row['offerStartsOn'] as String).compareTo(today) <= 0 &&
            (row['offerEndsOn'] as String).compareTo(today) >= 0).toList()
        : <Map<String, dynamic>>[];
    return HomeSponsorSnapshot(sponsors, expiry, deals: deals);
  }

  Future<HomeSponsorSnapshot?> readCachedHomeSponsors() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_homeCacheKey);
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final snapshot = HomeSponsorSnapshot(
        _parseHomeSponsors(data['sponsors']),
        _parseExpiry(data['expiresAt']),
      ).paidOnly;
      return snapshot.freshAt(now()) && snapshot.sponsors.isNotEmpty
          ? snapshot
          : null;
    } catch (_) {
      // Optional caching must never block the Home screen.
      return null;
    }
  }

  Future<void> saveHomeSponsors(HomeSponsorSnapshot snapshot) async {
    snapshot = snapshot.paidOnly; // Never persist a public trial or replay it offline.
    try {
      final prefs = await SharedPreferences.getInstance();
      if (snapshot.sponsors.isEmpty || !snapshot.freshAt(now())) {
        await prefs.remove(_homeCacheKey);
      } else {
        await prefs.setString(
          _homeCacheKey,
          jsonEncode({
            'sponsors': snapshot.sponsors,
            'expiresAt': snapshot.expiresAt!.toUtc().toIso8601String(),
          }),
        );
      }
    } catch (_) {
      // The app still has the live response when local storage is unavailable.
    }
  }

  static DateTime? _parseExpiry(dynamic value) {
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    return parsed != null && parsed.isUtc ? parsed : null;
  }

  static List<Map<String, dynamic>> _parseHomeSponsors(dynamic value) {
    if (value is! List) {
      throw const FormatException('Invalid Home sponsors');
    }
    const optionalText = [
      'description',
      'categoryName',
      'phoneNumber',
      'secondaryNumber',
      'whatsAppNumber',
    ];
    return value
        .map((entry) {
          if (entry is! Map<String, dynamic> ||
              entry['name'] is! String ||
              (entry['name'] as String).trim().isEmpty ||
              optionalText.any(
                (key) => entry[key] != null && entry[key] is! String,
              )) {
            throw const FormatException('Invalid Home sponsor');
          }
          return entry;
        })
        .toList(growable: false);
  }

  Future<void> reportHomeSponsorEvent(int id, String kind) async {
    try {
      await _api.post('/api/promotions/$id/home-events', body: {'kind': kind});
    } catch (_) {
      // Optional online analytics: never delay resident actions or replay offline.
    }
  }

  Future<Map<String, dynamic>> homeStats(
    int id, String from, String through,
  ) async => (await _api.get(
    '$_admin/$id/home-stats?from=$from&through=$through',
    auth: true,
  ) as Map<String, dynamic>);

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

  Future<Map<String, dynamic>> homeCreative(int id) async =>
      (await _api.get('$_admin/$id/home-creative', auth: true)
          as Map<String, dynamic>);

  Future<void> setHomeCreative(int id, Map<String, dynamic> fields) async {
    await _api.put('$_admin/$id/home-creative', auth: true, body: fields);
  }

  Future<Map<String, dynamic>> dealCreative(int id) async =>
      (await _api.get('$_admin/$id/deal-creative', auth: true) as Map<String, dynamic>);

  Future<void> setDealCreative(int id, Map<String, dynamic> fields) async {
    await _api.put('$_admin/$id/deal-creative', auth: true, body: fields);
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

  static const _drafts = '/api/admin/promotion-drafts';
  static const _trials = '/api/admin/promotion-trials';

  Future<Map<String, dynamic>> trialStatus() async =>
      await _api.get(_trials, auth: true) as Map<String, dynamic>;

  Future<void> startTrial(String draftId, int minutes) async {
    await _api.post('$_trials/$draftId/start', auth: true, body: {'minutes': minutes});
  }

  Future<void> stopTrial(String draftId) async {
    await _api.post('$_trials/$draftId/stop', auth: true);
  }

  Future<List<Map<String, dynamic>>> drafts() async =>
      (await _api.get(_drafts, auth: true) as List).cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>> draft(String id) async =>
      await _api.get('$_drafts/$id', auth: true) as Map<String, dynamic>;

  Future<void> saveDraft(String? id, Map<String, dynamic> fields) async {
    if (id == null) {
      await _api.post(_drafts, auth: true, body: fields);
    } else {
      await _api.put('$_drafts/$id', auth: true, body: fields);
    }
  }

  Future<Map<String, dynamic>> shareDraft(String id) async =>
      await _api.post('$_drafts/$id/share', auth: true) as Map<String, dynamic>;

  Future<void> revokeDraft(String id) async =>
      _api.post('$_drafts/$id/revoke', auth: true);

  Future<void> discardDraft(String id) async =>
      _api.delete('$_drafts/$id', auth: true);

  Future<Map<String, dynamic>> readPrivatePreview(String token) async =>
      await _api.post('/api/promotions/private-preview', body: {'token': token})
          as Map<String, dynamic>;

  void dispose() => _api.dispose();
}
