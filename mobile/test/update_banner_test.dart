import 'package:family_share/features/album/release_notes.dart';
import 'package:family_share/features/album/update_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'release notes show all three changes on the first eligible launch',
    (tester) async {
      const channel = MethodChannel('biz.wisemap.family_share/app');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var consumed = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'takeReleaseNotes');
        final show = !consumed && call.arguments['eligible'] == true;
        consumed = true;
        return show;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ReleaseNotes.showIfNeeded(context),
                child: const Text('起動'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('起動'));
      await tester.pumpAndSettle();
      expect(find.text('アルバムの自動更新'), findsOneWidget);
      expect(find.text('動画を画面いっぱいに再生'), findsOneWidget);
      expect(find.text('お知らせタブの自動更新'), findsOneWidget);
      await tester.tap(find.text('閉じる'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('起動'));
      await tester.pumpAndSettle();
      expect(find.text('今回のアップデート'), findsNothing);
    },
  );

  test('Android reads update availability from Google Play', () async {
    const channel = MethodChannel('biz.wisemap.family_share/app');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    var availableBuild = 15;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return availableBuild;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final base = Uri.https('worker.example.test');
    expect(await AlbumUpdate.android.latestBuild(base), 15);
    availableBuild = 0;
    expect(await AlbumUpdate.android.latestBuild(base), 0);
    expect(calls, ['playUpdateBuild', 'playUpdateBuild']);
  });
}
