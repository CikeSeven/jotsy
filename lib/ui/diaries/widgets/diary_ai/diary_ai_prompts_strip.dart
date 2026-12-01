// 写作灵感（DESIGN.md §5.29）：新建空白日记时标题下的一条，与模板建议条
// 同一位置、排在它后面；以及 `/` 菜单与 ⋮ 菜单打开的面板。
//
// 灵感条状态：收起（一枚“来点写作灵感”胶囊）→ 生成中（可停止）→ 几个问题
// （点一个插进正文；“换一批”重新生成，刷新期间显示加载态并可停止）。标题
// 或正文有字后整条收起（不再打扰）；用户也可以点 × 收起，本次编辑不再出现。
// 只在点了之后才请求。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/services/http_cancel_token.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../ai/controllers/ai_prompts_flow.dart';
import '../../../ai/viewmodels/ai_memory_snapshot.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/expressive_loading_indicator.dart';
import '../../controllers/diary_editor_controller.dart';

class DiaryAiPromptsStrip extends StatefulWidget {
  const DiaryAiPromptsStrip({
    super.key,
    required this.title,
    required this.content,
    required this.onGenerate,
    required this.onPick,
    this.onGenerateWithCues,
    this.onDismissFollowup,
    this.busy = false,
  });

  final TextEditingController title;
  final DiaryEditorController content;

  /// 生成问题；取消或失败为 null。
  final Future<List<String>?> Function(HttpCancelToken token) onGenerate;

  /// 可选：生成问题并返回参考的记忆线索（供展示“不再追问这件事”）。
  final Future<AiPromptsResult?> Function(HttpCancelToken token)?
  onGenerateWithCues;

  /// 用户点“不再追问这件事”后归档该 `followup` 记忆。
  final ValueChanged<String>? onDismissFollowup;

  final ValueChanged<String> onPick;
  final bool busy;

  @override
  State<DiaryAiPromptsStrip> createState() => _DiaryAiPromptsStripState();
}

class _DiaryAiPromptsStripState extends State<DiaryAiPromptsStrip> {
  List<String>? _prompts;
  List<AiPromptsMemoryCue> _followupCues = const <AiPromptsMemoryCue>[];
  bool _loading = false;
  bool _dismissed = false;
  HttpCancelToken? _token;

  bool get _isEmpty =>
      widget.title.text.trim().isEmpty && !widget.content.hasContent;

  @override
  void initState() {
    super.initState();
    _bindListeners(widget);
  }

  @override
  void didUpdateWidget(covariant DiaryAiPromptsStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title ||
        oldWidget.content != widget.content) {
      _unbindListeners(oldWidget);
      _bindListeners(widget);
      if (!_isEmpty && (_loading || _token != null)) {
        final token = _token;
        _token = null;
        token?.cancel();
        _loading = false;
      }
    }
  }

  void _bindListeners(DiaryAiPromptsStrip target) {
    target.title.addListener(_onInputChanged);
    target.content.addListener(_onInputChanged);
  }

  void _unbindListeners(DiaryAiPromptsStrip target) {
    target.title.removeListener(_onInputChanged);
    target.content.removeListener(_onInputChanged);
  }

  /// 用户开始输入标题或正文时灵感条立即收起，同时取消进行中的请求，避免
  /// 停止入口隐藏后仍在后台继续调用 AI。
  void _onInputChanged() {
    if (!_isEmpty && (_loading || _token != null)) {
      _stop();
    }
  }

  @override
  void dispose() {
    _unbindListeners(widget);
    _token?.cancel();
    super.dispose();
  }

  void _stop() {
    final token = _token;
    _token = null;
    token?.cancel();
    if (mounted && _loading) setState(() => _loading = false);
  }

  Future<void> _generate() async {
    _token?.cancel();
    final token = _token = HttpCancelToken();
    setState(() => _loading = true);
    List<String>? prompts;
    var cues = const <AiPromptsMemoryCue>[];
    var isCurrent = false;
    try {
      if (widget.onGenerateWithCues case final loader?) {
        final result = await loader(token);
        prompts = result?.prompts;
        cues = (result?.cues ?? const <AiPromptsMemoryCue>[])
            .where((c) => c.kind == 'followup')
            .toList(growable: false);
      } else {
        prompts = await widget.onGenerate(token);
      }
    } finally {
      isCurrent = identical(_token, token);
      if (isCurrent) _token = null;
    }
    if (!mounted || !isCurrent || token.isCancelled) return;
    setState(() {
      _loading = false;
      if (prompts != null && prompts.isNotEmpty) {
        _prompts = prompts;
        _followupCues = cues;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[widget.title, widget.content]),
      builder: (BuildContext context, Widget? child) {
        final visible = _isEmpty && !_dismissed;
        return AnimatedSize(
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
          curve: ExpressiveMotion.effects,
          alignment: Alignment.topLeft,
          child: visible
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _buildBody(context),
                )
              : const SizedBox(width: double.infinity),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prompts = _prompts;
    if (prompts == null) {
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          ActionChip(
            avatar: _loading
                ? ExpressiveLoadingIndicator(
                    size: 16,
                    semanticLabel: l10n.aiPromptsLoading,
                  )
                : FaIcon(
                    FontAwesomeIcons.lightbulb,
                    size: 14,
                    color: colors.primary,
                  ),
            label: Text(
              _loading ? l10n.aiPromptsLoading : l10n.aiPromptsStripLabel,
            ),
            onPressed: _loading || widget.busy ? null : _generate,
          ),
          if (_loading)
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: colors.onSurfaceVariant,
              ),
              onPressed: _stop,
              icon: const FaIcon(FontAwesomeIcons.stop, size: 11),
              label: Text(l10n.aiPanelStop),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (_loading)
              ExpressiveLoadingIndicator(
                size: 14,
                semanticLabel: l10n.aiPromptsLoading,
              )
            else
              FaIcon(
                FontAwesomeIcons.lightbulb,
                size: 14,
                color: colors.primary,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _loading ? l10n.aiPromptsLoading : l10n.aiPromptsHint,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: _loading ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ),
            if (_loading)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: colors.onSurfaceVariant,
                ),
                onPressed: _stop,
                icon: const FaIcon(FontAwesomeIcons.stop, size: 11),
                label: Text(l10n.aiPanelStop),
              )
            else
              TextButton(
                onPressed: widget.busy ? null : _generate,
                child: Text(l10n.aiPromptsRefresh),
              ),
            IconButton(
              tooltip: l10n.aiPromptsClose,
              visualDensity: VisualDensity.compact,
              onPressed: () {
                _stop();
                setState(() => _dismissed = true);
              },
              icon: const FaIcon(FontAwesomeIcons.xmark, size: 14),
            ),
          ],
        ),
        const SizedBox(height: 4),
        AnimatedOpacity(
          opacity: _loading ? 0.55 : 1,
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          curve: ExpressiveMotion.effects,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final prompt in prompts)
                ActionChip(
                  label: Text(prompt, maxLines: 3),
                  onPressed: widget.busy || _loading
                      ? null
                      : () => widget.onPick(prompt),
                ),
            ],
          ),
        ),
        if (_followupCues.isNotEmpty &&
            widget.onDismissFollowup != null) ...<Widget>[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final cue in _followupCues)
                InputChip(
                  avatar: FaIcon(
                    FontAwesomeIcons.brain,
                    size: 12,
                    color: colors.onSurfaceVariant,
                  ),
                  label: Text(
                    cue.content,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  deleteButtonTooltipMessage: l10n.aiPromptsDismissFollowup,
                  onDeleted: () {
                    widget.onDismissFollowup!(cue.memoryId);
                    setState(() {
                      _followupCues = _followupCues
                          .where((c) => c.memoryId != cue.memoryId)
                          .toList(growable: false);
                    });
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// `/` 菜单与 ⋮ 菜单的写作灵感面板（只负责挑选）：打开即生成（可停止，关闭
/// 自动取消），点一个问题返回它；“换一批”重新生成。
Future<String?> showDiaryAiPromptsSheet(
  BuildContext context, {
  required Future<List<String>?> Function(HttpCancelToken token) generate,
}) {
  return showAppModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) => _PromptsSheet(generate: generate),
  );
}

class _PromptsSheet extends StatefulWidget {
  const _PromptsSheet({required this.generate});

  final Future<List<String>?> Function(HttpCancelToken token) generate;

  @override
  State<_PromptsSheet> createState() => _PromptsSheetState();
}

class _PromptsSheetState extends State<_PromptsSheet> {
  List<String>? _prompts;
  bool _loading = true;
  HttpCancelToken? _token;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  void _stop() {
    final token = _token;
    _token = null;
    token?.cancel();
    if (!mounted) return;
    if (_prompts == null || _prompts!.isEmpty) {
      Navigator.of(context).pop();
    } else {
      setState(() => _loading = false);
    }
  }

  Future<void> _load() async {
    _token?.cancel();
    final token = _token = HttpCancelToken();
    setState(() => _loading = true);
    List<String>? prompts;
    var isCurrent = false;
    try {
      prompts = await widget.generate(token);
    } finally {
      isCurrent = identical(_token, token);
      if (isCurrent) _token = null;
    }
    if (!mounted || !isCurrent || token.isCancelled) return;
    setState(() {
      _loading = false;
      if (prompts != null) _prompts = prompts;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prompts = _prompts ?? const <String>[];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l10n.aiPromptsTitle,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (_loading)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onSurfaceVariant,
                      ),
                      onPressed: _stop,
                      icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
                      label: Text(l10n.aiPanelStop),
                    )
                  else
                    TextButton(
                      onPressed: _load,
                      child: Text(l10n.aiPromptsRefresh),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_loading)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: <Widget>[
                    ExpressiveLoadingIndicator(
                      size: 32,
                      semanticLabel: l10n.aiPromptsLoading,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.aiPromptsLoading,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              )
            else if (prompts.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.aiPromptsEmpty,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final prompt in prompts)
                ListTile(
                  titleAlignment: ListTileTitleAlignment.center,
                  leading: FaIcon(
                    FontAwesomeIcons.lightbulb,
                    size: 14,
                    color: colors.primary,
                  ),
                  title: Text(prompt),
                  onTap: () => Navigator.of(context).pop(prompt),
                ),
            if (!_loading && prompts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  l10n.aiPromptsHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
