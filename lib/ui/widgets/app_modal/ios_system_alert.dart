// 仅转译无损的标准文字确认框。业务回调仍拿着该对话框的 BuildContext，
// UIKit 只回传按下的下标，不能由按钮标题猜测业务结果。
part of 'app_dialog.dart';

Widget? _systemAlert(
  BuildContext context,
  AlertDialog dialog,
  Widget fallback,
) {
  final actions = dialog.actions;
  final title = dialog.title;
  final message = dialog.content;
  if (dialog.icon != null ||
      dialog.semanticLabel != null ||
      (title != null && (title is! Text || title.data == null)) ||
      (message != null && (message is! Text || message.data == null)) ||
      (title == null && message == null) ||
      actions == null ||
      actions.isEmpty ||
      actions.length > 2) {
    return null;
  }
  final rows = <Map<String, Object>>[];
  final callbacks = <VoidCallback>[];
  final colors = Theme.of(context).colorScheme;
  for (final action in actions) {
    if (action is! TextButton ||
        action.onLongPress != null ||
        action.onPressed == null) {
      return null;
    }
    final text = action.child;
    if (text is! Text || text.data == null) return null;
    final color = action.style?.foregroundColor?.resolve(const {});
    final destructive = color == colors.error;
    rows.add({
      'title': text.data!,
      'destructive': destructive,
      'cancel': !destructive && actions.length == 2 && rows.isEmpty,
    });
    callbacks.add(action.onPressed!);
  }
  return IosSystemModal(
    configuration: {
      'kind': 'alert',
      'title': ?(title as Text?)?.data,
      'message': ?(message as Text?)?.data,
      'actions': rows,
    },
    fallback: fallback,
    onComplete: (index) {
      if (index is int && index >= 0 && index < callbacks.length) {
        callbacks[index]();
      } else {
        Navigator.of(context).pop();
      }
    },
  );
}
