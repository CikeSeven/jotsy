import 'package:flutter/material.dart';

import '../../../core/services/home_widgets/home_widget_gateway.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../controllers/home_widget_studio_controller.dart';
import '../widgets/home_widget_kind_labels.dart';

/// 把小组件固定到桌面并展示反馈（成功提示或不支持固定时的手动添加指引）。
/// 工作室的“添加到桌面”与组件库的“单键快捷”一点即放共用这一套流程。
Future<HomeWidgetPinResult> presentHomeWidgetPinResult(
  BuildContext context, {
  required HomeWidgetKind kind,
  required HomeWidgetPinResult result,
  HomeWidgetGateway? gateway,
}) async {
  if (!context.mounted) return result;
  final l10n = context.l10n;
  final scheme = Theme.of(context).colorScheme;
  switch (result) {
    case HomeWidgetPinResult.pinned:
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(content: Text(l10n.homeWidgetPinAdded)),
      );
    case HomeWidgetPinResult.requested:
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(content: Text(l10n.homeWidgetPinRequested)),
      );
    case HomeWidgetPinResult.permissionDenied || HomeWidgetPinResult.noResponse:
      final openSettings = await showAppDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text(l10n.homeWidgetPinBlockedTitle),
          content: Text(
            l10n.homeWidgetPinBlockedBody(homeWidgetKindName(l10n, kind)),
          ),
          actions: <Widget>[
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
              ),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.commonClose),
            ),
            if (gateway != null)
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.homeWidgetPinOpenSettings),
              ),
          ],
        ),
      );
      if (openSettings == true && gateway != null) {
        await gateway.openPinSettings();
      }
    case HomeWidgetPinResult.unsupported || HomeWidgetPinResult.failed:
      await showAppDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text(l10n.homeWidgetPinUnsupportedTitle),
          content: Text(
            l10n.homeWidgetPinUnsupportedBody(homeWidgetKindName(l10n, kind)),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.commonConfirm),
            ),
          ],
        ),
      );
  }
  return result;
}

/// 直接把一份配置暂存并请求系统固定到桌面，随后给出提示。
Future<HomeWidgetPinResult?> pinHomeWidgetInstance(
  BuildContext context, {
  required SettingsService settingsService,
  required HomeWidgetSettings Function() readSettings,
  required HomeWidgetGateway? gateway,
  required HomeWidgetInstance instance,
}) async {
  if (gateway == null) return null;
  final result = await HomeWidgetStudioController.requestPinInstance(
    settingsService: settingsService,
    readSettings: readSettings,
    gateway: gateway,
    instance: instance,
  );
  if (!context.mounted) return result;
  return presentHomeWidgetPinResult(
    context,
    kind: instance.kind,
    result: result,
    gateway: gateway,
  );
}
