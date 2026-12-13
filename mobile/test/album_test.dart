import 'dart:async';
import 'dart:typed_data';

import 'package:family_share/features/album/album_api.dart';
import 'package:family_share/features/album/album_screen.dart';
import 'package:family_share/features/album/album_widgets.dart';
import 'package:family_share/features/album/update_banner.dart';
import 'package:family_share/features/album/post_screen.dart';
import 'package:family_share/features/album/settings_screens.dart';
import 'package:family_share/features/family/family_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Album extends AlbumApi {
  _Album(String role, {this.gallery = false})
    : super(
        FamilyApi(Uri.parse('https://example.invalid'), () async => null),
        FamilyMembership({
          'id': 'test',
          'name': '家族',
          'role': role,
          'side': 'paternal',
        }),
      );

  final bool gallery;

  @override
  Future<Uint8List> media(String post, String id) =>
      Completer<Uint8List>().future;

  @override
  Future<AlbumRow> get(String endpoint, {Map<String, String>? query}) async =>
      endpoint == 'children'
      ? {'children': []}
      : {
          'posts': gallery
              ? [
                  {
                    'id': '1',
                    'capturedAt': '2022-11-01',
                    'media': [
                      {'id': 'photo', 'type': 'image/jpeg'},
                    ],
                  },
                  {
                    'id': '2',
                    'capturedAt': '2021-07-01',
                    'media': [
                      {'id': 'movie', 'type': 'video/mp4'},
                    ],
                  },
                ]
              : [],
          'next': '',
        };
}

class _ChronologicalAlbum extends _Album {
  _ChronologicalAlbum() : super('grandparent');

  static const dates = {
    'later': '2022-12-29',
    'next-year': '2023-01-01',
    'early': '2022-12-01',
    'middle': '2022-12-05',
  };

  AlbumRow post(String id) => {
    'id': id,
    'capturedAt': dates[id],
    'scope': 'all',
    'author': '家族',
    'body': '',
    'childIds': [],
    'media': [
      {'id': id, 'type': 'image/jpeg'},
    ],
  };

  @override
  Future<AlbumRow> get(String endpoint, {Map<String, String>? query}) async {
    if (endpoint == 'children') return {'children': []};
    if (endpoint == 'posts') {
      return {'posts': dates.keys.map(post).toList(), 'next': ''};
    }
    if (endpoint.endsWith('/discussion')) return {'next': ''};
    return post(endpoint.split('/').last);
  }
}

class _PagedAlbum extends _Album {
  _PagedAlbum({this.filtered = false}) : super('grandparent');

  final bool filtered;
  final calls = <String>[];
  final pending = Completer<AlbumRow>();
  bool retry = false;

  static AlbumRow photoPost(int index) => {
    'id': '$index',
    'capturedAt': dateLabel(DateTime(2022, 12, index)),
    'media': [
      {'id': '$index', 'type': 'image/jpeg'},
    ],
  };

  @override
  Future<AlbumRow> get(String endpoint, {Map<String, String>? query}) async {
    if (endpoint == 'children') {
      return {
        'children': [
          if (filtered) {'id': 'child', 'name': 'はる', 'birthday': '2022-12-01'},
        ],
      };
    }
    final cursor = query?['cursor'];
    if (query?['child'] == 'child') {
      if (cursor == null)
        return {
          'posts': [photoPost(1)],
          'next': 'filtered',
        };
      calls.add(cursor);
      return {
        'posts': [photoPost(2)],
        'next': '',
      };
    }
    if (cursor == null) {
      return {
        'posts': [for (var i = 1; i <= 10; i++) photoPost(i)],
        'next': 'page-2',
      };
    }
    calls.add(cursor);
    if (retry)
      return {
        'posts': [photoPost(11)],
        'next': '',
      };
    return pending.future;
  }
}

class _RefreshingAlbum extends _Album {
  _RefreshingAlbum() : super('grandparent');

  int requests = 0;
  Completer<AlbumRow>? response;

  @override
  Future<AlbumRow> get(String endpoint, {Map<String, String>? query}) async {
    if (endpoint == 'children') return {'children': []};
    requests++;
    return response?.future ??
        {
          'posts': [_PagedAlbum.photoPost(1)],
          'next': '',
        };
  }
}

class _NoticeAlbum extends _Album {
  _NoticeAlbum() : super('grandparent');

  String actor = 'パパ';

  @override
  Future<AlbumRow> get(String endpoint, {Map<String, String>? query}) async => {
    'notices': [
      {'kind': 'join', 'actor': actor, 'at': '2026-01-01T00:00:00Z'},
    ],
    'next': '',
  };
}

void main() {
  testWidgets('an open notices tab refreshes when the app requests it', (
    tester,
  ) async {
    final api = _NoticeAlbum();
    final requests = ValueNotifier(0);
    await tester.pumpWidget(
      MaterialApp(home: NoticesScreen(api, refreshRequests: requests)),
    );
    await tester.pumpAndSettle();
    expect(find.text('パパさんがアルバムに参加しました'), findsOneWidget);

    api.actor = 'ママ';
    requests.value++;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('ママさんがアルバムに参加しました'), findsOneWidget);
    expect(find.text('パパさんがアルバムに参加しました'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    requests.dispose();
  });

  testWidgets(
    'automatic refresh coalesces requests and keeps the visible feed',
    (tester) async {
      final api = _RefreshingAlbum();
      final requests = ValueNotifier(0);
      await tester.pumpWidget(
        MaterialApp(home: AlbumScreen(api, refreshRequests: requests)),
      );
      await tester.pumpAndSettle();
      expect(find.text('12月1日'), findsOneWidget);

      final failed = api.response = Completer<AlbumRow>();
      requests.value++;
      await tester.pump(const Duration(milliseconds: 100));
      requests.value++;
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.requests, 2);
      expect(find.text('12月1日'), findsOneWidget);
      failed.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.text('12月1日'), findsOneWidget);

      final success = api.response = Completer<AlbumRow>();
      requests.value++;
      await tester.pump(const Duration(milliseconds: 300));
      success.complete({
        'posts': [_PagedAlbum.photoPost(1), _PagedAlbum.photoPost(2)],
        'next': '',
      });
      await tester.pumpAndSettle();
      expect(find.text('12月2日'), findsOneWidget);
      expect(api.requests, 3);

      await tester.pumpWidget(const SizedBox());
      requests.dispose();
    },
  );

  test('age uses completed calendar months, including the end of February', () {
    expect(ageAt('2024-01-31', '2024-02-28'), '0か月');
    expect(ageAt('2024-01-31', '2024-02-29'), '1か月');
    expect(ageAt('2024-01-31', '2024-02-29', includeZeroYears: true), '0歳1か月');
    expect(ageAt('2024-01-31', '2025-02-28'), '1歳1か月');
    expect(ageAt('2024-01-31', '2024-01-01'), '');
  });

  testWidgets('posting is available to parents and absent for grandparents', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: AlbumScreen(_Album('parent'))));
    await tester.pumpAndSettle();
    expect(find.text('追加'), findsOneWidget);
    await tester.tap(find.text('追加'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('カメラで撮影'), findsOneWidget);
    expect(find.text('ライブラリから選択'), findsOneWidget);
    Navigator.of(tester.element(find.text('カメラで撮影'))).pop();
    await tester.pumpAndSettle();

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpWidget(
      MaterialApp(home: AlbumScreen(_Album('grandparent'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('追加'), findsNothing);
    expect(find.text('この月の投稿はまだありません。'), findsOneWidget);
  });

  testWidgets('update banner is at the top of the album and can be dismissed', (
    tester,
  ) async {
    var visible = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => AlbumScreen(
            _Album('grandparent'),
            updateBanner: visible
                ? UpdateBanner(
                    AlbumUpdate.android,
                    onDismiss: () => setState(() => visible = false),
                  )
                : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('新しいバージョンがあります'), findsOneWidget);
    expect(find.text('更新する'), findsOneWidget);
    await tester.tap(find.byTooltip('更新案内を閉じる'));
    await tester.pumpAndSettle();
    expect(find.text('新しいバージョンがあります'), findsNothing);
  });

  testWidgets('filtering by year switches the visible month and media', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: AlbumScreen(_Album('parent', gallery: true))),
    );
    await tester.pumpAndSettle();
    expect(find.text('11月'), findsOneWidget);

    expect(find.text('2022年'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsNothing);
    await tester.tap(find.text('10月'));
    await tester.pumpAndSettle();
    expect(find.text('この月の投稿はまだありません。'), findsOneWidget);
    await tester.tap(find.text('11月'));
    await tester.pumpAndSettle();
    expect(find.text('11月1日'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2021年').last);
    await tester.pumpAndSettle();
    expect(find.text('7月'), findsOneWidget);
    expect(find.text('11月1日'), findsNothing);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
  });

  testWidgets('album and next-page fold follow the same chronological order', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: AlbumScreen(_ChronologicalAlbum())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2022年').last);
    await tester.pumpAndSettle();

    final labels = [
      for (final day in [1, 5, 29]) find.text('12月${day}日'),
    ];
    final positions = labels.map(tester.getTopLeft).toList();
    for (var i = 1; i < positions.length; i++) {
      final previous = positions[i - 1];
      final current = positions[i];
      expect(
        current.dy > previous.dy ||
            current.dy == previous.dy && current.dx > previous.dx,
        isTrue,
      );
    }
    await tester.tapAt(tester.getCenter(labels.first) - const Offset(0, 48));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final screen = find.byType(PostScreen);
    expect(tester.widget<PostScreen>(screen).id, 'early');

    for (final id in ['middle', 'later', 'next-year']) {
      await tester.tap(find.bySemanticsLabel('次の写真'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.widget<PostScreen>(screen).id, id);
    }
    expect(find.bySemanticsLabel('次の写真'), findsNothing);
  });

  testWidgets(
    'loads another page near the bottom and retries only on request',
    (tester) async {
      tester.view.physicalSize = const Size(390, 670);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _PagedAlbum();
      await tester.pumpWidget(MaterialApp(home: AlbumScreen(api)));
      await tester.pumpAndSettle();
      expect(api.calls, isEmpty);
      expect(find.text('さらに読み込む'), findsNothing);

      final grid = find.byType(CustomScrollView);
      await tester.drag(grid, const Offset(0, -850));
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.calls, ['page-2']);
      await tester.drag(grid, const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.calls, ['page-2']);

      api.pending.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(api.calls, ['page-2']);
      api.retry = true;
      await tester.tap(find.text('読み込みを再試行'));
      await tester.pumpAndSettle();
      expect(api.calls, ['page-2', 'page-2']);
      expect(find.text('12月11日'), findsOneWidget);
      expect(find.text('読み込みを再試行'), findsNothing);
    },
  );

  testWidgets('paginates short filtered albums and ignores the older request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 670);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _PagedAlbum(filtered: true);
    await tester.pumpWidget(MaterialApp(home: AlbumScreen(api)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -850));
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.calls, ['page-2']);

    await tester.tap(find.text('すべての子ども'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('はる'));
    await tester.pumpAndSettle();
    expect(api.calls, ['page-2', 'filtered']);
    expect(find.text('12月2日'), findsOneWidget);

    api.pending.complete({
      'posts': [_PagedAlbum.photoPost(11)],
      'next': '',
    });
    await tester.pumpAndSettle();
    expect(find.text('12月11日'), findsNothing);
    expect(find.text('12月2日'), findsOneWidget);
  });
}
