import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/ai/ai_failure.dart';
import '../../../core/services/http_cancel_token.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../widgets/expressive_loading_indicator.dart';
import '../viewmodels/ai_json_output.dart';
import '../widgets/ai_error_view.dart';

/// 用户在建议面板里勾选要应用的部分。
class AiSuggestionChoice {
  const AiSuggestionChoice({
    this.title,
    this.tags = const <String>[],
    this.newTags = const <String>[],
    this.mood,
  });

  final String? title;
  final List<String> tags;
  final List<String> newTags;
  final String? mood;

  bool get isEmpty =>
      title == null && tags.isEmpty && newTags.isEmpty && mood == null;
}

/// 智能填写的建议面板（直接展示已就绪的建议）：标题、已有标签、新标签与
/// 心情各自可取消；已经选上的标签不再列出。点“确定”返回选择，关掉为 null。
Future<AiSuggestionChoice?> showAiSuggestionSheet(
  BuildContext context, {
  required AiSuggestion suggestion,
  required Set<String> selectedTags,
  bool includeTitle = true,
}) {
  return showAppModalBottomSheet<AiSuggestionChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) => _SuggestionSheet(
      initialSuggestion: suggestion,
      selectedTags: selectedTags,
      includeTitle: includeTitle,
    ),
  );
}

/// 建议面板的加载回调：[isRetry] 为 true 时表示用户手动点击了“重试”，
/// 调用方须重新执行隐私确认（`confirmAiSend`），确认通过后调用
/// [onRequestStarted] 再发出请求；取消确认时抛出 [AiFailureKind.cancelled]。
typedef AiSuggestionLoader =
    Future<AiSuggestion?> Function(
      BuildContext sheetContext,
      HttpCancelToken token, {
      required bool isRetry,
      required VoidCallback onRequestStarted,
    });

/// 智能填写的建议面板（先开面板，在面板内加载并可随时停止 / 失败就地重试）：
/// 下拉关闭或点“停止”都会取消传入 [loader] 的 [HttpCancelToken]。
Future<AiSuggestionChoice?> showAiSuggestionLoadingSheet(
  BuildContext context, {
  required AiSuggestionLoader loader,
  required Set<String> selectedTags,
  bool includeTitle = true,
}) {
  return showAppModalBottomSheet<AiSuggestionChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) => _SuggestionSheet(
      loader: loader,
      selectedTags: selectedTags,
      includeTitle: includeTitle,
    ),
  );
}

class _SuggestionSheet extends StatefulWidget {
  const _SuggestionSheet({
    this.initialSuggestion,
    this.loader,
    required this.selectedTags,
    required this.includeTitle,
  }) : assert(initialSuggestion != null || loader != null);

  final AiSuggestion? initialSuggestion;
  final AiSuggestionLoader? loader;
  final Set<String> selectedTags;
  final bool includeTitle;

  @override
  State<_SuggestionSheet> createState() => _SuggestionSheetState();
}

class _SuggestionSheetState extends State<_SuggestionSheet> {
  AiSuggestion? _suggestion;
  bool _loading = false;
  bool _awaitingRetryConfirm = false;
  Object? _error;
  HttpCancelToken? _token;

  bool _title = false;
  final Set<String> _tags = <String>{};
  final Set<String> _newTags = <String>{};
  bool _mood = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialSuggestion case final initial?) {
      _applySuggestion(initial);
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  void _applySuggestion(AiSuggestion suggestion) {
    _suggestion = suggestion;
    _title = widget.includeTitle && suggestion.title != null;
    _tags
      ..clear()
      ..addAll(
        suggestion.tags.where((tag) => !widget.selectedTags.contains(tag)),
      );
    _newTags.clear();
    _mood = suggestion.mood != null;
  }

  Future<void> _load({bool isRetry = false}) async {
    final loader = widget.loader;
    if (loader == null) return;
    if (isRetry && _awaitingRetryConfirm) return;
    _token?.cancel();
    final token = _token = HttpCancelToken();
    final previousError = _error;
    final previousSuggestion = _suggestion;
    if (isRetry) {
      // 重试前可能弹出 confirmAiSend 确认面板：确认通过进入实际请求前保持
      // 原视图不闪加载动画，同时禁止连点重复弹出确认。
      setState(() => _awaitingRetryConfirm = true);
    } else {
      setState(() {
        _loading = true;
        _awaitingRetryConfirm = false;
        _error = null;
        _suggestion = null;
      });
    }
    try {
      final result = await loader(
        context,
        token,
        isRetry: isRetry,
        onRequestStarted: () {
          if (!mounted || !identical(_token, token) || token.isCancelled) {
            return;
          }
          if (!_loading || _awaitingRetryConfirm) {
            setState(() {
              _loading = true;
              _awaitingRetryConfirm = false;
              _error = null;
              _suggestion = null;
            });
          }
        },
      );
      if (!mounted || !identical(_token, token) || token.isCancelled) return;
      setState(() {
        _loading = false;
        _awaitingRetryConfirm = false;
        if (result != null) _applySuggestion(result);
      });
    } on AiException catch (error) {
      if (!mounted || !identical(_token, token)) return;
      if (token.isCancelled) return;
      if (error.kind == AiFailureKind.cancelled) {
        // 手动重试前在 confirmAiSend 里点取消：不发请求，恢复到重试前的状态。
        setState(() {
          _loading = false;
          _awaitingRetryConfirm = false;
          _error = previousError;
          if (previousSuggestion != null) _applySuggestion(previousSuggestion);
        });
        return;
      }
      setState(() {
        _loading = false;
        _awaitingRetryConfirm = false;
        _error = error;
      });
    } catch (error) {
      if (!mounted || !identical(_token, token) || token.isCancelled) return;
      setState(() {
        _loading = false;
        _awaitingRetryConfirm = false;
        _error = error;
      });
    } finally {
      if (identical(_token, token)) _token = null;
    }
  }

  void _stopAndClose() {
    _token?.cancel();
    if (mounted) Navigator.of(context).pop();
  }

  bool _hasVisibleItems(AiSuggestion suggestion) {
    final hasTitle = widget.includeTitle && suggestion.title != null;
    final hasTags = suggestion.tags.any(
      (tag) => !widget.selectedTags.contains(tag),
    );
    return hasTitle ||
        hasTags ||
        suggestion.newTags.isNotEmpty ||
        suggestion.mood != null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: AnimatedSize(
          duration: ExpressiveMotion.durationNonZero(
            context,
            ExpressiveMotion.medium,
          ),
          curve: ExpressiveMotion.effects,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  FaIcon(
                    FontAwesomeIcons.wandMagicSparkles,
                    size: 16,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.aiSuggestTagsHeader,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (_loading)
                _buildLoading(context, theme, colors, l10n)
              else if (_error != null)
                _buildError(context, colors, l10n)
              else if (_suggestion == null || !_hasVisibleItems(_suggestion!))
                _buildEmpty(context, theme, colors, l10n)
              else
                _buildResult(context, theme, colors, l10n, _suggestion!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoading(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    AppLocalizations l10n,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ExpressiveLoadingIndicator(
                size: 32,
                semanticLabel: l10n.aiSuggesting,
              ),
              const SizedBox(height: 14),
              Text(
                l10n.aiSuggesting,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.aiSuggestLoadingHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
              ),
              onPressed: _stopAndClose,
              icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
              label: Text(l10n.aiPanelStop),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildError(
    BuildContext context,
    ColorScheme colors,
    AppLocalizations l10n,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 16),
        AiErrorView(
          error: _error!,
          onRetry: widget.loader == null || _awaitingRetryConfirm
              ? null
              : () => unawaited(_load(isRetry: true)),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.commonClose),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmpty(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    AppLocalizations l10n,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Text(
            l10n.aiSuggestNothing,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.commonClose),
            ),
            if (widget.loader != null) ...<Widget>[
              const SizedBox(width: 8),
              TextButton(
                onPressed: _awaitingRetryConfirm
                    ? null
                    : () => unawaited(_load(isRetry: true)),
                child: Text(l10n.commonRetry),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildResult(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    AppLocalizations l10n,
    AiSuggestion suggestion,
  ) {
    final tags = [
      for (final tag in suggestion.tags)
        if (!widget.selectedTags.contains(tag)) tag,
    ];
    final label = theme.textTheme.labelLarge?.copyWith(
      color: colors.primary,
      fontWeight: FontWeight.w700,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.includeTitle && suggestion.title != null) ...<Widget>[
          const SizedBox(height: 16),
          Text(l10n.aiPromptFieldTitle, style: label),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _title,
            title: Text(suggestion.title!),
            onChanged: (bool? value) => setState(() => _title = value ?? false),
          ),
        ],
        if (tags.isNotEmpty || suggestion.newTags.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text(l10n.aiPromptFieldTags, style: label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final tag in tags)
                FilterChip(
                  label: Text('#$tag'),
                  selected: _tags.contains(tag),
                  onSelected: (bool selected) => setState(
                    () => selected ? _tags.add(tag) : _tags.remove(tag),
                  ),
                ),
              for (final tag in suggestion.newTags)
                FilterChip(
                  avatar: const FaIcon(FontAwesomeIcons.plus, size: 12),
                  label: Text(l10n.aiSuggestNewTag(tag)),
                  selected: _newTags.contains(tag),
                  onSelected: (bool selected) => setState(
                    () => selected ? _newTags.add(tag) : _newTags.remove(tag),
                  ),
                ),
            ],
          ),
        ],
        if (suggestion.mood != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(l10n.aiPromptFieldMood, style: label),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _mood,
            title: Text(suggestion.mood!, style: const TextStyle(fontSize: 22)),
            onChanged: (bool? value) => setState(() => _mood = value ?? false),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.commonCancel),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(
                AiSuggestionChoice(
                  title: _title ? suggestion.title : null,
                  tags: [
                    for (final tag in tags)
                      if (_tags.contains(tag)) tag,
                  ],
                  newTags: [
                    for (final tag in suggestion.newTags)
                      if (_newTags.contains(tag)) tag,
                  ],
                  mood: _mood ? suggestion.mood : null,
                ),
              ),
              child: Text(l10n.commonConfirm),
            ),
          ],
        ),
      ],
    );
  }
}
