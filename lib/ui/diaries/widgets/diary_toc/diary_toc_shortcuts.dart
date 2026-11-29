import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/services/app_platform.dart';

/// 桌面端标题目录快捷键的请求种类（#406 §5）：
/// - [toggle]：`Ctrl / ⌘ + Shift + O` 打开 / 聚焦 / 关闭目录；
/// - [prevHeading]：`Alt + ↑` 跳到上一节；
/// - [nextHeading]：`Alt + ↓` 跳到下一节。
enum DiaryTocShortcutKind { toggle, prevHeading, nextHeading }

/// 预览页（单篇 / 翻页器）向当前日记发出的目录快捷键请求通道，与
/// `DiaryPreviewFindRequests` 同款：翻页器同时挂载相邻多篇时按 [targetDiaryId]
/// 精准派发给当前那一篇。
class DiaryPreviewTocRequests extends ChangeNotifier {
  DiaryPreviewTocRequests({String? initialActiveDiaryId})
    : activeDiaryId = ValueNotifier<String?>(initialActiveDiaryId);

  String? _targetDiaryId;
  DiaryTocShortcutKind? _kind;
  int _seq = 0;

  /// 翻页器当前停留的日记 id：翻到新页时对应页的细条重放进场动画，离开的页
  /// 顺手关闭打开中的目录卡片，不触发整页重建。
  final ValueNotifier<String?> activeDiaryId;

  String? get targetDiaryId => _targetDiaryId;
  DiaryTocShortcutKind? get kind => _kind;
  int get seq => _seq;

  void dispatch(String diaryId, DiaryTocShortcutKind kind) {
    _targetDiaryId = diaryId;
    _kind = kind;
    _seq += 1;
    notifyListeners();
  }

  @override
  void dispose() {
    activeDiaryId.dispose();
    super.dispose();
  }

  static DiaryPreviewTocRequests? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_DiaryPreviewTocScope>()
        ?.requests;
  }
}

/// 在 `DesktopPageKeys` 外面接住桌面的 `Ctrl / ⌘ + Shift + O` 与 `Alt + ↑ / ↓`，
/// 交给 [currentDiaryId] 那一篇。手机上只提供通道，不注册快捷键。
class DiaryPreviewTocShortcuts extends StatefulWidget {
  const DiaryPreviewTocShortcuts({
    super.key,
    required this.currentDiaryId,
    this.activeDiaryId,
    required this.child,
  });

  final String Function() currentDiaryId;

  /// 翻页器传入当前页的日记 id，用于不重建子页而通知细条重放进场。
  final String? activeDiaryId;
  final Widget child;

  @override
  State<DiaryPreviewTocShortcuts> createState() =>
      _DiaryPreviewTocShortcutsState();
}

class _DiaryPreviewTocShortcutsState extends State<DiaryPreviewTocShortcuts> {
  late final DiaryPreviewTocRequests _requests = DiaryPreviewTocRequests(
    initialActiveDiaryId: widget.activeDiaryId,
  );

  @override
  void didUpdateWidget(DiaryPreviewTocShortcuts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeDiaryId != widget.activeDiaryId) {
      _requests.activeDiaryId.value = widget.activeDiaryId;
    }
  }

  @override
  void dispose() {
    _requests.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scoped = _DiaryPreviewTocScope(
      requests: _requests,
      child: widget.child,
    );
    return DiaryTocShortcuts(
      onToggle: () => _requests.dispatch(
        widget.currentDiaryId(),
        DiaryTocShortcutKind.toggle,
      ),
      onStep: (delta) => _requests.dispatch(
        widget.currentDiaryId(),
        delta < 0
            ? DiaryTocShortcutKind.prevHeading
            : DiaryTocShortcutKind.nextHeading,
      ),
      child: scoped,
    );
  }
}

class _DiaryPreviewTocScope extends InheritedWidget {
  const _DiaryPreviewTocScope({required this.requests, required super.child});

  final DiaryPreviewTocRequests requests;

  @override
  bool updateShouldNotify(_DiaryPreviewTocScope oldWidget) =>
      oldWidget.requests != requests;
}

/// 单页（如阅读式编辑页）直接使用的桌面标题目录快捷键（仅在 [AppPlatform.isDesktop] 生效）。
class DiaryTocShortcuts extends StatelessWidget {
  const DiaryTocShortcuts({
    super.key,
    required this.onToggle,
    required this.onStep,
    required this.child,
  });

  final VoidCallback onToggle;
  final ValueChanged<int> onStep;
  final Widget child;

  static SingleActivator toggleActivator() {
    final apple = switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => true,
      _ => false,
    };
    return SingleActivator(
      LogicalKeyboardKey.keyO,
      control: !apple,
      meta: apple,
      shift: true,
    );
  }

  static const SingleActivator prevHeadingActivator = SingleActivator(
    LogicalKeyboardKey.arrowUp,
    alt: true,
  );

  static const SingleActivator nextHeadingActivator = SingleActivator(
    LogicalKeyboardKey.arrowDown,
    alt: true,
  );

  @override
  Widget build(BuildContext context) {
    if (!AppPlatform.isDesktop) return child;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        toggleActivator(): onToggle,
        prevHeadingActivator: () => onStep(-1),
        nextHeadingActivator: () => onStep(1),
      },
      child: child,
    );
  }
}
