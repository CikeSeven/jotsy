import 'package:flutter/material.dart';

import '../../../core/services/personal_weather_service.dart';
import '../../../core/services/qweather_weather_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/app_modal/app_dialog.dart';

/// 不把系统定位授权当作第三方天气服务的授权。每次只对当前所选地点有效，
/// 弹窗期间改了地点、关了功能或离开页面，都不再发送请求。
Future<QWeatherNow?> requestPersonalWeather(
  BuildContext context, {
  required double latitude,
  required double longitude,
  required bool Function() stillCurrent,
  PersonalWeatherService service = const PersonalWeatherService(),
}) async {
  final approved = await showAppDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(c.l10n.weatherOnceTitle),
      content: Text(c.l10n.weatherOncePurpose),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(c).colorScheme.onSurfaceVariant,
          ),
          onPressed: () => Navigator.pop(c, false),
          child: Text(c.l10n.commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(c.l10n.weatherOnceAllow),
        ),
      ],
    ),
  );
  if (approved != true || !context.mounted || !stillCurrent()) return null;
  final result = await service.fetch(latitude, longitude);
  if (!context.mounted || !stillCurrent()) return null;
  return QWeatherNow(
    weatherText: context.l10n.weatherCondition(result.condition),
    temperatureCelsius: result.temperature,
    iconCode: result.icon,
  );
}
