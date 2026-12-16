// 将行与可选的二级选择器编成 UIKit 单选列表。索引只引用打开时的这一份快照。
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import 'ios_system_modal.dart';

class AppSheetChoice<T> {
  const AppSheetChoice({
    required this.icon,
    required this.title,
    this.detail,
    this.selected = false,
    this.destructive = false,
    this.value,
    this.picker,
  }) : assert((value == null) != (picker == null));

  final FaIconData icon;
  final String title;
  final String? detail;
  final bool selected;
  final bool destructive;
  final T? value;
  final IosSheet<T>? picker;
}

IosSheet<T> iosChoiceSheet<T>(
  BuildContext context,
  String title,
  List<AppSheetChoice<T>> rows,
) {
  return IosSheet(
    {
      'kind': 'choices',
      'title': title,
      'cancel': context.l10n.commonCancel,
      'rows': [
        for (final item in rows)
          {
            'title': item.title,
            'detail': ?item.detail,
            'selected': item.selected,
            'destructive': item.destructive,
            'codePoint': item.icon.codePoint,
            'fontFamily': item.icon.fontFamily!,
            'picker': ?item.picker?.configuration,
          },
      ],
    },
    (raw) {
      if (raw case {'index': int i} when i >= 0 && i < rows.length) {
        final item = rows[i];
        return item.picker?.decode(raw['selection']) ?? item.value;
      }
      return null;
    },
  );
}
