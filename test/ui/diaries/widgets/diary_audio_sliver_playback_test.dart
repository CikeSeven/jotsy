import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_audio_player.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_media_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_sliver_page.dart';
import 'package:node_diary/ui/diaries/widgets/publish_diary_preview.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_audio_player.dart';

class _TrackingFakeAudioPlayer extends FakeAudioPlayer {
  bool disposed = false;
  int pauseCalls = 0;

  @override
  Future<void> pause() {
    pauseCalls++;
    return super.pause();
  }

  @override
  Future<void> dispose() {
    disposed = true;
    return super.dispose();
  }
}

String _longAudioDiaryJson({
  required String audioPath,
  int trailingParagraphs = 60,
}) => jsonEncode(<String, Object?>{
  'document': <String, Object?>{
    'type': 'page',
    'children': <Map<String, Object?>>[
      <String, Object?>{
        'type': kDiaryBlockAudio,
        'data': <String, Object?>{
          'path': audioPath,
          'durationMs': 30000,
          'name': '语音随记',
          'waveform': <double>[0.2, 0.5, 0.8, 0.4, 0.6, 0.3],
        },
      },
      for (var i = 0; i < trailingParagraphs; i++)
        <String, Object?>{
          'type': kDiaryBlockParagraph,
          'data': <String, Object?>{
            'delta': <Map<String, Object?>>[
              <String, Object?>{
                'insert': '第 $i 段长正文：用于把顶部的录音卡片滚出 SliverList 缓存区，验证播放状态不中断。',
              },
            ],
          },
        },
    ],
  },
});

void main() {
  testWidgets(
    'keeps playing audio alive when scrolled past Sliver cache extent and resumes UI on return',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final fakePlayer = _TrackingFakeAudioPlayer();
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final controller = DiaryEditorController.fromContent(
        _longAudioDiaryJson(audioPath: '/diary_recordings/walk.m4a'),
        readOnly: true,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.localizationsDelegates,
              af.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DiaryEditor(
                controller: controller,
                appearance: const DiaryTextAppearance(
                  typography: DiaryTypography(),
                ),
                scrollController: scrollController,
                sliverPage: const DiarySliverPageConfig(
                  bodyHorizontalPadding: 16,
                ),
                blockComponentOverrides: <String, af.BlockComponentBuilder>{
                  kDiaryBlockAudio: DiaryMediaBlockBuilder(
                    controller: controller,
                    audioPlayer: fakePlayer,
                  ),
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 点击播放并推进到 5 秒。
      expect(find.byType(DiaryAudioPlayer), findsOneWidget);
      await tester.tap(find.byTooltip('播放录音'));
      await tester.pump();
      fakePlayer.positionController.add(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('00:05 / 00:30'), findsOneWidget);
      expect(fakePlayer.playCalls, 1);

      // 2. 向下大幅滚动，使录音块彻底滚出 SliverList 缓存区并卸载。
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.byType(DiaryAudioPlayer), findsNothing);
      expect(fakePlayer.disposed, isFalse);
      expect(fakePlayer.pauseCalls, 0);
      expect(controller.audioPlaybackSession.activeEntryCount, 1);

      // 离屏期间播放继续推进到 11 秒。
      fakePlayer.positionController.add(const Duration(seconds: 11));
      await tester.pump();

      // 3. 滚回顶部重新挂载录音块：无缝衔接 00:11 播放状态，不从头重播。
      scrollController.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.byType(DiaryAudioPlayer), findsOneWidget);
      expect(find.byTooltip('暂停播放'), findsOneWidget);
      expect(find.text('00:11 / 00:30'), findsOneWidget);
      expect(fakePlayer.playCalls, 1);

      // 4. 滚走后再退出页面：立即暂停并释放底层播放器。
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.byType(DiaryAudioPlayer), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.pump();
      expect(fakePlayer.pauseCalls, greaterThanOrEqualTo(1));
      expect(fakePlayer.disposed, isTrue);
      expect(controller.audioPlaybackSession.activeEntryCount, 0);
    },
  );

  testWidgets(
    'releases idle audio immediately on scroll-out and reclaims offscreen audio on completion or background',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // 场景 A：未播放的静止录音滚出缓存区，应立即释放不留在会话中。
      final idlePlayer = _TrackingFakeAudioPlayer();
      final scroll1 = ScrollController();
      addTearDown(scroll1.dispose);
      final controller1 = DiaryEditorController.fromContent(
        _longAudioDiaryJson(audioPath: '/diary_recordings/idle.m4a'),
        readOnly: true,
      );
      addTearDown(controller1.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.localizationsDelegates,
              af.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DiaryEditor(
                controller: controller1,
                appearance: const DiaryTextAppearance(
                  typography: DiaryTypography(),
                ),
                scrollController: scroll1,
                sliverPage: const DiarySliverPageConfig(),
                blockComponentOverrides: <String, af.BlockComponentBuilder>{
                  kDiaryBlockAudio: DiaryMediaBlockBuilder(
                    controller: controller1,
                    audioPlayer: idlePlayer,
                  ),
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      scroll1.jumpTo(scroll1.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.byType(DiaryAudioPlayer), findsNothing);
      expect(idlePlayer.disposed, isTrue);
      expect(controller1.audioPlaybackSession.activeEntryCount, 0);

      // 场景 B：离屏播放自然播完 -> 自动从会话回收释放。
      final completedPlayer = _TrackingFakeAudioPlayer();
      final scroll2 = ScrollController();
      addTearDown(scroll2.dispose);
      final controller2 = DiaryEditorController.fromContent(
        _longAudioDiaryJson(audioPath: '/diary_recordings/done.m4a'),
        readOnly: true,
      );
      addTearDown(controller2.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.localizationsDelegates,
              af.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DiaryEditor(
                controller: controller2,
                appearance: const DiaryTextAppearance(
                  typography: DiaryTypography(),
                ),
                scrollController: scroll2,
                sliverPage: const DiarySliverPageConfig(),
                blockComponentOverrides: <String, af.BlockComponentBuilder>{
                  kDiaryBlockAudio: DiaryMediaBlockBuilder(
                    controller: controller2,
                    audioPlayer: completedPlayer,
                  ),
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('播放录音'));
      await tester.pump();
      scroll2.jumpTo(scroll2.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(completedPlayer.disposed, isFalse);

      completedPlayer.stateController.add(PlayerState.completed);
      await tester.pump();
      expect(completedPlayer.disposed, isTrue);
      expect(controller2.audioPlaybackSession.activeEntryCount, 0);

      // 场景 C：离屏播放期间应用切后台 -> 会话级 observer 暂停并回收。
      final bgPlayer = _TrackingFakeAudioPlayer();
      final scroll3 = ScrollController();
      addTearDown(scroll3.dispose);
      final controller3 = DiaryEditorController.fromContent(
        _longAudioDiaryJson(audioPath: '/diary_recordings/bg.m4a'),
        readOnly: true,
      );
      addTearDown(controller3.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              ...AppLocalizations.localizationsDelegates,
              af.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DiaryEditor(
                controller: controller3,
                appearance: const DiaryTextAppearance(
                  typography: DiaryTypography(),
                ),
                scrollController: scroll3,
                sliverPage: const DiarySliverPageConfig(),
                blockComponentOverrides: <String, af.BlockComponentBuilder>{
                  kDiaryBlockAudio: DiaryMediaBlockBuilder(
                    controller: controller3,
                    audioPlayer: bgPlayer,
                  ),
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('播放录音'));
      await tester.pump();
      scroll3.jumpTo(scroll3.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(bgPlayer.disposed, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(bgPlayer.pauseCalls, greaterThanOrEqualTo(1));
      expect(bgPlayer.disposed, isTrue);
      expect(controller3.audioPlaybackSession.activeEntryCount, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('PublishDiaryPreview mounts audio with session-scoped playback', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    final draft = NewDiaryDraft(
      title: '发布页语音日记',
      contentDocJson: _longAudioDiaryJson(
        audioPath: '/diary_recordings/pub.m4a',
      ),
      contentText: '语音随记',
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PublishDiaryPreview(
              draft: draft,
              scrollController: scrollController,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final playerWidget = tester.widget<DiaryAudioPlayer>(
      find.byType(DiaryAudioPlayer),
    );
    final editor = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
    expect(
      identical(playerWidget.session, editor.controller.audioPlaybackSession),
      isTrue,
    );
    expect(playerWidget.sessionKey, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
