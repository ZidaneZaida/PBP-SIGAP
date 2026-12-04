import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/features/family/data/family_repository.dart';
import 'package:sigap/features/family/presentation/screens/keluarga_screen.dart';

void main() {
  for (final hasGroup in [false, true]) {
    testWidgets('Keluarga memakai respons API: punya grup = $hasGroup', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'sigap_user_data': '{"id":"b"}'});
      final paths = <String>[];
      final transport = MockClient((request) async {
        final path = request.url.path;
        paths.add(path);
        final data = switch (path) {
          '/api/family/my-groups/' =>
            hasGroup
                ? [
                    {
                      'id': 'g',
                      'name': 'Grup uji',
                      'is_group_admin': false,
                      'status': 'active',
                    },
                  ]
                : [],
          '/api/family/invitations/' => {
            'incoming': hasGroup
                ? []
                : [
                    {
                      'id': 'i',
                      'group_id': 'g',
                      'group_name': 'Grup uji',
                      'invited_by_name': 'Rani',
                    },
                  ],
            'sent': [],
          },
          '/api/family/groups/g/status/' => {
            'status': null,
            'reported_at': null,
          },
          '/api/family/groups/g/members/' => {
            'members': [
              {
                'user_id': 'a',
                'full_name': 'Rani',
                'display_name': 'Kakak',
                'alias': 'Kakak',
              },
            ],
          },
          _ => throw StateError(path),
        };
        return http.Response(
          jsonEncode({'status': 'success', 'data': data}),
          200,
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          home: KeluargaScreen(
            repository: FamilyRepository(client: ApiClient.forTest(transport)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Undang dengan ID'), findsNothing);
      expect(find.textContaining('via WhatsApp'), findsNothing);
      expect(find.text(hasGroup ? 'Kakak' : 'Undangan masuk'), findsOneWidget);
      expect(paths.contains('/api/family/groups/g/members/'), hasGroup);
      expect(find.text('Beranda'), findsOneWidget);
    });
  }
}
