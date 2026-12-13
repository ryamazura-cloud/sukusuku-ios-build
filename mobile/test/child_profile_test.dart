import 'dart:convert';

import 'package:family_share/features/album/album_api.dart';
import 'package:family_share/features/album/settings_screens.dart';
import 'package:family_share/features/family/family_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final album = AlbumApi(
  FamilyApi(Uri.https('example.invalid'), () async => 'test-token'),
  FamilyMembership({'id': 'family', 'name': 'Family', 'role': 'admin'}),
);

class ProfileAlbum extends AlbumApi {
  ProfileAlbum() : super(album.api, album.family);

  AlbumRow child = {
    'id': 'child',
    'name': 'はる',
    'birthday': '2026-12-01',
    'birthTime': '03:07',
  };
  Map<String, Object?>? saved;

  @override
  Future<AlbumRow> get(String endpoint, {Map<String, String>? query}) async => {
    'children': [child],
  };

  @override
  Future<AlbumRow?> changeChild(
    String id, [
    Map<String, Object?>? fields,
  ]) async {
    saved = fields;
    child = {...child, ...?fields};
    return null;
  }
}

void main() {
  testWidgets('edits optional birth details from the child profile screen', (
    tester,
  ) async {
    final api = ProfileAlbum();
    await tester.pumpWidget(MaterialApp(home: ChildScreen(api)));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-01 03:07'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('プロフィールを編集'));
    await tester.pumpAndSettle();

    final height = find.widgetWithText(TextFormField, '出生時の身長（任意）');
    final weight = find.widgetWithText(TextFormField, '出生時の体重（任意）');
    await tester.ensureVisible(height);
    await tester.enterText(height, '49.5');
    await tester.ensureVisible(weight);
    await tester.enterText(weight, '3120');
    final blood = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(blood);
    await tester.tap(blood);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AB型').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(api.saved, {
      'name': 'はる',
      'birthday': '2026-12-01',
      'birthTime': '03:07',
      'birthHeightCm': 49.5,
      'birthWeightGrams': 3120,
      'bloodType': 'AB',
    });
    expect(find.textContaining('出生時の身長  49.5 cm'), findsOneWidget);
  });

  for (final (endpoint, update, response) in [
    (
      'child',
      {'name': 'Updated', 'birthday': '2026-12-01'},
      http.Response('', 200),
    ),
    (
      'child/avatar',
      {'avatar': 'image'},
      http.Response('{"error":"service unavailable"}', 503),
    ),
    ('child/avatar', {'avatar': null}, http.Response('[]', 200)),
  ]) {
    test(
      'confirms saved child fields after an unclear response ($update)',
      () async {
        final child = {
          'id': 'child',
          'name': 'Previous',
          'birthday': '2025-12-01',
          ...update,
        };
        if (update.containsKey('avatar') && update['avatar'] == null) {
          child.remove('avatar');
        }
        final saved = {
          'children': [child],
        };
        final requests = <String>[];
        final result = await http.runWithClient(
          () => album.changeChild('child', update),
          () => MockClient((request) async {
            requests.add('${request.method} ${request.url.path}');
            if (request.method == 'PUT') {
              expect(jsonDecode(request.body), update);
              return response;
            }
            return http.Response(jsonEncode(saved), 200);
          }),
        );
        expect(result, saved);
        expect(requests, [
          'PUT /v1/families/family/children/$endpoint',
          'GET /v1/families/family/children',
        ]);
      },
    );
  }

  for (final status in [403, 503]) {
    test(
      'keeps the original error when the update is unconfirmed ($status)',
      () async {
        final requests = <String>[];
        await expectLater(
          http.runWithClient(
            () => album.changeChild('child', {'avatar': 'new'}),
            () => MockClient((request) async {
              requests.add(request.method);
              return request.method == 'PUT'
                  ? http.Response('{"error":"write failed"}', status)
                  : http.Response(
                      '{"children":[{"id":"child","avatar":"old"}]}',
                      200,
                    );
            }),
          ),
          throwsA(
            isA<FamilyApiException>().having((e) => e.status, 'status', status),
          ),
        );
        expect(requests, status == 403 ? ['PUT'] : ['PUT', 'GET']);
      },
    );
  }
}
