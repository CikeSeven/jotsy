// 回答里露在外面的动作卡片（重设计版，见设计稿 03 / 04 / 07 / 09#6 / 09#7）：
// 前往卡片（[AiDestinationCard]）、改动回执卡（[AiChangeGroupCard]）与确认卡
// （[AiConfirmCard]）。
//
// - 回执卡：20 圆角，多于一项时顶栏“✓ 做了 N 项改动” + “全部撤销” + 细分隔线；
//   单行带 36dp 领域徽标、14.5px 加粗标题、副标题与对象胶囊。撤销时就地动效
//   （设计稿 09 #7）：标题从左向右划删除线、整行淡至 55%、徽标逆时针旋转 -180°
//   换成撤销箭头、按钮淡切为“已撤销”并轻震。
// - 确认卡：删除类低透明 errorContainer 底 + error 边框，普通写操作 primaryContainer
//   底 + primary 边框；影响明细放进 14 圆角内层小卡，底部 44dp 胶囊动作按钮。
// - 前往卡：整卡可点，实时跟随日记 / 日记本 / 待办改名与删除状态。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../diaries/providers/diary_link_providers.dart';
import '../../../diary_templates/providers/diary_template_providers.dart';
import '../../../diary_templates/viewmodels/diary_template_auto_labels.dart';
import '../../../notebooks/providers/notebook_providers.dart';
import '../../../settings/providers/app_features_provider.dart';
import '../../../todos/providers/todo_providers.dart';
import '../../../widgets/expressive_loading_indicator.dart';
import '../../models/ai_agent_steps.dart';
import '../../providers/ai_providers.dart';
import '../../tools/ai_destinations.dart';
import '../../tools/ai_tool.dart';
import '../../tools/ai_tool_registry.dart';
import '../../viewmodels/ai_tool_facts.dart';
import '../../widgets/ai_tint_badge.dart';
import '../../widgets/ai_view_state.dart';
import 'ai_answer_actions.dart';
import 'ai_subject_chips.dart';
import 'ai_tool_details_view.dart';

/// 三种卡片共用的外壳。
class _CardShell extends StatelessWidget {
  const _CardShell({required this.child, this.color, this.side, this.onTap});

  final Widget child;
  final Color? color;
  final BorderSide? side;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    final isLight = theme.brightness == Brightness.light;
    return Material(
      color:
          color ??
          glass?.fill ??
          (isLight
              ? colors.surfaceContainerLowest
              : colors.surfaceContainerLow),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side:
            side ??
            glass?.border ??
            BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.55),
              width: 0.8,
            ),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? child : InkWell(onTap: onTap, child: child),
    );
  }
}

// ---------------------------------------------------------------- 前往

class AiDestinationCard extends ConsumerWidget {
  const AiDestinationCard({
    super.key,
    required this.call,
    required this.actions,
  });

  final AiAgentCallRecord call;
  final AiAnswerActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final navigation = call.navigation!;
    final destination = aiDestinationById(navigation.destination);
    if (destination == null) return const SizedBox.shrink();
    final env = AiToolEnv(
      features: ref.watch(appFeaturesProvider),
      prefs: ref.watch(aiPreferencesProvider),
    );
    final target = _resolve(context, ref, destination, navigation);
    final available = destination.isAvailable(env) && !target.missing;
    final subtitle = !destination.isAvailable(env)
        ? l10n.aiCardFeatureOff
        : target.missing
        ? l10n.aiCardMissing
        : target.subtitle;
    return _CardShell(
      onTap: available ? () => actions.onOpenPage(navigation) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        child: Row(
          children: <Widget>[
            AiTintBadge(
              icon: destination.icon,
              tint: destination.tint,
              size: 40,
              muted: !available,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    target.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: available ? null : colors.onSurfaceVariant,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: l10n.aiAgentOpenPage(target.title),
              style: AppGlassField.tonalButtonStyle(context),
              onPressed: available
                  ? () => actions.onOpenPage(navigation)
                  : null,
              icon: const FaIcon(FontAwesomeIcons.arrowRight, size: 13),
            ),
          ],
        ),
      ),
    );
  }

  /// 卡片的标题与副标题：具体对象实时读，读不到用快照。
  _Target _resolve(
    BuildContext context,
    WidgetRef ref,
    AiDestination destination,
    AiToolNavigation navigation,
  ) {
    final l10n = context.l10n;
    final snapshot = call.subjects.firstOrNull;
    final page = destination.title(l10n);
    String kind(String key) => aiToolArgLabel(l10n, key);
    String param(String key) => '${navigation.params[key] ?? ''}';
    final dateFormat = DateFormat.MMMEd(l10n.localeName);
    switch (destination.kind) {
      case AiDestinationKind.diary:
        final live = ref.watch(diaryLinkDiaryProvider(param('diary_id')));
        final diary = live.value?.diary;
        final missing = live.hasValue && diary == null;
        final title = diary == null
            ? (snapshot == null ? page : aiSubjectName(l10n, snapshot))
            : (diary.title.trim().isEmpty
                  ? DateFormat.yMMMd(l10n.localeName).format(diary.createdAt)
                  : diary.title.trim());
        final date = diary?.createdAt ?? snapshot?.date;
        return _Target(
          title: title,
          subtitle: [
            kind('kind_diary'),
            if (date != null) dateFormat.format(date),
          ].join(' · '),
          missing: missing,
        );
      case AiDestinationKind.notebook:
        final id = param('notebook_id');
        final tree = ref.watch(notebookTreeProvider);
        final notebook = tree?[id];
        final int? count;
        if (notebook == null) {
          count = null;
        } else if (notebook.isSmart || notebook.hasChildren) {
          count = ref.watch(computedNotebookCountProvider(id)).value;
        } else {
          count = ref.watch(notebookEntryCountsProvider).value?[id] ?? 0;
        }
        return _Target(
          title: notebook?.name ?? snapshot?.title ?? page,
          subtitle: [
            kind('kind_notebook'),
            if (count != null) l10n.aiCardEntries(count),
          ].join(' · '),
          missing: tree != null && notebook == null,
        );
      case AiDestinationKind.todo:
        final live = ref.watch(todoProvider(param('todo_id')));
        final todo = live.value;
        final due = todo?.dueDate == null
            ? snapshot?.date
            : DateTime.tryParse(todo!.dueDate!);
        return _Target(
          title: todo?.title ?? snapshot?.title ?? page,
          subtitle: [
            kind('kind_todo'),
            if (todo?.completedAt != null)
              l10n.aiCardTodoDone
            else if (due != null)
              l10n.aiCardTodoDue(dateFormat.format(due)),
          ].join(' · '),
          missing: live.hasValue && todo == null,
        );
      case AiDestinationKind.search:
        final query = param('query').trim();
        return _Target(
          title: query.isEmpty ? page : l10n.aiCardSearchFor(query),
          subtitle: query.isEmpty ? '' : page,
        );
      case AiDestinationKind.template || AiDestinationKind.newDiary:
        final id = param('template_id');
        final library = id.isEmpty
            ? null
            : watchDiaryTemplateLibrary(ref, l10n, live: true);
        final template = library?.library.byId(id);
        final name = template == null
            ? snapshot?.title
            : diaryTemplateDisplayName(l10n, template);
        final missing = (library?.loaded ?? false) && template == null;
        if (destination.kind == AiDestinationKind.newDiary) {
          return _Target(
            title: name == null || name.isEmpty
                ? page
                : l10n.aiToolWriteWithTemplate(name),
            subtitle: name == null || name.isEmpty ? '' : page,
          );
        }
        return _Target(
          title: name ?? page,
          subtitle: kind('kind_template'),
          missing: missing,
        );
      case AiDestinationKind.tab || AiDestinationKind.page:
        return _Target(
          title: page,
          subtitle: switch (destination.section) {
            AiDestinationSection.home => l10n.aiCardSectionHome,
            AiDestinationSection.settings => l10n.navSettings,
            AiDestinationSection.none => '',
          },
        );
    }
  }
}

class _Target {
  const _Target({
    required this.title,
    required this.subtitle,
    this.missing = false,
  });

  final String title;
  final String subtitle;
  final bool missing;
}

// ---------------------------------------------------------------- 改动回执

class AiChangeGroupCard extends StatelessWidget {
  const AiChangeGroupCard({
    super.key,
    required this.calls,
    required this.live,
    required this.actions,
    this.storagePrefix,
  });

  final List<AiAgentCallRecord> calls;
  final bool live;
  final AiAnswerActions actions;

  /// 行展开状态在对话存储桶里的前缀（这条回答的 id）；进行中为 null。
  final String? storagePrefix;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final undo = actions.onUndo;
    final undoable = {
      for (final call in calls)
        if (call.canUndo) call.id,
    };
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (calls.length > 1) ...<Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(
                  children: <Widget>[
                    FaIcon(
                      FontAwesomeIcons.circleCheck,
                      size: 14,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.aiChangeGroupTitle(calls.length),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    if (undo != null && undoable.length > 1)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: colors.primary,
                          textStyle: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: () {
                          unawaited(HapticFeedback.lightImpact());
                          undo(undoable);
                        },
                        icon: const FaIcon(
                          FontAwesomeIcons.rotateLeft,
                          size: 11,
                        ),
                        label: Text(l10n.aiChangeUndoAll),
                      ),
                  ],
                ),
              ),
            ),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.45),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final (index, call) in calls.indexed) ...<Widget>[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 62,
                      endIndent: 16,
                      color: colors.outlineVariant.withValues(alpha: 0.45),
                    ),
                  _ChangeRow(
                    key: ValueKey<String>(call.id),
                    call: call,
                    live: live,
                    actions: actions,
                    storageId: storagePrefix == null
                        ? null
                        : '$storagePrefix:change:${call.id}',
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChangeRow extends StatefulWidget {
  const _ChangeRow({
    super.key,
    required this.call,
    required this.live,
    required this.actions,
    this.storageId,
  });

  final AiAgentCallRecord call;
  final bool live;
  final AiAnswerActions actions;
  final String? storageId;

  @override
  State<_ChangeRow> createState() => _ChangeRowState();
}

class _ChangeRowState extends State<_ChangeRow> {
  late bool _details = aiReadExpanded(context, widget.storageId);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final call = widget.call;
    final tool = aiToolByName(call.tool);
    final running = widget.live && !call.status.finished;
    final declined =
        call.status == AiToolCallStatus.rejected ||
        call.status == AiToolCallStatus.cancelled ||
        (!running && call.status == AiToolCallStatus.executing);
    final muted = call.undone || declined;
    final note = call.undone
        ? l10n.aiAgentStepUndone
        : switch (call.status) {
            AiToolCallStatus.rejected ||
            AiToolCallStatus.cancelled => l10n.aiAgentStepCancelled,
            AiToolCallStatus.executing when !running =>
              l10n.aiAgentStepInterrupted,
            _ => call.summary,
          };
    final chips = [
      for (final subject in call.subjects)
        if (!subject.input) subject,
    ];
    final undo = widget.actions.onUndo;
    final expandable = AiToolDetailsView.hasDetails(l10n, call);
    final motion = ExpressiveMotion.duration(context, ExpressiveMotion.medium);

    return InkWell(
      onTap: expandable
          ? () {
              setState(() => _details = !_details);
              aiWriteExpanded(context, widget.storageId, _details);
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 撤销时徽标逆时针旋转 -180° 并切换为撤销箭头（设计稿 09 #7）。
            AnimatedRotation(
              turns: call.undone ? -0.5 : 0,
              duration: motion,
              curve: ExpressiveMotion.spatial,
              child: Transform.rotate(
                angle: call.undone ? 3.141592653589793 : 0,
                child: AiTintBadge(
                  icon: call.undone
                      ? FontAwesomeIcons.rotateLeft
                      : aiGroupIcon(tool?.group),
                  tint: aiGroupTint(tool?.group),
                  size: 36,
                  muted: muted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AnimatedOpacity(
                opacity: call.undone ? 0.55 : 1.0,
                duration: motion,
                curve: ExpressiveMotion.effects,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _AnimatedStrikeText(
                      text:
                          tool?.labelWith(l10n, call.args, call.subjects) ??
                          call.tool,
                      struck: call.undone,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: muted ? colors.onSurfaceVariant : null,
                      ),
                    ),
                    if (note != null && note.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          note,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (!_details && chips.isNotEmpty && !muted) ...<Widget>[
                      const SizedBox(height: 8),
                      AiSubjectChips(
                        subjects: chips,
                        more: call.moreSubjects,
                        max: 3,
                        onOpen: widget.actions.onOpenSubject,
                      ),
                    ],
                    AnimatedSize(
                      duration: ExpressiveMotion.durationNonZero(
                        context,
                        ExpressiveMotion.medium,
                      ),
                      curve: ExpressiveMotion.effects,
                      alignment: Alignment.topLeft,
                      child: !_details
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: AiToolDetailsView(
                                call: call,
                                onOpenSubject: widget.actions.onOpenSubject,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (running)
              const Padding(
                padding: EdgeInsets.all(8),
                child: ExpressiveLoadingIndicator(size: 16),
              )
            else if (call.canUndo && undo != null)
              FilledButton.tonal(
                style:
                    (AppGlassField.tonalButtonStyle(context) ??
                            FilledButton.styleFrom())
                        .copyWith(
                          visualDensity: VisualDensity.compact,
                          shape: const WidgetStatePropertyAll<OutlinedBorder>(
                            StadiumBorder(),
                          ),
                          padding: const WidgetStatePropertyAll<EdgeInsets>(
                            EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          ),
                          textStyle: WidgetStatePropertyAll<TextStyle?>(
                            theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                onPressed: () {
                  unawaited(HapticFeedback.lightImpact());
                  undo({call.id});
                },
                child: Text(l10n.aiAgentUndo),
              ),
          ],
        ),
      ),
    );
  }
}

/// 标题撤销时的自左向右删除线动画（设计稿 09 #7）。
class _AnimatedStrikeText extends StatelessWidget {
  const _AnimatedStrikeText({
    required this.text,
    required this.struck,
    required this.style,
  });

  final String text;
  final bool struck;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final color =
        style?.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: struck ? 1.0 : 0.0),
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      curve: ExpressiveMotion.effects,
      builder: (context, progress, child) {
        return CustomPaint(
          foregroundPainter: progress <= 0.001
              ? null
              : _StrikePainter(progress: progress, color: color),
          child: child,
        );
      },
      child: Text(text, style: style),
    );
  }
}

class _StrikePainter extends CustomPainter {
  const _StrikePainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.72)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final y = size.height * 0.52;
    canvas.drawLine(Offset(0, y), Offset(size.width * progress, y), paint);
  }

  @override
  bool shouldRepaint(_StrikePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

// ---------------------------------------------------------------- 确认

class AiConfirmCard extends StatelessWidget {
  const AiConfirmCard({super.key, required this.call, required this.actions});

  final AiAgentCallRecord call;
  final AiAnswerActions actions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tool = aiToolByName(call.tool);
    final destructive = tool?.effect == AiToolEffect.destructive;
    final decide = actions.onDecide;
    final lines = call.preview?.lines ?? const <String>[];
    final accent = destructive ? colors.error : colors.primary;
    final isLight = theme.brightness == Brightness.light;
    final innerFill =
        (isLight ? colors.surfaceContainerLowest : colors.surfaceContainerHigh)
            .withValues(alpha: 0.78);

    return _CardShell(
      color: (destructive ? colors.errorContainer : colors.primaryContainer)
          .withValues(alpha: 0.42),
      side: BorderSide(color: accent.withValues(alpha: 0.34), width: 1),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AiTintBadge(
                  icon: destructive
                      ? FontAwesomeIcons.trashCan
                      : FontAwesomeIcons.circleQuestion,
                  tint: AiTint.primary,
                  danger: destructive,
                  size: 36,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        destructive
                            ? l10n.aiAgentConfirmDelete
                            : l10n.aiAgentConfirmChange,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tool?.labelWith(l10n, call.args, call.subjects) ??
                            call.tool,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (lines.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              for (final (i, line) in lines.indexed) ...<Widget>[
                if (i > 0) const SizedBox(height: 6),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: innerFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.35),
                      width: 0.8,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                            child: const SizedBox.square(dimension: 5),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            line,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 14,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSurfaceVariant,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: const StadiumBorder(),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: decide == null
                      ? null
                      : () {
                          unawaited(HapticFeedback.lightImpact());
                          decide(call.id, false);
                        },
                  child: Text(l10n.commonCancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: destructive
                        ? colors.onError
                        : colors.onPrimary,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    shape: const StadiumBorder(),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: decide == null
                      ? null
                      : () {
                          unawaited(HapticFeedback.mediumImpact());
                          decide(call.id, true);
                        },
                  child: Text(
                    destructive ? l10n.aiAgentDelete : l10n.aiAgentProceed,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
