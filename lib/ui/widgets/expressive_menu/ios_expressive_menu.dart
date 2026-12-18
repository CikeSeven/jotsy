// 把明确的 Expressive 菜单配置编码成 UIKit 菜单。只读配置公开字段，不挂载
// Flutter 锚点或遍历 Element 树。不能无损表达的菜单由调用方整组回退。
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'expressive_menu_item.dart';
import 'expressive_menu_row.dart';
import 'expressive_submenu.dart';

/// UIKit 可持有展开时的旧菜单。每一版都用不同的动作 ID，回调只保留在 Dart。
class IosExpressiveMenu {
  IosExpressiveMenu._(List<Widget> items) : _source = List.of(items);

  static int _nextVersion = 0;
  final int _version = ++_nextVersion;
  final List<Widget> _source;
  final _actions = <String, VoidCallback>{};
  late final List<Map<String, Object>> rows;

  static IosExpressiveMenu? tryCreate(
    List<Widget> items, {
    IosExpressiveMenu? previous,
  }) {
    // 显隐或主题变化不重装同一份菜单；即便标题相同，换篇后的回调也不能复用。
    if (previous != null && listEquals(previous._source, items)) {
      return previous;
    }
    final menu = IosExpressiveMenu._(items);
    final rows = menu._encode(items, 'm${menu._version}');
    if (rows == null) return null;
    menu.rows = rows;
    return menu;
  }

  VoidCallback? actionFor(String id) => _actions[id];

  List<Map<String, Object>>? _encode(List<Widget> items, String prefix) {
    final result = <Map<String, Object>>[];
    for (final (index, item) in items.indexed) {
      final id = '$prefix:$index';
      if (item.runtimeType == ExpressiveMenuDivider) {
        result.add({'kind': 'divider', 'id': id});
        continue;
      }
      final Widget child;
      final Widget? leading;
      final row = <String, Object>{'id': id};
      switch (item) {
        case ExpressiveMenuItem():
          if (item.runtimeType != ExpressiveMenuItem ||
              item.focusNode != null ||
              item.highlighted ||
              item.secondary != null ||
              item.onSecondaryPressed != null ||
              item.trailingIcon != null) {
            return null;
          }
          child = item.child;
          leading = item.leadingIcon;
          final callback = item.onPressed;
          if (callback != null) _actions[id] = callback;
          final summary = item.summary;
          if (summary != null) {
            final label = _plainLabel(summary);
            if (label == null) return null;
            row['summary'] = label;
          }
          row.addAll({
            'kind': 'action',
            'enabled': callback != null,
            'selected': ?item.selected,
            'destructive': item.destructive,
            'closeOnActivate': item.closeOnActivate,
          });
        case ExpressiveSubmenuItem():
          if (item.runtimeType != ExpressiveSubmenuItem ||
              item.onCollapseRequest != null) {
            return null;
          }
          child = item.child;
          leading = item.leadingIcon;
          final children = _encode(item.menuChildren, id);
          if (children == null) return null;
          row.addAll({
            'kind': 'submenu',
            'enabled': children.isNotEmpty,
            'destructive': false,
            'closeOnActivate': false,
            'children': children,
          });
        default:
          return null;
      }
      final label = _plainLabel(child);
      if (label == null) return null;
      row['label'] = label;
      if (leading != null) {
        if (leading is! FaIcon) return null;
        final glyph = leading.icon;
        final size = leading.size ?? ExpressiveMenuRowMetrics.iconSize;
        if (glyph?.fontPackage != 'font_awesome_flutter' ||
            glyph?.fontFamily == null ||
            !size.isFinite ||
            size <= 0 ||
            size > 48) {
          return null;
        }
        row.addAll({
          'fontFamily': glyph!.fontFamily!,
          'codePoint': glyph.codePoint,
          'size': size,
        });
      }
      result.add(row);
    }
    return result;
  }

  // UIKit 直接读出标题和说明。自定义读屏文字需要保留在原 Flutter 条目中。
  static String? _plainLabel(Widget widget) =>
      widget.runtimeType == Text &&
          widget is Text &&
          (widget.semanticsLabel == null ||
              widget.semanticsLabel == widget.data)
      ? widget.data
      : null;
}
