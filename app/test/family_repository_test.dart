import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/features/family/data/family_repository.dart';

/// Memastikan model keluarga memakai alias pribadi pemanggil, bukan nama akun.
void main() {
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
