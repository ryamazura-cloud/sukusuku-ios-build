import 'package:family_share/features/album/update_banner.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
