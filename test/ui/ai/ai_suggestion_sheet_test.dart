import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ai/ai_failure.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/sections/ai_suggestion_sheet.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_json_output.dart';
import 'package:node_diary/ui/widgets/expressive_loading_indicator.dart';

import '../../support/expressive_test_theme.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return captured;
  }

  testWidgets('loading sheet shows progress then transitions to choices', (
    tester,
  ) async {
    final context = await pumpHost(tester);
    final completer = Completer<AiSuggestion?>();
    final retryFlags = <bool>[];
    final future = showAiSuggestionLoadingSheet(
      context,
      loader: (_, _, {required isRetry, required onRequestStarted}) {
        retryFlags.add(isRetry);
        onRequestStarted();
        return completer.future;
      },
      selectedTags: const <String>{'already'},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(retryFlags, <bool>[false]);
    expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
    expect(find.text(l10n.aiSuggesting), findsOneWidget);
    expect(find.text(l10n.aiSuggestLoadingHint), findsOneWidget);
    expect(find.text(l10n.aiPanelStop), findsOneWidget);

    completer.complete(
      const AiSuggestion(
        title: 'A Quiet Walk',
        tags: <String>['already', 'walk'],
        newTags: <String>['evening'],
        mood: '😊',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
    expect(find.text('A Quiet Walk'), findsOneWidget);
    expect(find.text('#walk'), findsOneWidget);
    expect(find.text('#already'), findsNothing);

    await tester.tap(find.text(l10n.commonConfirm));
    await tester.pumpAndSettle();
    final choice = await future;
    expect(choice, isNotNull);
    expect(choice!.title, 'A Quiet Walk');
    expect(choice.tags, <String>['walk']);
    expect(choice.mood, '😊');
  });

  testWidgets('stopping cancels the token and closes the sheet', (
    tester,
  ) async {
    final context = await pumpHost(tester);
    HttpCancelToken? capturedToken;
    final completer = Completer<AiSuggestion?>();
    final future = showAiSuggestionLoadingSheet(
      context,
      loader: (_, token, {required isRetry, required onRequestStarted}) {
        capturedToken = token;
        onRequestStarted();
        return completer.future;
      },
      selectedTags: const <String>{},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(capturedToken?.isCancelled, isFalse);
    await tester.tap(find.text(l10n.aiPanelStop));
    await tester.pumpAndSettle();

    expect(capturedToken?.isCancelled, isTrue);
    expect(await future, isNull);
  });

  testWidgets('failure shows error view, passes isRetry, handles declined '
      'retry confirmation and succeeds on next retry', (tester) async {
    final context = await pumpHost(tester);
    var attempts = 0;
    final retryFlags = <bool>[];
    final future = showAiSuggestionLoadingSheet(
      context,
      loader: (_, _, {required isRetry, required onRequestStarted}) async {
        attempts++;
        retryFlags.add(isRetry);
        if (attempts == 1) {
          onRequestStarted();
          throw const AiException(AiFailureKind.network, detail: 'offline');
        }
        if (attempts == 2) {
          // 模拟用户在重试的隐私确认里点“取消”（未调用 onRequestStarted）。
          throw const AiException(AiFailureKind.cancelled);
        }
        onRequestStarted();
        return const AiSuggestion(title: 'Recovered Title');
      },
      selectedTags: const <String>{},
    );
    await tester.pumpAndSettle();

    expect(attempts, 1);
    expect(retryFlags, <bool>[false]);
    expect(find.text(l10n.commonRetry), findsOneWidget);

    // 第一次重试取消确认：保留错误态，可再次重试。
    await tester.tap(find.text(l10n.commonRetry));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(retryFlags, <bool>[false, true]);
    expect(find.text(l10n.commonRetry), findsOneWidget);

    // 第二次重试确认发送并成功。
    await tester.tap(find.text(l10n.commonRetry));
    await tester.pumpAndSettle();

    expect(attempts, 3);
    expect(retryFlags, <bool>[false, true, true]);
    expect(find.text('Recovered Title'), findsOneWidget);

    await tester.tap(find.text(l10n.commonConfirm));
    await tester.pumpAndSettle();
    expect((await future)?.title, 'Recovered Title');
  });
}
