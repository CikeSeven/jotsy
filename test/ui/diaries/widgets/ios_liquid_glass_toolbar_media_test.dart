// 通过实际平台视图的首帧与增量状态选择来源，不直接执行菜单闭包。
// 导入只替换文件选择器，验证等待和取消时常驻行与旧通道的交接。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderUiKitView;
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_media_import_controller.dart';
import 'package:node_diary/ui/diaries/widgets/diary_floating_toolbar_surface.dart';
import 'package:node_diary/ui/diaries/widgets/diary_mobile_toolbar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_media_button.dart';
import 'package:node_diary/ui/widgets/expressive_loading_indicator.dart';

import '../../../support/diary_color_panel_harness.dart';
import '../../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _native = find.byType(UiKitView);
const _order = [
  DiaryToolbarItem.image,
  DiaryToolbarItem.video,
  DiaryToolbarItem.attachment,
];

List<Map> _menu(TestIosPlatformView row, String id) =>
    (row.item(id)['menu'] as List).cast<Map>();

bool _hitsButton(WidgetTester tester, Map item) {
  final point =
      tester.getRect(_native).centerLeft + Offset(item['centerX'] as double, 0);
  return tester
      .hitTestOnBinding(point)
      .path
      .any((entry) => entry.target is RenderUiKitView);
}

void main() {
  setUpAll(loadColorPanelFonts);
  late GlassIslandHarness harness;
  setUp(() => harness = GlassIslandHarness()..install());
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name} 下图片与视频只经 UIKit 来源菜单选择，附件仍直接导入', (
      tester,
    ) async {
      final picked = <DiaryMediaKind>[];
      final captured = <DiaryMediaKind>[];
      final panel = await pumpColorPanel(
        tester,
        order: _order,
        brightness: brightness,
        locale: brightness == Brightness.light
            ? const Locale('zh')
            : const Locale('en'),
        onMediaPressed: picked.add,
        onCameraPressed: captured.add,
        wrapToolbar: withDiaryToolbarPresence,
      );
      panel.editorFocus.requestFocus();
      await tester.pumpAndSettle();
      final row = harness.buttons.single;
      final l10n = tester.element(_native).l10n;
      expect(row.isToolbar, isTrue);
      expect(row.state['dark'], brightness == Brightness.dark);
      expect(find.byType(DiaryToolbarMediaSourceButton), findsNothing);
      expect(row.item('more')['menu'], isNull);
      expect(row.item('attachment')['menu'], isNull);
      final ids = <String>{};
      for (final (id, label, library, capture) in [
        (
          'image',
          l10n.diaryMediaTakePhoto,
          FontAwesomeIcons.images,
          FontAwesomeIcons.camera,
        ),
        (
          'video',
          l10n.diaryMediaRecordVideo,
          FontAwesomeIcons.film,
          FontAwesomeIcons.video,
        ),
      ]) {
        expect(row.item(id)['enabled'], isTrue);
        expect(_hitsButton(tester, row.item(id)), isTrue);
        final menu = _menu(row, id);
        expect(menu.map((item) => item['label']), [
          l10n.diaryMediaFromLibrary,
          label,
        ]);
        expect(menu.map((item) => item['codePoint']), [
          library.codePoint,
          capture.codePoint,
        ]);
        for (final item in menu) {
          expect(item['kind'], 'action');
          expect(item['enabled'], isTrue);
          expect(item['closeOnActivate'], isTrue);
          expect(ids.add(item['id'] as String), isTrue);
          await row.send('onAction', item['id']);
        }
        // 原生按钮本身只开菜单；按钮与菜单事件串线不得打开选择器。
        await row.send('onAction', id);
        await row.send('onMenuAction', id);
      }
      expect(picked, isEmpty);
      expect(captured, isEmpty);
      for (final id in ['image', 'video']) {
        await row.send('onMenuAction', _menu(row, id).first['id']);
        await row.send('onMenuAction', _menu(row, id).last['id']);
      }
      await row.send('onAction', 'attachment');
      expect(picked, [
        DiaryMediaKind.image,
        DiaryMediaKind.video,
        DiaryMediaKind.attachment,
      ]);
      expect(captured, [DiaryMediaKind.image, DiaryMediaKind.video]);
      expect(panel.editorFocus.hasFocus, isTrue);
    }, variant: _ios);
  }

  testWidgets('相同位置更换回调、禁用、撤销拍摄及卸载后，旧菜单都不能触发导入', (tester) async {
    final calls = <String>[];
    final editor = colorPanelController();
    Future<void> show(
      String version, {
      bool recording = false,
      bool picker = true,
      bool camera = true,
    }) => pumpGlassIsland(
      tester,
      DiaryFloatingToolbarSurface(
        child: DiaryFloatingToolbar(
          controller: editor,
          order: _order,
          recordingOpen: recording,
          onMediaPressed: picker
              ? (kind) => calls.add('$version:pick:${kind.name}')
              : null,
          onCameraPressed: camera
              ? (kind) => calls.add('$version:capture:${kind.name}')
              : null,
        ),
      ),
    );
    await show('A');
    final row = harness.buttons.single;
    final old = _menu(row, 'image');
    await show('B');
    final current = _menu(row, 'image');
    expect(current.last['id'], isNot(old.last['id']));
    await row.send('onMenuAction', old.last['id']);
    await row.send('onMenuAction', current.last['id']);
    expect(calls, ['B:capture:image']);
    Future<void> checkDisabled() async {
      final image = row.item('image');
      expect(image['enabled'], isFalse);
      expect(image['menu'], isNull);
      expect(_hitsButton(tester, image), isFalse);
      await row.send('onAction', 'image');
      await row.send('onMenuAction', current.first['id']);
      await row.send('onMenuAction', current.last['id']);
      expect(calls, ['B:capture:image']);
    }

    await show('recording', recording: true);
    await checkDisabled();
    await show('noPicker', picker: false);
    await checkDisabled();
    editor.readOnly = true;
    await show('readOnly');
    await checkDisabled();
    editor.readOnly = false;
    await show('direct', camera: false);
    expect(row.item('image')['menu'], isNull);
    await row.send('onMenuAction', current.last['id']);
    await row.send('onAction', 'image');
    await show('C');
    expect(harness.buttons.single, same(row));
    final latest = _menu(row, 'image').last['id'];
    await tester.pumpWidget(const SizedBox.shrink());
    await row.send('onMenuAction', latest);
    expect(calls, ['B:capture:image', 'direct:pick:image']);
  }, variant: _ios);

  testWidgets('常驻图片导入时整行回退显示加载动画，取消后恢复新菜单并丢弃旧事件', (tester) async {
    final editor = colorPanelController();
    final wait = Completer<void>();
    final imports = DiaryMediaImportController(
      picker: (kind) async {
        await wait.future;
        return null;
      },
    );
    addTearDown(imports.dispose);
    final captures = <DiaryMediaKind>[];
    late Future<DiaryMediaImportOutcome> result;
    await pumpGlassIsland(
      tester,
      DiaryFloatingToolbarSurface(
        child: DiaryFloatingToolbar(
          controller: editor,
          order: _order,
          mediaImportController: imports,
          onMediaPressed: (kind) {
            result = imports.pickAndInsert(
              controller: editor,
              kind: kind,
              isCurrent: () => true,
            );
          },
          onCameraPressed: captures.add,
        ),
      ),
    );
    final old = harness.buttons.single;
    final menu = _menu(old, 'image');
    await old.send('onMenuAction', menu.first['id']);
    // 尚未重建的同一帧也不能由另一项重新发起拍摄。
    await old.send('onMenuAction', menu.last['id']);
    expect(captures, isEmpty);
    await tester.pump();
    await tester.pump();
    expect(imports.activeKind, DiaryMediaKind.image);
    expect(tester.widget<UiKitView>(_native).viewType, glassIslandType);
    expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
    expect(find.byType(DiaryToolbarMediaSourceButton), findsNWidgets(2));
    await old.send('onMenuAction', menu.last['id']);
    wait.complete();
    // 取消导入时还要等正文事务流解除订阅；仅推进动画时钟会一直等加载指示器。
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(imports.isBusy, isFalse);
    expect(await result, DiaryMediaImportOutcome.cancelled);
    await tester.pumpAndSettle();
    expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
    final row = harness.buttons.last;
    expect(row, isNot(same(old)));
    await row.send('onMenuAction', menu.last['id']);
    await row.send('onMenuAction', _menu(row, 'video').last['id']);
    expect(captures, [DiaryMediaKind.video]);
  }, variant: _ios);
}
