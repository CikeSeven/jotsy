// 只替换标准对话框的卡片材质。SDK 仍负责键盘避让、约束、滚动、按钮溢出、
// 焦点和语义；业务子树不拆解，平台视图不持有任何业务动作。
part of 'app_dialog.dart';

const _dialogShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(AppRadii.dialog)),
);

Widget? _nativeDialog(BuildContext context, Widget dialog) {
  final shape = DialogTheme.of(context).shape;
  if (shape != null && shape != _dialogShape) return null;

  // 不展开 Builder / PopScope / 自定义子类，也不能把 adaptive 当普通 AlertDialog。
  // 调用方明确指定材质、形状或裁剪时，改成透明或套第二层圆角都不是无损替换。
  if (dialog is AlertDialog && dialog.runtimeType == AlertDialog) {
    if (dialog.backgroundColor != null ||
        dialog.elevation != null ||
        dialog.shadowColor != null ||
        dialog.surfaceTintColor != null ||
        dialog.shape != null ||
        dialog.clipBehavior != null) {
      return null;
    }
    return _LiquidAlertDialog(
      dialog,
      Theme.of(context),
      TextButtonTheme.of(context),
    );
  }
  if (dialog is Dialog &&
      dialog.runtimeType == Dialog &&
      _plainDialogContent(dialog.child) &&
      dialog.backgroundColor == null &&
      // Dialog.fullscreen 固定 elevation 为 0，不能当居中卡片处理。
      dialog.elevation == null &&
      dialog.shadowColor == null &&
      dialog.surfaceTintColor == null &&
      dialog.shape == null &&
      dialog.clipBehavior == null) {
    return _glassCard(dialog);
  }
  return null;
}

// 普通 Dialog 没有 AlertDialog 的内容槽，只接受直接可确认的前景。
// 自绘卡片、全屏画布及未知业务外壳都不猜测其内部底色或越界绘制方式。
bool _plainDialogContent(Widget? child) => switch (child) {
  Text() ||
  RichText() ||
  Padding() ||
  SizedBox() ||
  ConstrainedBox() ||
  SingleChildScrollView() ||
  TextField() ||
  Column(mainAxisSize: MainAxisSize.min) ||
  Row(mainAxisSize: MainAxisSize.min) => true,
  _ => false,
};

Widget _glassCard(Dialog dialog) => Dialog(
  key: dialog.key,
  backgroundColor: Colors.transparent,
  elevation: 0,
  shadowColor: Colors.transparent,
  surfaceTintColor: Colors.transparent,
  shape: _dialogShape,
  clipBehavior: Clip.none,
  insetPadding: dialog.insetPadding,
  insetAnimationCurve: dialog.insetAnimationCurve,
  insetAnimationDuration: dialog.insetAnimationDuration,
  alignment: dialog.alignment,
  constraints: dialog.constraints,
  semanticsRole: dialog.semanticsRole,
  child: IosLiquidGlassSurface(
    cornerRadius: AppRadii.dialog,
    // 打开后切换高对比度时，只把 UIKit 背景换为实色。不能整棵换回原 Dialog，
    // 否则输入框会丢掉焦点、未提交的组字与局部状态。
    backgroundBuilder: (context, passive) {
      if (AppGlass.of(context).translucent) return passive;
      return DecoratedBox(
        decoration: ShapeDecoration(
          shape: _dialogShape,
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
        ),
      );
    },
    child: dialog.child!,
  ),
);

/// 只接管 AlertDialog 的最外层 Dialog，不复制 SDK 的 IntrinsicWidth、Flexible、
/// OverflowBar 或读屏逻辑。副标题和操作区的紧凑布局只用于普通文字提示。
class _LiquidAlertDialog extends AlertDialog {
  _LiquidAlertDialog(
    AlertDialog source,
    ThemeData theme,
    TextButtonThemeData buttons,
  ) : super(
        key: source.key,
        icon: source.icon,
        iconPadding: source.iconPadding,
        iconColor: source.iconColor,
        title: _centerText(source.title),
        titlePadding: source.titlePadding,
        titleTextStyle:
            source.titleTextStyle ??
            theme.textTheme.titleMedium?.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
        content: _centerText(source.content),
        contentPadding:
            source.contentPadding ??
            (source.content is Text && source.title != null
                ? const EdgeInsets.fromLTRB(22, 8, 22, 18)
                : null),
        contentTextStyle:
            source.contentTextStyle ??
            theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
        actions: _dialogActions(source, theme, buttons),
        actionsPadding:
            source.actionsPadding ?? const EdgeInsets.fromLTRB(12, 0, 12, 12),
        actionsAlignment: source.actionsAlignment ?? MainAxisAlignment.center,
        actionsOverflowAlignment:
            source.actionsOverflowAlignment ?? OverflowBarAlignment.center,
        actionsOverflowDirection: source.actionsOverflowDirection,
        actionsOverflowButtonSpacing: source.actionsOverflowButtonSpacing ?? 8,
        buttonPadding: source.buttonPadding,
        semanticLabel: source.semanticLabel,
        insetPadding:
            source.insetPadding ??
            const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        alignment: source.alignment,
        constraints: source.constraints,
        // 大字号的长说明允许滚动，但不把列表或表单装进额外的滚动容器。
        scrollable:
            source.scrollable ||
            (source.content is Text &&
                (source.title == null || source.title is Text)),
      );

  @override
  Widget build(BuildContext context) {
    final card = super.build(context);
    // SDK 将来若不再直接返回 Dialog，不猜它的内部层级。
    return card is Dialog && card.child != null ? _glassCard(card) : card;
  }
}

Widget? _centerText(Widget? child) => child is Text
    ? DefaultTextStyle.merge(textAlign: TextAlign.center, child: child)
    : child;

List<Widget>? _dialogActions(
  AlertDialog source,
  ThemeData theme,
  TextButtonThemeData buttons,
) {
  final actions = source.actions;
  if (actions == null ||
      actions.length > 2 ||
      !actions.every((a) => a is TextButton)) {
    return actions;
  }
  // 只改按钮的默认衬底与字阶，保持业务设置的 error / primary、禁用态和顺序。
  final style = (buttons.style ?? const ButtonStyle()).copyWith(
    // 回退到 Flutter 的表单也不能继承 MD3 按压时的胶囊变方动画。
    shape: const WidgetStatePropertyAll(StadiumBorder()),
    splashFactory: NoSplash.splashFactory,
    minimumSize: WidgetStatePropertyAll(
      Size(actions.length == 1 ? 248 : 120, 48),
    ),
    backgroundColor: WidgetStatePropertyAll(
      OnGlass.wellColor(theme.colorScheme),
    ),
    textStyle: WidgetStatePropertyAll(theme.textTheme.titleMedium),
  );
  final data = TextButtonThemeData(style: style);
  return [
    for (final action in actions) TextButtonTheme(data: data, child: action),
  ];
}
