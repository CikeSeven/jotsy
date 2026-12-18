// 个性化最后一步 · 安全与联网：应用锁、自动定位天气、自动检查更新与待办通知权限。
//
// 平台门控严格经 `AppPlatform`：
// - Linux 不支持系统验证（`AppPlatform.supportsDeviceAuth == false`），默认引导应用密码；
// - 自动获取地点与天气仅在 `AppPlatform.supportsAutoLocation` 时展示，此处不请求权限；
// - 通知权限卡片仅在开启待办且 `AppPlatform.supportsBackgroundReminders` 时展示。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/app_passcode/app_passcode_config.dart';
import '../../../core/services/app_platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_lock/models/app_lock_options.dart';
import '../../app_lock/sections/app_lock_options_sections.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../settings/widgets/settings_reveal.dart';
import '../../widgets/expressive_button_group.dart';
import '../widgets/onboarding_common_widgets.dart';

/// 最后一步 · 安全与联网。
class OnboardingSecurityStep extends StatelessWidget {
  const OnboardingSecurityStep({
    super.key,
    required this.stepNumber,
    required this.appLockEnabled,
    required this.lockMethod,
    required this.lockAfterLeaving,
    required this.autoLocationEnabled,
    required this.autoUpdateEnabled,
    required this.showTodoNotificationCard,
    required this.notifRequested,
    required this.onAppLockChanged,
    required this.onLockMethodChanged,
    required this.onLockAfterLeavingChanged,
    required this.onAutoLocationChanged,
    required this.onAutoUpdateChanged,
    required this.onRequestNotifications,
  });

  static const List<AppLockAfterLeaving> _delayOptions = <AppLockAfterLeaving>[
    AppLockAfterLeaving.immediately,
    AppLockAfterLeaving.minutes1,
    AppLockAfterLeaving.minutes5,
    AppLockAfterLeaving.never,
  ];

  final int stepNumber;
  final bool appLockEnabled;
  final AppVerificationMethod lockMethod;
  final AppLockAfterLeaving lockAfterLeaving;
  final bool autoLocationEnabled;
  final bool autoUpdateEnabled;
  final bool showTodoNotificationCard;
  final bool notifRequested;
  final ValueChanged<bool> onAppLockChanged;
  final ValueChanged<AppVerificationMethod> onLockMethodChanged;
  final ValueChanged<AppLockAfterLeaving> onLockAfterLeavingChanged;
  final ValueChanged<bool> onAutoLocationChanged;
  final ValueChanged<bool> onAutoUpdateChanged;
  final VoidCallback onRequestNotifications;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final supportsSystemAuth = AppPlatform.supportsDeviceAuth;
    final effectiveMethod = supportsSystemAuth
        ? lockMethod
        : AppVerificationMethod.passcode;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          OnboardingEyebrow(
            l10n.onboardingStepLabel(
              stepNumber,
              l10n.onboardingStepSecurityName,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingSecurityTitle,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 28,
              height: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingSecuritySubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14.5,
              height: 1.55,
              color: scheme.onSurfaceVariant,
            ),
          ),
          OnboardingSectionLabel(l10n.onboardingSecurityLockGroup),
          OnboardingCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _SecuritySwitchRow(
                  icon: FontAwesomeIcons.lock,
                  title: l10n.onboardingSecurityLockGroup,
                  subtitle: l10n.onboardingSecurityLockDesc,
                  value: appLockEnabled,
                  onChanged: onAppLockChanged,
                ),
                SettingsReveal(
                  visible: appLockEnabled,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(70, 0, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.onboardingSecurityLockMethodLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ExpressiveButtonGroup<AppVerificationMethod>(
                          minSegmentWidth: 108,
                          selected: <AppVerificationMethod>{effectiveMethod},
                          onSelectionChanged:
                              (Set<AppVerificationMethod> next) {
                                final value = next.firstOrNull;
                                if (value != null) onLockMethodChanged(value);
                              },
                          segments: <ButtonSegment<AppVerificationMethod>>[
                            ButtonSegment<AppVerificationMethod>(
                              value: AppVerificationMethod.system,
                              enabled: supportsSystemAuth,
                              label: Text(l10n.appLockMethodSystem),
                            ),
                            ButtonSegment<AppVerificationMethod>(
                              value: AppVerificationMethod.passcode,
                              label: Text(l10n.appLockMethodPasscode),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          l10n.onboardingSecurityLockDelayLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            for (final option in _delayOptions)
                              ChoiceChip(
                                label: Text(
                                  appLockAfterLeavingLabel(l10n, option),
                                ),
                                selected: lockAfterLeaving == option,
                                onSelected: (_) =>
                                    onLockAfterLeavingChanged(option),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          OnboardingSectionLabel(l10n.onboardingSecurityNetworkGroup),
          OnboardingCard(
            child: Column(
              children: <Widget>[
                if (AppPlatform.supportsAutoLocation) ...<Widget>[
                  _SecuritySwitchRow(
                    icon: FontAwesomeIcons.locationDot,
                    title: l10n.settingsAutoLocation,
                    subtitle: l10n.settingsAutoLocationSubtitle,
                    value: autoLocationEnabled,
                    onChanged: onAutoLocationChanged,
                  ),
                  const OnboardingRowDivider(),
                ],
                _SecuritySwitchRow(
                  icon: FontAwesomeIcons.arrowsRotate,
                  title: l10n.appUpdateAutoCheck,
                  subtitle: l10n.onboardingSecurityAutoUpdateDesc,
                  value: autoUpdateEnabled,
                  onChanged: onAutoUpdateChanged,
                ),
              ],
            ),
          ),
          if (showTodoNotificationCard) ...<Widget>[
            OnboardingSectionLabel(l10n.onboardingSecurityReminderGroup),
            OnboardingCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final action = !notifRequested
                      ? FilledButton.tonal(
                          onPressed: onRequestNotifications,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            textStyle: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ).merge(AppGlassField.tonalButtonStyle(context)),
                          child: Text(l10n.onboardingSecurityNotifAllow),
                        )
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(17),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              FaIcon(
                                FontAwesomeIcons.check,
                                size: 12,
                                color: scheme.onSecondaryContainer,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                l10n.onboardingSecurityNotifDone,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: scheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        );

                  final textBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.onboardingSecurityNotifTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.onboardingSecurityNotifDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          height: 1.45,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );

                  final stackAction =
                      constraints.maxWidth < 280 ||
                      MediaQuery.textScalerOf(context).scale(14) > 18;
                  if (stackAction) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            const OnboardingIconTile(
                              icon: FontAwesomeIcons.bell,
                            ),
                            const SizedBox(width: 14),
                            Expanded(child: textBlock),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 54, top: 10),
                          child: action,
                        ),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      const OnboardingIconTile(icon: FontAwesomeIcons.bell),
                      const SizedBox(width: 14),
                      Expanded(child: textBlock),
                      const SizedBox(width: 10),
                      action,
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SecuritySwitchRow extends StatelessWidget {
  const _SecuritySwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final FaIconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            OnboardingIconTile(icon: icon, active: value),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      height: 1.45,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
