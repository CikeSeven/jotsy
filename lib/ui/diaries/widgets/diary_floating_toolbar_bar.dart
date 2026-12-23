part of 'diary_floating_toolbar.dart';

/// 工具栏一排与单个工具的构建，从 [DiaryFloatingToolbar] 拆出；面板状态机
/// 仍在主文件里，这里只读取状态并转发点按。
extension _DiaryFloatingToolbarBar on _DiaryFloatingToolbarState {
  Widget _buildBar(
    BuildContext context,
    DiaryToolbarLayout layout,
    double width,
  ) {
    final actions = [for (final item in layout.pinned) _toolAction(item)];
    final more = layout.hasOverflow
        ? DiaryToolbarMoreButton(
            controller: widget.controller,
            overflow: layout.overflow,
            expanded: _moreExpanded,
            recordingOpen: widget.recordingOpen,
            onPressed: _toggleMore,
          )
        : null;
    final fallback = more == null
        ? _buildCompactBar(context, actions)
        : _buildOverflowBar(context, layout, actions, more);
    if (!IosLiquidGlassToolbarRow.available(context)) return fallback;
    return _nativeBar(context, layout, width, actions, more, fallback);
  }

  /// 全部放得下：紧凑居中（与改版前一致）。
  Widget _buildCompactBar(
    BuildContext context,
    List<DiaryToolbarAction> items,
  ) {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var index = 0; index < items.length; index++) ...<Widget>[
            if (index > 0) const SizedBox(width: kDiaryToolbarItemGap),
            _buildTool(context, items[index]),
          ],
        ],
      ),
    );
  }

  /// 放不下：整排按列等分，常驻工具从左依次占格，「更多」固定在最后一格；
  /// 「更多」面板沿用同样的列宽，上下两部分的按钮对齐成一张网格。
  Widget _buildOverflowBar(
    BuildContext context,
    DiaryToolbarLayout layout,
    List<DiaryToolbarAction> actions,
    DiaryToolbarMoreButton more,
  ) {
    final cellWidth = _overflowCellWidth(layout, _width);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: kDiaryToolbarHorizontalPadding,
      ),
      child: Row(
        children: <Widget>[
          for (final action in actions) _overflowCell(context, action, layout),
          const Spacer(),
          SizedBox(
            width: cellWidth,
            child: Center(
              child: _scaledTool(more, width: kDiaryToolbarButtonExtent),
            ),
          ),
        ],
      ),
    );
  }

  double _overflowCellWidth(DiaryToolbarLayout layout, double width) =>
      (width - 2 * kDiaryToolbarHorizontalPadding) / layout.columns;

  Widget _overflowCell(
    BuildContext context,
    DiaryToolbarAction action,
    DiaryToolbarLayout layout,
  ) => SizedBox(
    width:
        _overflowCellWidth(layout, _width) * diaryToolbarItemSlots(action.tool),
    child: Center(child: _buildTool(context, action)),
  );

  DiaryColorTarget? _colorTargetFor(DiaryToolbarItem item) => switch (item) {
    DiaryToolbarItem.textColor => DiaryColorTarget.text,
    DiaryToolbarItem.backgroundColor => DiaryColorTarget.background,
    _ => null,
  };

  /// 常驻按钮与「更多」共用动作路由，面板的开关仍由工具栏状态机处理。
  DiaryToolbarAction _toolAction(
    DiaryToolbarItem item, {
    bool fromMore = false,
  }) {
    VoidCallback? onPressed;
    var panelOpen = false;
    if (_colorTargetFor(item) case final target?) {
      onPressed = () => _handleColorTool(target, fromMore: fromMore);
      panelOpen =
          _panel == _ToolbarPanel.color &&
          _colorTarget == target &&
          !_panelFromMore;
    } else if (item == DiaryToolbarItem.orderedList ||
        item == DiaryToolbarItem.bulletList) {
      onPressed = () => _handleListTool(item, fromMore: fromMore);
      panelOpen = _listPanelOpenFor(item);
    } else if (_textStylePanelFor(item) != null) {
      onPressed = () => _handleTextStyleTool(item, fromMore: fromMore);
      panelOpen = _textStylePanelOpenFor(item);
    } else if (item == DiaryToolbarItem.callout) {
      onPressed = () => _handleCalloutTool(fromMore: fromMore);
      panelOpen = _calloutPanelOpen;
    } else if (item == DiaryToolbarItem.table) {
      onPressed = () => _handleTableTool(fromMore: fromMore);
      panelOpen = _tablePanelOpen;
    } else if (item == DiaryToolbarItem.codeBlock) {
      onPressed = () => _handleCodeBlockTool(fromMore: fromMore);
      panelOpen = _panel == _ToolbarPanel.code && !_panelFromMore;
    }
    return DiaryToolbarAction(
      tool: item,
      controller: widget.controller,
      onPressed: onPressed,
      panelOpen: !fromMore && panelOpen,
      currentTimeFormatPattern: widget.currentTimeFormatPattern,
      onRecordingPressed: widget.onRecordingPressed,
      recordingOpen: widget.recordingOpen,
      onAiPressed: widget.onAiPressed,
      aiOpen: widget.aiOpen,
      onMediaPressed: widget.onMediaPressed,
      activeMediaKind: widget.mediaImportController?.activeKind,
      mediaImportBusy: widget.mediaImportController?.isBusy ?? false,
    );
  }

  /// 特殊按钮保留各自的 Flutter 外观和来源菜单。
  Widget _buildTool(BuildContext context, DiaryToolbarAction action) {
    final item = action.tool;
    final Widget tool;
    if (_colorTargetFor(item) case final target?) {
      tool = DiaryToolbarColorButton(
        controller: widget.controller,
        target: target,
        selected: action.panelOpen,
        tooltip: item.label(context.l10n),
        onPressed: action.onPressed!,
      );
    } else if (item == DiaryToolbarItem.table) {
      tool = DiaryToolbarTableButton(
        controller: widget.controller,
        panelOpen: action.panelOpen,
        tooltip: item.label(context.l10n),
        onPressed: action.onPressed!,
      );
    } else if (item == DiaryToolbarItem.codeBlock) {
      tool = DiaryToolbarCodeBlockButton(
        controller: widget.controller,
        panelOpen: action.panelOpen,
        tooltip: item.label(context.l10n),
        onPressed: action.onPressed!,
      );
    } else if (_cameraKindFor(item) case final kind?) {
      // 能拍摄时图片 / 视频先选来源；按钮本身（停用、导入中的加载图标）
      // 照旧由 buildDiaryToolbarItem 画，点按改为开合菜单。
      final mediaImportController = widget.mediaImportController;
      final onMediaPressed = widget.onMediaPressed;
      tool = DiaryToolbarMediaSourceButton(
        kind: kind,
        onPickFromLibrary: () => onMediaPressed?.call(kind),
        onCapture: () => widget.onCameraPressed!(kind),
        builder: (context, onPressed, menuOpen) => buildDiaryToolbarItem(
          context,
          item,
          widget.controller,
          onPressed: onPressed,
          panelOpen: menuOpen,
          recordingOpen: widget.recordingOpen,
          onMediaPressed: onMediaPressed,
          activeMediaKind: mediaImportController?.activeKind,
          mediaImportBusy: mediaImportController?.isBusy ?? false,
        ),
      );
    } else {
      tool = action.buildButton();
    }
    return KeyedSubtree(
      key: ValueKey('diary-toolbar-tool-${item.storageKey}'),
      child: _scaledTool(tool, width: diaryToolbarItemExtent(item)),
    );
  }

  /// 图片 / 视频工具在能拍摄时（给了 [DiaryFloatingToolbar.onCameraPressed]）
  /// 对应的媒体类型；其余工具为 null。
  DiaryMediaKind? _cameraKindFor(DiaryToolbarItem item) {
    if (widget.onCameraPressed == null) return null;
    return switch (item) {
      DiaryToolbarItem.image => DiaryMediaKind.image,
      DiaryToolbarItem.video => DiaryMediaKind.video,
      _ => null,
    };
  }

  Widget _scaledTool(Widget tool, {required double width}) =>
      diaryToolbarScaledTool(tool, width: width, scale: _scale);
}
