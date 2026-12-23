part of 'diary_floating_toolbar.dart';

/// 仅将常驻行交给原生外壳。输入是已排布的工具动作，点按沿用编辑器命令；
/// 不移动焦点，不为「更多」另开菜单，也不接管卡片内的任何面板。
extension _DiaryFloatingToolbarNative on _DiaryFloatingToolbarState {
  Widget _nativeBar(
    BuildContext context,
    DiaryToolbarLayout layout,
    double width,
    List<DiaryToolbarAction> actions,
    DiaryToolbarMoreButton? more,
    Widget fallback,
  ) {
    // 导入动画仍由 Flutter 绘制；收在「更多」里的加载项不影响底行。
    if (actions.any((action) => action.loading)) return fallback;
    final scale = _scale;
    final extent = diaryToolbarButtonExtent(scale);
    final cell = layout.hasOverflow ? _overflowCellWidth(layout, width) : null;
    if (cell != null && cell < extent) return fallback;
    final slots = _nativeSlots(actions, width, cell, scale);
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final size = kDiaryToolbarIconSize * scale;
    final controller = widget.controller;
    // 查找和段落选择先改变会话，下一帧才撤下原生行。期间不能执行旧按钮。
    bool canActivate() =>
        mounted &&
        identical(widget.controller, controller) &&
        !controller.find.isOpen &&
        !controller.blockSelection.isActive;

    final listeners = <Listenable>{
      for (final action in actions) ?action.listenable,
      if (more != null) more.controller,
    };
    // 快照只在本次排布内复用。面板、主题、尺寸或回调改变时外层会重新构建；
    // 普通打字未改变任何按钮时则不让原生外壳重新注册、编码整行。
    List<({DiaryToolbarButtonSnapshot state, Color? marker})>? previous;
    bool? previousDot;
    Widget? row;
    return ListenableBuilder(
      listenable: Listenable.merge(listeners.toList()),
      builder: (context, _) {
        final snapshots = [
          for (final slot in slots)
            (
              state: slot.action.snapshot(outdent: slot.outdent),
              marker: _selectionColor(slot.action),
            ),
        ];
        final dot = more?.showDot ?? false;
        if (previousDot == dot && listEquals(previous, snapshots)) return row!;
        previous = snapshots;
        previousDot = dot;
        final items = <IosGlassToolbarItem>[];
        for (final (index, slot) in slots.indexed) {
          final action = slot.action;
          final snapshot = snapshots[index].state;
          final callback = action.callback(
            context,
            snapshot,
            outdent: slot.outdent,
          );
          // 只有原本可点的媒体按钮才有来源菜单。禁用时撤销整份菜单。
          IosExpressiveMenu? menu;
          final kind = _cameraKindFor(action.tool);
          if (kind != null && callback != null) {
            final capture = widget.onCameraPressed!;
            // 导入开始后到下一帧撤销菜单前，可能还有 UIKit 事件在途。
            // 重新读取同一工具的可用状态，不依赖构建时的忙碌快照。
            VoidCallback whenEnabled(VoidCallback select) => () {
              if (_toolAction(action.tool).snapshot().enabled) select();
            };

            menu = IosExpressiveMenu.tryCreate(
              DiaryToolbarMediaSourceButton.menuItems(
                l10n,
                kind: kind,
                onPickFromLibrary: whenEnabled(callback),
                onCapture: whenEnabled(() => capture(kind)),
              ),
            );
            if (menu == null) return row = fallback;
          }
          items.add(
            IosGlassToolbarItem(
              id: slot.outdent ? 'outdent' : action.tool.storageKey,
              label: action.label(l10n, outdent: slot.outdent),
              icon: action.icon(snapshot, outdent: slot.outdent),
              size: size,
              color: !snapshot.enabled
                  ? colors.onSurface.withValues(alpha: 0.38)
                  : snapshot.active
                  ? colors.onPrimaryContainer
                  : colors.onSurface,
              centerX: slot.centerX,
              extent: extent,
              selected: snapshot.active,
              selectedColor: colors.primaryContainer,
              dotColor: snapshots[index].marker,
              menu: menu,
              onPressed: menu == null && callback != null
                  ? () {
                      if (canActivate() &&
                          action.snapshot(outdent: slot.outdent).enabled) {
                        callback();
                      }
                    }
                  : null,
            ),
          );
        }
        if (more != null) {
          items.add(
            IosGlassToolbarItem(
              id: 'more',
              label: more.label(l10n),
              icon: more.icon,
              size: size,
              color: more.expanded
                  ? colors.onPrimaryContainer
                  : colors.onSurface,
              centerX: width - kDiaryToolbarHorizontalPadding - cell! / 2,
              extent: extent,
              selected: more.expanded,
              selectedColor: colors.primaryContainer,
              dotColor: dot ? colors.primary : null,
              value: dot ? l10n.diaryToolbarMoreToolsActive : null,
              onPressed: () {
                if (canActivate()) more.onPressed();
              },
            ),
          );
        }
        return row = IosLiquidGlassToolbarRow(
          height: diaryToolbarBarHeight(scale),
          items: items,
          fallback: fallback,
        );
      },
    );
  }

  Color? _selectionColor(DiaryToolbarAction action) {
    final target = _colorTargetFor(action.tool);
    if (target == null) return null;
    return DiaryColorValue.of(
      action.controller.selectionAttributes,
      target,
    ).color;
  }
}

/// 等分时中心落在工具占用的整组列中间；紧凑时按实际宽度整排居中。
/// 缩进在两格中间再按原按钮间距拆开。始终使用逻辑坐标，RTL 由宿主镜像。
List<({DiaryToolbarAction action, double centerX, bool outdent})> _nativeSlots(
  List<DiaryToolbarAction> actions,
  double width,
  double? cell,
  double scale,
) {
  final slots = <({DiaryToolbarAction action, double centerX, bool outdent})>[];
  var left = kDiaryToolbarHorizontalPadding;
  if (cell == null) {
    var total = (actions.length - 1) * kDiaryToolbarItemGap;
    for (final action in actions) {
      total += diaryToolbarItemExtent(action.tool, scale: scale);
    }
    left = (width - total) / 2;
  }
  for (final action in actions) {
    final span = cell == null
        ? diaryToolbarItemExtent(action.tool, scale: scale)
        : diaryToolbarItemSlots(action.tool) * cell;
    final center = left + span / 2;
    final indent = action.tool == DiaryToolbarItem.indent;
    final offset = indent
        ? (kDiaryToolbarButtonExtent + kDiaryToolbarIndentGap) * scale / 2
        : 0.0;
    slots.add((action: action, centerX: center - offset, outdent: false));
    if (indent) {
      slots.add((action: action, centerX: center + offset, outdent: true));
    }
    left += span + (cell == null ? kDiaryToolbarItemGap : 0);
  }
  return slots;
}
