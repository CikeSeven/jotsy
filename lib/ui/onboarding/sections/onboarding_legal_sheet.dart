// 《用户协议》《隐私政策》底部阅读面板，以及“不同意”二次确认对话框。
//
// 弹层统一经 `showAppModalBottomSheet` 与 `showAppDialog` 展示；正文全部
// 走 `context.l10n` 并与官网 `docs/privacy.html` 保持事实一致。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../l10n/app_localizations.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../models/onboarding_state.dart';
import '../widgets/onboarding_common_widgets.dart';

/// 弹出《用户协议》或《隐私政策》全文阅读底部面板。
Future<void> showOnboardingLegalSheet(
  BuildContext context, {
  required OnboardingLegalDoc doc,
}) {
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (BuildContext sheetContext) => _OnboardingLegalSheet(doc: doc),
  );
}

/// 弹出“确定不同意吗？”二次确认对话框，返回 true 表示用户确认退出应用。
Future<bool> showOnboardingDeclineDialog(BuildContext context) async {
  final result = await showAppDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final l10n = dialogContext.l10n;
      final theme = Theme.of(dialogContext);
      final scheme = theme.colorScheme;
      return AlertDialog(
        title: Text(l10n.onboardingDeclineDialogTitle),
        content: Text(
          l10n.onboardingDeclineDialogBody,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.6,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
            ),
            child: Text(l10n.onboardingDeclineStay),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            child: Text(l10n.onboardingDeclineExit),
          ),
        ],
      );
    },
  );
  return result == true;
}

class _OnboardingLegalSheet extends StatelessWidget {
  const _OnboardingLegalSheet({required this.doc});

  final OnboardingLegalDoc doc;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isTerms = doc == OnboardingLegalDoc.terms;
    final title = isTerms
        ? l10n.onboardingTermsSheetTitle
        : l10n.onboardingPrivacySheetTitle;
    final meta = isTerms
        ? l10n.onboardingTermsSheetMeta
        : l10n.onboardingPrivacySheetMeta;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 2, 12, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        meta,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.commonClose,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const FaIcon(FontAwesomeIcons.xmark, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
              child: isTerms
                  ? _buildTermsBody(context)
                  : _buildPrivacyBody(context),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 10, 24, 16 + bottomInset),
            child: OnboardingTonalButton(
              label: l10n.onboardingSheetGotIt,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrivacyBody(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _LegalHeading(l10n.onboardingPrivacySec1Title, top: 8),
        _LegalParagraph(l10n.onboardingPrivacySec1Body),
        _LegalHeading(l10n.onboardingPrivacySec2Title),
        _LegalParagraph(l10n.onboardingPrivacySec2Body),
        _LegalHeading(l10n.onboardingPrivacySec3Title),
        _LegalParagraph(l10n.onboardingPrivacySec3Body),
        _LegalHeading(l10n.onboardingPrivacySec4Title),
        _LegalParagraph(l10n.onboardingPrivacySec4Body),
        _LegalHeading(l10n.onboardingPrivacySec5Title),
        _LegalParagraph(l10n.onboardingPrivacySec5Body),
        const SizedBox(height: 12),
        _LegalParagraph(l10n.onboardingPrivacyFooter),
      ],
    );
  }

  Widget _buildTermsBody(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _LegalParagraph(l10n.onboardingTermsIntro, top: 8),
        _LegalHeading(l10n.onboardingTermsSec1Title),
        _LegalParagraph(l10n.onboardingTermsSec1Body1),
        _LegalParagraph(l10n.onboardingTermsSec1Body2),
        _LegalHeading(l10n.onboardingTermsSec2Title),
        _LegalParagraph(l10n.onboardingTermsSec2Body1),
        _LegalParagraph(l10n.onboardingTermsSec2Body2),
        _LegalHeading(l10n.onboardingTermsSec3Title),
        _LegalParagraph(l10n.onboardingTermsSec3Body1),
        _LegalParagraph(l10n.onboardingTermsSec3Body2),
        _LegalHeading(l10n.onboardingTermsSec4Title),
        _LegalParagraph(l10n.onboardingTermsSec4Body),
        _LegalHeading(l10n.onboardingTermsSec5Title),
        _LegalParagraph(l10n.onboardingTermsSec5Body1),
        _LegalParagraph(l10n.onboardingTermsSec5Body2),
        _LegalHeading(l10n.onboardingTermsSec6Title),
        _LegalParagraph(l10n.onboardingTermsSec6Body),
      ],
    );
  }
}

class _LegalHeading extends StatelessWidget {
  const _LegalHeading(this.text, {this.top = 20});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _LegalParagraph extends StatelessWidget {
  const _LegalParagraph(this.text, {this.top = 6});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontSize: 14,
          height: 1.65,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
