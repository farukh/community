import 'dart:convert';

import 'package:community/core/network/api_client.dart';
import 'package:community/data/repositories/community_services_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'resident settings use the public route and preserve ordered contacts',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/community-services');
        expect(request.headers['Authorization'], isNull);
        return http.Response(
          jsonEncode([
            {
              'key': 'gym',
              'title': '',
              'status': 'hidden',
              'sortOrder': 0,
              'contacts': [],
            },
            {
              'key': 'local_rides',
              'title': 'Local ride options',
              'status': 'open',
              'sortOrder': 1,
              'featuredCategoryCode': 'custom-rides',
              'contacts': [
                {'id': 'first', 'name': 'First ride', 'phone': '051 0000000'},
                {
                  'id': 'second',
                  'name': 'Other ride',
                  'bookingUrl': 'https://example.com/book',
                },
              ],
            },
          ]),
          200,
        );
      });
      final repository = CommunityServicesRepository(
        api: ApiClient(client: client),
      );
      addTearDown(repository.dispose);
      final sections = await repository.fetchSections();
      expect(sections.first.isHidden, isTrue);
      expect(sections.last.featuredCategoryCode, 'custom-rides');
      expect(sections.last.contacts.map((x) => x.id), ['first', 'second']);
      expect(sections.last.contacts.first.secondPhone, isNull);
    },
  );
}
