/// 合并各功能重复的源码规则检查：每个文件只读一次，每条规则只注册一个用例。
///
/// 这里只约束公共组件与样式的使用，不替代交互测试。检查范围沿用原有各模块的
/// 白名单；控制器的防抖计时仍排除在动画时长规则外。违规一次列出全部文件与行号，
/// 不再为每个源码文件启动一个仅重复相同 expect 的测试。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const common = <String>[
    '.showSnackBar(',
    'CircularProgressIndicator',
    'Gradient(',
  ];
  const animation = 'Duration(milliseconds';
  const fixedColors = <String>['Colors.white', 'Colors.black'];
  final rulesByFile = <String, Set<String>>{};

  List<File> filesUnder(String directory) {
    final files = Directory(directory)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    if (files.isEmpty) {
      throw StateError('No guarded source files in $directory');
    }
    return files;
  }

  void guard(Iterable<File> files, List<String> rules) {
    for (final file in files) {
      rulesByFile.putIfAbsent(file.path, () => <String>{}).addAll(rules);
    }
  }

  final notebooks = filesUnder('lib/ui/notebooks');
  guard(notebooks, [...common, ...fixedColors, 'Icon(Icons.']);
  guard(notebooks.where((file) => !file.path.contains('/controllers/')), [
    animation,
  ]);
  // SDK 菜单已由 expressive_menu_source_test.dart 在全应用统一检查。
  guard(filesUnder('lib/ui/diary_templates'), [
    ...common,
    ...fixedColors,
    animation,
    'Icon(Icons.',
    // createTag 会改写同名标签的颜色；模板只能补建缺失的标签。
    'createTag(',
  ]);
  guard(filesUnder('lib/ui/anniversaries'), [...common, animation]);
  // 待办：防抖计时在 controllers（TodoDebouncedWriter），不算动画时长。
  final todos = filesUnder('lib/ui/todos');
  guard(todos, [...common, ...fixedColors, 'Icon(Icons.']);
  guard(todos.where((file) => !file.path.contains('/controllers/')), [
    animation,
  ]);
  // 局域网同步界面：循环动画的周期也只取 ExpressiveMotion（pulseLoop 等）。
  guard(filesUnder('lib/ui/lan_sync'), [
    ...common,
    ...fixedColors,
    animation,
    'Icon(Icons.',
  ]);
  guard(filesUnder('lib/ui/calendar'), ['.showSnackBar(']);
  // 存储管理：公共组件、主题色与动效 token 同其他新模块。
  guard(filesUnder('lib/ui/storage'), [
    ...common,
    ...fixedColors,
    animation,
    'Icon(Icons.',
  ]);
  final appLock = filesUnder('lib/ui/app_lock');
  guard(appLock, [...common, ...fixedColors, 'Icon(Icons.']);
  // 控制器里的被拒保留时长是显示计时，不是动画时长。
  guard(appLock.where((file) => !file.path.contains('/controllers/')), [
    animation,
  ]);
  // 思维导图：公共组件、主题色与动效 token 同其他新模块；主题配色只经
  // MindMapPalette 由种子色推出（见 docs/rules/mind_maps.md）。
  final mindMaps = filesUnder('lib/ui/mind_maps');
  guard(mindMaps, [...common, ...fixedColors, 'Icon(Icons.']);
  guard(mindMaps.where((file) => !file.path.contains('/controllers/')), [
    animation,
  ]);
  // AI 助手：公共组件、主题色与动效 token 同其他新模块。
  final ai = filesUnder('lib/ui/ai');
  guard(ai, [...common, ...fixedColors, 'Icon(Icons.']);
  guard(ai.where((file) => !file.path.contains('/controllers/')), [animation]);
  // MCP 服务：公共组件、主题色与动效 token 同其他新模块。
  final mcp = filesUnder('lib/ui/mcp');
  guard(mcp, [...common, ...fixedColors, 'Icon(Icons.']);
  guard(mcp.where((file) => !file.path.contains('/controllers/')), [animation]);
  // 启动欢迎页与首次引导：公共组件、主题色与动效 token 同其他新模块。
  final onboarding = filesUnder('lib/ui/onboarding');
  guard(onboarding, [...common, ...fixedColors, 'Icon(Icons.']);
  guard(onboarding.where((file) => !file.path.contains('/controllers/')), [
    animation,
  ]);
  // 设置搜索：公共组件、主题色与动效 token 同其他新模块。
  guard(
    [
      for (final path in [
        'lib/ui/settings/models/settings_search_engine.dart',
        'lib/ui/settings/models/settings_search_entry.dart',
        'lib/ui/settings/models/settings_search_preferences.dart',
        'lib/ui/settings/providers/settings_search_provider.dart',
        'lib/ui/settings/controllers/settings_search_catalog.dart',
        'lib/ui/settings/controllers/settings_search_catalog_general.dart',
        'lib/ui/settings/controllers/settings_search_catalog_writing.dart',
        'lib/ui/settings/controllers/settings_search_catalog_organize.dart',
        'lib/ui/settings/controllers/settings_search_catalog_data.dart',
        'lib/ui/settings/controllers/settings_search_catalog_more.dart',
        'lib/ui/settings/controllers/settings_search_navigation.dart',
        'lib/ui/settings/pages/settings_search_page.dart',
        'lib/ui/settings/sections/settings_search_top_bar.dart',
        'lib/ui/settings/sections/settings_search_suggestions.dart',
        'lib/ui/settings/sections/settings_search_results.dart',
        'lib/ui/settings/widgets/settings_search_chip.dart',
        'lib/ui/settings/widgets/settings_search_tile.dart',
        'lib/ui/settings/widgets/settings_spotlight.dart',
      ])
        File(path),
    ],
    [...common, ...fixedColors, animation, 'Icon(Icons.'],
  );

  guard(
    [
      for (final directory in [
        'lib/ui/diaries/models/diary_card_style',
        'lib/ui/diaries/widgets/diary_card',
        'lib/ui/settings/sections/diary_card_style',
        'lib/ui/diaries/models/style_library',
        'lib/ui/settings/widgets/style_editor',
        'lib/ui/diaries/models/diary_preview_style',
        'lib/ui/diaries/widgets/diary_preview',
        'lib/ui/diaries/widgets/diary_toc',
        'lib/ui/settings/sections/diary_preview_style',
      ])
        ...filesUnder(directory),
      for (final path in [
        'lib/ui/diaries/viewmodels/diary_card_appearance.dart',
        'lib/ui/diaries/viewmodels/diary_card_colors.dart',
        'lib/ui/diaries/viewmodels/diary_card_date_formatter.dart',
        'lib/ui/diaries/viewmodels/diary_card_media_summary.dart',
        'lib/ui/diaries/viewmodels/diary_card_resolved_style.dart',
        'lib/ui/diaries/viewmodels/diary_card_shadows.dart',
        'lib/ui/diaries/viewmodels/diary_card_surface_spec.dart',
        'lib/ui/diaries/sections/diaries_list_section.dart',
        'lib/ui/settings/pages/diary_card_style_page.dart',
        'lib/ui/settings/controllers/diary_card_style_editor_controller.dart',
        'lib/ui/settings/controllers/style_editor_controller.dart',
        'lib/ui/settings/widgets/diary_card_color_tile.dart',
        'lib/ui/settings/widgets/settings_option_tiles.dart',
        'lib/ui/settings/sections/settings_diary_card_style_tile.dart',
        'lib/ui/diaries/pages/diary_preview_page.dart',
        'lib/ui/diaries/providers/diary_preview_style_provider.dart',
        'lib/ui/diaries/viewmodels/diary_preview_resolved_style.dart',
        'lib/ui/diaries/viewmodels/diary_preview_view_data.dart',
        'lib/ui/settings/pages/diary_preview_style_page.dart',
        'lib/ui/settings/controllers/diary_preview_style_editor_controller.dart',
        'lib/ui/settings/sections/settings_diary_preview_style_tile.dart',
        'lib/ui/settings/widgets/style_editor/style_editor_scaffold.dart',
        'lib/ui/settings/widgets/style_editor/style_custom_color_tile.dart',
        'lib/app/theme/seeded_theme_cache.dart',
        'lib/utils/text_stats.dart',
      ])
        File(path),
    ],
    [...common, animation],
  );

  guard(
    [
      for (final path in [
        'lib/ui/settings/pages/cloud_backup_page.dart',
        'lib/ui/settings/pages/cloud_backup_target_page.dart',
        'lib/ui/settings/sections/cloud_backup_account_section.dart',
        'lib/ui/settings/sections/cloud_backup_config_forms.dart',
        'lib/ui/settings/sections/cloud_backup_remote_list.dart',
        'lib/ui/settings/widgets/cloud_backup_authorization_dialogs.dart',
        'lib/ui/settings/widgets/cloud_backup_config_field.dart',
        'lib/ui/settings/widgets/cloud_backup_dialogs.dart',
        'lib/ui/settings/widgets/cloud_backup_provider_sheet.dart',
        'lib/ui/settings/pages/local_backup_page.dart',
        'lib/ui/settings/pages/local_backup_target_page.dart',
        'lib/ui/settings/sections/local_backup_folder_card.dart',
        'lib/ui/settings/sections/local_backup_policy_section.dart',
        'lib/ui/settings/sections/local_backup_list_section.dart',
        'lib/ui/settings/widgets/local_backup_dialogs.dart',
        'lib/ui/settings/widgets/local_backup_state_builder.dart',
      ])
        File(path),
    ],
    [
      ...common,
      ...fixedColors,
      animation,
      'ScaffoldMessenger',
      'Material Icons',
    ],
  );

  final sources = <String, List<String>>{
    for (final path in rulesByFile.keys) path: File(path).readAsLinesSync(),
  };
  final rules = rulesByFile.values.expand((rules) => rules).toSet().toList()
    ..sort();
  for (final rule in rules) {
    test('guarded UI sources avoid $rule', () {
      final pattern = rule == 'Material Icons'
          ? RegExp(r'(?<!FontAwesome)Icons\.')
          : RegExp(RegExp.escape(rule));
      final offenders = <String>[
        for (final entry in rulesByFile.entries)
          if (entry.value.contains(rule))
            for (final (index, line) in sources[entry.key]!.indexed)
              if (pattern.hasMatch(line)) '${entry.key}:${index + 1}',
      ];
      expect(offenders, isEmpty, reason: 'Uses $rule');
    });
  }
}
