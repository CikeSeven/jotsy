import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_launch.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_launch_inbox.dart';
import 'package:node_diary/ui/home_widgets/providers/home_widget_providers.dart';

import '../../support/fake_home_widget_gateway.dart';

class _DelayedLaunchGateway extends FakeHomeWidgetGateway {
  final initial = Completer<Uri?>();

  @override
  Future<Uri?> initialLaunch() => initial.future;
}

void main() {
  final diary = Uri.parse('jotsy-widget://open/new-diary?homeWidget=1');
  final todos = Uri.parse('jotsy-widget://open/todos?homeWidget=1');
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  test('extension links match only the two public shortcuts', () {
    final swift = File(
      'ios/JotsyWidgets/JotsyWidgets.swift',
    ).readAsStringSync();
    expect(swift, contains(diary.toString()));
    expect(swift, contains(todos.toString()));
    for (final invalid in [
      'jotsy://widget/write?with=voice&homeWidget=1',
      'jotsy-widget://open/new-diary',
      '$diary&notebook=1',
      '$diary&with=camera',
      '$todos#focus',
      'jotsy-widget://open/diary?homeWidget=1',
      'jotsy-widget://other/todos?homeWidget=1',
    ]) {
      expect(
        HomeWidgetLaunch.parseWidgetKit(Uri.parse(invalid)),
        isNull,
        reason: invalid,
      );
    }
  });

  ProviderContainer listen(FakeHomeWidgetGateway gateway) {
    final container = ProviderContainer(
      overrides: [homeWidgetLaunchGatewayProvider.overrideWithValue(gateway)],
    );
    addTearDown(container.dispose);
    expect(container.read(homeWidgetGatewayProvider), isNull);
    container.read(homeWidgetLaunchInboxProvider);
    return container;
  }

  testWidgets(
    'WidgetKit handles cold and warm links without sharing any snapshots',
    (tester) async {
      final gateway = FakeHomeWidgetGateway()..launchUri = diary;
      final container = listen(gateway);
      await tester.pump();
      final write =
          container.read(homeWidgetLaunchRequestProvider)
              as HomeWidgetWriteLaunch;
      expect(write.capture, isNull);
      expect(write.notebookId, isNull);
      container.read(homeWidgetLaunchRequestProvider.notifier).consume();
      gateway.tap(Uri.parse('jotsy://widget/write?with=voice&homeWidget=1'));
      await tester.pump();
      expect(container.read(homeWidgetLaunchRequestProvider), isNull);
      gateway.tap(todos);
      await tester.pump();
      expect(
        container.read(homeWidgetLaunchRequestProvider),
        isA<HomeWidgetTodosLaunch>(),
      );
      expect(gateway.snapshots, isEmpty);
      expect(gateway.backgroundCallback, isNull);
    },
    variant: ios,
  );

  testWidgets(
    'an initial URL arriving after a newer tap does not open a stale editor',
    (tester) async {
      final gateway = _DelayedLaunchGateway();
      final container = listen(gateway);
      gateway.tap(todos);
      await tester.pump();
      expect(
        container.read(homeWidgetLaunchRequestProvider),
        isA<HomeWidgetTodosLaunch>(),
      );
      container.read(homeWidgetLaunchRequestProvider.notifier).consume();
      gateway.initial.complete(diary);
      await tester.pump();
      expect(container.read(homeWidgetLaunchRequestProvider), isNull);
    },
    variant: ios,
  );
}
