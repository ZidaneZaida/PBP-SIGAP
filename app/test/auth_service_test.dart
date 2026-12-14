import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/core/network/token_manager.dart';
import 'package:sigap/features/auth/data/auth_service.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TokenManager.clear();
  });

  group('AuthService Fase 1', () {
    test(
      'requestPasswordReset mengirim email ter-normalisasi tanpa header auth',
      () async {
        late http.Request captured;
        final mock = MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'status': 'success',
              'message': 'Jika email terdaftar, tautan reset telah dikirim.',
            }),
            200,
          );
        });

        final service = AuthService(api: ApiClient.forTest(mock));
        await service.requestPasswordReset(email: '  Warga@Example.COM ');

        expect(captured.method, 'POST');
        expect(captured.url.path, '/api/auth/password/reset/');
        expect(captured.headers.containsKey('Authorization'), isFalse);
        expect(jsonDecode(captured.body), {'email': 'warga@example.com'});
      },
    );

    test(
      'uploadProfilePhoto mengirim multipart dengan content-type dan memperbarui cache user',
      () async {
        await TokenManager.saveTokens(access: 'acc-1', refresh: 'ref-1');
        await TokenManager.saveUserData({
          'id': 'u1',
          'email': 'warga@example.com',
          'full_name': 'Warga Padang',
          'photo_url': '',
        });

        late http.BaseRequest captured;
        late String capturedBodyText;
        final mock = MockClient((request) async {
          captured = request;
          capturedBodyText = utf8.decode(request.bodyBytes, allowMalformed: true);
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {'photo_url': 'https://cdn.sigap.test/avatars/u1.png'},
            }),
            200,
          );
        });

        final service = AuthService(api: ApiClient.forTest(mock));
        final url = await service.uploadProfilePhoto(
          bytes: [137, 80, 78, 71],
          filename: 'foto.png',
          mimeType: 'image/png',
        );

        expect(url, 'https://cdn.sigap.test/avatars/u1.png');
        expect(captured.method, 'POST');
        expect(captured.url.path, '/api/me/upload-photo/');
        expect(captured.headers['Authorization'], 'Bearer acc-1');
        expect(
          captured.headers['content-type'] ?? captured.headers['Content-Type'],
          contains('multipart/form-data'),
        );
        expect(capturedBodyText, contains('name="photo"'));
        expect(capturedBodyText, contains('filename="foto.png"'));
        expect(
          capturedBodyText.toLowerCase(),
          contains('content-type: image/png'),
        );

        final updatedUser = await TokenManager.getUserData();
        expect(
          updatedUser?['photo_url'],
          'https://cdn.sigap.test/avatars/u1.png',
        );
      },
    );

    test(
      'changePassword memperbarui pasangan token JWT dari respon server',
      () async {
        await TokenManager.saveTokens(access: 'old-acc', refresh: 'old-ref');
        late http.Request captured;
        final mock = MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {
                'tokens': {'access': 'new-acc', 'refresh': 'new-ref'},
              },
            }),
            200,
          );
        });

        final service = AuthService(api: ApiClient.forTest(mock));
        await service.changePassword(
          oldPassword: 'SandiLama2026!',
          newPassword: 'SandiBaru2026!',
        );

        expect(captured.method, 'POST');
        expect(captured.url.path, '/api/auth/password/change/');
        expect(jsonDecode(captured.body), {
          'old_password': 'SandiLama2026!',
          'new_password': 'SandiBaru2026!',
        });
        expect(await TokenManager.getAccessToken(), 'new-acc');
        expect(await TokenManager.getRefreshToken(), 'new-ref');
      },
    );

    test(
      'deleteAccount mengirim password dan menghapus token serta data lokal',
      () async {
        SharedPreferences.setMockInitialValues({
          'sigap_local_family_meeting_point': 'Gedung TES UNP',
          'sigap_vision_reports_v1': '[]',
        });
        await TokenManager.saveTokens(access: 'acc-1', refresh: 'ref-1');
        await TokenManager.saveUserData({'id': 'u1'});

        late http.Request captured;
        final mock = MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({'status': 'success', 'message': 'Akun dihapus'}),
            200,
          );
        });

        final service = AuthService(api: ApiClient.forTest(mock));
        await service.deleteAccount(password: 'SandiBenar2026!');

        expect(captured.method, 'DELETE');
        expect(captured.url.path, '/api/me/');
        expect(jsonDecode(captured.body), {'password': 'SandiBenar2026!'});
        expect(await TokenManager.getAccessToken(), isNull);
        expect(await TokenManager.getRefreshToken(), isNull);
        expect(await TokenManager.getUserData(), isNull);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('sigap_local_family_meeting_point'), isNull);
        expect(prefs.getString('sigap_vision_reports_v1'), isNull);
      },
    );
  });
}
