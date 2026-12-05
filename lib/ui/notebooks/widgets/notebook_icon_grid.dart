import 'package:flutter/material.dart';

import '../../widgets/accent_icon_grid.dart';
import '../models/notebook_icon.dart';
import 'notebook_cover_parts.dart';

/// 日记本图标选择（外观见 [AccentIconGrid]）：选中的格子补间到日记本强调色
/// 的容器色。编辑页与快速新建弹窗共用。
class NotebookIconGrid extends StatelessWidget {
  const NotebookIconGrid({
    super.key,
    required this.selected,
    required this.color,
    required this.onSelected,
    this.icons = NotebookIcon.values,
  });

  final NotebookIcon selected;

  /// 强调色种子，决定选中格子的容器色。
  final int? color;
  final ValueChanged<NotebookIcon> onSelected;
  final List<NotebookIcon> icons;

  @override
  Widget build(BuildContext context) {
    final accent = notebookAccentColors(color, Theme.of(context).colorScheme);
    return AccentIconGrid<NotebookIcon>(
      items: icons,
      iconOf: (NotebookIcon icon) => icon.data,
      labelOf: (NotebookIcon icon) => icon.name,
      selected: selected,
      selectedFill: accent.container,
      selectedForeground: accent.onContainer,
      onSelected: onSelected,
    );
  }
}
