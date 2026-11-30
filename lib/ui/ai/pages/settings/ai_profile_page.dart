import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../settings/widgets/settings_card_group.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../models/ai_preferences.dart';
import '../../providers/ai_providers.dart';
import '../../widgets/ai_page_scaffold.dart';
import 'ai_memory_page.dart';

/// 设置 → AI 助手 → 写作风格（旧版“关于我”已按 D6 迁移至 AI 记忆）。
///
/// 离开页面时将文风写回偏好（输入中不反复写入）。
class AiProfilePage extends ConsumerStatefulWidget {
  const AiProfilePage({super.key});

  @override
  ConsumerState<AiProfilePage> createState() => _AiProfilePageState();
}

class _AiProfilePageState extends ConsumerState<AiProfilePage> {
  late final TextEditingController _style;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(aiPreferencesProvider);
    _style = TextEditingController(text: prefs.writingStyle);
  }

  @override
  void dispose() {
    _style.dispose();
    super.dispose();
  }

  Future<bool> _commit() async {
    final style = _style.text.trim();
    final prefs = ref.read(aiPreferencesProvider);
    if (style != prefs.writingStyle) {
      await updateAiPreferences(ref, (p) => p.copyWith(writingStyle: style));
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AiPageScaffold(
      title: l10n.aiProfileStyleOnlyTitle,
      onWillPopGuard: _commit,
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            AiNavTile(
              icon: FontAwesomeIcons.brain,
              title: l10n.aiProfileAboutMeMovedTitle,
              subtitle: l10n.aiProfileAboutMeMovedSubtitle,
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => const AiMemoryPage()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsCardGroup(
          footer: l10n.aiProfileFooter,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _style,
                minLines: 4,
                maxLines: 10,
                maxLength: AiPreferences.maxWritingStyleLength,
                decoration: InputDecoration(
                  labelText: l10n.aiProfileStyle,
                  hintText: l10n.aiProfileStyleHint,
                  alignLabelWithHint: true,
                ),
                contextMenuBuilder: appTextContextMenuBuilder,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
