import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:node_diary/ui/widgets/delayed_loading_indicator.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_playback_controller.dart';
import '../controllers/diary_block_selection.dart';
import '../controllers/diary_editor_controller.dart' as editor;
import '../controllers/diary_editor_scroll_memory.dart';
import '../controllers/diary_editor_scroll_metrics.dart';
import '../controllers/diary_mind_map_editing.dart';
import '../controllers/diary_markdown_source.dart';
import '../controllers/diary_scroll_position_capture.dart';
import '../controllers/diary_source_scroll_sync.dart';
import '../controllers/diary_toc_controller.dart';
import '../controllers/diary_toc_scroll_targets.dart';
import '../models/diary_link_candidate.dart';
import '../models/diary_create_initial_action.dart';
import '../models/diary_thumbnail_rows.dart';
import '../widgets/diary_editor/diary_editor.dart';
import '../widgets/diary_markdown_source/diary_markdown_source_controller.dart';
import '../widgets/diary_markdown_source/diary_markdown_source_editor.dart';
import '../widgets/diary_toc/diary_find_overlay.dart';
import '../widgets/diary_toc/diary_toc_glow.dart';
import '../widgets/diary_toc/diary_toc_overlay.dart';
import '../widgets/diary_toc/diary_toc_shortcuts.dart';
import '../widgets/diary_pangu_text.dart';
import '../models/diary_find_query.dart';
import '../widgets/diary_find_bar/diary_find_bar.dart';
import '../widgets/diary_find_bar/diary_floating_find_transitions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/content_codec.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/day_photo_library.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/diary_audio_storage_service.dart';
import 'package:node_diary/core/services/diary_media_references.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:node_diary/core/services/recording_keep_alive.dart';
import 'package:node_diary/ui/diaries/models/diary_recording_state.dart';
import 'package:node_diary/ui/diaries/models/edit_diary_create_seed.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/models/time_capsule.dart';
import 'package:node_diary/ui/diaries/models/edit_diary_snapshot.dart';
import 'package:node_diary/ui/diaries/models/diary_edit_neighbors.dart';
import 'package:node_diary/ui/diaries/models/publish_metadata_composer.dart';
import 'package:node_diary/ui/diaries/models/recording_insertion.dart';
import 'package:node_diary/ui/diaries/controllers/diary_location_preference.dart';
import 'package:node_diary/ui/diaries/controllers/diary_meta_actions.dart';
import 'package:node_diary/ui/diaries/models/diary_meta_draft.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_meta_draft_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_recording_controller.dart';
import 'package:node_diary/ui/diaries/controllers/debounced_auto_save_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_media_import_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_video_player_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_audio_player_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_day_photos_controller.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/ui/ai/controllers/ai_memory_consolidation_flow.dart';
import 'package:node_diary/ui/diaries/pages/publish_diary_page.dart';
import 'package:node_diary/ui/diaries/controllers/publish_new_diary_directly.dart';
import 'package:node_diary/ui/diaries/providers/diary_create_prefs_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_edit_prefs_provider.dart';
import 'package:node_diary/ui/settings/providers/day_start_settings_provider.dart';
import 'package:node_diary/ui/widgets/day_boundary_scope.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_text_context_menu.dart';
import 'package:node_diary/utils/optional_text.dart';
import 'package:node_diary/ui/diaries/providers/diary_detail_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_saved_colors_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_typography_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor_drop_target.dart';
import 'package:node_diary/ui/diaries/widgets/diary_floating_toolbar_surface.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_panel_limit.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/app_surface/widgets/app_page_background.dart';
import 'package:node_diary/ui/diaries/widgets/diary_mobile_toolbar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_recording_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_media_import_overlay.dart';
import 'package:node_diary/ui/diaries/widgets/diary_day_photos/diary_day_photos_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_day_photos/diary_day_photos_strip.dart';
import 'package:node_diary/ui/diaries/widgets/publish_diary_panel.dart';
import 'package:node_diary/ui/diaries/widgets/publish_time_picker.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/diary_templates/controllers/diary_template_apply_controller.dart';
import 'package:node_diary/ui/diary_templates/controllers/diary_template_save_as.dart';
import 'package:node_diary/ui/diary_templates/models/diary_template.dart';
import 'package:node_diary/ui/diary_templates/models/diary_template_prefs.dart';
import 'package:node_diary/ui/diary_templates/models/diary_template_selection.dart';
import 'package:node_diary/ui/diary_templates/providers/diary_template_providers.dart';
import 'package:node_diary/ui/diary_templates/sections/diary_template_picker_sheet.dart';
import 'package:node_diary/ui/diary_templates/widgets/diary_template_strip.dart';
import 'package:node_diary/ui/settings/pages/editor_settings_page.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';
import 'package:node_diary/ui/settings/widgets/style_editor/style_editor_common.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';
import 'package:node_diary/ui/widgets/soft_keyboard_selection_keys.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/mind_map/mind_map_blocks.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/ui/diaries/widgets/diary_mind_map_entry_chip.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_ai_scope.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_io_flow.dart';
import 'package:node_diary/ui/mind_maps/sections/mind_map_export_sheet.dart';
import 'package:node_diary/ui/mind_maps/sections/mind_map_style_sheet.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_page_scaffold.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_reveal.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_workspace.dart';
import '../../../app/theme/app_breakpoints.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_platform.dart';
import '../../widgets/desktop_page_arrows.dart';
import '../../widgets/expressive_entrance.dart';
import '../../widgets/expressive_icon_swap.dart';
import 'package:node_diary/ui/widgets/route_entrance_waiter.dart';
import 'package:node_diary/ui/widgets/container_transform/morph_landing.dart';
import 'package:node_diary/ui/widgets/container_transform/morph_page_route.dart';
import 'package:node_diary/ui/diaries/controllers/diary_create_morph.dart';
import 'package:node_diary/ui/ai/controllers/ai_writing_flow.dart';
import 'package:node_diary/ui/ai/controllers/ai_writing_session.dart';
import 'package:node_diary/ui/ai/models/ai_built_ins.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/ai/sections/ai_suggestion_sheet.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_json_output.dart';
import 'package:node_diary/ui/ai/widgets/ai_activity_pill.dart';
import 'package:node_diary/ui/diaries/widgets/diary_ai/diary_ai_writing_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_ai/diary_ai_prompts_strip.dart';
import 'package:node_diary/ui/diaries/controllers/diary_ai_editing.dart';
import 'package:node_diary/ui/ai/controllers/ai_prompts_flow.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_block_commands.dart';
import 'package:node_diary/ui/ai/controllers/ai_reply_flow.dart';
import 'package:node_diary/core/services/ai/ai_failure.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/ui/widgets/expressive_loading_indicator.dart';
import 'package:node_diary/ui/anniversaries/controllers/anniversary_navigation.dart';
import 'package:node_diary/ui/anniversaries/models/anniversary_draft.dart';
import 'package:node_diary/ui/diaries/controllers/diary_comment_flows.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_export_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_extras.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_mood_palette_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_preview_style_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_scroll_position_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_resolved_style.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_reading_snapshot.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_annotation_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_navigation.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_focus_controller.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comments_section.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_quote_tap_layer.dart';
import 'package:node_diary/ui/diaries/widgets/diary_link/diary_backlinks_section.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor_trailing_region.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_more_menu.dart';
import 'package:node_diary/ui/todos/viewmodels/diary_todo_items.dart';
import 'package:node_diary/ui/todos/widgets/todo_convert_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_body.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_dialogs.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_header.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_meta.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_overlays.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_neighbors.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_surface.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_top_bar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_trailing.dart';
import 'package:node_diary/ui/diaries/widgets/diary_reading_editor/diary_edit_active_scope.dart';
import 'package:node_diary/ui/diaries/widgets/diary_reading_editor/diary_reading_cover.dart';
import 'package:node_diary/ui/diaries/widgets/diary_reading_editor/diary_reading_editor_header.dart';
import 'package:node_diary/ui/diaries/controllers/diary_tag_search_flow.dart';
import 'package:node_diary/ui/notebooks/controllers/notebook_navigation.dart';
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:node_diary/ui/widgets/action_loading_overlay.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_action_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar_host.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:node_diary/ui/widgets/primary_shortcut.dart';
import 'package:node_diary/ui/widgets/unsaved_changes_dialog.dart';
import 'package:node_diary/ui/widgets/keyboard_visibility.dart';
import 'package:node_diary/ui/widgets/snack_bar_clearance.dart';
import 'package:node_diary/ui/widgets/width_layout_builder.dart';

part '../controllers/edit_diary_controller.dart';
part '../controllers/edit_diary_persistence_controller.dart';
part '../controllers/edit_diary_create_leave_flow.dart';
part '../controllers/edit_diary_recording_controller.dart';
part '../controllers/edit_diary_media_controller.dart';
part '../controllers/edit_diary_template_flow.dart';
part '../controllers/edit_diary_ai_flow.dart';
part '../controllers/edit_diary_reading_flow.dart';
part '../controllers/edit_diary_reading_actions.dart';
part '../controllers/edit_diary_mind_map_flow.dart';
part '../controllers/edit_diary_find_flow.dart';
part '../controllers/edit_diary_source_flow.dart';

/// 日记编辑页。
///
/// - `diaryId == null`：新建模式（[createDraftId] 为 null 时新建空白，否则续写
///   草稿箱里的那一份）；每次新建都是草稿箱里独立的一份，自动保存，发布后删除
/// - `diaryId != null`：编辑模式，版式与预览页相同（阅读式编辑，见
///   `edit_diary_reading_flow.dart`）
class EditDiaryPage extends ConsumerStatefulWidget {
  const EditDiaryPage({
    super.key,
    this.diaryId,
    this.entryMode = EditDiaryEntryMode.edit,
    this.createDraftId,
    this.createSeed,
    this.createDateOverride,
    this.createCapsuleUnlockAt,
    this.createTemplate,
    this.createNotebookId,
    this.createNotebookChapterId,
    this.createInitialAction,
    this.initialCaret,
    this.initialFind,
    this.initialDetail,
    this.coverHero,
    this.neighbors,
  });

  final String? diaryId;
  final EditDiaryEntryMode entryMode;

  /// 新建模式下要续写的草稿（草稿表业务 id）；null 为新建空白。
  final String? createDraftId;

  /// 新建模式下带进来的初始标题与正文（AI 的“另存为日记”）：原样未动时不算
  /// 草稿（见 [EditDiaryCreateSeed]）。续写草稿时不使用。
  final EditDiaryCreateSeed? createSeed;
  final DateTime? createDateOverride;

  /// 新建模式下预设的时间胶囊解封日（按“日期”精度）：日历从未来日期进入
  /// “写给这一天的时间胶囊”时传入，发布页打开即为该日解封的胶囊，用户仍可
  /// 在发布页修改或取消。恢复的草稿若自带胶囊设置则以草稿为准。
  final DateTime? createCapsuleUnlockAt;

  /// 新建空白日记时直接套用的模板（新建入口里先在模板面板选好、预览过）。
  /// 续写草稿时不使用。
  final DiaryTemplateSelection? createTemplate;

  /// 新建空白日记时预先收进的日记本（在日记本里点“新建”）；续写草稿时不
  /// 使用，草稿自带它的日记本。
  final String? createNotebookId;

  /// 与 [createNotebookId] 同时传入：首页正停在这本的某一章时，新日记落在
  /// 这一章（发布时写入，见 `createDiary.notebookChapterIds`）。
  final String? createNotebookChapterId;

  /// 新建空白日记时入场后立即开始的拍照或录音（桌面小组件的拍照记 / 录音记，见
  /// `runDiaryCreateEntryFlow`）；续写草稿时不使用。
  final DiaryCreateInitialAction? createInitialAction;

  /// 编辑已有日记时打开后的光标位置（预览页双击正文处）：放好光标、等入场
  /// 转场结束再聚焦弹出键盘。位置在正文里找不到（块已不在、不是文字块）时
  /// 照常从文首打开、不聚焦。新建模式不使用。
  final editor.Position? initialCaret;

  /// 编辑已有日记时打开后带着的查找条件（从搜索结果直接进编辑页）：打开
  /// 查找、跳到第一处，不弹键盘；正文里没有匹配时不打开。新建模式不使用。
  final DiaryFindQuery? initialFind;

  /// 编辑模式下入口已持有的同一篇日记：详情查询返回前直接用它回填，路由
  /// 滑入时就是完整的页面（头图共享元素才有落点）。
  final DiaryWithTags? initialDetail;

  /// 入口抓取的封面画面：头图以它为共享元素落点与占位。本页销毁时释放。
  final ImageViewerHero? coverHero;

  /// 直接编辑时按列表顺序的上一篇 / 下一篇（#539，由 `DiaryEditSequencePage`
  /// 给出）：正文末尾按预览页样式的开关显示卡片，点按先收尾再换篇。从预览页
  /// 进入、单篇入口与新建时为 null。
  final DiaryEditNeighbors? neighbors;

  @override
  ConsumerState<EditDiaryPage> createState() => _EditDiaryPageState();
}

class _EditDiaryPageState extends ConsumerState<EditDiaryPage>
    with WidgetsBindingObserver {
  /// 悬浮工具栏一排之外再留的 12dp：卡片与键盘之间的空隙。
  static const double _floatingToolbarGap = 12.0;
  static const double _recordingPanelReservedSpace = 310.0;
  // 键盘弹起时光标与悬浮工具栏之间留出的空隙：光标贴着工具栏时下一行没有
  // 余地、读起来像被压住。底部占位同样加上它，最后一行才能被顶到这么高。
  static const double _caretToolbarClearance = 40.0;
  // 阅读式版式里正文之后的留白（与预览页页尾相同），再加系统导航条高度。
  static const double _readingBottomGap = 28.0;

  // ==================== 文本输入与焦点控制 ====================
  final DiaryPanguTextEditingController _titleController =
      DiaryPanguTextEditingController();
  final FocusNode _titleFocusNode = FocusNode();
  final FocusNode _contentFocusNode = FocusNode();
  // Markdown 源码模式（见 edit_diary_source_flow.dart）：切换查看与编辑源码。
  bool _sourceMode = false;
  DiaryMarkdownSourceSession? _sourceSession;
  final DiaryMarkdownSourceController _sourceController =
      DiaryMarkdownSourceController();
  final FocusNode _sourceFocusNode = FocusNode(
    debugLabel: 'diary-markdown-source',
  );
  final ScrollController _sourceScrollController = ScrollController();
  final GlobalKey _sourceFieldKey = GlobalKey();
  int _sourceScrollSyncGeneration = 0;
  bool _syncingSourceText = false;
  bool _sourceImportLocked = false;
  _DiarySourceSnapshot? _sourceSnapshotCache;
  // AI 面板还有独立的入场动画，iOS 材质切换换掉这一层时保留指令输入焦点。
  late final _aiPanelSurfaceKey = AppPlatform.isIOS ? GlobalKey() : null;
  // 包住悬浮工具栏：颜色面板里的颜色代码输入框拿到焦点时，正文与标题都失焦，
  // 工具栏仍须留着（它的显示条件含“正在编辑”），否则输入框随之卸载。
  // 自身不可获得焦点，只用来判断焦点是否在工具栏内。
  final FocusNode _toolbarFocusNode = FocusNode(
    debugLabel: 'diary-floating-toolbar',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final RouteEntranceWaiter _routeEntranceWaiter = RouteEntranceWaiter();
  // 悬浮工具栏「更多」面板的目标高度（收起为 0），驱动正文末尾的额外留白。
  final ValueNotifier<double> _toolbarPanelExtent = ValueNotifier<double>(0);
  // 查找栏（见 edit_diary_find_flow）：页面经它把焦点交回查找框 / 替换框；
  // 这一次打开时焦点先给替换框（替换的快捷键）、或不取焦点（从搜索进来）；
  // 关闭后卡片还在收起的过渡里。
  final GlobalKey<DiaryFindBarState> _findBarKey =
      GlobalKey<DiaryFindBarState>();
  bool _findFocusReplace = false;
  bool _findAutofocus = true;
  bool _findExitPending = false;
  // 悬浮工具栏面板最多占的高度，布局时按可用高度写入（见
  // DiaryToolbarPanelLimit），工具栏只在面板展开时跟随。
  final ValueNotifier<double> _toolbarMaxPanelExtent = ValueNotifier<double>(
    double.infinity,
  );
  // 最近一次构建是否显示了悬浮工具栏：帧末的光标揭示据此取与这一帧布局一致
  // 的遮挡高度（见 [_editorBottomCover]）。
  bool _floatingToolbarShown = false;
  final DiaryRecordingController _recordingController =
      DiaryRecordingController();
  final DiaryMediaImportController _mediaImportController =
      DiaryMediaImportController();
  final PublishDiaryPanelController _editPanelController =
      PublishDiaryPanelController();
  DateTime? _createDateOverride;

  // 日记那天相册里拍的照片（见 [_dayPhotosDay]）：新建时跟随
  // _createDateOverride（日历入口、恢复的草稿、发布页改日期都会改它），编辑
  // 时跟随 _draftPublishAt。补写时提示条是否自动出现取决于编辑器设置；顶栏
  // 菜单随时可打开面板。
  late final DiaryDayPhotosController _dayPhotos;
  SettingsService? _dayPhotoSettings;

  // 导图日记（正文是一张导图）时的编辑会话，见 edit_diary_mind_map_flow；
  // 刚由新建页转成导图时，画布从“思维导图”按钮的矩形展开。
  _EditDiaryMindMapSession? _mindMapSession;
  Rect? _mindMapRevealOrigin;

  // ==================== 发布上下文草稿字段 ====================
  late editor.DiaryEditorController _contentController;
  String _metadataJson = '{}';
  // 封面、标签、此时此地、天气、心情、精力与（新建时预设的）胶囊：与发布页
  // 共用同一草稿模型与动作。编辑模式下草稿变化经 [_onMetaChanged] 自动保存；
  // 新建模式只随草稿带进发布页。新日记默认不记录精力。
  late final DiaryMetaDraftController _meta;
  late final DiaryMetaActions _metaActions;
  // 本次编辑页从正文图片设为封面时的源图与对应封面路径（封面转码或未去重时
  // 两者路径可能不同）；封面在别处被更换或清除时在 [_onMetaChanged] 清掉。
  String? _imageCoverSource;
  String? _imageCoverPath;
  late final editor.DiaryImageCoverActions _imageCoverActions;
  // 新建空白日记时的模板建议条与套用、撤销（见 edit_diary_template_flow）。
  late final DiaryTemplateApplyController _templates;
  // 模板套用读的“此刻”（diaryTemplateClockProvider）：自动套用的时间段、
  // 变量与“今天”都按它算，测试据此固定时间。
  late final DateTime Function() _templateClock;
  // 已发布日记的发表时间（created_at）：详情回填时取库中原值，面板改选后随
  // 自动保存写回。新建模式不用它，发表时间经 _createDateOverride 交给发布页。
  DateTime? _draftPublishAt;
  bool _panelMetadataDirty = false;
  // 所在日记本不在 metadata 里：编辑模式只在用户改过之后才随自动保存写回
  // （未改过时不传，别处同时改了收录也不会被这份旧快照覆盖）。读回期间的
  // 整体恢复不算修改。
  bool _notebookIdsDirty = false;
  bool _restoringNotebookIds = false;
  // 上一次通知时的面板草稿：区分“只改了日记本”（不重组 metadata）与其他修改。
  late DiaryMetaDraft _lastMeta;
  // 元数据面板拖拽进度逐帧变化，只用于正文底部占位的连续插值；放进
  // ValueNotifier 让占位局部刷新，页面仅在跨越展开阈值时 setState。
  final ValueNotifier<double> _editPanelExpandProgress = ValueNotifier<double>(
    0,
  );
  late List<DiaryToolbarItem> _toolbarOrder;
  Set<DiaryToolbarItem> _toolbarHiddenItems = <DiaryToolbarItem>{};
  String? _toolbarCurrentTimeFormatPattern;
  // 编辑器设置“始终显示工具栏”：打开后工具栏不再随软键盘出现与消失。
  bool _toolbarAlwaysVisible = false;
  // 编辑器设置“工具栏大小”：一排高度与正文底部占位随之变化。
  DiaryToolbarSize _toolbarSize = DiaryToolbarSize.standard;
  SettingsService? _boundToolbarSettingsService;
  VoidCallback? _toolbarSettingsListener;
  bool _recordingPanelOpen = false;
  int _recordingPanelGeneration = 0;
  editor.Selection? _recordingSelection;

  /// AI 写作面板的会话：打开时建立，关闭时释放（见 EditDiaryAiFlow）。
  AiWritingSession? _aiSession;

  /// 智能填写（生成标题、推荐标签与心情）进行中。
  bool _aiBusy = false;

  /// 标题生成中（独立通知标题栏按钮与占位文案，避免重建整页）。
  final ValueNotifier<bool> _aiTitleGenerating = ValueNotifier<bool>(false);

  /// 顶部浮岛下方展示的 AI 活动项（生成标题、描述图片等）。
  final ValueNotifier<List<AiActivityItem>> _aiActivities =
      ValueNotifier<List<AiActivityItem>>(const <AiActivityItem>[]);

  HttpCancelToken? _aiTitleToken;
  final Map<String, HttpCancelToken> _aiImageTokens =
      <String, HttpCancelToken>{};

  bool get _aiPanelOpen => _aiSession != null;

  /// 录音或 AI 写作面板占着工具栏下方的位置（正文锁定、工具栏保持显示）。
  bool get _bottomPanelOpen => _recordingPanelOpen || _aiPanelOpen;

  /// AI 写作在这里可用：AI 助手可用且写作模块开启。
  bool get _aiWritingAvailable =>
      ref.read(aiModuleAvailableProvider(AiModule.writing));

  // ==================== 阅读式版式（编辑已有日记） ====================
  // 详情回填时的原日记（id、归档、胶囊等列）；新建模式为 null。
  Diary? _readingBase;
  // 自动保存最近写下的正文与时间：页头页尾（借用的首图、字数、最后编辑于）
  // 按它们显示，见 [_EditDiaryReadingFlow._onReadingSaved]。
  String _readingContentJson = '';
  String _readingContentText = '';
  int _readingContentRevision = -1;
  DateTime? _readingUpdatedAt;
  final DiaryReadingSnapshotBuilder _readingSnapshots =
      DiaryReadingSnapshotBuilder();
  // 信息面板挂着（点信息栏打开，收回到底后卸载）；升起过才算可以收回。
  bool _metaPanelOpen = false;
  bool _metaPanelRaised = false;
  final GlobalKey _readingCommentsKey = GlobalKey();
  final DiaryQuoteAnnotationController _readingQuoteAnnotations =
      DiaryQuoteAnnotationController();
  final DiaryCommentsFocusController _readingCommentsFocus =
      DiaryCommentsFocusController();

  /// 阅读式页头的末尾：浮岛的标题胶囊在它滚过之后浮出。
  final GlobalKey _readingTitleAnchor = GlobalKey();
  // 按列表下标滚动编辑器：点信息栏的“N 条留言”与标题目录共用。
  final DiaryEditorScrollHandle _readingScroll = DiaryEditorScrollHandle();

  /// 阅读式版式顶端进度线与“回到顶部”读的滚动来源（#539）：正文是虚拟
  /// 列表，进度与离顶端几屏按可见项估算（与标题目录同一口径，见
  /// [readDiaryEditorScrollMetrics]），回到顶部不挂第二份列表。
  late final DiaryReadingScrollSource _readingScrollSource =
      DiaryReadingScrollSource(
        listenable: _readingScroll.positionsListenable,
        progress: () => readDiaryEditorScrollMetrics(_readingScroll)?.progress,
        scrolledScreens: () =>
            readDiaryEditorScrollMetrics(_readingScroll)?.scrolledScreens,
        scrollToTop: (_) => unawaited(_readingScroll.revealTop()),
      );
  late final DiaryTocController _readingToc;
  // 阅读式编辑页的滚动位置记忆（仅编辑已有日记时创建，新建模式为 null）。
  DiaryScrollMemoryStore? _readingScrollStore;
  DiaryEditorScrollMemory? _readingScrollMemory;
  bool _rememberScrollPosition = true;
  int _initialScrollIndex = 0;
  // 分享与导出（没有长图：编辑页没有可整页截取的阅读视图）。
  late final DiaryPreviewExportController _readingExport;
  // 本页是不是路由栈最上层（上次看到的值）；被盖住与回到最上层时分别补存、
  // 检查别处的修改（见 _EditDiaryReadingActions._onRouteCurrentChanged）。
  bool? _routeIsCurrent;
  bool _checkingElsewhere = false;

  // ==================== 生命周期与保存状态 ====================
  bool _initialized = false;
  bool _saving = false;
  // 编辑已有日记是否手动保存（`DiaryEditPrefs`，见 EditDiaryPersistenceFlow）：
  // 打开时读入，设置中途切换（“更多 → 编辑器设置”）随之生效。
  bool _manualSave = false;
  // 手动保存成功后“保存”按钮短暂显示对勾（[_flashEditSaved]）。
  final _editSavedFlash = ValueNotifier<bool>(false);
  Timer? _editSavedFlashTimer;
  // 新建模式对应的草稿（草稿表业务 id）：续写时取入口传入的 id，新建空白在
  // 第一次有内容写入时由数据库生成。草稿写入与发布后的删除都按它进行。
  String? _createDraftId;

  /// 带进来的初始内容填好后的标题与正文（[EditDiaryPage.createSeed]）：
  /// 当前仍是这两样时不算草稿。没有带内容时为 null。
  (String, String)? _createSeedBaseline;
  // 进入页面时就取好：返回与 dispose 时补存的草稿在页面卸载后才写完，那时
  // 不能再经 ref 读取 provider。
  late final AppDatabase _database;

  // ==================== 业务控制器 ====================
  late final EditDiaryController _controller;

  /// 这个平台有没有悬浮工具栏：手机与桌面有（网页没有）。
  bool get _hasFloatingToolbar => AppPlatform.isMobile || AppPlatform.isDesktop;

  /// 工具栏不看键盘与焦点、一直显示：桌面上总是如此（没有软键盘，等同
  /// “始终显示工具栏”一直开着），手机上取决于那个设置。
  bool get _toolbarAlwaysShown =>
      AppPlatform.isDesktop || _toolbarAlwaysVisible;

  /// 录音入口（工具栏与斜杠菜单）：不支持录音的平台（Linux）不提供。
  bool get _recordingAvailable =>
      !diaryToolbarUnavailableItems().contains(DiaryToolbarItem.recording);

  /// 工具栏实际隐藏的工具：用户隐藏的，加上本平台不提供的（AI 写作在 AI
  /// 不可用时不提供）。
  Set<DiaryToolbarItem> get _effectiveToolbarHiddenItems {
    final unavailable = diaryToolbarUnavailableItems(ai: _aiWritingAvailable);
    return unavailable.isEmpty
        ? _toolbarHiddenItems
        : <DiaryToolbarItem>{..._toolbarHiddenItems, ...unavailable};
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _database = ref.read(appDatabaseProvider);
    _createDraftId = widget.createDraftId;
    _createDateOverride = widget.createDateOverride;
    // 先于草稿监听创建：_onMetaChanged 会同步封面角标。
    _dayPhotos = DiaryDayPhotosController(
      library: ref.read(dayPhotoLibraryProvider),
    );
    // 时间胶囊功能关闭时隐藏入口，数据保留：入口预设的解封日不再生效（兜底；
    // 日历的“写时间胶囊”入口已隐藏，新建流程也已忽略它）。
    final presetCapsule = ref.read(appFeaturesProvider).timeCapsules
        ? widget.createCapsuleUnlockAt
        : null;
    // 在日记本里新建空白日记：预先收进这本（用户仍可在发布页取消）。
    final presetNotebookId = _isCreateEntry && widget.createDraftId == null
        ? widget.createNotebookId
        : null;
    final presetChapterId = widget.createNotebookChapterId;
    _meta = DiaryMetaDraftController(
      DiaryMetaDraft(
        notebookIds: presetNotebookId == null
            ? const <String>{}
            : <String>{presetNotebookId},
        notebookChapterIds: presetNotebookId != null && presetChapterId != null
            ? <String, String>{presetNotebookId: presetChapterId}
            : const <String, String>{},
        capsule: presetCapsule == null
            ? null
            : TimeCapsuleSchedule(
                unlockAt: TimeCapsuleSchedule.normalizeUnlockAt(
                  presetCapsule,
                  precision: TimeCapsulePrecision.date,
                ),
                precision: TimeCapsulePrecision.date,
              ),
      ),
    );
    _lastMeta = _meta.value;
    _meta.addListener(_onMetaChanged);
    _metaActions = DiaryMetaActions(ref, draft: _meta, isBusy: () => _saving);
    // 先于业务控制器创建：草稿自动保存读快照时要经它判断“原样未动”。
    _templateClock = ref.read(diaryTemplateClockProvider);
    _templates = DiaryTemplateApplyController(
      enabled: _isCreateEntry && widget.createDraftId == null,
      port: _EditDiaryTemplatePort(this),
      database: _database,
      clock: _templateClock,
      // 时间胶囊功能关闭时模板里的胶囊预设不套用（预设本身留在模板里）。
      capsulesEnabled: () => ref.read(appFeaturesProvider).timeCapsules,
      onUsed: (templateId) async {
        final settings = await ref.read(settingsServiceProvider.future);
        await recordDiaryTemplateUse(settings, templateId);
      },
    );
    _contentController = editor.DiaryEditorController(
      document: editor.diaryEditorDocument(''),
      selection: editor.Selection.single(path: [0], startOffset: 0),
      linkSource: _linkSource,
    );
    _readingQuoteAnnotations.attachEditor(_contentController);
    _readingToc = DiaryTocController(
      editorController: _contentController,
      scrollTarget: DiaryEditorTocScrollTarget(
        scrollHandle: _readingScroll,
        readEditorController: () => _contentController,
      ),
      editing: true,
    );
    if (_isEditEntry) {
      // 提前缓存存储实例与开关状态：dispose 时不再经 container.read 访问 Provider，
      // 防止整棵 ProviderScope 卸载时容器已先释放导致 StateError。
      final container = ProviderScope.containerOf(context, listen: false);
      _readingScrollStore = container.read(diaryScrollMemoryProvider);
      _rememberScrollPosition = container
          .read(diaryPreviewBehaviorProvider)
          .rememberScrollPosition;
      _readingScrollMemory = DiaryEditorScrollMemory(
        diaryId: widget.diaryId!,
        scrollHandle: _readingScroll,
        readEditorController: () => _contentController,
        readStore: () => _readingScrollStore!,
        readEnabled: () => _rememberScrollPosition,
        readSuppressed: () => !_initialized || _mindMapSession != null,
        isMounted: () => mounted,
        hasInitialFind: widget.initialFind != null,
      );
    }
    _toolbarOrder = List<DiaryToolbarItem>.from(kDefaultDiaryToolbarOrder);
    _manualSave = ref.read(diaryEditPrefsProvider).manualSave;
    ref.listenManual<bool>(
      diaryEditPrefsProvider.select((prefs) => prefs.manualSave),
      (bool? previous, bool next) => _onManualSaveChanged(next),
    );
    _controller = EditDiaryController(this);
    _imageCoverActions = (
      isCover: _controller.isBodyImageCover,
      onSetCover: _controller.setBodyImageCover,
      onClearCover: _controller.clearBodyImageCover,
    );
    _contentController.imageCoverActions = _imageCoverActions;
    _readingExport = DiaryPreviewExportController(
      onHint: _controller._showHint,
    );
    _mediaImportController.addListener(_onMediaImportChanged);
    // 阅读式顶栏在编辑标题或正文时收起分享：焦点进出时重建（接实体键盘、
    // 桌面上没有键盘高度变化来带动重建）。
    _titleFocusNode.addListener(_onEditingFocusChanged);
    _contentFocusNode.addListener(_onEditingFocusChanged);
    _sourceFocusNode.addListener(_onEditingFocusChanged);
    _titleController.addListener(_controller.onCreateDraftInputChanged);
    _contentController.addListener(_controller.onCreateDraftInputChanged);
    _sourceController.addListener(_onSourceTextChanged);
    // 段落选择模式进出时重建：工具栏换成段落操作栏、键盘收起也显示，返回
    // 键先退出模式（只在进出时，不随每次点选）。
    _contentController.blockSelection.active.addListener(_onBlockModeChanged);
    // 新建模式无需等详情查询，直接允许渲染编辑区域。
    _initialized = widget.diaryId == null;
    final prepared = _isCreateEntry
        ? _controller.prepareCreateEntry(draftId: widget.createDraftId)
        : null;
    if (prepared != null) unawaited(prepared);
    final initialAction = _isCreateEntry && widget.createDraftId == null
        ? widget.createInitialAction
        : null;
    if (initialAction != null) {
      // 等入场转场结束、草稿基线（模板）就绪后再拍：照片插在模板之后的光标处，
      // 草稿自动保存也从带着模板的基线算起。
      _routeEntranceWaiter.schedule(
        this,
        () => unawaited(_runInitialAction(initialAction, prepared)),
      );
    } else if (widget.diaryId == null) {
      _routeEntranceWaiter.schedule(this, _contentFocusNode.requestFocus);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onRouteCurrentChanged(ModalRoute.isCurrentOf(context) ?? true);
    // 从新建按钮展开时（MorphPageRoute），返回时按此刻有没有写东西决定收回到
    // 草稿箱角标还是新建按钮（直接发表时为列表里的新卡片）。
    if (_isCreateEntry) {
      MorphPageRoute.bindLanding(context, _createMorphLanding);
    }
  }

  /// 新建页返回时的候选落点（见 [DiaryCreateMorph.editorLanding]）。在路由
  /// 开始返回的那一刻调用，早于 PopScope 回调里的草稿补存：是否留在草稿箱
  /// 与补存同一口径（[EditDiaryController.createSnapshotOf]）。
  List<MorphLanding> _createMorphLanding(Object? result) =>
      DiaryCreateMorph.editorLanding(
        result: result,
        keepsDraft: _controller
            .createSnapshotOf(_currentCreateDraft)
            .hasContent,
      );

  @override
  void dispose() {
    // 必须排在释放输入控制器之前：flush 当场读出快照，写库在页面卸载后完成。
    // 发布后草稿自动保存已关闭，这里不会把刚删除的草稿写回去。
    if (_isCreateEntry) unawaited(_controller.flushCreateDraft());
    _editSavedFlashTimer?.cancel();
    _editSavedFlash.dispose();
    _aiTitleToken?.cancel();
    for (final token in _aiImageTokens.values) {
      token.cancel();
    }
    _aiImageTokens.clear();
    _aiActivities.dispose();
    _aiTitleGenerating.dispose();
    _aiSession?.dispose();
    _mindMapSession?.dispose();
    // 返回飞行在本帧绘制前已结束，此时释放占位画面是安全的。
    widget.coverHero?.dispose();
    _readingExport.dispose();
    _routeEntranceWaiter.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _titleController.removeListener(_controller.onCreateDraftInputChanged);
    _contentController.removeListener(_controller.onCreateDraftInputChanged);
    _sourceController.removeListener(_onSourceTextChanged);
    _contentController.blockSelection.active.removeListener(
      _onBlockModeChanged,
    );
    _mediaImportController.removeListener(_onMediaImportChanged);
    _mediaImportController.dispose();
    _dayPhotoSettings?.dayPhotoSuggestionsEnabledNotifier.removeListener(
      _syncDayPhotos,
    );
    _dayPhotos.dispose();
    _titleController.dispose();
    _meta.removeListener(_onMetaChanged);
    _metaActions.dispose();
    _templates.dispose();
    _meta.dispose();
    _titleFocusNode.removeListener(_onEditingFocusChanged);
    _contentFocusNode.removeListener(_onEditingFocusChanged);
    _sourceFocusNode.removeListener(_onEditingFocusChanged);
    _titleFocusNode.dispose();
    _contentFocusNode.dispose();
    _sourceFocusNode.dispose();
    _sourceScrollSyncGeneration += 1;
    _sourceController.dispose();
    _sourceScrollController.dispose();
    _toolbarFocusNode.dispose();
    _editPanelExpandProgress.dispose();
    _toolbarPanelExtent.dispose();
    _toolbarMaxPanelExtent.dispose();
    // 先于正文与滚动句柄释放：销毁前捕获并刷盘最后的编辑滚动位置。
    _readingScrollMemory?.dispose();
    _readingQuoteAnnotations.dispose();
    _readingCommentsFocus.dispose();
    _readingToc.dispose();
    _readingScroll.dispose();
    _contentController.dispose();
    _recordingController.dispose();
    _unbindToolbarSettingsService();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置（开启相册权限）或相机回来：权限与当天照片都可能变了。
    if (state == AppLifecycleState.resumed) {
      _dayPhotos.refresh();
    }
    if (!_isActivePage) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // 切到后台可能就被系统回收进程：已有日记与新建草稿都不等防抖，立即补存。
      // 手动保存时不写：未保存的修改只在用户点保存时写入。
      if (_isEditEntry) {
        _readingScrollMemory?.captureNow(flush: true);
      }
      if (_isEditEntry && !_controller.manualEditSave) {
        unawaited(_controller.flushEditAutoSave());
      }
      if (_isCreateEntry) unawaited(_controller.flushCreateDraft());
    }
  }

  /// 设置里切换了自动 / 手动保存（编辑页之上打开的编辑器设置）。切到手动：
  /// 比对一次，“保存”按钮按实际状态显示；切回自动：手动期间没保存的修改
  /// 按自动保存的节拍写下去。
  void _onManualSaveChanged(bool manual) {
    if (manual == _manualSave || !mounted) return;
    setState(() => _manualSave = manual);
    _controller.scheduleEditAutoSave();
  }

  /// 手动保存成功：“保存”按钮显示对勾 1 秒再换回（同改版前的保存按钮）。
  /// 计时只决定对勾停留多久，切换动画本身取 ExpressiveMotion。
  void _flashEditSaved() {
    _editSavedFlashTimer?.cancel();
    _editSavedFlash.value = true;
    _editSavedFlashTimer = Timer(const Duration(seconds: 1), () {
      _editSavedFlash.value = false;
    });
  }

  /// 当前正文纯文本（用于搜索、字数统计和空内容判断）。
  String get _currentContentText => _sourceMode
      ? _resolveSourceSnapshot().plainText
      : _contentController.plainText;

  /// 当前正文块文档 JSON（用于富文本持久化）。
  String get _currentContentDocJson => _sourceMode
      ? _resolveSourceSnapshot().json
      : _contentController.contentJson;

  /// 模板变量按哪天展开、推荐按哪天判断：补写时是那一天，否则是逻辑今天。
  DateTime get _templateDiaryDate =>
      _createDateOverride ??
      ref.read(diaryDayBoundaryProvider).dayOf(_templateClock());

  /// 正文能插入日记链接；正在编辑的这篇不出现在候选里。
  DiaryLinkSource get _linkSource => DiaryLinkSource(diaryId: widget.diaryId);

  bool get _isCreateEntry =>
      widget.diaryId == null && widget.entryMode == EditDiaryEntryMode.create;
  bool get _isEditEntry =>
      widget.diaryId != null && widget.entryMode == EditDiaryEntryMode.edit;

  /// 在换篇宿主里是不是当前编辑页（滑出离场时为 false）；单独打开时恒为 true。
  bool get _isActivePage =>
      mounted && DiaryEditActiveScope.readIsActiveOf(context);
  bool get _isEditPanelExpanded =>
      _isEditEntry && _editPanelExpandProgress.value >= 0.56;
  bool get _isEditingNoteText =>
      _titleFocusNode.hasFocus ||
      _contentFocusNode.hasFocus ||
      _sourceFocusNode.hasFocus ||
      _toolbarFocusNode.hasFocus;

  void _onMediaImportChanged() {
    if (mounted) setState(() {});
  }

  /// 监听“补写时推荐当天照片”开关；设置服务异步就绪后才能绑定，绑定后
  /// 在下一帧同步一次（不在 build 中直接改控制器状态）。
  void _bindDayPhotoSettings(SettingsService settings) {
    if (identical(_dayPhotoSettings, settings)) return;
    _dayPhotoSettings?.dayPhotoSuggestionsEnabledNotifier.removeListener(
      _syncDayPhotos,
    );
    _dayPhotoSettings = settings;
    settings.dayPhotoSuggestionsEnabledNotifier.addListener(_syncDayPhotos);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncDayPhotos();
    });
  }

  /// “这天的照片”看哪一天：新建为发表日期（没改过就是今天），编辑为日记的
  /// 发表时间（详情回填前为 null）；未来的日子（时间胶囊）没有照片可看。
  ///
  /// 顶栏菜单在 build 时直接据此决定是否显示入口，不依赖照片控制器的通知。
  DateTime? get _dayPhotosDay {
    final boundary = ref.read(diaryDayBoundaryProvider);
    if (_isCreateEntry) {
      final override = _createDateOverride;
      return DiaryDayPhotosController.diaryDay(
        override ?? DateTime.now(),
        boundary: boundary,
        isLogicalDay: override != null,
      );
    }
    return DiaryDayPhotosController.diaryDay(
      _draftPublishAt,
      boundary: boundary,
    );
  }

  /// 把日记那天与是否自动显示提示条交给照片控制器。提示条只在新建模式、
  /// 日期早于今天且编辑器设置开着时自动出现；顶栏菜单打开面板不受这些限制。
  void _syncDayPhotos() {
    final boundary = ref.read(diaryDayBoundaryProvider);
    _dayPhotos.configure(
      day: _dayPhotosDay,
      autoShow:
          _isCreateEntry &&
          DiaryDayPhotosController.backfillDay(
                _createDateOverride,
                boundary: boundary,
                isLogicalDay: true,
              ) !=
              null &&
          (_dayPhotoSettings?.isDayPhotoSuggestionsEnabled ?? false),
    );
  }

  /// 面板输入同正文一样自动保存，新建模式继续沿用草稿链路。
  void _markEditPanelDirty() {
    _panelMetadataDirty = true;
    _controller.scheduleEditAutoSave();
  }

  /// 编辑模式下面板草稿每次真实变化都排程自动保存。详情回填（未初始化）
  /// 时的整体恢复不算修改；新建模式的草稿只随发布页往返，不走这里。
  ///
  /// 只改了所在日记本时不重组 metadata（那会刷新生成时间等字段），只记下
  /// “日记本改过”并排程保存；读回日记本时的恢复不算修改。
  void _onMetaChanged() {
    final previous = _lastMeta;
    final current = _meta.value;
    _lastMeta = current;
    // 发布页换了封面或清除封面时，“这天的照片”里的封面角标与正文封面追踪随之同步。
    _dayPhotos.syncCover(current.cover);
    if (_imageCoverPath != null && current.cover != _imageCoverPath) {
      _imageCoverSource = null;
      _imageCoverPath = null;
    }
    if (!_isEditEntry || !_initialized) {
      return;
    }
    // 阅读式版式：信息栏与配色基调读面板草稿的当前值，改了立刻重建。
    _rebuildReading();
    final notebooksChanged =
        !setEquals(previous.notebookIds, current.notebookIds) ||
        !mapEquals(previous.notebookChapterIds, current.notebookChapterIds);
    if (notebooksChanged && !_restoringNotebookIds) {
      _notebookIdsDirty = true;
    }
    final othersChanged =
        previous.copyWith(
          notebookIds: current.notebookIds,
          notebookChapterIds: current.notebookChapterIds,
        ) !=
        current;
    if (othersChanged) {
      _markEditPanelDirty();
    } else if (notebooksChanged && _notebookIdsDirty) {
      _controller.scheduleEditAutoSave();
    }
  }

  void _onEditingFocusChanged() {
    if (_titleFocusNode.hasFocus || _contentFocusNode.hasFocus) {
      _readingScrollMemory?.onUserInteraction();
    }
    if (_isEditEntry) _rebuildReading();
  }

  void _onBlockModeChanged() {
    if (mounted) setState(_yieldFindToBlockMode);
  }

  /// 阅读式版式重建页面：面板草稿变化（信息栏、头图、配色基调）与编辑焦点
  /// 进出（顶栏“完成”）。变化可能来自构建期间（极少：回填后的同步恢复），
  /// 那时推到这一帧之后。
  void _rebuildReading() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  /// 编辑模式读回这篇日记所在的日记本。在详情回填之后进行，读回之前用户
  /// 已经在面板里改过日记本时以用户的选择为准。用一次性查询而不是订阅：
  /// 编辑期间别处的收录变化不改面板（保存时也不写回，见 [_notebookIdsDirty]）。
  Future<void> _loadEditNotebooks(String diaryId) async {
    final memberships = await _database.getDiaryNotebookMemberships(diaryId);
    if (!mounted || _notebookIdsDirty) return;
    _restoringNotebookIds = true;
    try {
      _meta.restore(
        _meta.value.copyWith(
          notebookIds: Set<String>.unmodifiable(memberships.keys),
          notebookChapterIds: Map<String, String>.unmodifiable(<String, String>{
            for (final entry in memberships.entries)
              if (entry.value != null && entry.value!.isNotEmpty)
                entry.key: entry.value!,
          }),
        ),
      );
    } finally {
      _restoringNotebookIds = false;
    }
  }

  /// 正文滚动容器的底部占位，也就是视口底部被浮层盖住、光标要让开的部分：
  /// 查找栏（按它量好的高度，见 [_findBottomSpacer]）最先；其次悬浮工具栏
  /// （连同光标上方的空隙）/录音面板；否则编辑模式在信息面板挂着时按展开
  /// 进度在 140~460 之间插值，面板不在时只留阅读版式的页尾留白（与预览页
  /// 相同，再让开系统导航条）。
  double _editorBottomSpacer(
    double panelProgress, {
    required bool showFloatingToolbar,
  }) {
    if (_findOpen) return _findBottomSpacer();
    if (showFloatingToolbar) {
      if (_recordingPanelOpen) return _recordingPanelReservedSpace;
      if (_aiPanelOpen) {
        return _floatingToolbarReservedSpace +
            DiaryAiWritingPanel.reservedHeight;
      }
      return _floatingToolbarReservedSpace + _caretToolbarClearance;
    }
    if (!_isEditEntry) {
      return 16.0;
    }
    if (_metaPanelOpen) return _metaPanelBottomSpacer(panelProgress);
    // 用 viewPadding 而不是 padding：padding 底边在键盘盖过导航条的那几帧
    // 里逐帧变小，读它会让整页在键盘动画开头 / 结尾逐帧重建。键盘收着时
    // 两者相同。
    return _readingBottomGap + MediaQuery.viewPaddingOf(context).bottom;
  }

  /// 悬浮工具栏一排（不含面板）在正文底部占的高度，随工具栏大小变化。
  double get _floatingToolbarReservedSpace =>
      diaryToolbarBarHeight(_toolbarSize.scale) + _floatingToolbarGap;

  double _metaPanelBottomSpacer(double panelProgress) =>
      (lerpDouble(140, 460, panelProgress) ?? 140) + 16;

  /// 此刻被浮层盖住的高度：底部占位再加「更多」面板展开时的额外让位。
  double _editorBottomCover() =>
      _editorBottomSpacer(
        _editPanelExpandProgress.value,
        showFloatingToolbar: _floatingToolbarShown,
      ) +
      _toolbarPanelExtent.value;

  /// 汇总当前编辑态数据，形成可持久化的新建草稿对象。
  NewDiaryDraft get _currentCreateDraft => _meta.value.applyTo(
    NewDiaryDraft(
      title: _titleController.text,
      contentDocJson: _currentContentDocJson,
      contentText: _currentContentText,
      createdAtOverride: _createDateOverride,
      metadataJson: _metadataJson,
    ),
  );

  /// 编辑模式的信息面板（与发布页同一组件）；区块直接写共享草稿，变化经
  /// [_onMetaChanged] 自动保存，这里只做装配。平时不挂载，点信息栏才挂上并
  /// 展开，收起时整块沉到底边之下、随后卸载（不留收起栏）。
  Widget _buildMetaPanel({required bool fillWidth}) {
    return PublishDiaryPanel(
      fillWidth: fillWidth,
      hideWhenCollapsed: true,
      controller: _editPanelController,
      draft: _meta,
      actions: _metaActions,
      busy: _saving,
      publishTime: PublishTimeOption(
        label: _controller.publishTimeLabelForEdit,
        onPick: _controller.pickPublishAtForEdit,
      ),
      onProgressChanged: (progress) {
        if (!mounted) {
          return;
        }
        final wasExpanded = _isEditPanelExpanded;
        // 连续进度只通知底部占位；页面层仅在越过展开阈值时
        // setState（切换正文锁定、悬浮工具栏等离散状态），收回到底时卸载。
        _editPanelExpandProgress.value = progress;
        _onMetaPanelProgress(progress);
        if (!_metaPanelOpen) return;
        final nextExpanded = _isEditPanelExpanded;
        if (wasExpanded == nextExpanded) {
          return;
        }
        if (nextExpanded) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
        setState(() {});
      },
    );
  }

  /// 元数据面板所在的列：铺满 body、贴底对齐，面板据此拿到可用高度，矮屏时
  /// 展开高度收缩。宽窗口（≥ 600）里与悬浮工具栏完全同一列——同样的左右
  /// 边距、最宽 760 居中，面板不再自行内缩，收起栏与叠在上方的工具栏同宽
  /// 同边；手机上照旧左右各 16、面板自己内缩。
  Widget _metaPanelColumn(Widget Function(bool wide) panel) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final wide = constraints.maxWidth >= AppBreakpoints.medium;
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? kDiaryFloatingToolbarInset : 16,
          ),
          child: CenteredContent(
            maxWidth: AppContentWidth.editor,
            child: Align(alignment: Alignment.bottomCenter, child: panel(wide)),
          ),
        );
      },
    );
  }

  /// 标题输入框。
  ///
  /// 使用下划线风格，焦点态颜色高亮以提供明确输入反馈；字体跟随正文排版设置。
  Widget _buildTitleInput(
    BuildContext context, {
    required bool contentLocked,
    required DiaryTextAppearance appearance,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    _titleController.panguSpacing = appearance.typography.panguSpacing;
    final titleStyle = appearance.titleStyle(
      Theme.of(context).textTheme.headlineSmall,
    );
    return ValueListenableBuilder<bool>(
      valueListenable: _aiTitleGenerating,
      builder: (BuildContext context, bool titleGenerating, _) => TextField(
        controller: _titleController,
        focusNode: _titleFocusNode,
        enabled: !contentLocked,
        readOnly: contentLocked,
        textAlignVertical: TextAlignVertical.top,
        buildCounter:
            (
              BuildContext context, {
              required int currentLength,
              required bool isFocused,
              int? maxLength,
            }) => null,
        style: titleStyle,
        maxLength: 200,
        decoration: InputDecoration(
          // 标题为空、正文有字时，旁边出现“AI 生成标题”（可在 AI 设置里关）；
          // 正在生成标题时不论原标题是否为空都保留加载指示并可点击停止。
          suffixIcon: _AiTitleButton(
            visible:
                !contentLocked &&
                ref.watch(aiModuleAvailableProvider(AiModule.suggest)) &&
                ref.watch(aiPreferencesProvider.select((p) => p.titleButton)),
            busy: _aiBusy,
            generating: titleGenerating,
            title: _titleController,
            content: _contentController,
            sourceContent: _sourceController,
            hasBodyContent: () => _hasBodyContent,
            onPressed: () =>
                unawaited(_controller.suggestWithAi(titleOnly: true)),
            onStop: _controller.stopAiTitle,
          ),
          suffixIconConstraints: const BoxConstraints(),
          // 标题属于文档画布，不使用普通表单的填充表面。
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
          hintText: titleGenerating
              ? context.l10n.aiGeneratingTitle
              : context.l10n.autoT0106,
          hintStyle: titleStyle?.copyWith(color: colorScheme.onSurfaceVariant),
          border: UnderlineInputBorder(
            borderSide: BorderSide(color: colorScheme.outlineVariant),
          ),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: colorScheme.outlineVariant),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: colorScheme.primary, width: 2),
          ),
        ),
        contextMenuBuilder: appTextContextMenuBuilder,
      ),
    );
  }

  /// 标题、模板与照片建议和正文共用 AppFlowy 的滚动，不再嵌套页面滚动容器。
  Widget _buildEditor(
    BuildContext context, {
    required double Function(double panelProgress) resolveBottomSpacer,
    required bool contentLocked,
    required DiaryTextAppearance appearance,
    required bool templatesEnabled,
    _ReadingFrame? reading,
  }) {
    // 宽窗口里标题与正文收成最宽 760 的一列居中：留白放在编辑器自己的左右
    // 内边距里（滚动视图仍铺满，滚动条留在窗口边缘），页头与正文同一组
    // 边距，段落把手跟着内边距落在列左侧（contentLeft）。手机上为 16。
    // 阅读式版式（编辑已有日记）改按预览页样式的边距与正文列宽，按编辑器
    // 实际拿到的宽度换算（与预览页的 atWidth 相同）。只随宽度重建：键盘升降
    // 时正文区逐帧变矮，不必逐帧重建页头与编辑器（见 WidthLayoutBuilder）。
    return WidthLayoutBuilder(
      builder: (BuildContext context, double width) {
        final resolved = reading?.resolved.atWidth(width);
        return _buildEditorColumn(
          context,
          gutter: resolved == null
              ? AppContentWidth.gutter(width, AppContentWidth.editor)
              : _readingGutter(resolved, width),
          resolveBottomSpacer: resolveBottomSpacer,
          contentLocked: contentLocked,
          appearance: appearance,
          templatesEnabled: templatesEnabled,
          reading: reading,
          readingResolved: resolved,
        );
      },
    );
  }

  Widget _buildEditorColumn(
    BuildContext context, {
    required double gutter,
    required double Function(double panelProgress) resolveBottomSpacer,
    required bool contentLocked,
    required DiaryTextAppearance appearance,
    required bool templatesEnabled,
    _ReadingFrame? reading,
    DiaryPreviewResolvedStyle? readingResolved,
  }) {
    // 阅读式版式：页头、页尾与正文颜色按预览页样式；信息栏在页头或页尾
    // （按样式里的位置），只建一份。
    final readingMeta = reading == null || readingResolved == null
        ? null
        : _buildReadingMeta(
            reading.snapshot,
            readingResolved,
            notebooks: reading.notebooks,
            commentCount: reading.comments?.comments.length ?? 0,
            canRevealComments: reading.comments?.actions != null,
          );
    final readingTrailing = reading == null || readingResolved == null
        ? null
        : _buildReadingTrailing(
            context,
            frame: reading,
            resolved: readingResolved,
            meta: readingMeta,
          );
    final header = reading != null && readingResolved != null
        ? _buildReadingHeader(
            context,
            snapshot: reading.snapshot,
            resolved: readingResolved,
            appearance: appearance,
            contentLocked: contentLocked,
            meta: readingMeta,
          )
        // 新建页的表单页头从浮岛那一行以下开始（正文仍可从岛下面滚过）。
        : Padding(
            padding: EdgeInsets.only(
              top:
                  MediaQuery.viewPaddingOf(context).top + FloatingTopBar.extent,
            ),
            child: _buildClassicHeader(
              context,
              gutter: gutter,
              contentLocked: contentLocked,
              appearance: appearance,
              templatesEnabled: templatesEnabled,
            ),
          );
    final aiPrompts = ref.watch(aiModuleAvailableProvider(AiModule.prompts));
    final readingComments = reading?.comments;
    final hasReadingComments =
        _isEditEntry && reading != null && readingComments != null;
    final quoteEnabled = hasReadingComments && !_sourceMode;
    // 源码模式下仅停用正文标注与选区入口，保留上一次锚定索引，避免未改动的有效引用
    // 在页尾留言卡片上被误标为「原文已变动」。
    if (!_sourceMode) {
      _readingQuoteAnnotations.updateComments(
        hasReadingComments
            ? readingComments.comments
            : const <DiaryCommentRow>[],
      );
    } else if (!hasReadingComments) {
      _readingQuoteAnnotations.updateComments(const <DiaryCommentRow>[]);
    }
    _contentController.quoteCommentSelectionHandler = quoteEnabled
        ? () => unawaited(
            writeDiaryQuoteCommentFromSelection(
              context,
              ref,
              diary: reading.snapshot.detail.diary,
              editorController: _contentController,
              quoteAnnotations: _readingQuoteAnnotations,
            ),
          )
        : null;
    final foldLongImages = ref.watch(
      diaryPreviewBehaviorProvider.select(
        (b) => b.longImageMode == DiaryPreviewLongImageMode.fold,
      ),
    );
    // 拉伸页尾列宽，避免只有“最后编辑于”这类短文本时被 Column 默认居中收缩。
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?readingTrailing,
        DiaryToolbarPanelReserve(extent: _toolbarPanelExtent),
        // 查找栏量好高度（展开 / 收起替换一行）时同样刷新这一层。
        ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            _editPanelExpandProgress,
            _contentController.find.barHeight,
          ]),
          builder: (context, _) => SizedBox(
            key: const ValueKey('diary-editor-page-reserve'),
            height: resolveBottomSpacer(_editPanelExpandProgress.value),
          ),
        ),
      ],
    );
    return IgnorePointer(
      ignoring: contentLocked,
      // 自定义正文颜色（阅读式版式、通过对比度检查时）经 DefaultTextStyle
      // 交给正文，与预览页相同；没有时合并一个空样式，不改变什么。始终包
      // 这一层：颜色有无切换时组件树结构不变，编辑器不会重建。
      // 正文里的嵌入导图：AI 入口按这篇日记的私密口径判断（见 MindMapAiScope）。
      child: DefaultTextStyle.merge(
        style: TextStyle(color: readingResolved?.bodyColor),
        // 「更多」等面板展开 / 收起时只重建这一层，把新的遮挡高度交给正文：
        // 光标与选区避让（DiaryEditorViewport）、选区菜单与把手的边缘滚动都
        // 按面板上沿计算（#221）。面板只在展开 / 收起时报告一次目标高度，
        // 不逐帧重建；查找栏同样只在量好新高度时报告一次。
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            _toolbarPanelExtent,
            _contentController.find.barHeight,
          ]),
          builder: (context, _) => _sourceMode
              ? _buildSourceEditor(
                  context,
                  gutter: gutter,
                  contentLocked: contentLocked,
                  appearance: appearance,
                  header: header,
                  footer: footer,
                  bodyColor: readingResolved?.bodyColor,
                )
              : MindMapAiScope(
                  allowed: _controller._aiAllowed,
                  child: DiaryEditor(
                    controller: _contentController,
                    appearance: appearance,
                    focusNode: _contentFocusNode,
                    onMediaCommand: (kind) =>
                        unawaited(_controller.importMedia(kind)),
                    onCameraCommand: AppPlatform.supportsCameraCapture
                        ? (kind) => unawaited(_controller.captureMedia(kind))
                        : null,
                    onRecordingCommand: _recordingAvailable
                        ? _toggleRecordingPanel
                        : null,
                    onAiCommand: _aiWritingAvailable
                        ? (command) =>
                              unawaited(_controller.handleAiSlash(command))
                        : null,
                    aiPrompts: aiPrompts,
                    placeholder: context.l10n.autoT0133,
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    header: header,
                    scrollHandle: _readingScroll,
                    initialScrollIndex: _initialScrollIndex,
                    autoScrollEdgeOffset: _editorBottomCover(),
                    foldLongImages: foldLongImages,
                    footer: footer,
                    quoteAnnotations: quoteEnabled
                        ? _readingQuoteAnnotations
                        : null,
                    onTapQuote: quoteEnabled
                        ? (List<String> ids) => unawaited(
                            handleTapDiaryBodyQuote(
                              context,
                              ref,
                              diary: reading.snapshot.detail.diary,
                              allComments: readingComments.comments,
                              hitCommentIds: ids,
                              commentsFocus: _readingCommentsFocus,
                              quoteAnnotations: _readingQuoteAnnotations,
                              scrollHandle: _readingScroll,
                            ),
                          )
                        : null,
                  ),
                ),
        ),
      ),
    );
  }

  /// 新建页的页头：表单式标题、模板建议条、这天的照片与写作灵感。
  Widget _buildClassicHeader(
    BuildContext context, {
    required double gutter,
    required bool contentLocked,
    required DiaryTextAppearance appearance,
    required bool templatesEnabled,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildTitleInput(
            context,
            contentLocked: contentLocked,
            appearance: appearance,
          ),
          // 正文为空时可以把这篇变成思维导图（开始写正文后自己收起）。
          if (_isCreateEntry &&
              !_sourceMode &&
              ref.watch(appFeaturesProvider.select((f) => f.mindMaps)))
            DiaryMindMapEntryChip(
              content: _contentController,
              onPressed: contentLocked ? (_) {} : _convertToMindMap,
            ),
          if (_isCreateEntry && templatesEnabled)
            DiaryTemplateStrip(
              controller: _templates,
              diaryDate: _templateDiaryDate,
              busy:
                  _saving ||
                  _recordingPanelOpen ||
                  _mediaImportController.isBusy,
              onApply: (template) =>
                  unawaited(_controller.applyTemplateFromStrip(template)),
              onOpenAll: () => unawaited(_controller.openTemplatePicker()),
            ),
          if (_isCreateEntry)
            DiaryDayPhotosStrip(
              controller: _dayPhotos,
              busy:
                  _saving ||
                  _recordingPanelOpen ||
                  _mediaImportController.isBusy,
              onInsert: () => unawaited(_controller.insertDayPhotos()),
              onSetCover: (photo) =>
                  unawaited(_controller.setDayPhotoCover(photo)),
              onClearCover: _controller.clearDayPhotoCover,
            ),
          // 写作灵感：新建空白日记、AI 可用且灵感模块与灵感条都开着时出现，
          // 开始写字后自己收起。
          if (_isCreateEntry &&
              ref.watch(aiModuleAvailableProvider(AiModule.prompts)) &&
              ref.watch(aiPreferencesProvider.select((p) => p.promptsStrip)))
            DiaryAiPromptsStrip(
              title: _titleController,
              content: _contentController,
              busy:
                  _saving || _bottomPanelOpen || _mediaImportController.isBusy,
              onGenerate: _generateAiPrompts,
              onGenerateWithCues: _generateAiPromptsWithCues,
              onDismissFollowup: (String memoryId) => unawaited(
                _database.updateAiMemory(
                  memoryId,
                  status: AiMemoryStatus.archived.wire,
                  logOp: AiMemoryLogOp.archive.wire,
                  actorKind: AiMemoryActorKind.user.wire,
                ),
              ),
              onPick: _insertAiPrompt,
            ),
        ],
      ),
    );
  }

  /// 顶栏“更多”菜单的动作；菜单项经 [ExpressiveMenuItem] 先关菜单再调用这里。
  void _onEditorMenuAction(_EditorMenuAction action) => switch (action) {
    _EditorMenuAction.chooseTemplate => unawaited(
      _controller.openTemplatePicker(),
    ),
    _EditorMenuAction.dayPhotos => unawaited(_controller.openDayPhotos()),
    _EditorMenuAction.saveAsTemplate => unawaited(_controller.saveAsTemplate()),
    _EditorMenuAction.editorSettings => unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const EditorSettingsPage(),
        ),
      ),
    ),
  };

  /// 首次拿到详情时回填编辑器、面板草稿与阅读式版式（只执行一次）；
  /// [reload] 为 true 时是回到前台发现别处改过这篇，换成库里的最新内容
  /// （见 `_checkForChangesElsewhere`）：不再按入口的光标位置聚焦。
  ///
  /// 在 State 的 build 里调用：改标题文字、恢复面板草稿都会通知监听者，但
  /// 那时 [_initialized] 仍为 false，自动保存与阅读式重建都不响应；需要
  /// 通知控制器的部分（这天的照片）推到这一帧之后。重新载入时调用方先把
  /// [_initialized] 置回 false，效果相同。
  void _initializeFromDetail(DiaryWithTags detail, {bool reload = false}) {
    _titleController.text = detail.diary.title;
    final document = editor.diaryEditorDocument(detail.diary.content);
    final caret = reload ? null : widget.initialCaret;
    final caretSelection = caret == null
        ? null
        : editor.DiaryEditorController.collapsedSelectionAt(document, caret);
    _controller.replaceContentController(
      editor.DiaryEditorController(
        document: document,
        selection:
            caretSelection ??
            editor.Selection.single(path: [0], startOffset: 0),
        linkSource: _linkSource,
      ),
    );
    // 预览页双击进来：光标已放在双击处，转场结束后聚焦弹出键盘，
    // 正文随键盘升起揭示光标（DiaryEditorViewport）。
    if (caretSelection != null) {
      _routeEntranceWaiter.schedule(this, _contentFocusNode.requestFocus);
    }
    // 从搜索结果进来：带着搜索词打开查找（这一帧之后，正文会话已换好）。
    final initialFind = reload ? null : widget.initialFind;
    if (initialFind != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openInitialFind(initialFind),
      );
    }
    try {
      _metadataJson = prettyMetadataJson(detail.diary.metadata);
    } catch (_) {
      _metadataJson = detail.diary.metadata;
    }
    // 面板字段从 metadata 读回；封面与标签以日记表的列为准。
    _meta.restore(
      PublishMetadataComposer.parse(detail.diary.metadata).copyWith(
        cover: normalizeOptionalText(detail.diary.cover),
        tagIds: Set<int>.unmodifiable(detail.tags.map((Tag tag) => tag.id)),
      ),
    );
    _draftPublishAt = detail.diary.createdAt;
    _panelMetadataDirty = false;
    _controller.initializeEditAutoSave();
    _initialized = true;
    _sourceScrollSyncGeneration += 1;
    _initialScrollIndex =
        _readingScrollMemory?.initialScrollIndexFor(
          _contentController,
          reload: reload,
        ) ??
        0;
    _readingScrollMemory?.onDocumentReady(reload: reload);
    unawaited(_loadEditNotebooks(detail.diary.diaryId));
    // “这天的照片”跟随日记的发表日期；configure 会通知监听者，不能在
    // build 中直接调用，放到这一帧之后。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncDayPhotos();
    });
    _initReading(detail);
  }

  @override
  Widget build(BuildContext context) {
    // 整页只关心键盘在不在，不读逐帧变化的键盘高度：否则键盘升降动画的每
    // 一帧都会整页重建（连同正文每个段落块），拉起、收起明显卡顿。正文随
    // 键盘让位由 Scaffold 缩小 body 完成，光标揭示见 DiaryEditorViewport。
    final keyboardVisible = KeyboardVisibility.of(context);
    // 信息面板只在点信息栏后挂着（见 _EditDiaryReadingActions._openMetaPanel）。
    final showEditMetaPanel = _isEditEntry && _metaPanelOpen;
    // 日记模板功能关闭时隐藏入口，数据保留：没有建议条，顶栏菜单里没有
    // “选择模板”与“另存为模板”（自动套用见 applyInitialTemplate）。
    final templatesEnabled = ref.watch(
      appFeaturesProvider.select((features) => features.templates),
    );
    // AI 入口随 AI 助手的可用性与模块开关显隐（工具栏、`/` 菜单、选区菜单、
    // ⋮ 菜单与标题旁按钮）。
    final aiWriting = ref.watch(aiModuleAvailableProvider(AiModule.writing));
    final aiSuggest = ref.watch(aiModuleAvailableProvider(AiModule.suggest));
    _contentController.aiSelectionHandler = aiWriting
        ? () => unawaited(_controller.toggleAiPanel())
        : null;
    final aiVision = ref.watch(aiModuleAvailableProvider(AiModule.vision));
    _contentController.aiImageDescriber = aiVision
        ? _controller.describeImageWithAi
        : null;
    _contentController.onAiDescribeImage = aiVision
        ? _controller.describeAndInsertImageWithAi
        : null;
    _contentController.stopAiImageDescriber = aiVision
        ? _controller.stopDescribeImageWithAi
        : null;
    _contentController.defaultMediaThumbnail = ref.watch(
      diaryEditPrefsProvider.select((prefs) => prefs.defaultMediaThumbnail),
    );
    // 新建页“返回时直接发表”（#196）：打开时 PopScope 拦下返回，交给
    // attemptExit → leaveCreateEntryPublishing 写库后退场。
    final publishOnLeave =
        _isCreateEntry &&
        ref.watch(diaryCreatePrefsProvider.select((p) => p.publishOnLeave));
    final settingsAsync = ref.watch(settingsServiceProvider);
    // 先绑定设置再判断显示条件：首次绑定在本次构建里同步读入“始终显示工具栏”。
    settingsAsync.whenData(_bindToolbarSettingsService);
    settingsAsync.whenData(_bindDayPhotoSettings);
    // 默认随软键盘出现：编辑标题或正文且键盘弹起时显示。焦点在工具栏内（颜色
    // 代码输入框）时不看键盘高度：焦点从正文交给输入框时，输入法可能先收起
    // 再弹出，键盘高度会短暂归零；此时卸载工具栏会连同面板与输入框一起丢掉。
    // 打开“始终显示工具栏”后不看键盘与焦点（接实体键盘时软键盘不弹出），
    // 只在信息面板挂着时让位；桌面上一直如此（见 [_toolbarAlwaysShown]）。
    // 段落选择模式里卡片换成段落操作栏：键盘已收起也显示，工具都被隐藏时
    // 同样显示（操作栏不看工具顺序）。
    final blockMode = _contentController.blockSelection.isActive;
    final rawShowFloatingToolbar =
        _hasFloatingToolbar &&
        !_sourceMode &&
        !_metaPanelOpen &&
        (blockMode ||
            _toolbarAlwaysShown ||
            ((keyboardVisible || _toolbarFocusNode.hasFocus) &&
                _isEditingNoteText));
    final enabledToolbarOrder = filterEnabledDiaryToolbarOrder(
      _toolbarOrder,
      _effectiveToolbarHiddenItems,
    );
    final showFloatingToolbar =
        (enabledToolbarOrder.isNotEmpty || blockMode) &&
        (rawShowFloatingToolbar ||
            (_hasFloatingToolbar && _bottomPanelOpen && !_metaPanelOpen));
    // 查找开着时悬浮卡片里放查找栏（键盘收着也显示，见 edit_diary_find_flow）；
    // 关上后工具栏会显示时直接在卡片里淡化回工具栏，否则卡片降下淡出、
    // 播完才拿掉。
    final findOpen = _findOpen;
    if (_findExitPending && (showFloatingToolbar || findOpen)) {
      _findExitPending = false;
    }
    final findCardShown = findOpen || _findExitPending;
    final showFloatingSlot = showFloatingToolbar || findCardShown;
    _floatingToolbarShown = showFloatingSlot;
    // 外层与 AI 面板都含工具栏外壳；录音面板自绘 Flutter 材质，不能因
    // 原生玻璃开关跳过它自己在经典模式下的淡入。
    final toolbarGlass =
        showFloatingSlot && DiaryFloatingToolbarSurface.usesGlass(context, ref);
    final recordingGlass = AppGlass.of(
      context,
    ).isGlass(AppGlassComponent.toolbar);
    // 面板进度由 ValueNotifier 驱动，占位随之局部刷新，不触发整页重建。
    double resolveEditorBottomSpacer(double panelProgress) =>
        _editorBottomSpacer(
          panelProgress,
          showFloatingToolbar: showFloatingToolbar,
        );

    final queried = widget.diaryId == null
        ? const AsyncData<DiaryWithTags?>(null)
        : ref.watch(diaryDetailProvider(widget.diaryId!));
    // 入口已持有同一篇时，查询返回前直接用它：路由滑入时就是完整页面，头图
    // 共享元素有落点。
    final initialDetail = widget.initialDetail;
    final detailAsync =
        initialDetail != null && !queried.hasValue && !queried.hasError
        ? AsyncData<DiaryWithTags?>(initialDetail)
        : queried;
    // 首次拿到详情时回填编辑器与草稿上下文（后续重建不重复执行）。放在本
    // State 的 build 里：阅读式版式这一帧就要用到回填的内容。
    final loadedDetail = detailAsync.value;
    if (!_initialized && loadedDetail != null) {
      _initializeFromDetail(loadedDetail);
    }
    // 正文是导图日记时换成导图工作区（会话随正文控制器重建，见
    // edit_diary_mind_map_flow）。
    _syncMindMapSession();
    // 编辑已有日记：与预览页同一版式（页头、页尾、主题与边距）。
    final reading = _readingFrame(context);

    // 编辑页统一处理三态：加载中 / 加载失败 / 数据可用。三态都画编辑区域的
    // 背景（AppPageBackground 在 Scaffold 外面、按路由尺寸铺满，键盘弹出时
    // 不缩放不移动）；页面底色经 Builder 从背景组件之下读：有背景时透明。
    // 没有背景时 pageColor 就是 surface，与接入前一致。
    // 在本 State 的 build 里订阅：下面 Builder 的 build 不在本元素的依赖
    // 记录窗口内，在那里 watch 会在每次重建时退订再重订。
    final appearance = ref.watch(diaryTextAppearanceProvider);
    final headingTocSetting = ref.watch(
      diaryPreviewBehaviorProvider.select((b) => b.headingToc),
    );
    _rememberScrollPosition = ref.watch(
      diaryPreviewBehaviorProvider.select((b) => b.rememberScrollPosition),
    );
    final readingTocEnabled =
        reading != null &&
        headingTocSetting &&
        !_sourceMode &&
        !keyboardVisible &&
        !_metaPanelOpen &&
        _mindMapSession == null &&
        !_contentController.blockSelection.isActive;
    final findOverviewEnabled =
        !_sourceMode &&
        !_metaPanelOpen &&
        _mindMapSession == null &&
        !_contentController.blockSelection.isActive;
    // 阅读进度线与“回到顶部”（#539）只认富文本正文的虚拟列表：源码模式
    // 与导图工作区另有滚动。回到顶部在编辑中（键盘升起）、查找、各面板与
    // 段落选择时让位，同预览页查找栏打开时不显示。
    final readingScrollChrome =
        reading != null && !_sourceMode && _mindMapSession == null;
    final readingBackToTop =
        readingScrollChrome &&
        !keyboardVisible &&
        !_findOpen &&
        !_metaPanelOpen &&
        !_bottomPanelOpen &&
        !_recordingPanelOpen &&
        !_aiPanelOpen &&
        !_contentController.blockSelection.isActive;
    return AppPageBackground(
      // 阅读式版式与预览页同一背景区域：页面与预览页看起来一样。
      area: _isEditEntry ? AppBackgroundArea.preview : AppBackgroundArea.editor,
      child: Builder(
        builder: (BuildContext context) {
          final pageColor = AppPageBackdrop.pageColorOf(context);
          return detailAsync.when(
            loading: () => Scaffold(
              backgroundColor: pageColor,
              body: const DelayedLoadingIndicator(),
            ),
            error: (Object error, StackTrace stackTrace) => Scaffold(
              backgroundColor: pageColor,
              body: _messageIslands(
                context,
                Center(child: Text(context.l10n.autoT0121(error.toString()))),
              ),
            ),
            data: (DiaryWithTags? detail) {
              // 工具栏顺序和启用状态已在外层解析，避免详情流重建时重复解析设置。

              if (widget.diaryId != null && detail == null) {
                return Scaffold(
                  backgroundColor: pageColor,
                  body: _messageIslands(
                    context,
                    Center(child: Text(context.l10n.autoT0124)),
                  ),
                );
              }

              final showDayPhotosMenu =
                  _dayPhotos.library.isSupported && _dayPhotosDay != null;
              // 阅读式版式在整页主题（配色基调、纸张深浅）之下构建：下面的
              // 组件都按换过的主题取色。始终包 Theme，主题切换时结构不变。
              // 外包 SnackBarClearanceHost：让浮动提示条避开底部悬浮工具栏、
              // 查找栏、录音 / AI 面板与信息面板，不遮挡操作。
              Widget buildScaffold(
                BuildContext context,
              ) => SnackBarClearanceHost(
                child: Scaffold(
                  backgroundColor: reading == null
                      ? pageColor
                      : diaryPreviewScaffoldColor(context, reading.resolved),
                  // 没有整条顶栏：浮岛叠在正文上（见 _wrapEditorIslands）。
                  // 底部键盘弹起时（或打开了“始终显示工具栏”时）显示悬浮工具栏，并对
                  // 正文底部做避让。
                  body: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      // 软键盘“选择”模式的方向键在 Flutter 3.47 上只会移动光标，这里
                      // 为标题与正文补回扩选（见 [SoftKeyboardSelectionKeys]）。
                      // 桌面上可以把文件拖进正文（手机上 DiaryEditorDropTarget 原样
                      // 返回子树）；面板展开、录音或保存中不接收。
                      _wrapEditorIslands(
                        context,
                        reading,
                        templatesEnabled: templatesEnabled,
                        showDayPhotosMenu: showDayPhotosMenu,
                        aiSuggest: aiSuggest,
                        readingTocEnabled: readingTocEnabled,
                        findOverviewEnabled: findOverviewEnabled,
                        readingScrollChrome: readingScrollChrome,
                        readingBackToTop: readingBackToTop,
                        DiaryEditorDropTarget(
                          enabled:
                              !_saving &&
                              !_isEditPanelExpanded &&
                              !_bottomPanelOpen &&
                              !_sourceImportLocked &&
                              !_mediaImportController.isBusy,
                          onDropFiles: (paths) =>
                              unawaited(_controller.insertDroppedFiles(paths)),
                          child: SoftKeyboardSelectionKeys(
                            child: _buildEditor(
                              context,
                              resolveBottomSpacer: resolveEditorBottomSpacer,
                              contentLocked:
                                  _isEditPanelExpanded || _bottomPanelOpen,
                              appearance: appearance,
                              templatesEnabled: templatesEnabled,
                              reading: reading,
                            ),
                          ),
                        ),
                      ),
                      if (showEditMetaPanel)
                        // 铺满 body、贴底对齐：面板据此拿到可用高度，矮屏时展开高度收缩。
                        // 两个浮层都带 key：面板插在已有的工具栏之前时，按位置匹配会
                        // 把工具栏的 Element 交给面板，工具栏重建、丢掉「更多」与颜色
                        // 面板的状态并重播入场动画。面板自己从底边升起（收起即离场），
                        // 不再套入场动画。
                        Positioned.fill(
                          key: const ValueKey<String>('edit-meta-panel'),
                          child: _metaPanelColumn(
                            (bool wide) => _buildMetaPanel(fillWidth: wide),
                          ),
                        ),
                      if (showFloatingSlot)
                        Positioned(
                          key: const ValueKey<String>('edit-floating-toolbar'),
                          left: kDiaryFloatingToolbarInset,
                          right: kDiaryFloatingToolbarInset,
                          // Scaffold 已根据键盘缩小 body，高度不需要再叠加键盘高度。
                          bottom: 0,
                          // 面板上限按可用高度在布局时写入，工具栏本身不随键盘
                          // 升降逐帧重建（见 DiaryToolbarPanelLimit）。面板最多
                          // 铺满工具栏上方的整块正文区，极矮的窗口里改为面板内
                          // 滚动而不溢出。
                          child: DiaryToolbarPanelLimit(
                            limit: _toolbarMaxPanelExtent,
                            extentOf: (context, constraints) =>
                                constraints.maxHeight -
                                math.max(
                                  MediaQuery.paddingOf(context).bottom,
                                  8.0,
                                ) -
                                diaryToolbarBarHeight(_toolbarSize.scale),
                            // 宽窗口里与正文列同宽居中（最宽 760）；手机上铺满。
                            child: CenteredContent(
                              maxWidth: AppContentWidth.editor,
                              // 出现时升起淡入；只剩收起中的查找栏时反向
                              // 离场，播完拿掉（见 edit_diary_find_flow）。
                              child: DiaryFloatingPresence(
                                glass: toolbarGlass,
                                visible: showFloatingToolbar || findOpen,
                                onHidden: _onFindCardHidden,
                                child: SafeArea(
                                  top: false,
                                  minimum: const EdgeInsets.only(bottom: 8),
                                  // 录音面板插入/移除时整列高度平滑变化，工具栏随之
                                  // 上移，不再瞬间跳到 300dp 之上；经
                                  // SnackBarClearanceArea 上报顶边，提示条停在
                                  // 工具栏 / 查找栏 / 面板之上。
                                  child: SnackBarClearanceArea(
                                    enabled: showFloatingToolbar || findOpen,
                                    child: AnimatedSize(
                                      duration:
                                          ExpressiveMotion.durationNonZero(
                                            context,
                                            ExpressiveMotion.medium,
                                          ),
                                      curve: ExpressiveMotion.effects,
                                      alignment: Alignment.bottomCenter,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          DiaryFloatingToolbarSurface(
                                            allowNativeRow:
                                                showFloatingToolbar &&
                                                !findCardShown &&
                                                !blockMode,
                                            // 工具栏与查找栏在同一张卡片里交叉
                                            // 淡化，卡片高度随外层补间。
                                            child: DiaryFloatingContentSwap(
                                              showSecond: findCardShown,
                                              first: showFloatingToolbar
                                                  ? Focus(
                                                      focusNode:
                                                          _toolbarFocusNode,
                                                      // 焦点在正文与颜色代码输入
                                                      // 框之间交接时，按新的焦点
                                                      // 重新判断工具栏是否显示。
                                                      onFocusChange: (_) =>
                                                          setState(() {}),
                                                      child:
                                                          _buildFloatingToolbar(
                                                            enabledToolbarOrder,
                                                          ),
                                                    )
                                                  : null,
                                              second: _buildFindBar(),
                                            ),
                                          ),
                                          if (_recordingPanelOpen) ...[
                                            const SizedBox(height: 8),
                                            ExpressiveEntrance(
                                              glass: recordingGlass,
                                              child: _buildRecordingPanel(),
                                            ),
                                          ],
                                          if (_aiSession
                                              case final session?) ...[
                                            const SizedBox(height: 8),
                                            ExpressiveEntrance(
                                              glass: toolbarGlass,
                                              child: _buildAiPanel(session),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      _EditDiaryAiActivityBar(
                        activities: _aiActivities,
                        diaryId: reading?.snapshot.detail.diary.diaryId,
                        topOffset:
                            MediaQuery.viewPaddingOf(context).top +
                            FloatingTopBar.extent +
                            4,
                        onRevealReplies: () => unawaited(
                          _sourceMode
                              ? _revealSourceBottom()
                              : _readingScroll.revealFooter(),
                        ),
                      ),
                      DiaryMediaImportOverlay(
                        copying: _mediaImportController.isCopying,
                      ),
                      // 阅读式版式里分享与导出时的加载遮罩（与预览页相同）。
                      if (reading != null)
                        Positioned.fill(
                          key: const ValueKey<String>('edit-reading-loading'),
                          child: ListenableBuilder(
                            listenable: _readingExport,
                            builder: (BuildContext context, Widget? _) =>
                                ActionLoadingOverlay(
                                  visible: _readingExport.showLoading,
                                  label: _readingExport.loadingLabel,
                                ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
              final scaffold = _mindMapSession != null
                  ? _buildMindMapScaffold(context, reading: reading)
                  : reading == null
                  ? buildScaffold(context)
                  : Theme(
                      data: reading.resolved.theme,
                      child: Builder(builder: buildScaffold),
                    );
              final isActive = DiaryEditActiveScope.isActiveOf(context);
              // 根节点必须恒为 PopScope：若按 `_recordingPanelOpen` 在 Scaffold 与
              // PopScope(Scaffold) 之间切换，根 widget 类型变化会销毁整棵子树，
              // 连带 原生块编辑器、播放器与输入法连接一起重建。只用 canPop 表达差异。
              return PopScope(
                // 编辑模式返回时先补存最后一次输入，面板和录音仍优先收起；
                // 新建模式设为“返回时直接发表”时同样先拦下（见上）。
                // 换篇滑出中的离场页（!isActive）不再拦截也不处理系统返回，
                // 保证只由当前编辑页决定是否弹确认框或出栈（#539）。
                canPop:
                    !isActive ||
                    (!_isEditEntry &&
                        !_bottomPanelOpen &&
                        !publishOnLeave &&
                        !_contentController.blockSelection.isActive &&
                        !_findOpen),
                onPopInvokedWithResult: (didPop, result) {
                  if (!isActive) return;
                  if (!didPop) {
                    unawaited(_controller.attemptExit());
                    return;
                  }
                  // 新建模式直接返回：补存防抖窗口里的输入，草稿静默留在草稿箱。
                  if (_isCreateEntry) unawaited(_controller.flushCreateDraft());
                },
                // 桌面上 Esc 与顶栏返回按钮相同（补存、先收起面板与录音）；
                // 手动保存时 Ctrl / ⌘ + S 与顶栏“保存”相同。页面快捷键包在
                // DesktopPageKeys 外面：它自带一个 autofocus 的 Focus，正文
                // 与输入框都没有焦点时按键从那里起冒泡，包在里面就收不到。
                child: AppPlatform.isDesktop
                    ? CallbackShortcuts(
                        bindings: <ShortcutActivator, VoidCallback>{
                          if (_controller.manualEditSave)
                            primaryShortcut(LogicalKeyboardKey.keyS): () =>
                                unawaited(_controller.saveEditManually()),
                          // Ctrl / ⌘ + F 查找、Ctrl + H 替换（导图日记没有）。
                          if (_mindMapSession == null) ..._findShortcuts,
                          // Ctrl / ⌘ + / 切换 Markdown 源码与富文本视图（#427）。
                          if (_mindMapSession == null)
                            primaryShortcut(LogicalKeyboardKey.slash):
                                _toggleSourceMode,
                          // 阅读式编辑页的标题目录快捷键（#406 §5）：Alt+↑/↓ 跳节，
                          // Ctrl/⌘+Shift+O 切换/聚焦目录；与覆盖层共用 readingTocEnabled 门控。
                          if (readingTocEnabled) ...<
                            ShortcutActivator,
                            VoidCallback
                          >{
                            DiaryTocShortcuts.toggleActivator():
                                _readingToc.toggleOverlay,
                            DiaryTocShortcuts.prevHeadingActivator: () =>
                                unawaited(
                                  _readingToc.jumpStep(
                                    -1,
                                    isDesktop: true,
                                    reduced: ExpressiveMotion.reduceMotion(
                                      context,
                                    ),
                                  ),
                                ),
                            DiaryTocShortcuts.nextHeadingActivator: () =>
                                unawaited(
                                  _readingToc.jumpStep(
                                    1,
                                    isDesktop: true,
                                    reduced: ExpressiveMotion.reduceMotion(
                                      context,
                                    ),
                                  ),
                                ),
                          },
                        },
                        child: DesktopPageKeys(
                          onEscape: () => unawaited(_controller.attemptExit()),
                          child: scaffold,
                        ),
                      )
                    : DesktopPageKeys(
                        onEscape: () => unawaited(_controller.attemptExit()),
                        child: scaffold,
                      ),
              );
            },
          );
        },
      ),
    );
  }

  /// 绑定设置服务中的工具栏可见性配置。
  ///
  /// 设置页保存后只会更新 [SettingsService] 内部 ValueNotifier，
  /// 编辑页需要监听这些 notifier，才能在返回编辑器时立刻刷新悬浮工具栏。
  void _bindToolbarSettingsService(SettingsService settingsService) {
    if (identical(_boundToolbarSettingsService, settingsService)) {
      _applyToolbarSettings(settingsService, notify: false);
      return;
    }
    _unbindToolbarSettingsService();
    _boundToolbarSettingsService = settingsService;
    _toolbarSettingsListener = () {
      _applyToolbarSettings(settingsService, notify: true);
    };
    settingsService.diaryToolbarOrderRawNotifier.addListener(
      _toolbarSettingsListener!,
    );
    settingsService.diaryToolbarHiddenItemsRawNotifier.addListener(
      _toolbarSettingsListener!,
    );
    settingsService.diaryToolbarCurrentTimeFormatRawNotifier.addListener(
      _toolbarSettingsListener!,
    );
    settingsService.diaryToolbarAlwaysVisibleNotifier.addListener(
      _toolbarSettingsListener!,
    );
    settingsService.diaryToolbarSizeRawNotifier.addListener(
      _toolbarSettingsListener!,
    );
    _applyToolbarSettings(settingsService, notify: false);
  }

  void _unbindToolbarSettingsService() {
    final settingsService = _boundToolbarSettingsService;
    final listener = _toolbarSettingsListener;
    if (settingsService != null && listener != null) {
      settingsService.diaryToolbarOrderRawNotifier.removeListener(listener);
      settingsService.diaryToolbarHiddenItemsRawNotifier.removeListener(
        listener,
      );
      settingsService.diaryToolbarCurrentTimeFormatRawNotifier.removeListener(
        listener,
      );
      settingsService.diaryToolbarAlwaysVisibleNotifier.removeListener(
        listener,
      );
      settingsService.diaryToolbarSizeRawNotifier.removeListener(listener);
    }
    _boundToolbarSettingsService = null;
    _toolbarSettingsListener = null;
  }

  void _applyToolbarSettings(
    SettingsService settingsService, {
    required bool notify,
  }) {
    final nextOrder = decodeDiaryToolbarOrder(
      settingsService.diaryToolbarOrderRaw,
    );
    final nextHiddenItems = decodeDiaryToolbarHiddenItems(
      settingsService.diaryToolbarHiddenItemsRaw,
    );
    final nextCurrentTimeFormat =
        settingsService.diaryToolbarCurrentTimeFormatRaw;
    final nextAlwaysVisible = settingsService.isDiaryToolbarAlwaysVisible;
    final nextSize = DiaryToolbarSize.decode(
      settingsService.diaryToolbarSizeRaw,
    );
    if (nextAlwaysVisible == _toolbarAlwaysVisible &&
        nextSize == _toolbarSize &&
        _hasSameToolbarSettings(
          nextOrder,
          nextHiddenItems,
          nextCurrentTimeFormat,
        )) {
      return;
    }
    void apply() {
      _toolbarOrder = nextOrder;
      _toolbarHiddenItems = nextHiddenItems;
      _toolbarCurrentTimeFormatPattern = nextCurrentTimeFormat;
      _toolbarAlwaysVisible = nextAlwaysVisible;
      _toolbarSize = nextSize;
    }

    if (notify && mounted) {
      setState(apply);
      return;
    }
    apply();
  }

  bool _hasSameToolbarSettings(
    List<DiaryToolbarItem> nextOrder,
    Set<DiaryToolbarItem> nextHiddenItems,
    String? nextCurrentTimeFormat,
  ) {
    if (_toolbarOrder.length != nextOrder.length ||
        _toolbarHiddenItems.length != nextHiddenItems.length ||
        _toolbarCurrentTimeFormatPattern != nextCurrentTimeFormat) {
      return false;
    }
    for (var index = 0; index < nextOrder.length; index += 1) {
      if (_toolbarOrder[index] != nextOrder[index]) {
        return false;
      }
    }
    for (final item in nextHiddenItems) {
      if (!_toolbarHiddenItems.contains(item)) {
        return false;
      }
    }
    return true;
  }

  /// 新建页（表单式）“更多”菜单的条目。
  List<Widget> _createMoreItems({
    required bool templatesEnabled,
    required bool showDayPhotosMenu,
    required bool aiSuggest,
  }) {
    return <Widget>[
      // 只在新建空白日记里出现（编辑已有日记、续写草稿时没有）。
      if (_templates.enabled && templatesEnabled)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.wandMagicSparkles),
          onPressed:
              _saving || _recordingPanelOpen || _mediaImportController.isBusy
              ? null
              : () => _onEditorMenuAction(_EditorMenuAction.chooseTemplate),
          child: Text(context.l10n.diaryTemplateChoose),
        ),
      // 新建与编辑都有，与“自动显示当天照片”开关无关；未来日期
      // 与不支持读取相册的平台没有。
      if (showDayPhotosMenu)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.solidImages),
          onPressed:
              _saving || _recordingPanelOpen || _mediaImportController.isBusy
              ? null
              : () => _onEditorMenuAction(_EditorMenuAction.dayPhotos),
          child: Text(context.l10n.diaryDayPhotosMenu),
        ),
      if (ref.watch(aiModuleAvailableProvider(AiModule.prompts)))
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.lightbulb),
          onPressed: _saving || _bottomPanelOpen
              ? null
              : () => unawaited(_openAiPrompts()),
          child: Text(context.l10n.aiSlashPrompts),
        ),
      if (aiSuggest) ...<Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.heading),
          onPressed: _saving || _aiBusy || _bottomPanelOpen
              ? null
              : () => unawaited(_controller.suggestWithAi(titleOnly: true)),
          child: Text(context.l10n.aiSuggestTitle),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.wandMagicSparkles),
          onPressed: _saving || _aiBusy || _bottomPanelOpen
              ? null
              : () => unawaited(_controller.suggestWithAi(titleOnly: false)),
          child: Text(context.l10n.aiSuggestMeta),
        ),
      ],
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.magnifyingGlass),
        onPressed: _saving ? null : _openFind,
        child: Text(context.l10n.diaryFindReplace),
      ),
      if (templatesEnabled)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.layerGroup),
          onPressed: () =>
              _onEditorMenuAction(_EditorMenuAction.saveAsTemplate),
          child: Text(context.l10n.diaryTemplateSaveAs),
        ),
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.penNib),
        onPressed: () => _onEditorMenuAction(_EditorMenuAction.editorSettings),
        child: Text(context.l10n.settingsEditorTitle),
      ),
    ];
  }

  /// 出错、日记不见了时的整页：只有返回岛，提示从岛那一行以下开始。
  Widget _messageIslands(BuildContext context, Widget body) =>
      FloatingTopBarHost(
        insetChild: true,
        contentMaxWidth: AppContentWidth.editor,
        statusBarColor: AppPageBackdrop.solidBarColorOf(context),
        leading: const FloatingBackIsland(),
        child: body,
      );

  FloatingIslandButton _buildPublishButton({required bool busy}) =>
      FloatingIslandButton(
        id: 'publish',
        tooltip: context.l10n.autoT0136,
        onPressed: busy ? null : _controller.openPublishPage,
        icon: const FaIcon(FontAwesomeIcons.paperPlane, size: 16),
      );

  /// 把正文放到浮岛顶栏下面：阅读式版式见 [_wrapReadingIslands]；新建页
  /// （表单式）为返回岛 + [切换 · 发布 · 更多]（“更多”在最右侧），常驻、不随
  /// 滚动隐藏，没有标题胶囊（页头就是标题输入框）。
  Widget _wrapEditorIslands(
    BuildContext context,
    _ReadingFrame? reading,
    Widget editor, {
    required bool templatesEnabled,
    required bool showDayPhotosMenu,
    required bool aiSuggest,
    required bool readingTocEnabled,
    required bool findOverviewEnabled,
    required bool readingScrollChrome,
    required bool readingBackToTop,
  }) {
    if (reading != null) {
      return _wrapReadingIslands(
        context,
        frame: reading,
        tocEnabled: readingTocEnabled,
        findOverviewEnabled: findOverviewEnabled,
        scrollChrome: readingScrollChrome,
        backToTopAllowed: readingBackToTop,
        child: editor,
      );
    }
    final l10n = context.l10n;
    final busy =
        _saving || _recordingPanelOpen || _mediaImportController.isBusy;
    return FloatingTopBarHost(
      contentMaxWidth: AppContentWidth.editor,
      statusBarColor: AppPageBackdrop.solidBarColorOf(context),
      leading: FloatingBackIsland(onPressed: _controller.attemptExit),
      trailing: FloatingActionIsland.buttons(
        buttons: <FloatingIslandButton>[
          _buildSourceModeToggleButton(),
          if (widget.entryMode == EditDiaryEntryMode.create)
            _buildPublishButton(busy: busy),
          FloatingIslandButton.menu(
            id: 'editorMore',
            tooltip: l10n.diaryEditorMoreActions,
            icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 16),
            items: _createMoreItems(
              templatesEnabled: templatesEnabled,
              showDayPhotosMenu: showDayPhotosMenu,
              aiSuggest: aiSuggest,
            ),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          editor,
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Listenable.merge(<Listenable>[
                _toolbarPanelExtent,
                _contentController.find.barHeight,
              ]),
              builder: (BuildContext context, _) {
                final bottomCover = _editorBottomCover();
                return DiaryFindOverviewOverlay(
                  editorController: _contentController,
                  enabled: findOverviewEnabled,
                  contentMaxWidth: AppContentWidth.editor,
                  editing: true,
                  bottomAvoid: math.max(72.0, bottomCover + 24.0),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingToolbar(List<DiaryToolbarItem> toolbarOrder) {
    return DiaryFloatingToolbar(
      controller: _contentController,
      order: toolbarOrder,
      hiddenItems: _effectiveToolbarHiddenItems,
      currentTimeFormatPattern: _toolbarCurrentTimeFormatPattern,
      onRecordingPressed: _toggleRecordingPanel,
      recordingOpen: _recordingPanelOpen,
      onAiPressed: _aiWritingAvailable
          ? () => unawaited(_controller.toggleAiPanel())
          : null,
      aiOpen: _aiPanelOpen,
      mediaImportController: _mediaImportController,
      onMediaPressed: (kind) => unawaited(_controller.importMedia(kind)),
      onCameraPressed: AppPlatform.supportsCameraCapture
          ? (kind) => unawaited(_controller.captureMedia(kind))
          : null,
      onPanelExtentChanged: _handleToolbarPanelExtentChanged,
      maxPanelExtent: _toolbarMaxPanelExtent,
      savedColors: ref.watch(diarySavedColorsProvider),
      onEditSavedColors: ref.read(diarySavedColorsProvider.notifier).edit,
      size: _toolbarSize,
    );
  }

  /// 「更多」面板展开/收起：正文末尾留白（[DiaryToolbarPanelReserve]）与交给
  /// 正文的遮挡高度跟着变（见 [_buildEditorColumn]）；展开时光标或选中的文字
  /// 会被面板挡住的，由正文的 DiaryEditorViewport 在留白生效的同一帧之后滚到
  /// 面板上方。编辑标题时正文没有焦点，不滚动。
  void _handleToolbarPanelExtentChanged(double extent) {
    if (mounted) {
      _toolbarPanelExtent.value = extent;
    }
  }

  Widget _buildRecordingPanel() {
    return AnimatedBuilder(
      animation: _recordingController,
      builder: (BuildContext context, Widget? child) {
        return DiaryRecordingPanel(
          phase: _recordingController.phase,
          elapsed: _recordingController.elapsed,
          failure: _recordingController.failure,
          waveform: _recordingController.waveform,
          recordingName: _recordingController.name,
          onNameChanged: _recordingController.setName,
          onStart: () => unawaited(_controller.startRecording()),
          onPause: () => unawaited(_recordingController.pause()),
          onResume: () => unawaited(_recordingController.resume()),
          onFinish: () => unawaited(_controller.finishRecording()),
          onClose: _closeRecordingPanel,
        );
      },
    );
  }

  Widget _buildAiPanel(AiWritingSession session) {
    final l10n = context.l10n;
    final prefs = ref.watch(aiPreferencesProvider);
    return DiaryFloatingToolbarSurface(
      key: _aiPanelSurfaceKey,
      child: DiaryAiWritingPanel(
        session: session,
        actions: aiWritingActions(l10n, l10n, prefs),
        showReasoning: prefs.showReasoning,
        onAction: (action) => unawaited(_controller.runAiAction(action)),
        onInstruction: (text) => unawaited(_controller.runAiInstruction(text)),
        onApply: _controller.applyAiResult,
        onCopy: (text) => unawaited(copyAiResult(context, text)),
        onClose: _controller.closeAiPanel,
      ),
    );
  }

  /// 为这篇（新建时按所选日期）生成写作灵感。
  Future<List<String>?> _generateAiPrompts(HttpCancelToken token) async {
    if (!await _controller.aiAllowedForPrompts() || !mounted) return null;
    final isPrivate = await _controller.isCurrentDiaryPrivate();
    if (!mounted) return null;
    return requestAiPrompts(
      context,
      ref,
      date: _isCreateEntry
          ? _templateDiaryDate
          : _draftPublishAt ?? DateTime.now(),
      weather: _meta.value.weather,
      isPrivate: isPrivate,
      cancelToken: token,
    );
  }

  Future<AiPromptsResult?> _generateAiPromptsWithCues(
    HttpCancelToken token,
  ) async {
    if (!await _controller.aiAllowedForPrompts() || !mounted) return null;
    final isPrivate = await _controller.isCurrentDiaryPrivate();
    if (!mounted) return null;
    return requestAiPromptsWithCues(
      context,
      ref,
      date: _isCreateEntry
          ? _templateDiaryDate
          : _draftPublishAt ?? DateTime.now(),
      weather: _meta.value.weather,
      isPrivate: isPrivate,
      cancelToken: token,
    );
  }

  /// 把选中的问题按设置的样式插进正文（一步撤销）。
  void _insertAiPrompt(String question) {
    if (_sourceMode) _commitSourceToEditor();
    insertDiaryAiPrompt(
      _contentController,
      question,
      ref.read(aiPreferencesProvider).promptStyle,
    );
    if (_sourceMode) {
      _refreshSourceFromEditor();
      _sourceFocusNode.requestFocus();
    } else {
      _contentFocusNode.requestFocus();
    }
  }

  /// 写作灵感面板（`/` 菜单与 ⋮ 菜单）：挑一个问题插在光标处。
  Future<void> _openAiPrompts() async {
    if (!await _controller.aiAllowedForPrompts() || !mounted) return;
    final question = await showDiaryAiPromptsSheet(
      context,
      generate: _generateAiPrompts,
    );
    if (question == null || !mounted) return;
    _insertAiPrompt(question);
  }

  /// 入场后立即开始的拍照或录音（[EditDiaryPage.createInitialAction]）。不能拍摄 /
  /// 录音的平台照常聚焦正文。
  Future<void> _runInitialAction(
    DiaryCreateInitialAction action,
    Future<void>? prepared,
  ) async {
    await prepared;
    if (!mounted) return;
    switch (action) {
      case DiaryCreateInitialAction.camera
          when AppPlatform.supportsCameraCapture:
        await _controller.captureMedia(DiaryMediaKind.image);
      case DiaryCreateInitialAction.voice when _recordingAvailable:
        if (!_recordingPanelOpen) _toggleRecordingPanel();
        await _controller.startRecording();
      case DiaryCreateInitialAction.mindMap
          when ref.read(appFeaturesProvider).mindMaps:
        _convertToMindMap(null);
      case _:
        _contentFocusNode.requestFocus();
    }
  }

  void _toggleRecordingPanel() {
    if (_mediaImportController.isBusy) return;
    // 录音面板与 AI 写作面板在同一位置，打开一个先收起另一个。
    if (_aiPanelOpen) _controller.closeAiPanel();
    if (_recordingPanelOpen) {
      _closeRecordingPanel();
      return;
    }

    setState(() {
      _recordingPanelOpen = true;
      _recordingPanelGeneration++;
      _recordingSelection = _contentController.selection;
    });
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _closeRecordingPanel() {
    if (!_recordingPanelOpen) {
      return;
    }
    unawaited(_recordingController.cancel());
    setState(() {
      _recordingPanelOpen = false;
      _recordingPanelGeneration++;
      _recordingSelection = null;
    });
  }
}

/// 编辑页顶部的 AI 活动胶囊：合并页面级活动（生成标题、描述图片）与阅读式
/// 编辑页正在进行的 AI 回应任务，仅重建胶囊自身，不牵连正文。
class _EditDiaryAiActivityBar extends ConsumerWidget {
  const _EditDiaryAiActivityBar({
    required this.activities,
    required this.diaryId,
    required this.topOffset,
    required this.onRevealReplies,
  });

  final ValueNotifier<List<AiActivityItem>> activities;
  final String? diaryId;
  final double topOffset;
  final VoidCallback onRevealReplies;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = diaryId;
    final replyJob = id == null
        ? null
        : ref.watch(aiReplyJobsProvider.select((jobs) => jobs[id]));
    return Positioned(
      top: topOffset,
      left: 16,
      right: 16,
      child: ListenableBuilder(
        listenable: replyJob == null
            ? activities
            : Listenable.merge(<Listenable>[activities, replyJob.run]),
        builder: (BuildContext context, _) {
          final items = <AiActivityItem>[
            ...activities.value,
            if (id != null && replyJob != null && replyJob.run.running)
              AiActivityItem(
                id: 'reply:$id',
                label: context.l10n.aiReplyWriting,
                startedAt: replyJob.startedAt,
                onStop: () => ref.read(aiReplyJobsProvider.notifier).stop(id),
                onTap: onRevealReplies,
              ),
          ];
          return AiActivityPill(items: items);
        },
      ),
    );
  }
}

/// 标题旁的“AI 生成标题”：标题为空、正文有字时才出现（跟随输入实时
/// 显隐）；生成标题进行中时无论标题是否为空都显示加载状态，点按可停止。
class _AiTitleButton extends StatelessWidget {
  const _AiTitleButton({
    required this.visible,
    required this.busy,
    required this.generating,
    required this.title,
    required this.content,
    required this.onPressed,
    required this.onStop,
    this.sourceContent,
    this.hasBodyContent,
  });

  final bool visible;
  final bool busy;
  final bool generating;
  final TextEditingController title;
  final editor.DiaryEditorController content;
  final Listenable? sourceContent;
  final bool Function()? hasBodyContent;
  final VoidCallback onPressed;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    if (!visible && !generating) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        title,
        content,
        ?sourceContent,
      ]),
      builder: (BuildContext context, Widget? child) {
        final l10n = context.l10n;
        if (generating) {
          return IconButton(
            tooltip: l10n.aiPanelStop,
            visualDensity: VisualDensity.compact,
            onPressed: onStop,
            icon: ExpressiveLoadingIndicator(
              size: 16,
              semanticLabel: l10n.aiGeneratingTitle,
            ),
          );
        }
        final hasBody = hasBodyContent?.call() ?? content.hasContent;
        if (!visible || title.text.trim().isNotEmpty || !hasBody) {
          return const SizedBox.shrink();
        }
        return IconButton(
          tooltip: l10n.aiSuggestTitle,
          visualDensity: VisualDensity.compact,
          onPressed: busy ? null : onPressed,
          icon: FaIcon(
            FontAwesomeIcons.wandMagicSparkles,
            size: 16,
            color: Theme.of(context).colorScheme.primary,
          ),
        );
      },
    );
  }
}

enum EditDiaryEntryMode { create, edit }

/// 顶栏菜单：选择模板（只在新建空白日记）、这天的照片（日记那天不晚于今天
/// 且平台能读相册时）、存为模板、编辑器设置。
enum _EditorMenuAction {
  chooseTemplate,
  dayPhotos,
  saveAsTemplate,
  editorSettings,
}
