import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_core/mebabl_core.dart';

class _RecordingAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      '{"ok":true}',
      200,
      headers: const {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _RecordingAdapter adapter;
  late MebablHttpClient client;

  setUp(() {
    adapter = _RecordingAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    client = MebablHttpClient(
      config: const MebablConfig(
        applicationId: 'app-id',
        platformId: 'platform-id',
        platform: 'android',
        apiKey: 'public-key',
        baseUrl: 'https://api.example.com/v1',
      ),
      dio: dio,
    );
  });

  tearDown(() => client.close(force: true));

  test('adds correlation ID but does not send untrusted scope headers', () async {
    await client.get(
      '/health',
      headers: const {
        'X-Application-Id': 'spoofed-app',
        'X-Platform-Id': 'spoofed-platform',
        'Authorization': 'Bearer caller-supplied-token',
      },
    );

    expect(adapter.lastRequest!.headers.containsKey('X-Application-Id'), isFalse);
    expect(adapter.lastRequest!.headers.containsKey('X-Platform-Id'), isFalse);
    expect(adapter.lastRequest!.headers.containsKey('Authorization'), isFalse);
    expect(
      adapter.lastRequest!.headers[MebablHttpClient.requestIdHeader],
      matches(RegExp(r'^[0-9a-f]{32}$')),
    );
    expect(
      adapter.lastRequest!.extra[MebablHttpClient.apiRequestExtraKey],
      isTrue,
    );
  });

  test('strips application context and bearer headers from external URLs',
      () async {
    await client.postUrl(
      'https://storage.example.net/upload/object',
      data: 'payload',
      headers: const {
        'authorization': 'Bearer must-not-leak',
        'x-application-id': 'other-app',
        'x-platform-id': 'other-platform',
        'x-request-id': 'caller-request-id',
      },
    );

    expect(adapter.lastRequest!.headers.containsKey('Authorization'), isFalse);
    expect(
      adapter.lastRequest!.headers.containsKey('X-Application-Id'),
      isFalse,
    );
    expect(
      adapter.lastRequest!.headers.containsKey('X-Platform-Id'),
      isFalse,
    );
    expect(
      adapter.lastRequest!.headers.keys.any(
        (key) => key.toLowerCase() == 'x-request-id',
      ),
      isFalse,
    );
    expect(
      adapter.lastRequest!.extra[MebablHttpClient.apiRequestExtraKey],
      isFalse,
    );
  });

  test('resolves backend-relative media URLs and preserves signed URLs', () {
    expect(
      client.resolveUrl('/api/sdk/media/assets/asset-id').toString(),
      'https://api.example.com/api/sdk/media/assets/asset-id',
    );
    expect(
      client.resolveUrl('media/assets/asset-id').toString(),
      'https://api.example.com/v1/media/assets/asset-id',
    );

    const signedUrl = 'https://cdn.example.net/object?signature=abc';
    expect(client.resolveUrl(signedUrl).toString(), signedUrl);
  });

  test('rejects unsafe URL schemes and network-path references', () {
    expect(
      () => client.resolveUrl('javascript:alert(1)'),
      throwsFormatException,
    );
    expect(
      () => client.resolveUrl('//cdn.example.net/object'),
      throwsFormatException,
    );
  });

  test('attaches the user token only when user auth mode is selected', () async {
    client.addInterceptor(
      MebablAuthInterceptor(
        getValidAccessToken: () async => 'valid-user-token',
      ),
    );

    await client.get('/api/sdk/auth/me', authMode: MebablAuthMode.user);

    expect(
      adapter.lastRequest!.headers['Authorization'],
      'Bearer valid-user-token',
    );
  });

  test('does not ask the user auth provider for an external URL', () async {
    var providerCalled = false;
    client.addInterceptor(
      MebablAuthInterceptor(
        getValidAccessToken: () async {
          providerCalled = true;
          return 'user-token';
        },
      ),
    );

    await client.get(
      'https://storage.example.net/object',
      authMode: MebablAuthMode.user,
    );

    expect(providerCalled, isFalse);
    expect(adapter.lastRequest!.headers.containsKey('Authorization'), isFalse);
  });
}
