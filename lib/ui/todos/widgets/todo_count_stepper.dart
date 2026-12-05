import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app_surface/widgets/app_glass_field.dart';

/// 减 / 数值 / 加 的步进器（重复的间隔与次数、打卡的次数与每周天数共用）。
/// [trailing] 为数值后面的单位文字（如“次”）。
class TodoCountStepper extends StatelessWidget {
  const TodoCountStepper({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    this.min = 1,
    this.trailing,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final style = AppGlassField.tonalButtonStyle(context);
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        IconButton.filledTonal(
          style: style,
          tooltip: '−',
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const FaIcon(FontAwesomeIcons.minus, size: 14),
        ),
        SizedBox(
          width: 56,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: textTheme.titleMedium,
          ),
        ),
        IconButton.filledTonal(
          style: style,
          tooltip: '+',
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const FaIcon(FontAwesomeIcons.plus, size: 14),
        ),
        if (trailing case final trailing?) ...<Widget>[
          const SizedBox(width: 12),
          Text(trailing, style: textTheme.bodyLarge),
        ],
      ],
    );
  }
}
