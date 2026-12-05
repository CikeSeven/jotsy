// 自动同步的提示条（DESIGN.md §5.28 自动同步提示）。
//
// - 输入：同步控制器的事件流，以及取当前可用 context 的回调（宿主已销毁时
//   返回 null）；
// - 输出：无；
// - 副作用：收到 [LanSyncAutoSyncAppliedEvent] / [LanSyncAutoSyncNeedsAttentionEvent]
//   时经 showTrackedSnackBar（`blocksSyncWrite: false`，纯导航按钮不登记撤销窗口）
//   显示提示，按钮“查看”打开同步页；应用处于不可见或停帧状态（hidden / paused /
//   detached）时暂存并合并，回到可见态（resumed / inactive）后再展示，避免后台触发
//   的提示既不可见又卡住动画；桌面窗口可见但失焦（inactive）时直接显示。
//   其余事件交给同步页与各面板，这里不处理。
//
// 挂在首页（与自动检查更新同一处）：首页在整个应用生命周期里都在路由栈
// 底部，它的 context 能找到根 ScaffoldMessenger，提示条在任何页面上都看得见；
// 应用级的 MaterialApp.builder 位于 Navigator 之上，拿不到能 push 页面的
// context。由宿主在 dispose 时调用 [dispose] 取消订阅。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../home/widgets/home_hint_visibility_scope.dart';
import '../models/lan_sync_ui_events.dart';
import '../pages/lan_sync_page.dart';

/// 见文件头注释。
class LanSyncAutoSyncNotices {
  /// [_contextOf] 取当前可用的 context，宿主已销毁时返回 null。
  LanSyncAutoSyncNotices(Stream<LanSyncUiEvent> events, this._contextOf) {
    _subscription = events.listen(_handle);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycleChanged);
  }

  final BuildContext? Function() _contextOf;
  late final StreamSubscription<LanSyncUiEvent> _subscription;
  late final AppLifecycleListener _lifecycle;
  LanSyncUiEvent? _pending;

  /// 应用是否处于可见、仍在出帧的生命周期态：桌面可见但失焦（inactive）与引擎
  /// 前台口径一致，直接提示；仅 hidden / paused / detached 暂存。
  bool get _isVisible {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  void _onLifecycleChanged(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        state != AppLifecycleState.inactive) {
      return;
    }
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    _show(pending);
  }

  void _handle(LanSyncUiEvent event) {
    switch (event) {
      case LanSyncAutoSyncAppliedEvent(:final diaries):
        // 没有变化时控制器本就不发事件；这里再兜一次，0 篇不提示。
        if (diaries <= 0) return;
      case LanSyncAutoSyncNeedsAttentionEvent():
        break;
      default:
        return;
    }
    if (!_isVisible) {
      _enqueuePending(event);
      return;
    }
    _show(event);
  }

  void _enqueuePending(LanSyncUiEvent event) {
    final current = _pending;
    if (current is LanSyncAutoSyncNeedsAttentionEvent &&
        event is LanSyncAutoSyncAppliedEvent) {
      return;
    }
    if (current is LanSyncAutoSyncAppliedEvent &&
        event is LanSyncAutoSyncAppliedEvent &&
        current.peerId == event.peerId) {
      _pending = LanSyncAutoSyncAppliedEvent(
        peerId: event.peerId,
        peerName: event.peerName,
        diaries: current.diaries + event.diaries,
      );
      return;
    }
    _pending = event;
  }

  void _show(LanSyncUiEvent event) {
    final context = _contextOf();
    if (context == null || !context.mounted) return;
    final l10n = context.l10n;
    final String message;
    switch (event) {
      case LanSyncAutoSyncAppliedEvent(:final peerName, :final diaries):
        if (diaries <= 0) return;
        message = l10n.lanSyncAutoSyncApplied(peerName, diaries);
      case LanSyncAutoSyncNeedsAttentionEvent(:final peerName):
        message = l10n.lanSyncAutoSyncNeedsAttention(peerName);
      default:
        return;
    }
    final navigator = Navigator.of(context);
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        blocksSyncWrite: false,
        snackBar: SnackBar(
          persist: false,
          content: Row(
            children: <Widget>[
              // 图标取提示条正文的颜色：经典为反色、玻璃为玻璃上的可读色
              // （见 AppGlassSnackBarTheme），两种材质下都看得清。
              Builder(
                builder: (BuildContext context) => FaIcon(
                  FontAwesomeIcons.arrowsRotate,
                  size: 16,
                  color: DefaultTextStyle.of(context).style.color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          action: SnackBarAction(
            label: l10n.lanSyncReview,
            onPressed: () => navigator.push(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => const LanSyncPage(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 取消订阅与生命周期监听。
  void dispose() {
    _pending = null;
    _lifecycle.dispose();
    unawaited(_subscription.cancel());
  }
}
