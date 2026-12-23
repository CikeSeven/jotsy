import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/pages/publish_diary_page.dart';

import '../../../support/diary_drafts_harness.dart';
import '../../../support/ios_liquid_glass_harness.dart';
import '../../../support/publish_panel_driver.dart';

// 发布页的顶栏返回不同于系统返回：即使信息面板展开，也要先补存，再携带
// 新日记 id 退场。共用顶栏改用 UIKit 后不能把业务回调替换为 maybePop。
void main() {
  testWidgets(
    'iOS publish back stays on save failure and returns the saved id once on retry',
    (tester) async {
      final glass = GlassIslandHarness()..install();
      addTearDown(IosLiquidGlassPlatform.debugReset);
      final h = await DiaryDraftsHarness.create(tester);
      final results = <String?>[];
      await h.pump(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                results.add(
                  await Navigator.of(context).push<String>(
                    MaterialPageRoute(
                      builder: (_) => const PublishDiaryPage(
                        initialDraft: NewDiaryDraft(
                          title: 'A walk',
                          contentDocJson: '[{"insert":"A walk\\n"}]',
                          contentText: 'A walk',
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      final panel = PublishPanelDriver(tester);
      await panel.waitUntilPublished();
      await tester.pumpAndSettle();
      expect(panel.expandedHeader, findsOneWidget);
      final back = glass.buttons.singleWhere(
        (view) => view.state['back'] == true,
      );
      final label = panel.l10n.publishSaveFailed;
      expect(back.item('back')['enabled'], isTrue);
      await tester.runAsync(
        () => h.database.customStatement('''
      CREATE TRIGGER reject_update BEFORE UPDATE ON diaries
      BEGIN SELECT RAISE(ABORT, 'disk unavailable'); END;
    '''),
      );
      panel.setMood('🙂');
      await back.send('onAction', 'back');
      await h.settle();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(label), findsOneWidget);
      expect(results, isEmpty);
      expect(back.item('back')['enabled'], isTrue);

      await tester.runAsync(
        () => h.database.customStatement('DROP TRIGGER reject_update'),
      );
      await back.send('onAction', 'back');
      await h.settle();
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      final diaries = await tester.runAsync(
        () => h.database.select(h.database.diaries).get(),
      );
      final diary = diaries!.single;
      expect(results, [diary.diaryId]);
      expect((jsonDecode(diary.metadata) as Map)['context']['moodEmoji'], '🙂');
      await h.unmount();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
