import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/core/network/session_events.dart';
import 'package:sigap/core/network/token_manager.dart';
import 'package:sigap/core/storage/secure_kv_store.dart';

void main() {
  late InMemoryKeyValueStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = InMemoryKeyValueStore();
    TokenManager.overrideStoreForTesting(store);
    SessionEvents.instance.resetDebounce();
  });

  tearDown(() {
    TokenManager.overrideStoreForTesting(null);
  });

  group('TokenManager & Migrasi Secure Storage', () {
    test('memigrasi token lama dari SharedPreferences ke secure store', () async {
      SharedPreferences.setMockInitialValues({
        'sigap_access_token': 'legacy-access',
        'sigap_refresh_token': 'legacy-refresh',
        'sigap_user_data': '{"id":"u1","full_name":"Warga"}',
      });

      expect(await TokenManager.getAccessToken(), 'legacy-access');
      expect(await TokenManager.getRefreshToken(), 'legacy-refresh');
      expect((await TokenManager.getUserData())?['id'], 'u1');

      // Kunci lama di SharedPreferences telah dibersihkan setelah migrasi.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('sigap_access_token'), isNull);
      expect(prefs.getString('sigap_refresh_token'), isNull);
      expect(prefs.getString('sigap_user_data'), isNull);

      // Kini terbaca dari secure store.
      expect(await store.read('sigap_access_token'), 'legacy-access');
      expect(await TokenManager.isLoggedIn(), isTrue);
    });
  });

  group('ApiClient Auto-Refresh JWT', () {
    test(
      '401 memicu refresh token dengan rotasi lalu mengulang request 1 kali',
      () async {
        await TokenManager.saveTokens(access: 'old-acc', refresh: 'old-ref');

        var meAttempts = 0;
        var refreshCalls = 0;
        final mock = MockClient((request) async {
          if (request.url.path == '/api/auth/token/refresh/') {
            refreshCalls += 1;
            expect(jsonDecode(request.body), {'refresh': 'old-ref'});
            return http.Response(
              jsonEncode({
                'status': 'success',
                'data': {'access': 'new-acc', 'refresh': 'new-ref'},
              }),
              200,
            );
          }
          if (request.url.path == '/api/me/') {
            meAttempts += 1;
            if (meAttempts == 1) {
              expect(request.headers['Authorization'], 'Bearer old-acc');
              return http.Response(
                jsonEncode({'status': 'error', 'message': 'Expired'}),
                401,
              );
            }
            expect(request.headers['Authorization'], 'Bearer new-acc');
            return http.Response(
              jsonEncode({
                'status': 'success',
                'data': {'id': 'u1'},
              }),
              200,
            );
          }
          throw StateError('Unexpected path: ${request.url.path}');
        });

        final client = ApiClient.forTest(mock);
        final data = await client.get('/api/me/');

        expect(data, {'id': 'u1'});
        expect(refreshCalls, 1);
        expect(meAttempts, 2);
        expect(await TokenManager.getAccessToken(), 'new-acc');
        expect(await TokenManager.getRefreshToken(), 'new-ref');
      },
    );

    test(
      '3 request paralel 401 hanya memanggil endpoint refresh satu kali',
      () async {
        await TokenManager.saveTokens(access: 'old-acc', refresh: 'old-ref');

        var refreshCalls = 0;
        final mock = MockClient((request) async {
          if (request.url.path == '/api/auth/token/refresh/') {
            refreshCalls += 1;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return http.Response(
              jsonEncode({
                'status': 'success',
                'data': {'access': 'fresh-acc', 'refresh': 'fresh-ref'},
              }),
              200,
            );
          }
          if (request.headers['Authorization'] == 'Bearer old-acc') {
            return http.Response(
              jsonEncode({'status': 'error', 'message': 'Expired'}),
              401,
            );
          }
          expect(request.headers['Authorization'], 'Bearer fresh-acc');
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {'ok': request.url.path},
            }),
            200,
          );
        });

        final client = ApiClient.forTest(mock);
        final results = await Future.wait([
          client.get('/api/me/'),
          client.get('/api/me/preferences/'),
          client.get('/api/family/my-groups/'),
        ]);

        expect(refreshCalls, 1);
        expect(results.length, 3);
      },
    );

    test(
      'refresh ditolak (401) menghapus token dan memancarkan SessionEvents.onExpired',
      () async {
        await TokenManager.saveTokens(access: 'old-acc', refresh: 'bad-ref');

        var expiredCount = 0;
        final sub = SessionEvents.instance.onExpired.listen((_) {
          expiredCount += 1;
        });
        addTearDown(sub.cancel);

        final mock = MockClient((request) async {
          if (request.url.path == '/api/auth/token/refresh/') {
            return http.Response(
              jsonEncode({'status': 'error', 'message': 'Token blacklisted'}),
              401,
            );
          }
          return http.Response(
            jsonEncode({'status': 'error', 'message': 'Unauthorized'}),
            401,
          );
        });

        final client = ApiClient.forTest(mock);
        await expectLater(
          client.get('/api/me/'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
          ),
        );

        await Future<void>.delayed(Duration.zero);
        expect(expiredCount, 1);
        expect(await TokenManager.getAccessToken(), isNull);
        expect(await TokenManager.getRefreshToken(), isNull);
      },
    );

    test(
      'refresh gagal karena jaringan (SocketException) mempertahankan token lokal',
      () async {
        await TokenManager.saveTokens(access: 'old-acc', refresh: 'valid-ref');

        var expiredCount = 0;
        final sub = SessionEvents.instance.onExpired.listen((_) {
          expiredCount += 1;
        });
        addTearDown(sub.cancel);

        final mock = MockClient((request) async {
          if (request.url.path == '/api/auth/token/refresh/') {
            throw const SocketException('Offline');
          }
          return http.Response(
            jsonEncode({'status': 'error', 'message': 'Unauthorized'}),
            401,
          );
        });

        final client = ApiClient.forTest(mock);
        await expectLater(
          client.get('/api/me/'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 503),
          ),
        );

        await Future<void>.delayed(Duration.zero);
        expect(expiredCount, 0);
        expect(await TokenManager.getAccessToken(), 'old-acc');
        expect(await TokenManager.getRefreshToken(), 'valid-ref');
      },
    );

    test(
      'request tanpa token (mode darurat) yang menerima 401 tidak memicu onExpired',
      () async {
        var expiredCount = 0;
        var refreshCalls = 0;
        final sub = SessionEvents.instance.onExpired.listen((_) {
          expiredCount += 1;
        });
        addTearDown(sub.cancel);

        final mock = MockClient((request) async {
          if (request.url.path == '/api/auth/token/refresh/') {
            refreshCalls += 1;
          }
          return http.Response(
            jsonEncode({'status': 'error', 'message': 'Unauthorized'}),
            401,
          );
        });

        final client = ApiClient.forTest(mock);
        await expectLater(
          client.get('/api/me/'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
          ),
        );

        await Future<void>.delayed(Duration.zero);
        expect(refreshCalls, 0);
        expect(expiredCount, 0);
      },
    );
  });
}

