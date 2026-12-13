import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_storage/mebabl_storage.dart';

void main() {
  test('resolves a relative, ticket-bearing delivery URL', () {
    final link = MebablMediaDeliveryLink.fromJson(
      {
        'url': '/api/sdk/media/asset/content?ticket=secret',
        'expiresAtUtc': '2026-12-08T10:05:00Z',
        'deliveryMode': 'api',
        'cacheControl': 'private, no-store',
      },
      resolveUrl: (value) =>
          Uri.parse('https://api.example.test').resolve(value),
    );

    expect(link.url.host, 'api.example.test');
    expect(link.url.queryParameters['ticket'], 'secret');
    expect(link.deliveryMode, 'api');
    expect(link.cacheControl, 'private, no-store');
  });
}
