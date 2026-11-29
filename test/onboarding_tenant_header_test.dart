import 'dart:convert';
import 'dart:typed_data';

import 'package:apna_pos/core/network/interceptors/auth_interceptor.dart';
import 'package:apna_pos/core/security/secure_storage_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CaptureAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': {}}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await SecureStorageService().clearAll();
  });

  test('isValidRemoteBusinessId rejects local placeholders and accepts remote IDs', () {
    expect(SecureStorageService.isValidRemoteBusinessId(null), isFalse);
    expect(SecureStorageService.isValidRemoteBusinessId(''), isFalse);
    expect(SecureStorageService.isValidRemoteBusinessId('   '), isFalse);
    expect(SecureStorageService.isValidRemoteBusinessId('rest_001'), isFalse);
    expect(SecureStorageService.isValidRemoteBusinessId('rest_custom'), isFalse);
    expect(SecureStorageService.isValidRemoteBusinessId('BUS-123456'), isFalse);

    expect(SecureStorageService.isValidRemoteBusinessId('business-test'), isTrue);
    expect(
      SecureStorageService.isValidRemoteBusinessId('67f1a2b3c4d5e6f7a8b9c0d1'),
      isTrue,
    );
  });

  test('clearBusinessId and clearAll purge fallback SharedPreferences business IDs', () async {
    final storage = SecureStorageService();
    await storage.saveAccessToken('tok_123');
    await storage.saveBusinessId('67f1a2b3c4d5e6f7a8b9c0d1');

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('business_id', 'stale_biz_a');
    await prefs.setString('apna_pos_business_id', 'stale_biz_b');

    await storage.clearBusinessId();
    expect(await storage.getBusinessId(), isNull);
    expect(prefs.getString('business_id'), isNull);
    expect(prefs.getString('apna_pos_business_id'), isNull);
    // clearBusinessId keeps auth tokens intact
    expect(await storage.getAccessToken(), 'tok_123');

    await storage.saveBusinessId('67f1a2b3c4d5e6f7a8b9c0d2');
    await prefs.setString('business_id', 'stale_biz_c');
    await prefs.setString('apna_pos_business_id', 'stale_biz_d');
    await storage.clearAll();

    expect(await storage.getBusinessId(), isNull);
    expect(await storage.getAccessToken(), isNull);
    expect(prefs.getString('business_id'), isNull);
    expect(prefs.getString('apna_pos_business_id'), isNull);
  });

  test('saveBusinessId rejects BUS-* and rest_* placeholders and clears stale header', () async {
    final storage = SecureStorageService();
    await storage.saveAccessToken('new_user_token');
    await storage.saveBusinessId('67f1a2b3c4d5e6f7a8b9c0d1');

    // Attempt to save a local placeholder must clear rather than keep stale or save placeholder
    await storage.saveBusinessId('BUS-987654');
    expect(await storage.getBusinessId(), isNull);

    await storage.saveBusinessId('rest_001');
    expect(await storage.getBusinessId(), isNull);

    final dio = Dio(BaseOptions(baseUrl: 'http://example.test/api/v1'));
    final adapter = _CaptureAdapter();
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(AuthInterceptor(storage, dio));

    await dio.patch('/onboarding/profile', data: {'name': 'Owner'});
    expect(adapter.requests.single.headers['Authorization'], 'Bearer new_user_token');
    expect(adapter.requests.single.headers.containsKey('X-Business-ID'), isFalse);

    await storage.saveBusinessId('business-test');
    await dio.patch('/onboarding/profile', data: {'name': 'Owner'});
    expect(adapter.requests.last.headers['X-Business-ID'], 'business-test');
    dio.close(force: true);
  });
}
