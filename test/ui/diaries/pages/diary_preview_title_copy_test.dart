import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_presets.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_resolved_style.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_paragraph_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_header.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_meta.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_selection_area.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_text_context_menu_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

var _idSeed = 0;

DiaryWithTags _diary({
  String title = '纸书心情色标题',
  String content = '[{"insert":"正文第一段文字内容\\n"}]',
  String text = '正文第一段文字内容',
}) {
  final created = DateTime(2025, 4, 12, 10, 0);
  return DiaryWithTags(
    diary: Diary(
      id: _idSeed,
      diaryId: 'preview-title-copy-${_idSeed++}',
      title: title,
      content: content,
      contentText: text,
      metadata:
          '{"context":{"moodEmoji":"😊","energyLevel":4,"location":"书房","weather":"晴","weatherIconCode":"100"}}',
      createdAt: created,
      updatedAt: created.add(const Duration(hours: 2)),
      isArchived: false,
      isPinned: false,
      isDeleted: false,
    ),
    tags: const <Tag>[Tag(id: 1, name: '读书', color: 0xFF4CAF50)],
  );
}

class _PendingDetailDatabase extends AppDatabase {
  _PendingDetailDatabase() : super.forTesting(NativeDatabase.memory());

  @override
  Future<DiaryWithTags?> getDiaryWithTagsByDiaryId(String diaryId) =>
      Completer<DiaryWithTags?>().future;
}

DiaryPreviewStyle _paperMoodStyle() {
  final paper = DiaryPreviewPresets.styleOf(DiaryPreviewPresetId.paper);
  return paper.copyWith(
    page: paper.page.copyWith(colorSeed: DiaryPreviewColorSeed.mood),
  );
}

Future<void> _pumpPreview(
  WidgetTester tester, {
  required DiaryPreviewStyle style,
  DiaryPreviewBehavior behavior = DiaryPreviewBehavior.defaults,
  Brightness brightness = Brightness.light,
  DiaryWithTags? detail,
  Size screenSize = const Size(1280, 800),
}) async {
  tester.view.physicalSize = screenSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);

  final encoded = DiaryPreviewSettings(
    current: style,
    behavior: behavior,
  ).encode();
  SharedPreferences.setMockInitialValues(<String, Object>{
    'app.settings.diary_preview_style': ?encoded,
  });
  final settings = await SettingsService.create();
  final database = _PendingDetailDatabase();
  addTearDown(database.close);
  final entry = detail ?? _diary();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
      child: MaterialApp(
        theme: expressiveTestTheme(brightness),
        locale: const Locale('zh'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          ...AppLocalizations.localizationsDelegates,
          af.AppFlowyEditorLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: DiaryPreviewPage(
          diaryId: entry.diary.diaryId,
          initialDetail: entry,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _sendPrimaryShortcut(
  WidgetTester tester,
  LogicalKeyboardKey key,
) async {
  final modifier = AppPlatform.isMacOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

Future<void> _mouseDrag(
  WidgetTester tester,
  int pointerId,
  Offset start,
  Offset end, {
  int steps = 4,
}) async {
  final pointer = TestPointer(pointerId, PointerDeviceKind.mouse);
  tester.binding.handlePointerEvent(pointer.down(start));
  for (var i = 1; i <= steps; i++) {
    tester.binding.handlePointerEvent(
      pointer.move(Offset.lerp(start, end, i / steps)!),
    );
  }
  tester.binding.handlePointerEvent(pointer.up());
  await tester.pumpAndSettle();
}

void _mouseClick(WidgetTester tester, int pointerId, Offset position) {
  final pointer = TestPointer(pointerId, PointerDeviceKind.mouse);
  tester.binding.handlePointerEvent(pointer.down(position));
  tester.binding.handlePointerEvent(pointer.up());
}

void _mouseRightClick(WidgetTester tester, int pointerId, Offset position) {
  final pointer = TestPointer(pointerId, PointerDeviceKind.mouse);
  tester.binding.handlePointerEvent(
    pointer.down(position, buttons: kSecondaryMouseButton),
  );
  tester.binding.handlePointerEvent(pointer.up());
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  String? copied;

  setUp(() {
    copied = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets(
    'paper + mood preview selects centered title from outer gutters and padding, copies via shortcut, and syncs selection highlight in light and dark themes',
    (tester) async {
      final style = _paperMoodStyle();
      for (final brightness in Brightness.values) {
        await _pumpPreview(tester, style: style, brightness: brightness);

        final titleFinder = find.text('纸书心情色标题');
        final titleRect = tester.getRect(titleFinder);
        final titleElement = tester.element(titleFinder);

        // 选区高亮色跟随“心情色 + 纸书”页面主题，而非外层应用主题。
        final appTheme = expressiveTestTheme(brightness);
        final expectedResolved = DiaryPreviewResolvedStyle.resolve(
          style: style,
          appTheme: appTheme,
          appSeed: appTheme.colorScheme.primary,
          screenSize: const Size(1280, 800),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
          moodEmoji: '😊',
        );
        expect(
          DefaultSelectionStyle.of(titleElement).selectionColor,
          expectedResolved.theme.colorScheme.primary.withValues(alpha: 0.40),
        );

        // 1. 从宽屏 640dp 限宽列外的左侧大留白起手拖过居中标题并 Ctrl/⌘+C。
        copied = null;
        await _mouseDrag(
          tester,
          10,
          Offset(120, titleRect.center.dy),
          Offset(titleRect.right + 80, titleRect.center.dy),
        );
        await _sendPrimaryShortcut(tester, LogicalKeyboardKey.keyC);
        expect(copied, '纸书心情色标题');

        // 2. 从标题上方留白（topPadding）起手斜拖过标题并 Ctrl/⌘+C。
        copied = null;
        await _mouseDrag(
          tester,
          12,
          Offset(titleRect.left, titleRect.top - 8),
          Offset(titleRect.right, titleRect.bottom + 4),
        );
        await _sendPrimaryShortcut(tester, LogicalKeyboardKey.keyC);
        expect(copied, '纸书心情色标题');

        // 3. 单击标题聚焦后按 Ctrl/⌘+A 再按 Ctrl/⌘+C：全选并复制标题，不误选正文。
        copied = null;
        _mouseClick(tester, 14, titleRect.center);
        await tester.pumpAndSettle();
        await _sendPrimaryShortcut(tester, LogicalKeyboardKey.keyA);
        await _sendPrimaryShortcut(tester, LogicalKeyboardKey.keyC);
        expect(copied, '纸书心情色标题');

        // 4. 在正文上拖选并 Ctrl/⌘+C：正文复制正常，且会清空旧标题选区。
        copied = null;
        final bodyRect = tester.getRect(find.byType(DiaryParagraphBlock).first);
        await _mouseDrag(
          tester,
          16,
          bodyRect.centerLeft + const Offset(4, 0),
          bodyRect.centerLeft + const Offset(96, 0),
        );
        await _sendPrimaryShortcut(tester, LogicalKeyboardKey.keyC);
        expect(copied, isNotNull);
        expect(copied, isNot('纸书心情色标题'));
        expect(copied, isNotEmpty);

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'right-clicking a selected preview title opens the context menu and copies the title',
    (tester) async {
      await _pumpPreview(tester, style: _paperMoodStyle());

      final titleRect = tester.getRect(find.text('纸书心情色标题'));
      await _mouseDrag(
        tester,
        20,
        Offset(120, titleRect.center.dy),
        Offset(titleRect.right + 40, titleRect.center.dy),
      );

      _mouseRightClick(tester, 22, titleRect.center);
      await tester.pumpAndSettle();

      expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);

      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();

      expect(copied, '纸书心情色标题');
      expect(find.byType(AppTextContextMenuPanel), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'disabling textSelection removes title AppSelectionArea and prevents keyboard copying',
    (tester) async {
      await _pumpPreview(
        tester,
        style: _paperMoodStyle(),
        behavior: const DiaryPreviewBehavior(textSelection: false),
      );

      expect(
        find.descendant(
          of: find.byType(DiaryPreviewTitle),
          matching: find.byType(AppSelectionArea),
        ),
        findsNothing,
      );

      final titleRect = tester.getRect(find.text('纸书心情色标题'));
      await _mouseDrag(
        tester,
        30,
        Offset(120, titleRect.center.dy),
        Offset(titleRect.right + 40, titleRect.center.dy),
      );
      await _sendPrimaryShortcut(tester, LogicalKeyboardKey.keyC);
      expect(copied, isNull);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'expanding title bottom hit area preserves exact spacing to meta, divider, and body without intruding on body selection',
    (tester) async {
      // 1. 信息栏在标题下方：标题底缘到信息栏顶缘严格保持 10dp。
      await _pumpPreview(
        tester,
        style: _paperMoodStyle(),
        screenSize: const Size(400, 800),
      );
      final titleRect1 = tester.getRect(find.text('纸书心情色标题'));
      final metaRect = tester.getRect(find.byType(DiaryPreviewMeta));
      expect(metaRect.top - titleRect1.bottom, closeTo(10, 0.01));

      // 2. 信息栏在上方 + 开启分隔线（bodyGap=18）：线上下各保持 18dp。
      await _pumpPreview(
        tester,
        style: const DiaryPreviewStyle(
          title: DiaryPreviewTitleStyle(divider: true, bodyGap: 18),
          meta: DiaryPreviewMetaStyle(
            position: DiaryPreviewMetaPosition.aboveTitle,
          ),
        ),
        screenSize: const Size(400, 800),
      );
      final titleRectDivider = tester.getRect(find.text('纸书心情色标题'));
      final dividerRect = tester.getRect(
        find.descendant(
          of: find.byType(DiaryPreviewTitleDivider),
          matching: find.byType(ColoredBox),
        ),
      );
      final bodyTopDivider = tester
          .getTopLeft(find.byType(DiaryParagraphBlock).first)
          .dy;
      expect(dividerRect.top - titleRectDivider.bottom, closeTo(18, 0.01));
      expect(bodyTopDivider - dividerRect.bottom, closeTo(18, 0.01));

      // 3. 信息栏在末尾且无分隔线、最小 bodyGap=8：标题底缘到正文严格保持 8dp，
      // 且从标题下热区（bottomPadding，位于文字下方对应行尾偏移）向左回拖仍只
      // 选中标题、不误选正文。
      await _pumpPreview(
        tester,
        style: const DiaryPreviewStyle(
          title: DiaryPreviewTitleStyle(bodyGap: 8),
          meta: DiaryPreviewMetaStyle(position: DiaryPreviewMetaPosition.end),
        ),
        screenSize: const Size(1280, 800),
      );
      final titleRect2 = tester.getRect(find.text('纸书心情色标题'));
      final bodyTop = tester
          .getTopLeft(find.byType(DiaryParagraphBlock).first)
          .dy;
      expect(bodyTop - titleRect2.bottom, closeTo(8, 0.01));

      copied = null;
      await _mouseDrag(
        tester,
        40,
        Offset(titleRect2.right, titleRect2.bottom + 2),
        Offset(titleRect2.left, titleRect2.center.dy),
      );
      await _sendPrimaryShortcut(tester, LogicalKeyboardKey.keyC);
      expect(copied, '纸书心情色标题');

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
