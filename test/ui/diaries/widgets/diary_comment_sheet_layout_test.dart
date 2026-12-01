import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/diaries/controllers/diary_comment_images_controller.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_image_strip.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_sheet_parts.dart';

import '../../../support/expressive_test_theme.dart';

/// 写留言面板在不同屏高、软键盘高度与底部系统导航栏下的布局兜底：
/// 底部操作行（添加图片 / 取消 / 保存）与选图提示必须固定在滚动区外，
/// 始终落在键盘或导航栏之上且可直接点按。
void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('jotsy_comment_layout_');
  });
  tearDown(() => root.delete(recursive: true));

  Future<({AppLocalizations l10n, Future<DiaryCommentDraft?> result})>
  openSheet(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = Brightness.light,
    AppGlassStyle? glass,
    FakeViewPadding viewPadding = const FakeViewPadding(top: 36, bottom: 24),
    FakeViewPadding viewInsets = FakeViewPadding.zero,
    DiaryCommentImagesController? imagesController,
  }) async {
    final effectiveBottomPadding = (viewPadding.bottom - viewInsets.bottom)
        .clamp(0.0, double.infinity);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..viewPadding = viewPadding
      ..padding = FakeViewPadding(
        left: viewPadding.left,
        top: viewPadding.top,
        right: viewPadding.right,
        bottom: effectiveBottomPadding,
      )
      ..viewInsets = viewInsets;
    addTearDown(tester.view.reset);

    late Future<DiaryCommentDraft?> result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (BuildContext context, Widget? child) => glass == null
              ? child!
              : AppGlassScope(style: glass, child: child!),
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: TextButton(
                onPressed: () => result = showDiaryCommentSheet(
                  context,
                  title: 'Write comment · 3 days later',
                  moodOptions: SettingsService.defaultMoodOptions,
                  imagesController: imagesController,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n = tester.element(find.byType(DiaryCommentSheet)).l10n;
    return (l10n: l10n, result: result);
  }

  void expectActionsAbove(
    WidgetTester tester,
    AppLocalizations l10n, {
    required double minTop,
    required double maxBottom,
  }) {
    final finders = <Finder>[
      find.byType(DiaryCommentAddImagesButton),
      find.widgetWithText(TextButton, l10n.commonCancel),
      find.widgetWithText(FilledButton, l10n.commonSave),
    ];
    for (final finder in finders) {
      final rect = tester.getRect(finder);
      expect(rect.top, greaterThanOrEqualTo(minTop));
      expect(rect.bottom, lessThanOrEqualTo(maxBottom));
    }
  }

  testWidgets(
    'action buttons stay above a tall keyboard on compact phones even after '
    'multiline input',
    (tester) async {
      const screen = Size(360, 780);
      const keyboard = 350.0;
      final opened = await openSheet(
        tester,
        size: screen,
        viewPadding: const FakeViewPadding(top: 36, bottom: 24),
        viewInsets: const FakeViewPadding(bottom: keyboard),
      );
      final l10n = opened.l10n;
      final keyboardTop = screen.height - keyboard;

      expectActionsAbove(tester, l10n, minTop: 36, maxBottom: keyboardTop);

      // 连续输入 8 行撑满输入框后，底部操作栏仍固定在键盘上方且可直接点按保存。
      final multiline = List<String>.generate(
        8,
        (i) => 'Line ${i + 1}',
      ).join('\n');
      await tester.enterText(
        find.descendant(
          of: find.byType(DiaryCommentSheet),
          matching: find.byType(TextField),
        ),
        multiline,
      );
      await tester.pumpAndSettle();
      expectActionsAbove(tester, l10n, minTop: 36, maxBottom: keyboardTop);

      await tester.tap(find.widgetWithText(FilledButton, l10n.commonSave));
      await tester.pumpAndSettle();
      final draft = await opened.result;
      expect(draft, isNotNull);
      expect(draft!.content, multiline);
    },
  );

  testWidgets(
    'glass dark sheet keeps action buttons and pick notice above the keyboard '
    'after adding images',
    (tester) async {
      const screen = Size(360, 760);
      const keyboard = 340.0;
      final images = DiaryCommentImagesController(
        picker: () async => <PlatformFile>[
          for (var i = 0; i < 10; i++)
            PlatformFile(name: 'img_$i.jpg', size: 1, path: '/picked/$i.jpg'),
        ],
        importer: (file) async => '${root.path}/${file.name}',
        discarder: (_) async {},
      );
      addTearDown(images.dispose);

      final opened = await openSheet(
        tester,
        size: screen,
        brightness: Brightness.dark,
        glass: const AppGlassStyle(mode: AppGlassMode.glass),
        viewPadding: const FakeViewPadding(top: 36, bottom: 24),
        viewInsets: const FakeViewPadding(bottom: keyboard),
        imagesController: images,
      );
      final l10n = opened.l10n;
      final keyboardTop = screen.height - keyboard;

      await tester.tap(find.byType(DiaryCommentAddImagesButton));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryCommentImageStrip), findsOneWidget);
      expect(find.byType(DiaryCommentPickNotice), findsOneWidget);

      final noticeRect = tester.getRect(find.byType(DiaryCommentPickNotice));
      expect(noticeRect.bottom, lessThanOrEqualTo(keyboardTop));
      expectActionsAbove(tester, l10n, minTop: 36, maxBottom: keyboardTop);
    },
  );

  testWidgets(
    'action buttons clear the bottom system navigation bar when the keyboard '
    'is hidden',
    (tester) async {
      const screen = Size(360, 780);
      const navBar = 48.0;
      final opened = await openSheet(
        tester,
        size: screen,
        viewPadding: const FakeViewPadding(top: 36, bottom: navBar),
        viewInsets: FakeViewPadding.zero,
      );

      expectActionsAbove(
        tester,
        opened.l10n,
        minTop: 36,
        maxBottom: screen.height - navBar,
      );
    },
  );

  testWidgets(
    'action buttons stay above the keyboard as viewInsets grows after opening',
    (tester) async {
      const screen = Size(360, 780);
      const viewPadding = FakeViewPadding(top: 36, bottom: 24);
      final opened = await openSheet(
        tester,
        size: screen,
        viewPadding: viewPadding,
        viewInsets: FakeViewPadding.zero,
      );

      for (final inset in <double>[120, 260, 360]) {
        tester.view
          ..viewInsets = FakeViewPadding(bottom: inset)
          ..padding = FakeViewPadding(
            top: viewPadding.top,
            bottom: (viewPadding.bottom - inset).clamp(0.0, double.infinity),
          );
        await tester.pump(const Duration(milliseconds: 16));
        expectActionsAbove(
          tester,
          opened.l10n,
          minTop: 36,
          maxBottom: screen.height - inset,
        );
      }
    },
  );

  testWidgets(
    'very short landscape viewport scrolls actions with the form so the text '
    'field stays usable without overflow',
    (tester) async {
      const screen = Size(800, 400);
      for (final keyboard in <double>[250, 264]) {
        final opened = await openSheet(
          tester,
          size: screen,
          viewPadding: const FakeViewPadding(top: 24, bottom: 0),
          viewInsets: FakeViewPadding(bottom: keyboard),
        );
        expect(tester.takeException(), isNull);

        final scroll = find.descendant(
          of: find.byType(DiaryCommentSheet),
          matching: find.byType(SingleChildScrollView),
        );
        final field = find.descendant(
          of: find.byType(DiaryCommentSheet),
          matching: find.byType(TextField),
        );
        final expectedViewport = screen.height - 24 - 48 - keyboard;
        final scrollRect = tester.getRect(scroll);
        expect(scrollRect.height, closeTo(expectedViewport, 1));

        // 滚到输入框后，整个可用视口都留给输入框而不是被固定底栏挤成 0～2dp。
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        final visibleField = tester.getRect(field).intersect(scrollRect);
        expect(visibleField.height, closeTo(expectedViewport, 1));

        await tester.enterText(field, 'Landscape note $keyboard');
        await tester.pumpAndSettle();

        // 底部操作行随表单滚入视口后仍可正常保存。
        final saveButton = find.widgetWithText(
          FilledButton,
          opened.l10n.commonSave,
        );
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(saveButton).bottom,
          lessThanOrEqualTo(screen.height - keyboard),
        );
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        final draft = await opened.result;
        expect(draft?.content, 'Landscape note $keyboard');
      }
    },
  );

  testWidgets(
    'switching between pinned and scrollable footer keeps text focus and '
    'input intact',
    (tester) async {
      const screen = Size(800, 400);
      const viewPadding = FakeViewPadding(top: 24, bottom: 16);
      final opened = await openSheet(
        tester,
        size: screen,
        viewPadding: viewPadding,
        viewInsets: FakeViewPadding.zero,
      );
      final field = find.descendant(
        of: find.byType(DiaryCommentSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, 'Keep focus');
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

      // 键盘从 0 升到 250 / 264 跨过切换阈值再降回 0：焦点与文字不丢、不溢出。
      for (final inset in <double>[120, 250, 264, 0]) {
        tester.view
          ..viewInsets = FakeViewPadding(bottom: inset)
          ..padding = FakeViewPadding(
            top: viewPadding.top,
            bottom: (viewPadding.bottom - inset).clamp(0.0, double.infinity),
          );
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        expect(tester.widget<TextField>(field).controller!.text, 'Keep focus');
      }

      expectActionsAbove(
        tester,
        opened.l10n,
        minTop: 24,
        maxBottom: screen.height - viewPadding.bottom,
      );
    },
  );
}
