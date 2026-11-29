import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/models/diary_create_prefs.dart';

void main() {
  test(
    'defaults keep drafts, auto-expand publish panel and are not stored',
    () {
      expect(DiaryCreatePrefs.defaults.publishOnLeave, isFalse);
      expect(DiaryCreatePrefs.defaults.expandPublishPanel, isTrue);
      expect(DiaryCreatePrefs.defaults.encode(), isNull);
    },
  );

  test(
    'round-trips publishing on leave and disabling auto-expand publish panel',
    () {
      const publishOnly = DiaryCreatePrefs(
        leaveAction: DiaryCreateLeaveAction.publish,
      );
      expect(publishOnly.encode(), '{"leave":"publish"}');
      expect(DiaryCreatePrefs.decode(publishOnly.encode()), publishOnly);

      const collapseOnly = DiaryCreatePrefs(expandPublishPanel: false);
      final collapseRaw = collapseOnly.encode();
      expect(collapseRaw, '{"expand_publish_panel":false}');
      expect(DiaryCreatePrefs.decode(collapseRaw), collapseOnly);
      expect(DiaryCreatePrefs.decode(collapseRaw).expandPublishPanel, isFalse);
      expect(DiaryCreatePrefs.decode(collapseRaw).publishOnLeave, isFalse);

      // 旧版本显式写入 true 的配置可平滑解码为当前默认态。
      expect(
        DiaryCreatePrefs.decode('{"expand_publish_panel":true}'),
        DiaryCreatePrefs.defaults,
      );

      const both = DiaryCreatePrefs(
        leaveAction: DiaryCreateLeaveAction.publish,
        expandPublishPanel: false,
      );
      expect(DiaryCreatePrefs.decode(both.encode()), both);
    },
  );

  test('broken or unknown values fall back to defaults', () {
    for (final raw in <String?>[
      null,
      '',
      'not json',
      '[1]',
      '{"leave":3,"expand_publish_panel":"yes"}',
      '{"leave":"somethingNewer","expand_publish_panel":1}',
    ]) {
      expect(DiaryCreatePrefs.decode(raw), DiaryCreatePrefs.defaults);
    }
  });
}
