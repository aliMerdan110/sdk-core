import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_core/mebabl_core.dart';

class _ErrorAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      '{"success":false,"message":"Validation failed.","statusCode":400,'
      '"code":"VALIDATION_FAILED","detail":"Validation failed.",'
      '"requestId":"request-123",'
      '"validationErrors":{"email":["Email is invalid."],"password":["Required."]}}',
      400,
      headers: const {
        Headers.contentTypeHeader: ['application/json'],
        'X-Request-ID': ['request-123'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('normalizes server code, request ID and field validation errors', () async {
    final adapter = _ErrorAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final client = MebablHttpClient(
      config: const MebablConfig(
        applicationId: 'app-id',
        platformId: 'platform-id',
        platform: 'android',
        apiKey: 'public-key',
        baseUrl: 'https://api.example.com',
      ),
      dio: dio,
    );
    addTearDown(() => client.close(force: true));

    await expectLater(
      client.get('/api/sdk/sample'),
      throwsA(
        isA<MebablException>()
            .having((error) => error.statusCode, 'statusCode', 400)
            .having((error) => error.serverCode, 'serverCode', 'VALIDATION_FAILED')
            .having((error) => error.requestId, 'requestId', 'request-123')
            .having((error) => error.hasValidationErrors, 'hasValidationErrors', true)
            .having(
              (error) => error.validationErrors['email'],
              'email validation errors',
              ['Email is invalid.'],
            ),
      ),
    );
  });

  test('normalizes failures from isolated Dio transports', () {
    final client = MebablHttpClient(
      config: const MebablConfig(
        applicationId: 'app-id',
        platformId: 'platform-id',
        platform: 'android',
        apiKey: 'public-key',
        baseUrl: 'https://api.example.com',
      ),
    );
    addTearDown(() => client.close(force: true));

    final externalDioError = DioException(
      requestOptions: RequestOptions(path: 'https://cdn.example.com/media'),
      response: Response<dynamic>(
        requestOptions: RequestOptions(path: 'https://cdn.example.com/media'),
        statusCode: 403,
        data: {
          'message': 'Delivery denied.',
          'code': 'MEDIA_DELIVERY_DENIED',
          'requestId': 'cdn-request-456',
          'validationErrors': {'mediaId': ['Not accessible.']},
        },
      ),
      type: DioExceptionType.badResponse,
    );

    final exception = client.toMebablException(externalDioError);
    expect(exception.statusCode, 403);
    expect(exception.serverCode, 'MEDIA_DELIVERY_DENIED');
    expect(exception.requestId, 'cdn-request-456');
    expect(exception.validationErrors['mediaId'], ['Not accessible.']);
  });
  test('decodes JSON error payloads received as bytes from isolated clients', () {
    final client = MebablHttpClient(
      config: const MebablConfig(
        applicationId: 'app-id',
        platformId: 'platform-id',
        platform: 'android',
        apiKey: 'public-key',
        baseUrl: 'https://api.example.com',
      ),
    );
    addTearDown(() => client.close(force: true));

    final body = utf8.encode(
      '{"message":"Denied.","code":"MEDIA_DENIED",'
      '"requestId":"bytes-request-789",'
      '"validationErrors":{"mediaId":["Not found."]}}',
    );
    final request = RequestOptions(path: 'https://cdn.example.com/media');
    final error = DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 404,
        data: Uint8List.fromList(body),
      ),
      type: DioExceptionType.badResponse,
    );

    final exception = client.toMebablException(error);
    expect(exception.message, 'Denied.');
    expect(exception.serverCode, 'MEDIA_DENIED');
    expect(exception.requestId, 'bytes-request-789');
    expect(exception.validationErrors['mediaId'], ['Not found.']);
  });

}
