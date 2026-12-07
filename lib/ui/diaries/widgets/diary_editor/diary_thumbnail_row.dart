import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../widgets/width_layout_builder.dart';
import '../../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../models/diary_thumbnail_rows.dart';
import '../diary_image_thumbnail.dart';
import 'diary_thumbnail_reorder_cell.dart';

/// 页面块（`DiaryScrollPage` / `DiaryInlinePage`）里并排的一排小图。
///
/// 输入是这一排每张小图已经建好的块组件（`state.renderer.build`，各自带着
/// `node.key`）：每块仍是完整的图片块，选区、光标、点按菜单、退格选中都照
/// 常；这里只负责横着摆。每格宽为同一个边长（[diaryThumbnailExtentFor]，按
/// 整排的宽度算，经 [DiaryThumbnailExtent] 交给每张小图），格间
/// [kDiaryThumbnailRowGap]；整排按第一张的对齐靠行首 / 居中 / 居右。
///
/// 编辑页（有 [DiaryThumbnailReorderScope]）里每格包一层
/// [DiaryThumbnailReorderCell]：长按拿起、拖动时让位（见
/// `DiaryThumbnailReorderLayer`）。格子按节点带 key，排序后同一排里的格子
/// 跟着块走。
///
/// 只按宽度构建（[WidthLayoutBuilder]）：键盘升降逐帧改变高度时不重建这一
/// 排。
class DiaryThumbnailRowView extends StatelessWidget {
  const DiaryThumbnailRowView({
    super.key,
    required this.align,
    required this.nodes,
    required this.children,
  }) : assert(nodes.length == children.length);

  /// 第一张图片块的 `data.align`（center / right，其余靠行首）。
  final Object? align;

  /// 这一排的块，与 [children] 一一对应。
  final List<af.Node> nodes;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => WidthLayoutBuilder(
    builder: (context, width) {
      final extent = diaryThumbnailExtentFor(width);
      final reorder = DiaryThumbnailReorderScope.maybeOf(context);
      return DiaryThumbnailExtent(
        extent: extent,
        child: Align(
          alignment: switch (align) {
            'center' => Alignment.center,
            'right' => Alignment.centerRight,
            _ => AlignmentDirectional.centerStart,
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(width: kDiaryThumbnailRowGap),
                SizedBox(
                  key: ObjectKey(nodes[i]),
                  width: extent,
                  child: reorder == null
                      ? children[i]
                      : DiaryThumbnailReorderCell(
                          host: reorder,
                          node: nodes[i],
                          child: children[i],
                        ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// 顶层块的分排（[diaryThumbnailRows]）变了才重建 [builder]。
///
/// 为什么要单独监听：页面块只在顶层块增删时重建（上游根节点的通知），
/// 某张图片设为 / 取消小图只通知它自己——它还画在原来那一项里，一排的
/// 划分却已经变了。这里在每个事务应用后（事务流同步广播，与节点通知同一
/// 帧）重算分排，有变化就重建列表：一排的几块挪进第一张那一项、其余项
/// 变空，块组件带着 `node.key` 在同一帧里换位置，不会出现同一个 key 两处
/// 都有。页面块重建（顶层块增删）时也重算。
class DiaryThumbnailRowsBuilder extends StatefulWidget {
  const DiaryThumbnailRowsBuilder({
    super.key,
    required this.state,
    required this.root,
    required this.builder,
  });

  final af.EditorState state;

  /// 页面根节点。
  final af.Node root;

  /// 每次调用都应生成新的列表项（分排变了，旧的项不能沿用）。
  final WidgetBuilder builder;

  @override
  State<DiaryThumbnailRowsBuilder> createState() =>
      _DiaryThumbnailRowsBuilderState();
}

class _DiaryThumbnailRowsBuilderState extends State<DiaryThumbnailRowsBuilder> {
  /// 上一次构建时的分排。在 initState 里算好：不能是惰性初值，否则第一次
  /// 读取已在改动之后，比较不出变化。
  late List<DiaryThumbnailRow> _rows;
  List<af.Node>? _lastChildren;
  StreamSubscription<af.EditorTransactionValue>? _edits;

  List<DiaryThumbnailRow> _compute() {
    final children = widget.root.children;
    _lastChildren = children;
    return diaryThumbnailRows(children);
  }

  @override
  void initState() {
    super.initState();
    _rows = _compute();
    _listen();
  }

  void _listen() {
    _edits = widget.state.transactionStream.listen((event) {
      if (event.$1 != af.TransactionTime.after) return;
      final change = _classifyTransaction(event.$2);
      if (change == _ThumbnailTxImpact.none) return;
      _refresh(forceRebuild: change == _ThumbnailTxImpact.rowAlign);
    });
  }

  /// 过滤不影响顶层小图分排的事务：普通正文打字（[af.UpdateTextOperation]）、
  /// 行内格式、以及嵌套子块改动不会改变顶层分排，直接跳过整篇扫描。
  static _ThumbnailTxImpact _classifyTransaction(af.Transaction tx) {
    var impact = _ThumbnailTxImpact.none;
    for (final op in tx.operations) {
      if (op.path.length != 1) continue;
      if (op is af.UpdateTextOperation) continue;
      if (op is af.UpdateOperation) {
        if (op.attributes[kDiaryImageThumbnailKey] !=
            op.oldAttributes[kDiaryImageThumbnailKey]) {
          return _ThumbnailTxImpact.rows;
        }
        if (op.attributes['align'] != op.oldAttributes['align'] &&
            op.attributes[kDiaryImageThumbnailKey] == true) {
          impact = _ThumbnailTxImpact.rowAlign;
        }
        continue;
      }
      // 顶层插入、删除或块类型变更可能改变小图分排。
      return _ThumbnailTxImpact.rows;
    }
    return impact;
  }

  void _refresh({bool forceRebuild = false}) {
    if (!mounted) return;
    // 构建、布局途中应用的事务（个别块在回调里改文档）不能当场标脏，留到
    // 这一帧结束；其余（点按、打字、菜单）当场重建，与节点通知同一帧。
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _refresh(forceRebuild: forceRebuild),
      );
      return;
    }
    final next = _compute();
    if (forceRebuild || !listEquals(next, _rows)) {
      setState(() => _rows = next);
    }
  }

  @override
  void didUpdateWidget(DiaryThumbnailRowsBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      unawaited(_edits?.cancel());
      _listen();
    }
    if (!identical(widget.root.children, _lastChildren) ||
        oldWidget.state != widget.state ||
        oldWidget.root != widget.root) {
      _rows = _compute();
    }
  }

  @override
  void dispose() {
    unawaited(_edits?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

enum _ThumbnailTxImpact { none, rows, rowAlign }
