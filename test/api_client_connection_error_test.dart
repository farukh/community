import 'package:community/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'transport failures never expose local setup details to residents',
    () async {
      final client = ApiClient(
        client: MockClient(
          (_) async => throw http.ClientException('port 5162'),
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        client.get('/api/water-supply/societies'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            'Unable to reach the server. Check your connection.',
          ),
        ),
      );
    },
  );
}
