import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ReleaseNotes {
  static const _app = MethodChannel('biz.wisemap.family_share/app');
  static const _release = 'album-refresh-video-notices';

  static Future<bool> take({required bool existingAlbum}) async {
    try {
      return await _app.invokeMethod<bool>('takeReleaseNotes', {
            'release': _release,
            'eligible': existingAlbum,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> showIfNeeded(BuildContext context) async {
    final shouldShow = await take(existingAlbum: true);
    if (!shouldShow || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('今回のアップデート'),
        content: const SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('アルバムの自動更新', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('別のアプリからすくすくアプリに戻ったときなどに自動で最新の投稿を読み込みます。'),
              SizedBox(height: 12),
              Text(
                '動画を画面いっぱいに再生',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text('縦横比を保ちながら、画面の最大サイズで再生します。'),
              SizedBox(height: 12),
              Text(
                'お知らせタブの自動更新',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text('お知らせタブがうまく更新されないバグを改修しました。'),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
  }
}
