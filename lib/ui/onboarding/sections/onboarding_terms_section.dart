// 协议与隐私确认页：数据承诺卡、协议勾选（未勾选点继续时轻摇提示）与操作区。

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/snack_bar_clearance.dart';
import '../models/onboarding_state.dart';
import '../widgets/onboarding_common_widgets.dart';
import '../widgets/onboarding_shapes.dart';

/// 协议与隐私页内容区（顶部返回、承诺卡、底部勾选与同意/不同意按钮）。
class OnboardingTermsSection extends StatefulWidget {
  const OnboardingTermsSection({
    super.key,
    required this.restoreIntent,
    required this.agreed,
    required this.shakeTick,
    required this.showAgreeTip,
    required this.onBack,
    required this.onToggleAgree,
    required this.onOpenLegal,
    required this.onAccept,
    required this.onDecline,
  });

  final bool restoreIntent;
  final bool agreed;
  final int shakeTick;
  final bool showAgreeTip;
  final VoidCallback onBack;
  final VoidCallback onToggleAgree;
  final ValueChanged<OnboardingLegalDoc> onOpenLegal;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  State<OnboardingTermsSection> createState() => _OnboardingTermsSectionState();
}

class _OnboardingTermsSectionState extends State<OnboardingTermsSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shakeController = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.onboardingShake,
  );

  @override
  void didUpdateWidget(covariant OnboardingTermsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shakeTick != oldWidget.shakeTick &&
        !ExpressiveMotion.reduceMotion(context)) {
      _shakeController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: IconButton(
                tooltip: l10n.commonBack,
                onPressed: widget.onBack,
                icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (widget.restoreIntent) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        FaIcon(
                          FontAwesomeIcons.clockRotateLeft,
                          size: 13,
                          color: scheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            l10n.onboardingRestoreIntentBanner,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSecondaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                const OnboardingCookieBadge(
                  icon: FontAwesomeIcons.shieldHalved,
                ),
                const SizedBox(height: 22),
                Text(
                  l10n.onboardingTermsTitle,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 30,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.onboardingTermsSubtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 15,
                    height: 1.55,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                OnboardingCard(
                  child: Column(
                    children: <Widget>[
                      _PromiseRow(
                        icon: FontAwesomeIcons.mobileScreenButton,
                        title: l10n.onboardingPromiseLocalTitle,
                        description: l10n.onboardingPromiseLocalDesc,
                      ),
                      const OnboardingRowDivider(),
                      _PromiseRow(
                        icon: FontAwesomeIcons.cloud,
                        title: l10n.onboardingPromiseNetworkTitle,
                        description: l10n.onboardingPromiseNetworkDesc,
                      ),
                      const OnboardingRowDivider(),
                      _PromiseRow(
                        icon: FontAwesomeIcons.key,
                        title: l10n.onboardingPromisePermTitle,
                        description: l10n.onboardingPromisePermDesc,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    l10n.onboardingOpenSourceNote,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SnackBarClearanceArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    if (widget.showAgreeTip)
                      Positioned(
                        left: 0,
                        top: -34,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.inverseSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            l10n.onboardingAgreeTip,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onInverseSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    AnimatedBuilder(
                      animation: _shakeController,
                      builder: (BuildContext context, Widget? child) {
                        final t = _shakeController.value;
                        final dx = t == 0 || t == 1
                            ? 0.0
                            : math.sin(t * math.pi * 4) * 8 * (1 - t);
                        return Transform.translate(
                          offset: Offset(dx, 0),
                          child: child,
                        );
                      },
                      child: _AgreeRow(
                        agreed: widget.agreed,
                        onToggleAgree: widget.onToggleAgree,
                        onOpenLegal: widget.onOpenLegal,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OnboardingPrimaryButton(
                  label: l10n.onboardingAcceptContinue,
                  dimmed: !widget.agreed,
                  onPressed: widget.onAccept,
                ),
                const SizedBox(height: 4),
                Center(
                  child: TextButton(
                    onPressed: widget.onDecline,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      foregroundColor: scheme.onSurfaceVariant,
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(l10n.onboardingDecline),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PromiseRow extends StatelessWidget {
  const _PromiseRow({
    required this.icon,
    required this.title,
    required this.description,
  });

  final FaIconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          OnboardingIconTile(icon: icon),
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
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AgreeRow extends StatelessWidget {
  const _AgreeRow({
    required this.agreed,
    required this.onToggleAgree,
    required this.onOpenLegal,
  });

  final bool agreed;
  final VoidCallback onToggleAgree;
  final ValueChanged<OnboardingLegalDoc> onOpenLegal;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bodyStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 13.5,
      color: scheme.onSurfaceVariant,
    );
    final linkStyle = theme.textTheme.labelLarge?.copyWith(
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      color: scheme.primary,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          key: const ValueKey<String>('onboarding_terms_checkbox'),
          onTap: onToggleAgree,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 8, 8),
            child: Semantics(
              checked: agreed,
              child: AnimatedContainer(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.fast,
                ),
                curve: ExpressiveMotion.effects,
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: agreed ? scheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: agreed ? scheme.primary : scheme.onSurfaceVariant,
                    width: 2,
                  ),
                ),
                child: agreed
                    ? FaIcon(
                        FontAwesomeIcons.check,
                        size: 11,
                        color: scheme.onPrimary,
                      )
                    : null,
              ),
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onToggleAgree,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(l10n.onboardingAgreePrefix, style: bodyStyle),
                ),
              ),
              TextButton(
                onPressed: () => onOpenLegal(OnboardingLegalDoc.terms),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: linkStyle,
                ),
                child: Text(l10n.onboardingTermsLink),
              ),
              Text(l10n.onboardingAgreeAnd, style: bodyStyle),
              TextButton(
                onPressed: () => onOpenLegal(OnboardingLegalDoc.privacy),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: linkStyle,
                ),
                child: Text(l10n.onboardingPrivacyLink),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
