import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/backup_settings.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_presets.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_scroll_position.dart';
import 'package:node_diary/ui/diaries/providers/diary_scroll_position_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/backup_test_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DiaryScrollPosition & DiaryScrollPositions', () {
    test('round-trips header, block and footer anchors with quantization', () {
      final header = DiaryScrollPosition.header(offset: 128.3);
      final block = DiaryScrollPosition.block(
        blockIndex: 14,
        offset: 42.6,
        blockFraction: 0.3548,
      );
      final negativeGap = DiaryScrollPosition.block(
        blockIndex: 3,
        offset: -7.4,
      );
      final footer = DiaryScrollPosition.footer(offset: 95.1);

      expect(DiaryScrollPosition.fromJson(header.toJson()), header);
      expect(header.offset, 128.5);
      expect(DiaryScrollPosition.fromJson(block.toJson()), block);
      expect(block.offset, 42.5);
      expect(block.blockFraction, 0.355);
      expect(DiaryScrollPosition.fromJson(negativeGap.toJson()), negativeGap);
      expect(negativeGap.blockFraction, isNull);
      expect(DiaryScrollPosition.fromJson(footer.toJson()), footer);
      expect(footer.offset, 95.0);
    });

    test(
      'resolveBlockOffset uses exact pixels or fraction fallback on shrink',
      () {
        final pos = DiaryScrollPosition.block(
          blockIndex: 2,
          offset: 240.0,
          blockFraction: 0.5,
        );
        // 块高仍足以容纳原偏移时逐像素恢复。
        expect(pos.resolveBlockOffset(480.0), 240.0);
        // 窗口变宽导致段落变矮时按块内比例回落，避免跨入下一块。
        expect(pos.resolveBlockOffset(200.0), 100.0);
        // 无比例字段时最多停在块底。
        final withoutFraction = DiaryScrollPosition.block(
          blockIndex: 2,
          offset: 240.0,
        );
        expect(withoutFraction.resolveBlockOffset(180.0), 180.0);
      },
    );

    test('decodes tolerantly and drops only malformed entries', () {
      expect(DiaryScrollPositions.decode(null).isEmpty, isTrue);
      expect(DiaryScrollPositions.decode('{bad json').isEmpty, isTrue);
      expect(
        DiaryScrollPositions.decode('{"v":1,"items":"nope"}').isEmpty,
        isTrue,
      );

      final decoded = DiaryScrollPositions.decode(
        '{"v":1,"items":{'
        '"good":{"k":"b","i":5,"o":20.5,"p":0.4},'
        '"goodBadFraction":{"k":"b","i":2,"o":18,"p":1e308},'
        '"overflowBlock":{"k":"b","i":3,"o":1e308},'
        '"overflowNegBlock":{"k":"b","i":4,"o":-1e308},'
        '"overflowHeader":{"k":"h","o":1e308},'
        '"overflowFooter":{"k":"f","o":1e20},'
        '"badKind":{"k":"x","o":10},'
        '"badBlock":{"k":"b","i":-1,"o":10},'
        '"topHeader":{"k":"h","o":0.5},'
        '"badOffset":{"k":"f","o":"nan"}'
        '}}',
      );
      expect(decoded.length, 2);
      expect(
        decoded['good'],
        DiaryScrollPosition.block(
          blockIndex: 5,
          offset: 20.5,
          blockFraction: 0.4,
        ),
      );
      expect(
        decoded['goodBadFraction'],
        DiaryScrollPosition.block(blockIndex: 2, offset: 18),
      );
      expect(decoded['overflowBlock'], isNull);
      expect(decoded['overflowNegBlock'], isNull);
      expect(decoded['overflowHeader'], isNull);
      expect(decoded['overflowFooter'], isNull);

      // 工厂构造面对极端值也会钳制而不抛溢出异常。
      expect(
        DiaryScrollPosition.block(blockIndex: 1, offset: 1e308).offset,
        DiaryScrollPosition.maxSupportedOffset,
      );
      expect(
        DiaryScrollPosition.header(offset: 1e308).offset,
        DiaryScrollPosition.maxSupportedOffset,
      );
      expect(
        DiaryScrollPosition.footer(offset: 1e308).offset,
        DiaryScrollPosition.maxSupportedOffset,
      );
    });

    test('evicts least-recently-updated entries beyond maxEntries', () {
      var positions = DiaryScrollPositions.empty;
      for (var i = 0; i < DiaryScrollPositions.maxEntries + 5; i += 1) {
        positions = positions.put(
          'diary-$i',
          DiaryScrollPosition.block(blockIndex: i + 1, offset: 12),
        );
      }
      expect(positions.length, DiaryScrollPositions.maxEntries);
      expect(positions['diary-0'], isNull);
      expect(positions['diary-4'], isNull);
      expect(positions['diary-5'], isNotNull);

      // 再次触碰最旧项将其移到末尾，随后新增一条应淘汰 diary-6 而保留 diary-5。
      positions = positions.put(
        'diary-5',
        DiaryScrollPosition.block(blockIndex: 99, offset: 8),
      );
      positions = positions.put(
        'diary-new',
        DiaryScrollPosition.block(blockIndex: 1, offset: 8),
      );
      expect(positions['diary-5']?.blockIndex, 99);
      expect(positions['diary-6'], isNull);
      expect(positions['diary-new'], isNotNull);

      // 停回顶端会移除该条；全部清空后编码为 null。
      var single = DiaryScrollPositions.empty.put(
        'only',
        DiaryScrollPosition.block(blockIndex: 2, offset: 10),
      );
      expect(single.encode(), isNotNull);
      single = single.put('only', DiaryScrollPosition.header(offset: 0.5));
      expect(single.isEmpty, isTrue);
      expect(single.encode(), isNull);
    });
  });

  group('DiaryPreviewBehavior.rememberScrollPosition', () {
    test('defaults true, encodes sparsely and survives presets', () {
      expect(DiaryPreviewBehavior.defaults.rememberScrollPosition, isTrue);
      expect(
        DiaryPreviewBehavior.defaults.toJson().containsKey(
          'rememberScrollPosition',
        ),
        isFalse,
      );

      final disabled = DiaryPreviewBehavior.defaults.copyWith(
        rememberScrollPosition: false,
      );
      expect(disabled.toJson(), <String, Object>{
        'rememberScrollPosition': false,
      });
      expect(
        DiaryPreviewBehavior.fromJson(disabled.toJson()).rememberScrollPosition,
        isFalse,
      );

      final settings = DiaryPreviewSettings(behavior: disabled);
      final roundTrip = DiaryPreviewSettings.decode(settings.encode());
      expect(roundTrip.behavior.rememberScrollPosition, isFalse);

      final afterPreset = roundTrip.withCurrent(
        DiaryPreviewPresets.styleOf(DiaryPreviewPresetId.night),
      );
      expect(afterPreset.behavior.rememberScrollPosition, isFalse);

      // 非布尔脏值回退默认 true，不影响同一份里的其他行为。
      final broken = DiaryPreviewBehavior.fromJson(<String, Object?>{
        'rememberScrollPosition': 'off',
        'headingToc': false,
      });
      expect(broken.rememberScrollPosition, isTrue);
      expect(broken.headingToc, isFalse);
    });
  });

  group('DiaryScrollMemoryStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test(
      'updates memory immediately, tracks writer revisions, persists locally and stays out of backups',
      () async {
        final settings = await SettingsService.create();
        final store = DiaryScrollMemoryStore(
          settings: settings,
          persistDebounce: const Duration(milliseconds: 50),
          observeLifecycle: false,
        );
        addTearDown(store.dispose);

        final previewWriter = Object();
        final editorWriter = Object();

        store.record(
          'd-1',
          DiaryScrollPosition.block(blockIndex: 12, offset: 30),
          writer: previewWriter,
        );
        expect(store.positionOf('d-1')?.blockIndex, 12);
        expect(store.revisionOf('d-1'), 1);
        expect(store.entryOf('d-1').lastWriter, same(previewWriter));

        // 1dp 以内的抖动不递增修订号。
        store.record(
          'd-1',
          DiaryScrollPosition.block(blockIndex: 12, offset: 30.5),
          writer: editorWriter,
        );
        expect(store.revisionOf('d-1'), 1);

        // 编辑页滚到别处并立即刷盘。
        store.record(
          'd-1',
          DiaryScrollPosition.block(blockIndex: 25, offset: 14),
          writer: editorWriter,
          flush: true,
        );
        expect(store.revisionOf('d-1'), 2);
        expect(store.entryOf('d-1').lastWriter, same(editorWriter));

        await Future<void>.delayed(Duration.zero);
        expect(settings.diaryScrollPositionsRaw, isNotNull);
        // 属于本机偏好，不进备份快照。
        expect(
          BackupSettings.capture(
            settings,
          ).containsKey('diaryScrollPositionsRaw'),
          isFalse,
        );

        // 重建存储可从 SettingsService 恢复。
        final reloaded = DiaryScrollMemoryStore(
          settings: settings,
          observeLifecycle: false,
        );
        addTearDown(reloaded.dispose);
        expect(reloaded.positionOf('d-1')?.blockIndex, 25);
        expect(reloaded.positionOf('d-1')?.offset, 14);

        // 清空后内存与本地键一并清除。
        await store.clearAll();
        expect(store.positionOf('d-1'), isNull);
        expect(settings.diaryScrollPositionsRaw, isNull);
      },
    );

    test(
      'replace-all restore clears persisted scroll positions even on cold start before store initialization',
      () async {
        final fixture = await BackupTestFixture.create();
        addTearDown(fixture.dispose);
        await fixture.seedCurrentData();

        final cachedRaw = DiaryScrollPositions.empty
            .put(
              'd-existing',
              DiaryScrollPosition.block(blockIndex: 18, offset: 40),
            )
            .encode();
        await fixture.settings.setDiaryScrollPositionsRaw(cachedRaw);
        expect(fixture.settings.diaryScrollPositionsRaw, isNotNull);

        final incoming = await fixture.capturePayload();
        final zip = await fixture.writeZip(incoming);

        // 覆盖恢复失败回滚时，不应误删原设备的滚动位置缓存。
        await fixture.database.customStatement('''
CREATE TRIGGER reject_scroll_restore BEFORE INSERT ON diaries
BEGIN SELECT RAISE(ABORT, 'forced restore failure'); END;
''');
        await expectLater(fixture.import(zip), throwsA(anything));
        expect(fixture.settings.diaryScrollPositionsRaw, cachedRaw);

        // 恢复成功后（全程未实例化 DiaryScrollMemoryStore），本机滚动缓存须被无条件清除。
        await fixture.database.customStatement(
          'DROP TRIGGER reject_scroll_restore',
        );
        await fixture.import(zip);
        expect(fixture.settings.diaryScrollPositionsRaw, isNull);
      },
    );
  });
}
