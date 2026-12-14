import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../utils/date_range_format.dart';
import '../../widgets/date_auto_format_formatter.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../models/explore_period.dart';
import '../viewmodels/explore_labels.dart';
import 'explore_date_range_calendar.dart';

/// 探索页手动选择时间范围对话框：支持「日历选区」与「手动输入（自动分割）」
/// 双模式切换，经 `showAppDialog` 打开以跟随全应用亮暗主题与玻璃材质。
///
/// 输入模式下起止输入框挂载 [DateAutoFormatFormatter]：输满年份（如 `2026`）
/// 或月份（如 `03`）自动追加分隔符并切入下一段；退格删分隔符时连删前一位
/// 数字不卡死；校验范围、存在性与起止先后后再返回 [ExploreDateRange]。
class ExploreDateRangeDialog extends StatefulWidget {
  const ExploreDateRangeDialog({
    super.key,
    required this.initialRange,
    required this.firstDate,
    required this.lastDate,
    required this.currentDate,
    required this.firstWeekday,
  });

  final DateTimeRange initialRange;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime currentDate;
  final int firstWeekday;

  @override
  State<ExploreDateRangeDialog> createState() => _ExploreDateRangeDialogState();
}

class _ExploreDateRangeDialogState extends State<ExploreDateRangeDialog> {
  late DateTime? _startDate = DateUtils.dateOnly(widget.initialRange.start);
  late DateTime? _endDate = DateUtils.dateOnly(widget.initialRange.end);
  bool _inputMode = false;

  late final TextEditingController _startController = TextEditingController();
  late final TextEditingController _endController = TextEditingController();
  final FocusNode _startFocus = FocusNode();
  final FocusNode _endFocus = FocusNode();

  DateInputFormatSpec _spec = DateInputFormatSpec.ymdSlash;
  bool _initializedControllers = false;
  String? _startError;
  String? _endError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextSpec = DateInputFormatSpec.of(MaterialLocalizations.of(context));
    if (!_initializedControllers || nextSpec != _spec) {
      _spec = nextSpec;
      _initializedControllers = true;
      _syncControllersFromDates();
    }
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    _startFocus.dispose();
    _endFocus.dispose();
    super.dispose();
  }

  void _syncControllersFromDates() {
    _startController.text = _startDate == null ? '' : _spec.format(_startDate!);
    _endController.text = _endDate == null ? '' : _spec.format(_endDate!);
  }

  void _selectAll(TextEditingController controller) {
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
  }

  void _toggleMode() {
    setState(() {
      _inputMode = !_inputMode;
      _startError = null;
      _endError = null;
      if (_inputMode) {
        _syncControllersFromDates();
      } else {
        // 从输入模式切回日历时，若已输入了合法且不倒置的日期则沿用。
        final parsedStart = _spec.parse(_startController.text);
        final parsedEnd = _spec.parse(_endController.text);
        if (parsedStart != null && _inBounds(parsedStart)) {
          _startDate = parsedStart;
        }
        if (parsedEnd != null && _inBounds(parsedEnd)) {
          _endDate = _startDate != null && parsedEnd.isBefore(_startDate!)
              ? null
              : parsedEnd;
        }
      }
    });
    if (_inputMode) {
      // 切进输入模式自动聚焦并全选开始日期，一敲年份即覆盖并自动补分隔符。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_inputMode) return;
        _startFocus.requestFocus();
        _selectAll(_startController);
      });
    }
  }

  bool _inBounds(DateTime day) =>
      !day.isBefore(widget.firstDate) && !day.isAfter(widget.lastDate);

  void _onStartTextChanged(String text) {
    final parsed = _spec.parse(text);
    setState(() {
      _startError = null;
      _startDate = parsed;
    });
  }

  void _onEndTextChanged(String text) {
    final parsed = _spec.parse(text);
    setState(() {
      _endError = null;
      _endDate = parsed;
    });
  }

  void _clearField(
    TextEditingController controller,
    FocusNode focus,
    bool isStart,
  ) {
    controller.clear();
    setState(() {
      if (isStart) {
        _startDate = null;
        _startError = null;
      } else {
        _endDate = null;
        _endError = null;
      }
    });
    focus.requestFocus();
  }

  void _confirm() {
    final materialL10n = MaterialLocalizations.of(context);
    if (_inputMode) {
      final start = _spec.parse(_startController.text);
      final end = _spec.parse(_endController.text);
      String? startErr = _validateSingle(start, materialL10n);
      final endErr = _validateSingle(end, materialL10n);
      if (startErr == null && endErr == null && start!.isAfter(end!)) {
        startErr = materialL10n.invalidDateRangeLabel;
      }
      if (startErr != null || endErr != null) {
        setState(() {
          _startError = startErr;
          _endError = endErr;
        });
        return;
      }
      Navigator.of(context).pop(ExploreDateRange.inclusive(start!, end!));
      return;
    }
    final start = _startDate;
    final end = _endDate;
    if (start == null || end == null) return;
    Navigator.of(context).pop(ExploreDateRange.inclusive(start, end));
  }

  String? _validateSingle(DateTime? date, MaterialLocalizations materialL10n) {
    if (date == null) return materialL10n.invalidDateFormatLabel;
    if (!_inBounds(date)) return materialL10n.dateOutOfRangeLabel;
    return null;
  }

  String _previewLabel(
    AppLocalizations l10n,
    MaterialLocalizations materialL10n,
  ) {
    final start = _startDate;
    final end = _endDate;
    if (start != null && end != null && !start.isAfter(end)) {
      return ExploreLabels.customRange(
        l10n,
        ExploreDateRange.inclusive(start, end),
        now: widget.currentDate,
      );
    }
    if (start != null) {
      final format = dateRangeEndpointFormat(
        l10n.localeName,
        first: start,
        last: start,
        now: widget.currentDate,
      );
      return l10n.explorePeriodCustomRange(
        format.format(start),
        materialL10n.dateRangeEndLabel,
      );
    }
    return materialL10n.unspecifiedDateRange;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final materialL10n = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canConfirm = _inputMode || (_startDate != null && _endDate != null);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.explorePeriodCustomPick,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _previewLabel(l10n, materialL10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    key: const ValueKey<String>(
                      'explore_date_range_mode_toggle',
                    ),
                    tooltip: _inputMode
                        ? materialL10n.calendarModeButtonLabel
                        : materialL10n.inputDateModeButtonLabel,
                    onPressed: _toggleMode,
                    icon: FaIcon(
                      _inputMode
                          ? FontAwesomeIcons.calendarDays
                          : FontAwesomeIcons.pen,
                      size: 16,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 14),
              AnimatedSize(
                duration: ExpressiveMotion.durationNonZero(
                  context,
                  ExpressiveMotion.medium,
                ),
                curve: ExpressiveMotion.effects,
                alignment: Alignment.topCenter,
                child: _inputMode
                    ? _buildInputFields(materialL10n, colors)
                    : ExploreDateRangeCalendar(
                        startDate: _startDate,
                        endDate: _endDate,
                        firstDate: widget.firstDate,
                        lastDate: widget.lastDate,
                        currentDate: widget.currentDate,
                        firstWeekday: widget.firstWeekday,
                        onRangeChanged: (DateTime? start, DateTime? end) {
                          setState(() {
                            _startDate = start;
                            _endDate = end;
                          });
                        },
                      ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    key: const ValueKey<String>('explore_date_range_cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onSurfaceVariant,
                    ),
                    child: Text(l10n.commonCancel),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: const ValueKey<String>('explore_date_range_confirm'),
                    onPressed: canConfirm ? _confirm : null,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.primary,
                    ),
                    child: Text(l10n.commonConfirm),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputFields(
    MaterialLocalizations materialL10n,
    ColorScheme colors,
  ) {
    final formatter = DateAutoFormatFormatter(_spec);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _buildDateField(
          fieldKey: const ValueKey<String>('explore_date_range_start_field'),
          clearKey: const ValueKey<String>('explore_date_range_start_clear'),
          controller: _startController,
          focusNode: _startFocus,
          labelText: materialL10n.dateRangeStartLabel,
          errorText: _startError,
          formatter: formatter,
          textInputAction: TextInputAction.next,
          colors: colors,
          onChanged: _onStartTextChanged,
          onClear: () => _clearField(_startController, _startFocus, true),
          onSubmitted: (_) {
            _endFocus.requestFocus();
            _selectAll(_endController);
          },
        ),
        const SizedBox(height: 14),
        _buildDateField(
          fieldKey: const ValueKey<String>('explore_date_range_end_field'),
          clearKey: const ValueKey<String>('explore_date_range_end_clear'),
          controller: _endController,
          focusNode: _endFocus,
          labelText: materialL10n.dateRangeEndLabel,
          errorText: _endError,
          formatter: formatter,
          textInputAction: TextInputAction.done,
          colors: colors,
          onChanged: _onEndTextChanged,
          onClear: () => _clearField(_endController, _endFocus, false),
          onSubmitted: (_) => _confirm(),
        ),
      ],
    );
  }

  Widget _buildDateField({
    required Key fieldKey,
    required Key clearKey,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String labelText,
    required String? errorText,
    required TextInputFormatter formatter,
    required TextInputAction textInputAction,
    required ColorScheme colors,
    required ValueChanged<String> onChanged,
    required VoidCallback onClear,
    required ValueChanged<String> onSubmitted,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      keyboardType: TextInputType.number,
      textInputAction: textInputAction,
      inputFormatters: <TextInputFormatter>[formatter],
      contextMenuBuilder: appTextContextMenuBuilder,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: _spec.hintText,
        errorText: errorText,
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                key: clearKey,
                tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                onPressed: onClear,
                icon: FaIcon(
                  FontAwesomeIcons.circleXmark,
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
              ),
      ),
    );
  }
}
