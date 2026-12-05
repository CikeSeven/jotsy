import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_fonts.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/app_platform.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../models/todo_focus_settings.dart';
import '../../../core/services/todo_reminders/todo_focus_format.dart';
import '../viewmodels/todo_focus_labels.dart';
import '../viewmodels/todo_focus_motion.dart';
import '../viewmodels/todo_focus_palette.dart';
import '../viewmodels/todo_habit_board.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../viewmodels/todo_habit_style.dart';
import '../viewmodels/todo_priority_colors.dart';
import 'todo_focus_custom_controls.dart';
import 'todo_focus_dial_styles.dart';
import 'todo_focus_journey.dart';

/// 自定义专注面板“外观”标签页：主题预设、六种表盘、四态 18 形状、十色盘与画面。
class FocusLookTab extends StatefulWidget {
  const FocusLookTab({
    super.key,
    required this.settings,
    required this.colors,
    required this.appScheme,
    required this.miniClock,
    required this.onUpdate,
    required this.onPreviewShape,
  });

  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final ColorScheme appScheme;
  final ValueNotifier<double> miniClock;
  final ValueChanged<TodoFocusSettings> onUpdate;
  final ValueChanged<TodoFocusShape> onPreviewShape;

  @override
  State<FocusLookTab> createState() => _FocusLookTabState();
}

class _FocusLookTabState extends State<FocusLookTab> {
  TodoFocusShapeTarget _shapeTarget = TodoFocusShapeTarget.focus;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final s = widget.settings;
    final app = s.appearance;
    final colors = widget.colors;
    final motion = s.motion.scheme;
    final reduce = ExpressiveMotion.reduceMotion(context);
    final fast = FocusMotionSpec.sampled(FocusMotionSpec.of(motion).fast);
    final fallbackFont =
        theme.textTheme.bodyMedium?.fontFamily ?? kAppBundledFontFamily;
    final activeShape = app.shapes.of(_shapeTarget);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 1. 主题预设
        FocusSectionHeader(title: l10n.todoFocusSecPresets, colors: colors),
        DesktopHorizontalScroll(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Row(
              children: <Widget>[
                for (
                  var i = 0;
                  i < TodoFocusPreset.values.length;
                  i++
                ) ...<Widget>[
                  if (i > 0) const SizedBox(width: 10),
                  _PresetCard(
                    preset: TodoFocusPreset.values[i],
                    selected: TodoFocusPreset.values[i].matches(s),
                    colors: colors,
                    appScheme: widget.appScheme,
                    miniClock: widget.miniClock,
                    seedOffset: i * 1.3,
                    fallbackFont: fallbackFont,
                    fastDuration: reduce ? Duration.zero : fast.duration,
                    fastCurve: fast.curve,
                    onTap: () {
                      unawaited(HapticFeedback.selectionClick());
                      widget.onUpdate(TodoFocusPreset.values[i].applyTo(s));
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        // 2. 六种表盘
        FocusSectionHeader(title: l10n.todoFocusSecDial, colors: colors),
        GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.96,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: <Widget>[
            for (var i = 0; i < TodoFocusDialStyle.values.length; i++)
              _StyleTile(
                style: TodoFocusDialStyle.values[i],
                shape: app.shapes.focus,
                selected: app.dial == TodoFocusDialStyle.values[i],
                colors: colors,
                miniClock: widget.miniClock,
                seedOffset: i * 0.9,
                fastDuration: reduce ? Duration.zero : fast.duration,
                fastCurve: fast.curve,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  widget.onUpdate(
                    s.copyWith(
                      appearance: app.copyWith(
                        dial: TodoFocusDialStyle.values[i],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 18),

        // 3. 四态形状（18 种有机形状）
        FocusSectionHeader(title: l10n.todoFocusSecShape, colors: colors),
        FocusConnectedGroup<TodoFocusShapeTarget>(
          expand: true,
          colors: colors,
          motionScheme: motion,
          selected: _shapeTarget,
          items: <FocusSegmentItem<TodoFocusShapeTarget>>[
            for (final target in TodoFocusShapeTarget.values)
              FocusSegmentItem<TodoFocusShapeTarget>(
                value: target,
                label: TodoFocusLabels.shapeTargetName(l10n, target),
              ),
          ],
          onSelect: (TodoFocusShapeTarget next) {
            unawaited(HapticFeedback.selectionClick());
            setState(() => _shapeTarget = next);
            widget.onPreviewShape(app.shapes.of(next));
          },
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 6,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: <Widget>[
            for (final shape in TodoFocusShape.values)
              _ShapeCell(
                shape: shape,
                selected: activeShape == shape,
                colors: colors,
                miniClock: widget.miniClock,
                fastDuration: reduce ? Duration.zero : fast.duration,
                fastCurve: fast.curve,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  widget.onPreviewShape(shape);
                  widget.onUpdate(
                    s.copyWith(
                      appearance: app.copyWith(
                        shapes: app.shapes.withTarget(_shapeTarget, shape),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          TodoFocusLabels.shapeName(l10n, activeShape),
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12,
            color: colors.onSurfaceV,
          ),
        ),
        const SizedBox(height: 18),

        // 4. 颜色种子（10 色盘 + 休息第三色）
        FocusSectionHeader(title: l10n.todoFocusSecColor, colors: colors),
        GridView.count(
          crossAxisCount: 5,
          mainAxisSpacing: 10,
          crossAxisSpacing: 8,
          childAspectRatio: 0.78,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: <Widget>[
            for (final seed in TodoFocusSeed.values)
              _SeedSwatch(
                seed: seed,
                selected: app.seed == seed,
                brightness: colors.scheme.brightness,
                appScheme: widget.appScheme,
                colors: colors,
                motionScheme: motion,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  widget.onUpdate(
                    s.copyWith(appearance: app.copyWith(seed: seed)),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 4),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusBreakTertiary,
          value: app.breakTertiary,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) => widget.onUpdate(
            s.copyWith(appearance: app.copyWith(breakTertiary: v)),
          ),
        ),
        const SizedBox(height: 14),

        // 5. 画面（背景浮游形状 + 纯净模式背景）
        FocusSectionHeader(title: l10n.todoFocusSecBackdrop, colors: colors),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusAmbientShapes,
          value: app.ambient,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) =>
              widget.onUpdate(s.copyWith(appearance: app.copyWith(ambient: v))),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.todoFocusZenBackdrop,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        FocusConnectedGroup<TodoFocusZenBackdrop>(
          expand: true,
          colors: colors,
          motionScheme: motion,
          selected: app.zenBackdrop,
          items: <FocusSegmentItem<TodoFocusZenBackdrop>>[
            FocusSegmentItem<TodoFocusZenBackdrop>(
              value: TodoFocusZenBackdrop.theme,
              label: l10n.todoFocusZenBackdropTheme,
            ),
            FocusSegmentItem<TodoFocusZenBackdrop>(
              value: TodoFocusZenBackdrop.dark,
              label: l10n.todoFocusZenBackdropDark,
            ),
          ],
          onSelect: (TodoFocusZenBackdrop v) {
            unawaited(HapticFeedback.selectionClick());
            widget.onUpdate(
              s.copyWith(appearance: app.copyWith(zenBackdrop: v)),
            );
          },
        ),
      ],
    );
  }
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.preset,
    required this.selected,
    required this.colors,
    required this.appScheme,
    required this.miniClock,
    required this.seedOffset,
    required this.fallbackFont,
    required this.fastDuration,
    required this.fastCurve,
    required this.onTap,
  });

  final TodoFocusPreset preset;
  final bool selected;
  final TodoFocusColors colors;
  final ColorScheme appScheme;
  final ValueNotifier<double> miniClock;
  final double seedOffset;
  final String fallbackFont;
  final Duration fastDuration;
  final Curve fastCurve;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final presetScheme = TodoFocusSeedSchemes.resolveScheme(
      seed: preset.seed,
      brightness: colors.scheme.brightness,
      appScheme: appScheme,
    );
    final presetColors = TodoFocusColors.resolve(
      scheme: presetScheme,
      isBreak: false,
      breakTertiary: true,
      paused: false,
      dialStyle: preset.dial,
    );
    final radius = selected ? 30.0 : 22.0;

    return Semantics(
      selected: selected,
      button: true,
      label: TodoFocusLabels.presetName(l10n, preset),
      child: AnimatedContainer(
        duration: fastDuration,
        curve: fastCurve,
        width: 96,
        decoration: BoxDecoration(
          color: selected ? colors.phC : colors.scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(radius),
          border: selected ? Border.all(color: colors.ph, width: 2) : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox.square(
                    dimension: 72,
                    child: CustomPaint(
                      painter: FocusDialMiniPainter(
                        clock: miniClock,
                        style: preset.dial,
                        shape: preset.shapes.focus,
                        colors: presetColors,
                        seedOffset: seedOffset,
                        previewText: '25',
                        previewWeight: preset.weight,
                        fallbackFontFamily: fallbackFont,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    TodoFocusLabels.presetName(l10n, preset),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? colors.onPhC : colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    TodoFocusLabels.presetSubtitle(l10n, preset),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11.5,
                      color: selected
                          ? colors.onPhC.withValues(alpha: 0.8)
                          : colors.onSurfaceV,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StyleTile extends StatelessWidget {
  const _StyleTile({
    required this.style,
    required this.shape,
    required this.selected,
    required this.colors,
    required this.miniClock,
    required this.seedOffset,
    required this.fastDuration,
    required this.fastCurve,
    required this.onTap,
  });

  final TodoFocusDialStyle style;
  final TodoFocusShape shape;
  final bool selected;
  final TodoFocusColors colors;
  final ValueNotifier<double> miniClock;
  final double seedOffset;
  final Duration fastDuration;
  final Curve fastCurve;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final radius = selected ? 28.0 : 20.0;
    final liveColors = TodoFocusColors.resolve(
      scheme: colors.scheme,
      isBreak: false,
      breakTertiary: true,
      paused: false,
      dialStyle: style,
    );

    return Semantics(
      selected: selected,
      button: true,
      label: TodoFocusLabels.dialName(l10n, style),
      child: AnimatedContainer(
        duration: fastDuration,
        curve: fastCurve,
        decoration: BoxDecoration(
          color: selected ? colors.phC : colors.scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(radius),
          border: selected ? Border.all(color: colors.ph, width: 2) : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 9),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  SizedBox.square(
                    dimension: 56,
                    child: CustomPaint(
                      painter: FocusDialMiniPainter(
                        clock: miniClock,
                        style: style,
                        shape: shape,
                        colors: liveColors,
                        seedOffset: seedOffset,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    TodoFocusLabels.dialName(l10n, style),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected ? colors.onPhC : colors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShapeCell extends StatelessWidget {
  const _ShapeCell({
    required this.shape,
    required this.selected,
    required this.colors,
    required this.miniClock,
    required this.fastDuration,
    required this.fastCurve,
    required this.onTap,
  });

  final TodoFocusShape shape;
  final bool selected;
  final TodoFocusColors colors;
  final ValueNotifier<double> miniClock;
  final Duration fastDuration;
  final Curve fastCurve;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = TodoFocusLabels.shapeName(context.l10n, shape);
    final radius = selected ? 22.0 : 16.0;
    return Tooltip(
      message: label,
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: AnimatedContainer(
          duration: fastDuration,
          curve: fastCurve,
          decoration: BoxDecoration(
            color: selected ? colors.surfHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(radius),
            border: selected ? Border.all(color: colors.ph, width: 2) : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: 0.78,
                  heightFactor: 0.78,
                  child: CustomPaint(
                    painter: FocusShapeMiniPainter(
                      clock: miniClock,
                      shape: shape,
                      selected: selected,
                      color: selected ? colors.ph : colors.onSurfaceV,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SeedSwatch extends StatelessWidget {
  const _SeedSwatch({
    required this.seed,
    required this.selected,
    required this.brightness,
    required this.appScheme,
    required this.colors,
    required this.motionScheme,
    required this.onTap,
  });

  final TodoFocusSeed seed;
  final bool selected;
  final Brightness brightness;
  final ColorScheme appScheme;
  final TodoFocusColors colors;
  final TodoFocusMotionScheme motionScheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final reduce = ExpressiveMotion.reduceMotion(context);
    final spDef = FocusMotionSpec.sampled(FocusMotionSpec.of(motionScheme).def);
    final sc = TodoFocusSeedSchemes.resolveScheme(
      seed: seed,
      brightness: brightness,
      appScheme: appScheme,
    );
    final name = TodoFocusLabels.seedName(l10n, seed);

    return Semantics(
      selected: selected,
      button: true,
      label: name,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox.square(
              dimension: 48,
              child: AnimatedRotation(
                turns: selected ? 0.125 : 0.0,
                duration: reduce ? Duration.zero : spDef.duration,
                curve: spDef.curve,
                child: AnimatedContainer(
                  duration: reduce ? Duration.zero : spDef.duration,
                  curve: spDef.curve,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(selected ? 16 : 24),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      CustomPaint(painter: _TriSwatchPainter(sc)),
                      Center(
                        child: AnimatedOpacity(
                          opacity: selected ? 1 : 0,
                          duration: ExpressiveMotion.duration(
                            context,
                            ExpressiveMotion.fast,
                          ),
                          child: Transform.rotate(
                            angle: selected ? -math.pi / 4 : 0,
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: sc.primaryContainer,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: FaIcon(
                                FontAwesomeIcons.check,
                                size: 13,
                                color: sc.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: selected ? colors.onSurface : colors.onSurfaceV,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TriSwatchPainter extends CustomPainter {
  const _TriSwatchPainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final hw = size.width / 2;
    final hh = size.height / 2;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, hh),
      Paint()..color = scheme.primary,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, hh, hw, hh),
      Paint()..color = scheme.primaryContainer,
    );
    canvas.drawRect(
      Rect.fromLTWH(hw, hh, hw, hh),
      Paint()..color = scheme.tertiary,
    );
  }

  @override
  bool shouldRepaint(_TriSwatchPainter old) => old.scheme != scheme;
}

/// 自定义专注面板“数字”标签页：字重/字宽/大小滑块、计时方式、切换动效、显示开关。
class FocusDigitsTab extends StatelessWidget {
  const FocusDigitsTab({
    super.key,
    required this.settings,
    required this.colors,
    required this.onUpdate,
  });

  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final ValueChanged<TodoFocusSettings> onUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final d = settings.digits;
    final motion = settings.motion.scheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FocusSectionHeader(title: l10n.todoFocusSecTypography, colors: colors),
        FocusExpressiveSlider(
          label: l10n.todoFocusDigitWeight,
          valueText: TodoFocusLabels.weightLabel(l10n, d.weight),
          ratio:
              (d.weight - TodoFocusDigitsSettings.minWeight) /
              (TodoFocusDigitsSettings.maxWeight -
                  TodoFocusDigitsSettings.minWeight),
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final steps =
                (TodoFocusDigitsSettings.maxWeight -
                    TodoFocusDigitsSettings.minWeight) ~/
                TodoFocusDigitsSettings.weightStep;
            final next =
                TodoFocusDigitsSettings.minWeight +
                (r * steps).round() * TodoFocusDigitsSettings.weightStep;
            if (next != d.weight) {
              onUpdate(settings.copyWith(digits: d.copyWith(weight: next)));
            }
          },
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusDigitWidth,
          valueText: TodoFocusLabels.widthLabel(l10n, d.width),
          ratio:
              (d.width - TodoFocusDigitsSettings.minWidth) /
              (TodoFocusDigitsSettings.maxWidth -
                  TodoFocusDigitsSettings.minWidth),
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final next =
                TodoFocusDigitsSettings.minWidth +
                (r *
                        (TodoFocusDigitsSettings.maxWidth -
                            TodoFocusDigitsSettings.minWidth))
                    .round();
            if (next != d.width) {
              onUpdate(settings.copyWith(digits: d.copyWith(width: next)));
            }
          },
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusDigitScale,
          valueText: '${(d.scale * 100).round()}%',
          ratio:
              (d.scale - TodoFocusDigitsSettings.minScale) /
              (TodoFocusDigitsSettings.maxScale -
                  TodoFocusDigitsSettings.minScale),
          stopsCount: 11,
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final idx = (r * 10).round().clamp(0, 10);
            final next = double.parse((0.8 + idx * 0.05).toStringAsFixed(2));
            if ((next - d.scale).abs() > 1e-4) {
              onUpdate(settings.copyWith(digits: d.copyWith(scale: next)));
            }
          },
        ),
        const SizedBox(height: 18),
        FocusSectionHeader(title: l10n.todoFocusSecCountMode, colors: colors),
        FocusConnectedGroup<TodoFocusDigitMode>(
          expand: true,
          colors: colors,
          motionScheme: motion,
          selected: d.mode,
          items: <FocusSegmentItem<TodoFocusDigitMode>>[
            FocusSegmentItem<TodoFocusDigitMode>(
              value: TodoFocusDigitMode.countdown,
              label: l10n.todoFocusModeCountdown,
            ),
            FocusSegmentItem<TodoFocusDigitMode>(
              value: TodoFocusDigitMode.countup,
              label: l10n.todoFocusModeCountup,
            ),
          ],
          onSelect: (TodoFocusDigitMode m) {
            unawaited(HapticFeedback.selectionClick());
            onUpdate(settings.copyWith(digits: d.copyWith(mode: m)));
          },
        ),
        const SizedBox(height: 18),
        FocusSectionHeader(title: l10n.todoFocusSecDigitAnim, colors: colors),
        FocusConnectedGroup<TodoFocusDigitAnim>(
          expand: true,
          colors: colors,
          motionScheme: motion,
          selected: d.anim,
          items: <FocusSegmentItem<TodoFocusDigitAnim>>[
            FocusSegmentItem<TodoFocusDigitAnim>(
              value: TodoFocusDigitAnim.roll,
              label: l10n.todoFocusAnimRoll,
            ),
            FocusSegmentItem<TodoFocusDigitAnim>(
              value: TodoFocusDigitAnim.fade,
              label: l10n.todoFocusAnimFade,
            ),
            FocusSegmentItem<TodoFocusDigitAnim>(
              value: TodoFocusDigitAnim.none,
              label: l10n.todoFocusAnimNone,
            ),
          ],
          onSelect: (TodoFocusDigitAnim a) {
            unawaited(HapticFeedback.selectionClick());
            onUpdate(settings.copyWith(digits: d.copyWith(anim: a)));
          },
        ),
        const SizedBox(height: 18),
        FocusSectionHeader(title: l10n.todoFocusSecDisplay, colors: colors),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusShowSeconds,
          subtitle: l10n.todoFocusShowSecondsSub,
          value: d.seconds,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(digits: d.copyWith(seconds: v))),
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusShowPercent,
          value: d.percent,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(digits: d.copyWith(percent: v))),
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusShowEndTime,
          value: d.endTime,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(digits: d.copyWith(endTime: v))),
        ),
      ],
    );
  }
}

/// 自定义专注面板“动效”标签页：动效风格、波纹幅度与转速滑块、呼吸/彩屑/暂停脉冲开关。
class FocusMotionTab extends StatelessWidget {
  const FocusMotionTab({
    super.key,
    required this.settings,
    required this.colors,
    required this.onUpdate,
  });

  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final ValueChanged<TodoFocusSettings> onUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final m = settings.motion;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FocusSectionHeader(title: l10n.todoFocusSecMotionStyle, colors: colors),
        FocusConnectedGroup<TodoFocusMotionScheme>(
          expand: true,
          colors: colors,
          motionScheme: m.scheme,
          selected: m.scheme,
          items: <FocusSegmentItem<TodoFocusMotionScheme>>[
            FocusSegmentItem<TodoFocusMotionScheme>(
              value: TodoFocusMotionScheme.expressive,
              label: l10n.todoFocusMotionExpressive,
            ),
            FocusSegmentItem<TodoFocusMotionScheme>(
              value: TodoFocusMotionScheme.standard,
              label: l10n.todoFocusMotionStandard,
            ),
          ],
          onSelect: (TodoFocusMotionScheme v) {
            unawaited(HapticFeedback.selectionClick());
            onUpdate(settings.copyWith(motion: m.copyWith(scheme: v)));
          },
        ),
        const SizedBox(height: 18),
        FocusSectionHeader(title: l10n.todoFocusSecDial, colors: colors),
        FocusExpressiveSlider(
          label: l10n.todoFocusWaveAmp,
          valueText: m.wave <= 0.001
              ? l10n.todoFocusWaveFlat
              : '×${m.wave.toStringAsFixed(1)}',
          ratio: (m.wave / 2.0).clamp(0.0, 1.0),
          colors: colors,
          motionScheme: m.scheme,
          onChangedRatio: (double r) {
            final next = double.parse(
              ((r * 20).round() / 10).toStringAsFixed(1),
            );
            if ((next - m.wave).abs() > 1e-4) {
              onUpdate(settings.copyWith(motion: m.copyWith(wave: next)));
            }
          },
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusShapeSpin,
          valueText: m.spin <= 0.001
              ? l10n.todoFocusShapeStill
              : '×${m.spin.toStringAsFixed(1)}',
          ratio: (m.spin / 2.0).clamp(0.0, 1.0),
          colors: colors,
          motionScheme: m.scheme,
          onChangedRatio: (double r) {
            final next = double.parse(
              ((r * 20).round() / 10).toStringAsFixed(1),
            );
            if ((next - m.spin).abs() > 1e-4) {
              onUpdate(settings.copyWith(motion: m.copyWith(spin: next)));
            }
          },
        ),
        const SizedBox(height: 18),
        FocusSectionHeader(
          title: l10n.todoFocusSecMotionDetails,
          colors: colors,
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusBreathing,
          subtitle: l10n.todoFocusBreathingSub,
          value: m.breathing,
          colors: colors,
          motionScheme: m.scheme,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(motion: m.copyWith(breathing: v))),
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusCelebrate,
          value: m.celebrate,
          colors: colors,
          motionScheme: m.scheme,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(motion: m.copyWith(celebrate: v))),
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusPausePulse,
          value: m.pausePulse,
          colors: colors,
          motionScheme: m.scheme,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(motion: m.copyWith(pausePulse: v))),
        ),
      ],
    );
  }
}

/// 自定义专注面板“声音”标签页：环境声选择、分通道独立音量（环境声 / 提示音 / 滴答）、
/// 提示音与滴答开关及试听按钮。
class FocusSoundTab extends StatelessWidget {
  const FocusSoundTab({
    super.key,
    required this.settings,
    required this.colors,
    required this.onUpdate,
    required this.onPickAmbience,
    required this.onTestChime,
    required this.onPreviewTick,
  });

  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final ValueChanged<TodoFocusSettings> onUpdate;
  final ValueChanged<TodoFocusAmbience> onPickAmbience;
  final VoidCallback onTestChime;
  final ValueChanged<double> onPreviewTick;

  static double _snapVolume(double ratio) =>
      double.parse(((ratio * 20).round() / 20).toStringAsFixed(2));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final snd = settings.sound;
    final motion = settings.motion.scheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FocusSectionHeader(title: l10n.todoFocusSecAmbience, colors: colors),
        FocusChoiceChips<TodoFocusAmbience>(
          selected: snd.ambience,
          colors: colors,
          motionScheme: motion,
          items: <FocusSegmentItem<TodoFocusAmbience>>[
            FocusSegmentItem<TodoFocusAmbience>(
              value: TodoFocusAmbience.none,
              label: l10n.todoFocusAmbienceNone,
              icon: FontAwesomeIcons.volumeXmark,
            ),
            FocusSegmentItem<TodoFocusAmbience>(
              value: TodoFocusAmbience.rain,
              label: l10n.todoFocusAmbienceRain,
              icon: FontAwesomeIcons.cloudRain,
            ),
            FocusSegmentItem<TodoFocusAmbience>(
              value: TodoFocusAmbience.ocean,
              label: l10n.todoFocusAmbienceOcean,
              icon: FontAwesomeIcons.water,
            ),
            FocusSegmentItem<TodoFocusAmbience>(
              value: TodoFocusAmbience.brown,
              label: l10n.todoFocusAmbienceBrown,
              icon: FontAwesomeIcons.wind,
            ),
            FocusSegmentItem<TodoFocusAmbience>(
              value: TodoFocusAmbience.fire,
              label: l10n.todoFocusAmbienceFire,
              icon: FontAwesomeIcons.fire,
            ),
          ],
          onSelect: (TodoFocusAmbience a) {
            unawaited(HapticFeedback.selectionClick());
            onUpdate(settings.copyWith(sound: snd.copyWith(ambience: a)));
            onPickAmbience(a);
          },
        ),
        const SizedBox(height: 6),
        FocusExpressiveSlider(
          label: l10n.todoFocusAmbienceVolume,
          valueText: '${(snd.ambienceVolume * 100).round()}%',
          ratio: snd.ambienceVolume.clamp(0.0, 1.0),
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final next = _snapVolume(r);
            if ((next - snd.ambienceVolume).abs() > 1e-4) {
              onUpdate(
                settings.copyWith(sound: snd.copyWith(ambienceVolume: next)),
              );
              if (snd.ambience != TodoFocusAmbience.none) {
                onPickAmbience(snd.ambience);
              }
            }
          },
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusSoundDuringBreak,
          value: snd.duringBreak,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(sound: snd.copyWith(duringBreak: v))),
        ),
        const SizedBox(height: 18),
        FocusSectionHeader(
          title: l10n.todoFocusSecSoundPrompts,
          colors: colors,
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusSoundChime,
          value: snd.chime,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(sound: snd.copyWith(chime: v))),
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusChimeVolume,
          valueText: '${(snd.chimeVolume * 100).round()}%',
          ratio: snd.chimeVolume.clamp(0.0, 1.0),
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final next = _snapVolume(r);
            if ((next - snd.chimeVolume).abs() > 1e-4) {
              onUpdate(
                settings.copyWith(sound: snd.copyWith(chimeVolume: next)),
              );
            }
          },
        ),
        const SizedBox(height: 6),
        Material(
          color: colors.phC,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTestChime,
            child: SizedBox(
              height: 44,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  FaIcon(FontAwesomeIcons.bell, size: 15, color: colors.onPhC),
                  const SizedBox(width: 10),
                  Text(
                    l10n.todoFocusSoundTestChime,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.onPhC,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusSoundTick,
          value: snd.tick,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) =>
              onUpdate(settings.copyWith(sound: snd.copyWith(tick: v))),
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusTickVolume,
          valueText: '${(snd.tickVolume * 100).round()}%',
          ratio: snd.tickVolume.clamp(0.0, 1.0),
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final next = _snapVolume(r);
            if ((next - snd.tickVolume).abs() > 1e-4) {
              onUpdate(
                settings.copyWith(sound: snd.copyWith(tickVolume: next)),
              );
              onPreviewTick(next);
            }
          },
        ),
      ],
    );
  }
}

/// 自定义专注面板“节奏”标签页：四项时长滑块、轮次预览、自动开始/长按结束/屏幕常亮开关。
class FocusRhythmTab extends StatelessWidget {
  const FocusRhythmTab({
    super.key,
    required this.settings,
    required this.colors,
    required this.onUpdate,
  });

  final TodoFocusSettings settings;
  final TodoFocusColors colors;
  final ValueChanged<TodoFocusSettings> onUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final motion = settings.motion.scheme;
    final every = settings.longBreakEvery;
    final totalMin =
        every * settings.focusMinutes +
        (every - 1) * settings.shortBreakMinutes +
        settings.longBreakMinutes;
    final focusMin = every * settings.focusMinutes;

    double choiceRatio(List<int> list, int v) {
      final idx = list.indexOf(v).clamp(0, list.length - 1);
      return idx / (list.length - 1);
    }

    int choiceFromRatio(List<int> list, double r) =>
        list[(r * (list.length - 1)).round().clamp(0, list.length - 1)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FocusSectionHeader(title: l10n.todoFocusSecDurations, colors: colors),
        FocusExpressiveSlider(
          label: l10n.todoFocusDurationFocus,
          valueText: l10n.todoFocusMinutes(settings.focusMinutes),
          ratio:
              (settings.focusMinutes - TodoFocusSettings.minFocusMinutes) /
              (TodoFocusSettings.maxFocusMinutes -
                  TodoFocusSettings.minFocusMinutes),
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final steps =
                (TodoFocusSettings.maxFocusMinutes -
                    TodoFocusSettings.minFocusMinutes) ~/
                TodoFocusSettings.focusStepMinutes;
            final next =
                TodoFocusSettings.minFocusMinutes +
                (r * steps).round() * TodoFocusSettings.focusStepMinutes;
            if (next != settings.focusMinutes) {
              onUpdate(settings.copyWith(focusMinutes: next));
            }
          },
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusDurationShortBreak,
          valueText: l10n.todoFocusMinutes(settings.shortBreakMinutes),
          ratio: choiceRatio(
            TodoFocusSettings.shortBreakChoices,
            settings.shortBreakMinutes,
          ),
          stopsCount: TodoFocusSettings.shortBreakChoices.length,
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final next = choiceFromRatio(
              TodoFocusSettings.shortBreakChoices,
              r,
            );
            if (next != settings.shortBreakMinutes) {
              onUpdate(settings.copyWith(shortBreakMinutes: next));
            }
          },
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusDurationLongBreak,
          valueText: l10n.todoFocusMinutes(settings.longBreakMinutes),
          ratio: choiceRatio(
            TodoFocusSettings.longBreakChoices,
            settings.longBreakMinutes,
          ),
          stopsCount: TodoFocusSettings.longBreakChoices.length,
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final next = choiceFromRatio(TodoFocusSettings.longBreakChoices, r);
            if (next != settings.longBreakMinutes) {
              onUpdate(settings.copyWith(longBreakMinutes: next));
            }
          },
        ),
        FocusExpressiveSlider(
          label: l10n.todoFocusDurationLongBreakEvery,
          valueText: l10n.todoFocusEveryNRounds(every),
          ratio: choiceRatio(TodoFocusSettings.longBreakEveryChoices, every),
          stopsCount: TodoFocusSettings.longBreakEveryChoices.length,
          colors: colors,
          motionScheme: motion,
          onChangedRatio: (double r) {
            final next = choiceFromRatio(
              TodoFocusSettings.longBreakEveryChoices,
              r,
            );
            if (next != every) {
              onUpdate(settings.copyWith(longBreakEvery: next));
            }
          },
        ),
        const SizedBox(height: 12),
        Center(
          child: TodoFocusMiniJourney(
            every: every,
            colors: colors,
            centered: true,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          l10n.todoFocusCycleTotalSummary(
            every,
            TodoFocusFormat.durationSmart(l10n, totalMin * 60),
            TodoFocusFormat.durationSmart(l10n, focusMin * 60),
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            color: colors.onSurfaceV,
          ),
        ),
        const SizedBox(height: 18),
        FocusSectionHeader(title: l10n.todoFocusSecFlow, colors: colors),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusAutoStartBreak,
          subtitle: l10n.todoFocusAutoStartBreakSub,
          value: settings.autoStartBreak,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) => onUpdate(settings.copyWith(autoStartBreak: v)),
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusAutoStartFocus,
          subtitle: l10n.todoFocusAutoStartFocusSub,
          value: settings.autoStartFocus,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) => onUpdate(settings.copyWith(autoStartFocus: v)),
        ),
        FocusExpressiveSwitchRow(
          title: l10n.todoFocusHoldToStop,
          subtitle: l10n.todoFocusHoldToStopSub,
          value: settings.holdToStop,
          colors: colors,
          motionScheme: motion,
          onChanged: (bool v) => onUpdate(settings.copyWith(holdToStop: v)),
        ),
        if (AppPlatform.supportsKeepScreenOn)
          FocusExpressiveSwitchRow(
            title: l10n.todoFocusKeepScreenOn,
            subtitle: l10n.todoFocusKeepScreenOnSub,
            value: settings.keepScreenOn,
            colors: colors,
            motionScheme: motion,
            onChanged: (bool v) => onUpdate(settings.copyWith(keepScreenOn: v)),
          ),
      ],
    );
  }
}

/// 关联待办面板内的列表内容：“不关联”→ 计时打卡（结束时记一笔）→ 未完成
/// 的待办。
class FocusTodoPickerList extends StatelessWidget {
  const FocusTodoPickerList({
    super.key,
    required this.openTodos,
    this.habits = const <TodoHabitEntry>[],
    required this.listNamesById,
    required this.selectedTodoId,
    required this.colors,
    required this.onSelect,
  });

  final List<TodoRow> openTodos;

  /// 进行中的计时打卡（`todoFocusHabitsProvider`）。
  final List<TodoHabitEntry> habits;
  final Map<String, String> listNamesById;
  final String? selectedTodoId;
  final TodoFocusColors colors;
  final ValueChanged<TodoRow?> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);

    Widget buildTile({
      required bool selected,
      required Widget leading,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
      ({String label, Color background, Color foreground})? badge,
    }) {
      final radius = BorderRadius.circular(selected ? 20 : 16);
      return AnimatedContainer(
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
        curve: ExpressiveMotion.habitPressCurve,
        decoration: BoxDecoration(
          color: selected ? colors.phC : Colors.transparent,
          borderRadius: radius,
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: <Widget>[
                    leading,
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: selected
                                        ? colors.onPhC
                                        : colors.onSurface,
                                  ),
                                ),
                              ),
                              if (badge != null) ...<Widget>[
                                const SizedBox(width: 6),
                                Container(
                                  height: 20,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badge.background,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    badge.label,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: badge.foreground,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (subtitle.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12.5,
                                color: selected
                                    ? colors.onPhC.withValues(alpha: 0.8)
                                    : colors.onSurfaceV,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedOpacity(
                      opacity: selected ? 1 : 0,
                      duration: ExpressiveMotion.duration(
                        context,
                        ExpressiveMotion.fast,
                      ),
                      child: FaIcon(
                        FontAwesomeIcons.check,
                        size: 14,
                        color: colors.onPhC,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        buildTile(
          selected: selectedTodoId == null,
          leading: SizedBox(
            width: 22,
            child: Center(
              child: FaIcon(
                FontAwesomeIcons.ban,
                size: 16,
                color: selectedTodoId == null
                    ? colors.onPhC
                    : colors.onSurfaceV,
              ),
            ),
          ),
          title: l10n.todoFocusNoTodoTitle,
          subtitle: l10n.todoFocusNoTodoSubtitle,
          onTap: () => onSelect(null),
        ),
        for (final entry in habits) ...<Widget>[
          const SizedBox(height: 2),
          Builder(
            builder: (BuildContext context) {
              final habit = entry.habit;
              final style = TodoHabitStyle.colorsOf(
                habit.colorKey,
                colors.scheme,
              );
              final span = entry.spanOn(entry.today);
              return buildTile(
                selected: entry.id == selectedTodoId,
                leading: Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: style.container,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: FaIcon(
                    TodoHabitStyle.iconOf(habit).data,
                    size: 11,
                    color: style.onContainer,
                  ),
                ),
                title: entry.row.title,
                badge: (
                  label: l10n.todoViewHabits,
                  background: style.container,
                  foreground: style.onContainer,
                ),
                subtitle: l10n.todoFocusHabitPickerMeta(
                  TodoHabitFormat.progress(l10n, habit, span.value, habit.goal),
                ),
                onTap: () => onSelect(entry.row),
              );
            },
          ),
        ],
        if (openTodos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            child: Text(
              l10n.todoFocusNoOpenTodos,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceV,
              ),
            ),
          )
        else
          for (final todo in openTodos.take(60)) ...<Widget>[
            const SizedBox(height: 2),
            Builder(
              builder: (BuildContext context) {
                final priority = TodoPriority.of(todo.priority);
                final prioColors = TodoPriorityColors.of(
                  colors.scheme,
                  priority,
                );
                final prioColor = prioColors?.accent ?? colors.scheme.outline;
                final listName = todo.listId == null
                    ? l10n.todoViewInbox
                    : (listNamesById[todo.listId!] ?? l10n.todoViewInbox);
                final steps = decodeTodoSteps(todo.steps);
                final done = steps.where((TodoStep s) => s.done).length;
                final subtitle = steps.isEmpty
                    ? listName
                    : '$listName · ${l10n.todoStepsTitleProgress(done, steps.length)}';
                return buildTile(
                  selected: todo.todoId == selectedTodoId,
                  leading: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: prioColor, width: 2),
                    ),
                  ),
                  title: todo.title,
                  badge: priority == TodoPriority.high
                      ? (
                          label: l10n.todoPriorityHigh,
                          background: colors.scheme.errorContainer,
                          foreground: colors.scheme.onErrorContainer,
                        )
                      : null,
                  subtitle: subtitle,
                  onTap: () => onSelect(todo),
                );
              },
            ),
          ],
      ],
    );
  }
}
