import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_media.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_media_edit.dart';
import 'package:node_diary/core/database/mind_map/mind_map_blocks.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_image.dart';
import 'package:node_diary/core/database/mind_map/mind_map_ops.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/core/services/diary_media_references.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_media_refs.dart';

/// 导图节点图片数据模型与托管媒体全链路（扫描、路径重绑、存储管理安全移除、
/// 媒体回收引用识别、局域网同步路径归一与还原）（#542）。
void main() {
  test('MindMapNodeImage decodes tolerantly and preserves unknown keys', () {
    expect(MindMapNodeImage.tryDecode(null), isNull);
    expect(MindMapNodeImage.tryDecode('bad'), isNull);
    expect(MindMapNodeImage.tryDecode(<String, Object?>{'url': '  '}), isNull);

    final decoded = MindMapNodeImage.tryDecode(<String, Object?>{
      'url': '/data/diary_images/media_1/pic.jpg',
      'w': 800,
      'h': 2600,
      'futureFlag': true,
    })!;
    expect(decoded.url, '/data/diary_images/media_1/pic.jpg');
    expect(decoded.width, 800);
    expect(decoded.height, 2600);
    expect(decoded.isLongImage, isTrue);
    expect(decoded.toJson(), <String, Object?>{
      'futureFlag': true,
      'url': '/data/diary_images/media_1/pic.jpg',
      'w': 800,
      'h': 2600,
    });
  });

  test('diary_blocks_media scans, rewrites, and trims mind map node images '
      'without removing the mind map block', () async {
    var map = MindMapDocument.blank(text: 'Diary');
    final (d1, childA) = MindMapOps.addChild(map, map.root.id, text: 'Photo A');
    final (d2, childB) = MindMapOps.addChild(d1, d1.root.id, text: 'Photo B');
    map = MindMapOps.setImage(
      d2,
      childA!,
      const MindMapNodeImage(
        url: '/old/diary_images/media_a/a.jpg',
        width: 1200,
        height: 900,
        extra: <String, Object?>{'caption': 'keep'},
      ),
    );
    map = MindMapOps.setImage(
      map,
      childB!,
      const MindMapNodeImage(
        url: '/old/diary_images/media_b/b.jpg',
        width: 600,
        height: 600,
      ),
    );

    final blockDoc = mindMapDiaryDocument(map);
    final raw = encodeDiaryBlocks(blockDoc);

    // 正文媒体扫描（备份、存储管理、画廊、AI 视觉）按先序提取全部导图图片。
    expect(extractDiaryImageSources(raw).toList(), <String>[
      '/old/diary_images/media_a/a.jpg',
      '/old/diary_images/media_b/b.jpg',
    ]);

    // 媒体回收引用识别与局域网同步路径归一 / 还原自动覆盖导图节点图片。
    final refs = DiaryMediaReferences(<String>[raw]);
    expect(refs.contains('diary_images/media_a/a.jpg'), isTrue);
    expect(refs.contains('diary_images/media_b/b.jpg'), isTrue);

    final normalized = syncNormalizeMediaRefs(blockDoc);
    final rebound =
        syncRebindMediaRefs(normalized, '/new_root') as Map<String, Object?>;
    final reboundMap = storedDiaryMindMapPage(encodeDiaryBlocks(rebound))!;
    expect(mindMapImagePaths(reboundMap), <String>[
      '/new_root/diary_images/media_a/a.jpg',
      '/new_root/diary_images/media_b/b.jpg',
    ]);

    // 路径改写（备份恢复 / 迁移 / 压缩 / 去重合并）原地更新并保留宽高与未知键。
    final editable = decodeStoredDiaryBlocks(raw);
    await rewriteDiaryBlocksMediaPaths(editable, (kind, path) async {
      expect(kind, DiaryBlockMediaKind.image);
      return path.replaceFirst('/old/', '/migrated/');
    });
    final migratedMap = storedDiaryMindMapPage(encodeDiaryBlocks(editable))!;
    final migratedA = mindMapImageOf(migratedMap.index[childA]!)!;
    expect(migratedA.url, '/migrated/diary_images/media_a/a.jpg');
    expect(migratedA.width, 1200);
    expect(migratedA.height, 900);
    expect(migratedA.extra['caption'], 'keep');

    // 存储管理删除单张图片时，只清掉对应节点的 image，导图与文字完整保留。
    final removed = removeDiaryBlocksMedia(
      editable,
      (kind, path) => path.endsWith('media_a/a.jpg'),
    );
    expect(removed, 1);
    final afterDelete = storedDiaryMindMapPage(encodeDiaryBlocks(editable))!;
    expect(afterDelete.index[childA]!.text, 'Photo A');
    expect(afterDelete.index[childA]!.image, isNull);
    expect(
      mindMapImageOf(afterDelete.index[childB]!)?.url,
      '/migrated/diary_images/media_b/b.jpg',
    );
  });

  test('mindMapIsBlank treats a root with only an image as non-blank', () {
    final blank = MindMapDocument.blank();
    expect(mindMapIsBlank(blank), isTrue);
    final withImage = MindMapOps.setImage(
      blank,
      blank.root.id,
      const MindMapNodeImage(url: '/data/diary_images/media_1/only.png'),
    );
    expect(mindMapIsBlank(withImage), isFalse);
    expect(mindMapHasOnlyRoot(withImage), isFalse);
  });
}
