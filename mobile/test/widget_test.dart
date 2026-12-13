import 'package:family_share/features/media/constraints.dart';
import 'package:family_share/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('unconfigured app presents setup guidance', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    await tester.pumpWidget(const SetupMessage('開発環境のFirebase設定を読み込んでください。'));
    await tester.pumpAndSettle();
    expect(find.text('開発環境のFirebase設定を読み込んでください。'), findsOneWidget);
    final context = tester.element(find.byType(Scaffold));
    expect(Localizations.localeOf(context), const Locale('ja', 'JP'));
    expect(MaterialLocalizations.of(context).closeButtonTooltip, '閉じる');
  });

  test('video duration boundary', () {
    expect(validVideoDuration(60000), isTrue);
    expect(validVideoDuration(60000.1), isFalse);
    expect(validVideoDuration(0), isFalse);
    expect(validVideoDuration(double.nan), isFalse);
    expect(validVideoDuration(null), isFalse);
  });
}
