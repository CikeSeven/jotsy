// AI 对话页（重设计版 + 超长列表极致性能优化）：
//
// 只负责装配与状态隔离，将频繁变化的区块拆分为独立子树，避免局部更新牵连全页重建：
// - [_AiChatTopBarSlot]：单独监听 `aiConversationProvider(id)`，标题/置顶更新不重建消息流；
// - [AiChatMessageList]：基于 `AiChatScrollView`（反向顶对齐视口）+ SQLite 尾部分页
//   （60 起步、按需 +80）+ LRU 消息解析缓存，数千条超长对话 O(1) 秒开、零跳动、零重解；
// - [_AiChatComposerSlot]：单独监听附图控制器与确认等待态，打字、选图、计时器跳秒
//   绝不重建上方历史消息。
// - 级联“＋”菜单提供“对话范围”（含自定义日期与固定一篇日记）、相册与拍照；
//   顶部标题菜单提供重命名、置顶、切换人设、导出与删除；欢迎态顶栏可直接切换人设。

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/ai/ai_provider_config.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/diary_camera_capture_service.dart';
import '../../../core/services/diary_media_storage_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../diaries/controllers/diary_comment_images_controller.dart';
import '../../widgets/keyboard_visibility.dart';
import '../../widgets/route_entrance_waiter.dart';
import '../../widgets/width_layout_builder.dart';
import '../controllers/ai_chat_controller.dart';
import '../controllers/ai_chat_flows.dart';
import '../controllers/ai_chat_links.dart';
import '../models/ai_agent_steps.dart';
import '../models/ai_built_ins.dart';
import '../models/ai_chat_scope.dart';
import '../models/ai_conversation_options.dart';
import '../models/ai_preference_parts.dart';
import '../models/ai_recap_range.dart';
import '../providers/ai_chat_return_provider.dart';
import '../providers/ai_chat_view_memory_provider.dart';
import '../providers/ai_providers.dart';
import '../providers/ai_records_providers.dart';
import '../sections/chat/ai_answer_actions.dart';
import '../sections/chat/ai_chat_composer.dart';
import '../sections/chat/ai_chat_composer_images.dart';
import '../sections/chat/ai_chat_history_drawer.dart';
import '../sections/chat/ai_chat_history_panel.dart';
import '../sections/chat/ai_chat_message_list.dart';
import '../sections/chat/ai_chat_model_sheet.dart';
import '../sections/chat/ai_chat_top_bar.dart';
import '../viewmodels/ai_labels.dart';
import '../viewmodels/ai_parsed_message.dart';
import '../viewmodels/ai_task_prompts.dart';
import '../widgets/ai_chat_scroll_controller.dart';
import '../widgets/ai_stream_reveal.dart';
import '../widgets/ai_tap_outside_unfocus.dart';
import 'ai_chat_export_page.dart';
import 'ai_recap_page.dart';
import 'settings/ai_personas_page.dart';
import 'settings/ai_providers_page.dart';
import 'settings/ai_settings_page.dart';

class AiChatPage extends ConsumerStatefulWidget {
  const AiChatPage({
    super.key,
    this.conversationId,
    this.scope = const AiChatScope.auto(),
    this.initialQuestion,
    this.seedReply,
    this.restoreView = false,
    this.parseCache,
  });

  final String? conversationId;
  final AiChatScope scope;

  /// 打开后立即发出的问题（新对话；选项读出来之后再发）。
  final String? initialQuestion;

  /// “继续聊聊”：那条回应（`ai_results` 行），对话以它开头。
  final AiResultRow? seedReply;

  /// 回到对话：恢复离开前的滚动位置与展开状态（`aiChatViewMemoryProvider`），
  /// 而不是从底部开始。
  final bool restoreView;

  /// 可选解析缓存（供测试直接观测超长列表解析命中率）。
  final AiParsedMessageCache? parseCache;

  @override
  ConsumerState<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends ConsumerState<AiChatPage> {
  /// 宽窗口常驻历史栏的宽度。
  static const double _dockWidth = 300;

  late final AiChatController _controller;
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final AiChatScrollController _scroll = AiChatScrollController(reverse: true);
  final RouteEntranceWaiter _entrance = RouteEntranceWaiter();
  final GlobalKey<ScaffoldState> _scaffold = GlobalKey<ScaffoldState>();

  /// 对话行 / 上次的选项读出来之前不让发送，免得用默认值发出去。
  bool _ready = false;

  /// 输入栏里这条消息的附图；发出去之后换一个新的（变动只通知输入栏子树）。
  late DiaryCommentImagesController _images = _newImages();

  /// 上一次选图的结果（截掉、没权限、失败）；只在输入栏子树里消费。
  final ValueNotifier<DiaryCommentImagePickResult?> _pickResult =
      ValueNotifier<DiaryCommentImagePickResult?>(null);

  /// 流式正文“放到了哪里”：进行中的那一项换成落库的回答时接着放完。
  final AiRevealHandoff _reveal = AiRevealHandoff();

  /// 当前这轮回答的起始时刻（给输入栏独立的 `正在回答 · 0:06` 计时用）。
  DateTime _busyStartedAt = DateTime.now();
  bool _wasBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(aiChatReturnProvider.notifier).disarm();
    });
    _controller = AiChatController(
      database: ref.read(appDatabaseProvider),
      conversationId: widget.conversationId,
      scope: widget.scope,
      personaId: _defaultPersonaId,
    );
    _controller.addListener(_onControllerChanged);
    _scroll.restoreSaved = widget.restoreView;
    if (widget.conversationId case final id?) {
      unawaited(_load(id));
    } else if (widget.seedReply != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_seed(widget.seedReply!));
      });
    } else {
      unawaited(_prepareNew());
      if (widget.initialQuestion == null) {
        _entrance.schedule(this, _inputFocus.requestFocus);
      }
    }
  }

  String? get _defaultPersonaId =>
      ref.read(aiPreferencesProvider).personaFor[AiPersonaUse.chat];

  Future<void> _prepareNew() async {
    await _controller.startNew(defaultPersonaId: _defaultPersonaId);
    if (!mounted) return;
    setState(() => _ready = true);
    if (widget.initialQuestion case final question?) {
      unawaited(_send(question));
    }
  }

  Future<void> _load(String id) async {
    await _controller.openConversation(id);
    if (!mounted) return;
    setState(() => _ready = true);
    if (!_scroll.restoreSaved) _scroll.jumpToBottom();
  }

  Future<void> _seed(AiResultRow reply) async {
    await _controller.seedFromReply(context.l10n, reply);
    if (!mounted) return;
    setState(() => _ready = true);
    _inputFocus.requestFocus();
  }

  DiaryCommentImagesController _newImages() =>
      DiaryCommentImagesController(maxImages: kAiMessageMaxImages);

  @override
  void dispose() {
    _images.dispose();
    _pickResult.dispose();
    _entrance.dispose();
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final nowBusy = _controller.busy;
    if (nowBusy && !_wasBusy) {
      _busyStartedAt = DateTime.now();
    }
    _wasBusy = nowBusy;
    if (mounted) setState(() {});
    if (!nowBusy) {
      final navigation = _controller.takeAutoOpen();
      if (navigation != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(
              openAiNavigation(
                context,
                ref,
                navigation,
                conversationId: _controller.conversationId,
              ),
            );
          }
        });
      }
    }
  }

  // ------------------------------------------------------------ 动作

  Future<void> _send([String? question]) async {
    final text = (question ?? _input.text).trim();
    final images = question == null ? _images.images : const <String>[];
    if (_controller.busy || !_ready) return;
    if (text.isEmpty && images.isEmpty) return;
    if (question == null && _images.isBusy) return;
    if (question == null) {
      _input.clear();
      if (images.isNotEmpty) {
        _images
          ..handOff()
          ..dispose();
        _pickResult.value = null;
        setState(() => _images = _newImages());
      }
    }
    _scroll.jumpToBottom();
    await _controller.send(context, ref, text, images: images);
  }

  Future<void> _pickImages({bool camera = false}) async {
    final result = await _images.pick(source: camera ? _capturePhoto : null);
    if (!mounted) return;
    _pickResult.value = switch (result) {
      DiaryCommentImagePickResult.added ||
      DiaryCommentImagePickResult.cancelled ||
      DiaryCommentImagePickResult.busy => null,
      _ => result,
    };
  }

  static Future<List<PlatformFile>?> _capturePhoto() =>
      DiaryCameraCaptureService.capture(DiaryMediaKind.image);

  void _closeDrawer() {
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
    }
  }

  Future<void> _openConversation(String id) async {
    _closeDrawer();
    if (id == _controller.conversationId) return;
    _scroll.restoreSaved = false;
    setState(() => _ready = false);
    await _load(id);
  }

  Future<void> _startNew() async {
    _closeDrawer();
    _scroll.restoreSaved = false;
    _inputFocus.requestFocus();
    await _controller.startNew(defaultPersonaId: _defaultPersonaId);
    if (mounted) setState(() => _ready = true);
  }

  void _onDeleted(String id) {
    ref.read(aiChatViewMemoryProvider).forget(id);
    if (id == _controller.conversationId) unawaited(_startNew());
  }

  Future<void> _deleteCurrent(AiConversationRow? row) async {
    if (row == null) return;
    _controller.stop();
    final deleted = await deleteAiConversation(context, ref, row);
    if (deleted) _onDeleted(row.conversationId);
  }

  void _openRecap([AiRecapPreset? preset]) {
    _closeDrawer();
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => preset == null
              ? const AiRecapPage()
              : AiRecapPage(initialPreset: preset, autoStart: true),
        ),
      ),
    );
  }

  void _openExport(String id) {
    _closeDrawer();
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => AiChatExportPage(conversationId: id),
        ),
      ),
    );
  }

  void _openSettings() {
    _closeDrawer();
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
      ),
    );
  }

  void _openProviders() {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const AiProvidersPage()),
      ),
    );
  }

  Future<void> _pickScopeSheet() async {
    final picked = await showAiChatScopeSheet(
      context,
      current: _controller.scope,
    );
    if (!mounted || picked == null) return;
    await _controller.updateScope(picked);
  }

  Future<void> _pickDateRange() async {
    final picked = await pickAiChatDateRange(
      context,
      current: _controller.scope,
    );
    if (!mounted || picked == null) return;
    await _controller.updateScope(picked);
  }

  Future<void> _pickDiaryScope() async {
    final picked = await pickAiChatDiary(context);
    if (!mounted || picked == null) return;
    await _controller.updateScope(picked);
  }

  Future<void> _pickPersona() async {
    final l10n = context.l10n;
    final prefs = ref.read(aiPreferencesProvider);
    final picked = await showAiPersonaPicker(
      context,
      personas: aiPersonas(l10n, prefs),
      selectedId: aiPersonaById(
        l10n,
        prefs,
        _controller.personaId,
        use: AiPersonaUse.chat,
      ).id,
      title: l10n.aiChatPersona,
    );
    if (!mounted || picked == null) return;
    await _controller.updatePersona(picked);
  }

  Future<void> _pickModel() {
    final config = ref.read(aiLocalConfigProvider);
    return showAiChatModelSheet(
      context,
      models: config.usableModels,
      defaultModel: config.resolveTask(AiTaskKind.chat),
      options: _controller.options,
      onChanged: (value) => unawaited(_controller.updateOptions(value)),
      onManageProviders: _openProviders,
    );
  }

  Future<void> _retryWithModel(AiResolvedModel model) async {
    await _controller.updateOptions(_controller.options.withModel(model.ref));
    if (!mounted) return;
    await _controller.regenerate(context, ref);
  }

  Future<void> _editLast(String question) async {
    final edited = await showAiEditQuestionDialog(context, question);
    if (!mounted || edited == null) return;
    await _controller.editLast(context, ref, edited);
  }

  AiAnswerActions _actions({
    required List<AiCitation> citations,
    void Function(String callId, bool approved)? onDecide,
    void Function(Set<String>? callIds)? onUndo,
  }) {
    final id = _controller.conversationId;
    return AiAnswerActions(
      onCitation: (refText) {
        for (final citation in citations) {
          if (citation.ref == refText) {
            unawaited(
              openAiSubject(
                context,
                ref,
                aiCitationSubject(citation),
                conversationId: id,
              ),
            );
            return;
          }
        }
      },
      onOpenPage: (navigation) => unawaited(
        openAiNavigation(context, ref, navigation, conversationId: id),
      ),
      onOpenSubject: (subject) =>
          unawaited(openAiSubject(context, ref, subject, conversationId: id)),
      onUndo: onUndo,
      onDecide: onDecide,
    );
  }

  // ------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    final id = _controller.conversationId;
    final busy = _controller.busy;
    final blank = id == null && !busy;
    final l10n = context.l10n;
    final prefs = ref.watch(aiPreferencesProvider);
    final persona = aiPersonaById(
      l10n,
      prefs,
      _controller.personaId,
      use: AiPersonaUse.chat,
    );
    final scopeLabel = aiChatScopeLabel(l10n, _controller.scope);

    return AppPageBackground(
      area: AppBackgroundArea.other,
      child: Builder(
        builder: (BuildContext context) => AiTapOutsideUnfocus(
          child: WidthLayoutBuilder(
            builder: (BuildContext context, double width) {
              final docked =
                  AppBreakpoints.classOf(width) == AppWindowClass.expanded;
              final chatWidth = docked ? width - _dockWidth - 1 : width;
              final side = AppContentWidth.gutter(
                chatWidth,
                AppContentWidth.reading,
              );
              final panel = AiChatHistoryPanel(
                currentId: id,
                onSelect: (value) => unawaited(_openConversation(value)),
                onNewChat: () => unawaited(_startNew()),
                onSettings: _openSettings,
                onDeleted: _onDeleted,
                onExport: _openExport,
                onRecaps: ref.watch(aiModuleAvailableProvider(AiModule.recap))
                    ? _openRecap
                    : null,
              );
              final messageList = AiChatMessageList(
                controller: _controller,
                scroll: _scroll,
                reveal: _reveal,
                side: side,
                docked: docked,
                parseCache: widget.parseCache,
                onAsk: (question) => unawaited(_send(question)),
                onOpenConversation: (value) =>
                    unawaited(_openConversation(value)),
                onShowAllChats: docked
                    ? null
                    : () => _scaffold.currentState?.openDrawer(),
                onRecap: _openRecap,
                onEditLast: (question) => unawaited(_editLast(question)),
                onRetryWithModel: (model) => unawaited(_retryWithModel(model)),
                actionsFor: _actions,
              );

              return Scaffold(
                key: _scaffold,
                backgroundColor: AppPageBackdrop.pageColorOf(context),
                drawer: docked
                    ? null
                    : AiChatHistoryDrawer(pageWidth: width, child: panel),
                drawerEnableOpenDragGesture: false,
                appBar: _AiChatTopBarSlot(
                  conversationId: id,
                  persona: persona,
                  scopeLabel: scopeLabel,
                  docked: docked,
                  blank: blank,
                  onHistory: () => _scaffold.currentState?.openDrawer(),
                  onNewChat: () => unawaited(_startNew()),
                  onDelete: (row) => unawaited(_deleteCurrent(row)),
                  onExport: _openExport,
                  onSettings: _openSettings,
                  onSwitchPersona: busy
                      ? null
                      : () => unawaited(_pickPersona()),
                ),
                body: docked
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          SizedBox(width: _dockWidth, child: panel),
                          VerticalDivider(
                            width: 1,
                            color: Theme.of(
                              context,
                            ).colorScheme.outlineVariant.withValues(alpha: 0.5),
                          ),
                          Expanded(child: messageList),
                        ],
                      )
                    : messageList,
                bottomNavigationBar: KeyboardInsetPadding(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: docked ? _dockWidth + 1 : 0,
                    ),
                    child: _AiChatComposerSlot(
                      controller: _controller,
                      input: _input,
                      inputFocus: _inputFocus,
                      images: _images,
                      pickResult: _pickResult,
                      side: side,
                      busy: busy,
                      blank: blank,
                      ready: _ready,
                      busyStartedAt: _busyStartedAt,
                      defaultPersonaId: _defaultPersonaId,
                      onSend: () => unawaited(_send()),
                      onStop: _controller.stop,
                      onPickImages: () => unawaited(_pickImages()),
                      onTakePhoto: AppPlatform.supportsCameraCapture
                          ? () => unawaited(_pickImages(camera: true))
                          : null,
                      onSelectScope: (scope) =>
                          unawaited(_controller.updateScope(scope)),
                      onPickScopeSheet: () => unawaited(_pickScopeSheet()),
                      onPickDateRange: () => unawaited(_pickDateRange()),
                      onPickDiary: () => unawaited(_pickDiaryScope()),
                      onPickPersona: () => unawaited(_pickPersona()),
                      onResetPersona: () => unawaited(
                        _controller.updatePersona(_defaultPersonaId),
                      ),
                      onPickModel: () => unawaited(_pickModel()),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 独立顶栏槽位：单独订阅 `aiConversationProvider(id)`，标题/置顶变更不重建消息流。
class _AiChatTopBarSlot extends ConsumerWidget implements PreferredSizeWidget {
  const _AiChatTopBarSlot({
    required this.conversationId,
    required this.persona,
    required this.scopeLabel,
    required this.docked,
    required this.blank,
    required this.onHistory,
    required this.onNewChat,
    required this.onDelete,
    required this.onExport,
    required this.onSettings,
    this.onSwitchPersona,
  });

  final String? conversationId;
  final AiPersonaInfo persona;
  final String scopeLabel;
  final bool docked;
  final bool blank;
  final VoidCallback onHistory;
  final VoidCallback onNewChat;
  final ValueChanged<AiConversationRow?> onDelete;
  final ValueChanged<String> onExport;
  final VoidCallback onSettings;
  final VoidCallback? onSwitchPersona;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final id = conversationId;
    final conversation = id == null
        ? null
        : ref.watch(aiConversationProvider(id)).value;
    final title = conversation?.title.trim().isNotEmpty ?? false
        ? conversation!.title
        : l10n.aiChatUntitled;
    return AiChatTopBar(
      title: title,
      persona: persona,
      scopeLabel: scopeLabel,
      conversation: conversation,
      docked: docked,
      blank: blank,
      onHistory: onHistory,
      onNewChat: onNewChat,
      onDelete: () => onDelete(conversation),
      onExport: () {
        if (conversation != null) onExport(conversation.conversationId);
      },
      onSettings: onSettings,
      onSwitchPersona: onSwitchPersona,
    );
  }
}

/// 独立输入栏槽位：单独监听附图、选图结果与确认等待态，打字/选图/计时器跳秒
/// 绝不触发上方历史消息列表重建。
class _AiChatComposerSlot extends ConsumerWidget {
  const _AiChatComposerSlot({
    required this.controller,
    required this.input,
    required this.inputFocus,
    required this.images,
    required this.pickResult,
    required this.side,
    required this.busy,
    required this.blank,
    required this.ready,
    required this.busyStartedAt,
    required this.defaultPersonaId,
    required this.onSend,
    required this.onStop,
    required this.onPickImages,
    required this.onTakePhoto,
    required this.onSelectScope,
    required this.onPickScopeSheet,
    required this.onPickDateRange,
    required this.onPickDiary,
    required this.onPickPersona,
    required this.onResetPersona,
    required this.onPickModel,
  });

  final AiChatController controller;
  final TextEditingController input;
  final FocusNode inputFocus;
  final DiaryCommentImagesController images;
  final ValueNotifier<DiaryCommentImagePickResult?> pickResult;
  final double side;
  final bool busy;
  final bool blank;
  final bool ready;
  final DateTime busyStartedAt;
  final String? defaultPersonaId;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onPickImages;
  final VoidCallback? onTakePhoto;
  final ValueChanged<AiChatScope> onSelectScope;
  final VoidCallback onPickScopeSheet;
  final VoidCallback onPickDateRange;
  final VoidCallback onPickDiary;
  final VoidCallback onPickPersona;
  final VoidCallback onResetPersona;
  final VoidCallback onPickModel;

  Widget? _buildNote(BuildContext context, {required bool canSeeImages}) {
    final l10n = context.l10n;
    final result = pickResult.value;
    if (result != null) {
      final (String text, bool error) = switch (result) {
        DiaryCommentImagePickResult.truncated => (
          l10n.aiChatImagesTruncated(kAiMessageMaxImages),
          false,
        ),
        DiaryCommentImagePickResult.permissionDenied => (
          l10n.diaryCommentImagePermissionDenied,
          true,
        ),
        DiaryCommentImagePickResult.cameraPermissionDenied => (
          l10n.diaryMediaCameraPermissionDenied,
          true,
        ),
        DiaryCommentImagePickResult.cameraUnavailable => (
          l10n.diaryMediaCameraUnavailable,
          true,
        ),
        _ => (l10n.diaryCommentImageAddFailed, true),
      };
      return AiComposerNote(text: text, error: error);
    }
    if (!canSeeImages && images.images.isNotEmpty) {
      return AiComposerNote(text: l10n.aiChatImagesNoVision);
    }
    return null;
  }

  bool _isWaitingConfirm() {
    final turn = controller.agentTurn;
    if (turn == null) return false;
    for (final step in turn.steps) {
      for (final call in step.calls) {
        if (call.status == AiToolCallStatus.awaitingConfirmation) return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final prefs = ref.watch(aiPreferencesProvider);
    final config = ref.watch(aiLocalConfigProvider);
    final persona = aiPersonaById(
      l10n,
      prefs,
      controller.personaId,
      use: AiPersonaUse.chat,
    );
    final options = controller.options;
    final model =
        config.resolveRef(options.model) ?? config.resolveTask(AiTaskKind.chat);
    final thinking = aiThinkingLevelLabel(l10n, options.thinking);
    final scopeLabel = aiChatScopeLabel(l10n, controller.scope);
    final scopeCustom = controller.scope.kind != AiChatScopeKind.auto;
    final personaCustom = controller.personaId != defaultPersonaId;
    final service = ref.watch(aiServiceProvider).value;
    final canSeeImages =
        prefs.isModuleEnabled(AiModule.vision) &&
        model != null &&
        (service?.acceptsImages(model) ?? model.model.supportsVision);

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable?>[
        images,
        pickResult,
        controller.agentTurn,
      ]),
      builder: (context, _) {
        final waitingConfirm = busy && _isWaitingConfirm();
        final String hintText;
        if (waitingConfirm) {
          hintText = l10n.aiChatInputHintConfirm;
        } else if (busy) {
          hintText = l10n.aiChatInputHintStreaming;
        } else if (blank) {
          hintText = l10n.aiChatInputHint;
        } else {
          hintText = l10n.aiChatInputHintFollowUp;
        }

        return AiChatComposer(
          controller: input,
          focusNode: inputFocus,
          side: side,
          busy: busy,
          enabled: ready && !waitingConfirm,
          hintText: hintText,
          onSend: onSend,
          onStop: onStop,
          images: images,
          onPickImages: onPickImages,
          onTakePhoto: onTakePhoto,
          note: _buildNote(context, canSeeImages: canSeeImages),
          contextChips: <Widget>[
            if (scopeCustom)
              AiComposerChip(
                icon: FontAwesomeIcons.filter,
                label: l10n.aiChatScopeChipLabel(scopeLabel),
                tooltip: l10n.aiChatScope,
                clearTooltip: l10n.aiChatScopeClear,
                onPressed: busy ? null : onPickScopeSheet,
                onClear: busy
                    ? null
                    : () => onSelectScope(const AiChatScope.auto()),
              ),
            if (personaCustom)
              AiComposerChip(
                emoji: persona.emoji,
                label: persona.name,
                tooltip: l10n.aiChatPersona,
                onPressed: busy ? null : onPickPersona,
                onClear: busy ? null : onResetPersona,
              ),
          ],
          scopeSubmenu: AiComposerScopeSubmenu(
            scope: controller.scope,
            enabled: !busy,
            onSelectScope: onSelectScope,
            onPickDateRange: onPickDateRange,
            onPickDiary: onPickDiary,
          ),
          statusIndicator: busy
              ? AiComposerLiveStatus(
                  waitingConfirmation: waitingConfirm,
                  startedAt: busyStartedAt,
                )
              : null,
          model: AiComposerModelButton(
            providerName: model?.provider.name,
            label: model == null
                ? l10n.aiChatModel
                : options.thinking == null
                ? model.model.label
                : '${model.model.label} · $thinking',
            custom: options != AiConversationOptions.defaults,
            tooltip: l10n.aiChatModelSheetTitle,
            onPressed: busy ? null : onPickModel,
          ),
        );
      },
    );
  }
}
