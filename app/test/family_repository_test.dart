import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/features/family/data/family_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Memastikan model keluarga memakai alias pribadi pemanggil, bukan nama akun.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// Menjalankan [body] dengan transport HTTP tiruan (`http.runWithClient`
  /// menimpa klien global yang dipakai `ApiClient`), sehingga method, path, dan
  /// parsing-response repository diuji apa adanya — bukan membandingkan dua
  /// konstanta.
  Future<T> withServer<T>(
    Future<http.Response> Function(http.Request request) handler,
    Future<T> Function(http.Client client) body,
  ) async {
    final client = MockClient(handler);
    return http.runWithClient(() => body(client), () => client);
  }

  /// Balasan sukses standar SIGAP (`{"status": "success", "data": ...}`).
  http.Response ok(dynamic data) => http.Response(
        jsonEncode({'status': 'success', 'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );

  group('FamilyRepository.myGroups — kontrak endpoint', () {
    test('memakai GET /api/family/my-groups/, bukan family/groups/', () async {
      late http.Request captured;
      await withServer(
        (request) async {
          captured = request;
          return ok(<dynamic>[]);
        },
        (client) async {
          final groups = await FamilyRepository(client: ApiClient.forTest(client))
              .myGroups();
          expect(groups, isEmpty);
        },
      );
      expect(captured.method, 'GET');
      expect(captured.url.path, '/api/family/my-groups/');
    });

    test('penerima tanpa grup tetap mendapat daftar kosong, bukan error',
        () async {
      await withServer(
        (request) async => ok(<dynamic>[]),
        (client) async {
          final repo = FamilyRepository(client: ApiClient.forTest(client));
          expect(await repo.myGroups(), isEmpty);
          expect(await repo.myGroupIds(), isEmpty);
        },
      );
    });

    test('membaca id, nama, dan peran admin dari server', () async {
      await withServer(
        (request) async => ok([
          {
            'id': '11111111-1111-1111-1111-111111111111',
            'name': 'Keluarga Rani',
            'is_group_admin': true,
          },
          {
            'id': '22222222-2222-2222-2222-222222222222',
            'name': 'Kos Dika',
            'is_group_admin': false,
          },
        ]),
        (client) async {
          final groups = await FamilyRepository(client: ApiClient.forTest(client))
              .myGroups();
          expect(groups, hasLength(2));
          expect(groups.first.name, 'Keluarga Rani');
          expect(groups.first.isGroupAdmin, isTrue);
          expect(groups.last.isGroupAdmin, isFalse);
        },
      );
    });

    test('405 dari endpoint salah method menjadi error, bukan "belum ada grup"',
        () async {
      await withServer(
        (request) async => http.Response(
          jsonEncode(
            {'code': 'METHOD_NOT_ALLOWED', 'message': 'Method not allowed'},
          ),
          405,
          headers: {'content-type': 'application/json'},
        ),
        (client) async {
          await expectLater(
            FamilyRepository(client: ApiClient.forTest(client)).myGroups(),
            throwsA(isA<ApiException>()),
          );
        },
      );
    });

    test('respons salah format menjadi error, bukan daftar kosong', () async {
      for (final body in ['<html>bad gateway</html>', '{"status":"success"}']) {
        await withServer(
          (request) async => http.Response(
            body,
            200,
            headers: {'content-type': 'application/json'},
          ),
          (client) async {
            await expectLater(
              FamilyRepository(client: ApiClient.forTest(client)).myGroups(),
              throwsA(isA<ApiException>()),
            );
          },
        );
      }
    });

    test('createGroup memakai POST /api/family/groups/', () async {
      late http.Request captured;
      await withServer(
        (request) async {
          captured = request;
          return ok({'id': 'g-1', 'name': 'Keluarga Rani'});
        },
        (client) async {
          final group =
              await FamilyRepository(client: ApiClient.forTest(client))
                  .createGroup('Keluarga Rani');
          expect(group.name, 'Keluarga Rani');
        },
      );
      expect(captured.method, 'POST');
      expect(captured.url.path, '/api/family/groups/');
      expect(jsonDecode(captured.body), {'name': 'Keluarga Rani'});
    });
  });

  group('FamilyMemberDto', () {
    test('memakai display_name dari server (alias pemanggil)', () {
      final member = FamilyMemberDto.fromJson({
        'user_id': 'u-2',
        'full_name': 'Dika',
        'alias': 'Adik',
        'display_name': 'Adik',
        'is_group_admin': false,
        'latest_status': {
          'status': 'safe',
          'reported_at': '2026-12-05T01:00:00Z',
        },
      });

      expect(member, isNotNull);
      expect(member!.displayName, 'Adik');
      expect(member.fullName, 'Dika');
      expect(member.latestStatus, 'safe');
      expect(member.reportedAt, isNotNull);
    });

    test('tanpa alias memakai nama akun', () {
      final member = FamilyMemberDto.fromJson({
        'user_id': 'u-1',
        'full_name': 'Rani',
        'alias': '',
        'display_name': 'Rani',
      });
      expect(member!.displayName, 'Rani');
      expect(member.alias, isEmpty);
    });

    test('tanpa status berarti belum memberi kabar', () {
      final member = FamilyMemberDto.fromJson({
        'user_id': 'u-3',
        'full_name': 'Budi',
      });
      expect(member!.latestStatus, isNull);
    });

    test('menolak item tanpa id atau nama', () {
      expect(FamilyMemberDto.fromJson({'full_name': 'X'}), isNull);
      expect(FamilyMemberDto.fromJson({'user_id': 'x'}), isNull);
    });
  });

  group('FamilyInvitationDto', () {
    test('membaca undangan pending', () {
      final inv = FamilyInvitationDto.fromJson({
        'id': 'i-1',
        'group_id': 'g-1',
        'group_name': 'Keluarga Rani',
        'invited_by_name': 'Rani',
        'invited_user_name': 'Dika',
        'status': 'pending',
      });
      expect(inv, isNotNull);
      expect(inv!.status, 'pending');
      expect(inv.groupName, 'Keluarga Rani');
      expect(inv.invitedByName, 'Rani');
    });

    test('menolak undangan tanpa id', () {
      expect(FamilyInvitationDto.fromJson({'group_id': 'g'}), isNull);
    });
  });
}
