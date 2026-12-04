import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/sections/diaries_list_section.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:node_diary/ui/widgets/qweather_icon.dart';

import '../../../support/expressive_test_theme.dart';

var _idSeed = 0;

/// 每个用例用新的 id：卡片派生数据按 (diaryId, updatedAt) 全局缓存。
DiaryWithTags _diary({
  String title = '卡片标题',
  String text = '正文摘要的内容',
  String? cover,
  List<String> images = const <String>[],
  String metadata = '{"context":{"moodEmoji":"😊","weatherIconCode":"100"}}',
  bool pinned = false,
  bool locked = false,
  List<Tag> tags = const <Tag>[Tag(id: 1, name: '生活', color: 0xFF4CAF50)],
}) {
  final now = DateTime.now();
  final id = 'style_${_idSeed++}';
  final embeds = images.map((image) => '{"insert":{"image":"$image"}},').join();
  return DiaryWithTags(
    diary: Diary(
      id: _idSeed,
      diaryId: id,
      title: title,
      content: '[$embeds{"insert":${jsonEncode('$text\n')}}]',
      contentText: text,
      metadata: metadata,
      cover: cover,
      createdAt: DateTime(2026, 3, 2, 9, 30),
      updatedAt: DateTime(2026, 3, 2, 9, 30),
      isArchived: false,
      isPinned: pinned,
      isDeleted: false,
      capsuleLockedAt: locked ? now : null,
      capsuleUnlockAt: locked ? now.add(const Duration(days: 30)) : null,
    ),
    tags: tags,
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required List<DiaryWithTags> diaries,
  DiaryCardStyle style = DiaryCardStyle.defaults,
  DiaryLayoutMode layout = DiaryLayoutMode.list,
  Brightness brightness = Brightness.light,
  Set<String> selected = const <String>{},
  bool selectionMode = false,
  bool opensLockedCapsulePage = true,
  void Function(DiaryWithTags diary)? onOpen,
  List<String> highlightTerms = const <String>[],
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: expressiveTestTheme(brightness),
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: CustomScrollView(
          slivers: <Widget>[
            DiariesListSection(
              diaries: diaries,
              layoutMode: layout,
              selectedDiaryIds: selected,
              isSelectionMode: selectionMode,
              maxVisibleTags: 3,
              onOpenEditor: (diary, _, _) {
                onOpen?.call(diary);
              },
              onToggleSelection: (_, _) {},
              cardStyle: style,
              opensLockedCapsulePage: opensLockedCapsulePage,
              highlightTerms: highlightTerms,
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

DiaryCardStyle _listMode(DiaryCardModeStyle Function(DiaryCardModeStyle) f) =>
    DiaryCardStyle.defaults.withMode(
      DiaryCardMode.list,
      f(DiaryCardModeStyle.listDefaults),
    );

Finder _icon(FaIconData icon) => find.byWidgetPredicate(
  (widget) => widget is FaIcon && widget.icon?.codePoint == icon.codePoint,
);

void main() {
  group('cover positions', () {
    testWidgets('end cover sits after the text', (tester) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(cover: '/cover.png')],
        style: _listMode(
          (m) => m.copyWith(coverPosition: DiaryCardCoverPosition.end),
        ),
      );
      expect(tester.takeException(), isNull);
      final image = tester.getRect(find.byType(Image));
      final title = tester.getRect(find.text('卡片标题'));
      expect(image.left, greaterThan(title.right));
      expect(
        tester.widget<ImageHero>(find.byType(ImageHero)).borderRadius,
        BorderRadius.circular(16),
      );
    });

    testWidgets('top cover spans the card with top-rounded corners', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(cover: '/cover.png')],
        style: _listMode(
          (m) => m.copyWith(coverPosition: DiaryCardCoverPosition.top),
        ),
      );
      expect(tester.takeException(), isNull);
      final image = tester.getRect(find.byType(Image));
      final title = tester.getRect(find.text('卡片标题'));
      expect(image.height, 160);
      expect(image.bottom, lessThanOrEqualTo(title.top));
      expect(
        tester.widget<ImageHero>(find.byType(ImageHero)).borderRadius,
        const BorderRadius.vertical(top: Radius.circular(24)),
      );
    });

    testWidgets('inset top cover keeps its own rounded corners', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(cover: '/cover.png')],
        style: _listMode(
          (m) => m.copyWith(
            coverPosition: DiaryCardCoverPosition.top,
            coverInset: true,
            coverRadius: 10,
          ),
        ),
      );
      expect(
        tester.widget<ImageHero>(find.byType(ImageHero)).borderRadius,
        BorderRadius.circular(10),
      );
    });

    testWidgets('background cover puts the text on a panel over the photo', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(cover: '/cover.png')],
        style: _listMode(
          (m) => m.copyWith(coverPosition: DiaryCardCoverPosition.background),
        ),
      );
      expect(tester.takeException(), isNull);
      final image = tester.getRect(find.byType(Image));
      final title = tester.getRect(find.text('卡片标题'));
      expect(image.height, greaterThanOrEqualTo(160));
      expect(image.contains(title.center), isTrue);
    });

    testWidgets('hidden cover renders no image', (tester) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(cover: '/cover.png')],
        style: _listMode(
          (m) => m.copyWith(coverPosition: DiaryCardCoverPosition.hidden),
        ),
      );
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('collage shows three photos with one shared element', (
      tester,
    ) async {
      final style = _listMode(
        (m) => m.copyWith(coverPosition: DiaryCardCoverPosition.top),
      );
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(images: const <String>['/a.png', '/b.png', '/c.png']),
        ],
        style: style.copyWith(content: style.content.copyWith(collage: true)),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNWidgets(3));
      expect(find.byType(ImageHero), findsOneWidget);
    });

    testWidgets('first body photo stops being the cover when turned off', (
      tester,
    ) async {
      final style = DiaryCardStyle.defaults.copyWith(
        content: const DiaryCardContentStyle(firstImageCover: false),
      );
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(images: const <String>['/a.png']),
        ],
        style: style,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNothing);
      expect(find.byType(ImageHero), findsNothing);

      // 手动设置的封面照常显示。
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(cover: '/cover.png', images: const <String>['/a.png']),
        ],
        style: style,
      );
      expect(find.byType(ImageHero), findsOneWidget);

      // 没设封面的日记改由“没有封面时”的占位顶上，也不拼贴正文图片。
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(images: const <String>['/a.png', '/b.png', '/c.png']),
        ],
        style: style.copyWith(
          content: style.content.copyWith(
            coverFallback: DiaryCardCoverFallback.dateBlock,
            collage: true,
          ),
          list: style.list.copyWith(coverPosition: DiaryCardCoverPosition.top),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNothing);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('placeholders fill the cover spot without a photo', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary()],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(
            coverFallback: DiaryCardCoverFallback.dateBlock,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('2'), findsOneWidget);
      expect(find.byType(ImageHero), findsNothing);

      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary()],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(
            coverFallback: DiaryCardCoverFallback.moodTile,
          ),
        ),
      );
      // 印章里一个、心情块里一个。
      expect(find.text('😊'), findsNWidgets(2));
    });

    testWidgets('mood and weather can sit on the cover', (tester) async {
      final style = _listMode(
        (m) => m.copyWith(metaPosition: DiaryCardMetaPosition.cover),
      );
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(cover: '/cover.png')],
        style: style,
      );
      final cover = tester.getRect(find.byType(Image));
      expect(cover.contains(tester.getCenter(find.text('😊'))), isTrue);

      // 没有封面时回到眉线。
      await _pump(tester, diaries: <DiaryWithTags>[_diary()], style: style);
      final eyebrow = tester.getRect(find.text('3月2日 · 周一'));
      expect(
        (tester.getCenter(find.text('😊')).dy - eyebrow.center.dy).abs(),
        lessThan(4),
      );
    });
  });

  // #289：手动填写的天气只存文字、没有和风图标编码，卡片曾因此整个不画天气。
  group('typed weather', () {
    const typedRain = '{"context":{"weather":"小雨"}}';

    String? resolvedAsset(WidgetTester tester) {
      final icon = tester.widget<QWeatherIcon>(find.byType(QWeatherIcon));
      return QWeatherIcon.iconUrl(icon.iconCode, weatherText: icon.weatherText);
    }

    testWidgets('weather text without an icon code still shows its icon', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(metadata: typedRain)],
      );
      expect(find.byType(QWeatherIcon), findsOneWidget);
      expect(resolvedAsset(tester), 'assets/weather_icons/qweather/305.svg');
    });

    testWidgets('typed weather can sit on the cover', (tester) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(cover: '/cover.png', metadata: typedRain),
        ],
        style: _listMode(
          (m) => m.copyWith(metaPosition: DiaryCardMetaPosition.cover),
        ),
      );
      final cover = tester.getRect(find.byType(Image));
      expect(
        cover.contains(tester.getCenter(find.byType(QWeatherIcon))),
        isTrue,
      );
    });

    testWidgets('unrecognized weather text falls back to the default icon', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(metadata: '{"context":{"weather":"好天气"}}'),
        ],
      );
      expect(resolvedAsset(tester), isNull);
      expect(_icon(FontAwesomeIcons.cloudSun), findsOneWidget);
    });

    testWidgets('hiding weather also hides typed weather', (tester) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(metadata: typedRain)],
        style: DiaryCardStyle.defaults.copyWith(
          meta: const DiaryCardMetaStyle(showWeather: false),
        ),
      );
      expect(find.byType(QWeatherIcon), findsNothing);
    });
  });

  group('content', () {
    testWidgets('block order changes the vertical order', (tester) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary()],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(
            blocks: <DiaryCardBlock>[
              DiaryCardBlock.preview,
              DiaryCardBlock.title,
              DiaryCardBlock.eyebrow,
              DiaryCardBlock.tags,
              DiaryCardBlock.footer,
            ],
          ),
        ),
      );
      final preview = tester.getRect(find.text('正文摘要的内容'));
      final title = tester.getRect(find.text('卡片标题'));
      final date = tester.getRect(find.text('3月2日 · 周一'));
      expect(preview.top, lessThan(title.top));
      expect(title.top, lessThan(date.top));
    });

    testWidgets('a hidden title moves the selection mark to the date line', (
      tester,
    ) async {
      final diary = _diary();
      await _pump(
        tester,
        diaries: <DiaryWithTags>[diary],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(showTitle: false),
        ),
        selected: <String>{diary.diary.diaryId},
        selectionMode: true,
      );
      expect(find.text('卡片标题'), findsNothing);
      final mark = tester.getCenter(_icon(FontAwesomeIcons.solidCircleCheck));
      final date = tester.getRect(find.text('3月2日 · 周一'));
      expect((mark.dy - date.center.dy).abs(), lessThan(6));
    });

    testWidgets('hiding title and date keeps the mark as an overlay', (
      tester,
    ) async {
      final diary = _diary(metadata: '{}');
      await _pump(
        tester,
        diaries: <DiaryWithTags>[diary],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(showTitle: false),
          meta: const DiaryCardMetaStyle(showDate: false),
        ),
        selected: <String>{diary.diary.diaryId},
        selectionMode: true,
      );
      expect(tester.takeException(), isNull);
      expect(_icon(FontAwesomeIcons.solidCircleCheck), findsOneWidget);
    });

    testWidgets('untitled entries use the first line as the title by default', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(title: '  ', text: '\n  台阶上的橘猫 \n晒着太阳\n眯着眼睛'),
        ],
      );
      expect(find.text('无标题'), findsNothing);
      final title = find.text('台阶上的橘猫');
      expect(title, findsOneWidget);
      // 摘要从第二行起，保留后续正文换行、不重复已当作标题的那一行。
      final preview = find.text('晒着太阳\n眯着眼睛');
      expect(preview, findsOneWidget);
      expect(
        tester.getRect(title).bottom,
        lessThanOrEqualTo(tester.getRect(preview).top),
      );
      // 用标题的字号，而不是摘要的。
      expect(
        tester.widget<Text>(title).style?.fontSize,
        greaterThan(tester.widget<Text>(preview).style?.fontSize ?? 0),
      );
    });

    testWidgets('a one-line untitled entry shows that line only once', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(title: '', text: '只有一行')],
      );
      expect(find.text('只有一行'), findsOneWidget);
      expect(find.text('无标题'), findsNothing);
    });

    testWidgets('untitled entries without text fall back to the placeholder', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(title: '', text: '')],
      );
      expect(find.text('无标题'), findsOneWidget);
    });

    testWidgets(
      'search hits only in the first line keep the second-line summary',
      (tester) async {
        await _pump(
          tester,
          diaries: <DiaryWithTags>[_diary(title: '', text: '橘猫\n晒着太阳')],
          highlightTerms: const <String>['橘猫'],
        );
        expect(find.textContaining('橘猫', findRichText: true), findsOneWidget);
        expect(find.textContaining('晒着太阳', findRichText: true), findsOneWidget);
      },
    );

    testWidgets('without the placeholder only untitled entries lose the line', (
      tester,
    ) async {
      final untitled = _diary(title: '');
      await _pump(
        tester,
        diaries: <DiaryWithTags>[untitled, _diary()],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(showUntitled: false),
        ),
        selected: <String>{untitled.diary.diaryId},
        selectionMode: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('无标题'), findsNothing);
      expect(find.text('卡片标题'), findsOneWidget);
      // 没有标题行的那篇把选择标记挂到日期行，且只有一个（不再叠加浮层）。
      final mark = tester.getCenter(_icon(FontAwesomeIcons.solidCircleCheck));
      final date = tester.getRect(find.text('3月2日 · 周一').first);
      expect((mark.dy - date.center.dy).abs(), lessThan(6));
    });

    testWidgets(
      'an untitled entry without a date line keeps the overlay mark',
      (tester) async {
        final diary = _diary(title: '', metadata: '{}');
        await _pump(
          tester,
          diaries: <DiaryWithTags>[diary],
          style: DiaryCardStyle.defaults.copyWith(
            content: const DiaryCardContentStyle(showUntitled: false),
            meta: const DiaryCardMetaStyle(showDate: false),
          ),
          selected: <String>{diary.diary.diaryId},
          selectionMode: true,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('无标题'), findsNothing);
        expect(_icon(FontAwesomeIcons.solidCircleCheck), findsOneWidget);
      },
    );

    testWidgets('locked capsules keep the untitled placeholder', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary(title: '', locked: true)],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(showUntitled: false),
        ),
      );
      expect(find.text('无标题'), findsOneWidget);
    });

    testWidgets('footer extras show location, word count and media', (
      tester,
    ) async {
      await _pump(
        tester,
        diaries: <DiaryWithTags>[
          _diary(
            // 新口径：汉字与全角标点各 1 字、英文按词，共 6 字（字符数是 14）。
            text: '一二三，Hello world',
            images: const <String>['/a.png', '/b.png'],
            metadata:
                '{"context":{"location":"西湖","energyLevel":3,"moodEmoji":"😊"}}',
          ),
        ],
        style: DiaryCardStyle.defaults.copyWith(
          meta: const DiaryCardMetaStyle(
            showLocation: true,
            showEnergy: true,
            showWordCount: true,
            showMedia: true,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('西湖'), findsOneWidget);
      expect(find.text('6 字'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(_icon(FontAwesomeIcons.locationDot), findsOneWidget);
    });

    testWidgets('tag styles change the chip decoration', (tester) async {
      Finder chipContainers() => find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xFF4CAF50).withValues(alpha: 0.08),
      );
      await _pump(tester, diaries: <DiaryWithTags>[_diary()]);
      expect(chipContainers(), findsOneWidget);
      await _pump(
        tester,
        diaries: <DiaryWithTags>[_diary()],
        style: DiaryCardStyle.defaults.copyWith(
          content: const DiaryCardContentStyle(
            tagStyle: DiaryCardTagStyle.plain,
          ),
        ),
      );
      expect(chipContainers(), findsNothing);
      expect(find.textContaining('生活', findRichText: true), findsOneWidget);
    });

    testWidgets(
      'multiline preview preserves line breaks while single-line collapses them',
      (tester) async {
        const body = '1. 买牛奶\n\n2. 取快递\n3. 整理周报';
        await _pump(
          tester,
          diaries: <DiaryWithTags>[_diary(title: '待办笔记', text: body)],
          style: _listMode((m) => m.copyWith(previewMaxLines: 6)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('1. 买牛奶\n2. 取快递\n3. 整理周报'), findsOneWidget);

        // 1 行摘要保持单行折叠，避免短首行后整行留白。
        await _pump(
          tester,
          diaries: <DiaryWithTags>[_diary(title: '待办笔记', text: body)],
          style: _listMode((m) => m.copyWith(previewMaxLines: 1)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('1. 买牛奶  2. 取快递 3. 整理周报'), findsOneWidget);
      },
    );

    for (final brightness in Brightness.values) {
      testWidgets(
        'background cover reserves headroom for corner indicators on tall cards in $brightness',
        (tester) async {
          final style =
              _listMode(
                (m) => m.copyWith(
                  coverPosition: DiaryCardCoverPosition.background,
                  coverHeight: 140,
                  previewMaxLines: 8,
                  metaPosition: DiaryCardMetaPosition.cover,
                ),
              ).copyWith(
                typography: const DiaryCardTypography(
                  titleScale: 1.3,
                  previewScale: 1.25,
                  metaScale: 1.25,
                ),
              );
          await _pump(
            tester,
            brightness: brightness,
            diaries: <DiaryWithTags>[
              _diary(
                title: '长卡片背景封面测试',
                text: List<String>.generate(
                  8,
                  (i) => '第 ${i + 1} 行记事内容，用来撑高背景封面卡片底板',
                ).join('\n'),
                cover: '/cover.png',
              ),
            ],
            style: style,
          );
          expect(tester.takeException(), isNull);
          final indicator = tester.getRect(find.text('😊'));
          final title = tester.getRect(find.text('长卡片背景封面测试'));
          final image = tester.getRect(find.byType(Image));
          expect(image.contains(indicator.center), isTrue);
          expect(image.contains(title.center), isTrue);
          expect(indicator.bottom, lessThan(title.top));
        },
      );
    }
  });

  group('surface', () {
    BoxDecoration surfaceDecoration(WidgetTester tester, DiaryWithTags diary) =>
        tester
                .widget<Container>(
                  find.byKey(
                    ValueKey<String>(
                      'diary_selection_surface_${diary.diary.diaryId}',
                    ),
                  ),
                )
                .decoration!
            as BoxDecoration;

    testWidgets('gradient and accent strip appear only when enabled', (
      tester,
    ) async {
      var diary = _diary();
      await _pump(tester, diaries: <DiaryWithTags>[diary]);
      expect(surfaceDecoration(tester, diary).gradient, isNull);
      expect(surfaceDecoration(tester, diary).color, isNotNull);

      diary = _diary();
      await _pump(
        tester,
        diaries: <DiaryWithTags>[diary],
        style: const DiaryCardStyle(
          surface: DiaryCardSurfaceStyle(
            gradient: true,
            accentBar: DiaryCardAccentBar.start,
            accentWidth: 5,
          ),
        ),
      );
      final decoration = surfaceDecoration(tester, diary);
      expect(decoration.gradient, isA<LinearGradient>());
      expect(decoration.color, isNull);
      final strip = find.byWidgetPredicate(
        (widget) =>
            widget is PositionedDirectional &&
            widget.width == 5 &&
            widget.child is ColoredBox,
      );
      expect(strip, findsOneWidget);
    });

    testWidgets('a zero-width border draws no outline at rest', (tester) async {
      final diary = _diary();
      await _pump(
        tester,
        diaries: <DiaryWithTags>[diary],
        style: const DiaryCardStyle(
          surface: DiaryCardSurfaceStyle(borderWidth: 0),
        ),
      );
      final surface = tester.widget<Container>(
        find.byKey(
          ValueKey<String>('diary_selection_surface_${diary.diary.diaryId}'),
        ),
      );
      expect((surface.foregroundDecoration! as BoxDecoration).border, isNull);
    });

    testWidgets('locked capsules ignore mood colors and stay sealed', (
      tester,
    ) async {
      final diary = _diary(
        locked: true,
        text: 'hidden content',
        metadata: '{"context":{"moodEmoji":"😭"}}',
      );
      await _pump(
        tester,
        diaries: <DiaryWithTags>[diary],
        style: const DiaryCardStyle(
          surface: DiaryCardSurfaceStyle(
            background: DiaryCardColorSpec(
              source: DiaryCardColorSource.mood,
              strength: 1,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('hidden content'), findsNothing);
      final context = tester.element(find.byType(DiariesListSection));
      expect(
        surfaceDecoration(tester, diary).color,
        Theme.of(context).colorScheme.surfaceContainerLowest,
      );
    });

    testWidgets('preview capsules open through the callback, not a page', (
      tester,
    ) async {
      final diary = _diary(locked: true);
      DiaryWithTags? opened;
      await _pump(
        tester,
        diaries: <DiaryWithTags>[diary],
        opensLockedCapsulePage: false,
        onOpen: (value) => opened = value,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(DiariesListSection),
          matching: find.byType(InkWell),
        ),
      );
      await tester.pumpAndSettle();
      expect(opened, same(diary));
    });
  });

  testWidgets('waterfall honors the column count and side margin', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final diaries = <DiaryWithTags>[_diary(), _diary(), _diary()];
    await _pump(
      tester,
      diaries: diaries,
      layout: DiaryLayoutMode.waterfall,
      style: DiaryCardStyle.defaults.withMode(
        DiaryCardMode.waterfall,
        DiaryCardModeStyle.waterfallDefaults.copyWith(
          columns: 3,
          sideMargin: 20,
          cardGap: 10,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final rects = <Rect>[
      for (final diary in diaries)
        tester.getRect(
          find.byKey(
            ValueKey<String>('diary_selection_surface_${diary.diary.diaryId}'),
          ),
        ),
    ];
    expect(rects.first.left, 20);
    expect(rects.map((rect) => rect.top.round()).toSet(), hasLength(1));
    expect(rects[1].left - rects[0].right, closeTo(10, 0.01));
  });
}
