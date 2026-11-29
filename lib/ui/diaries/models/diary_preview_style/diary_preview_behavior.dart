import 'package:flutter/foundation.dart';

import '../style_library/style_json.dart';
import 'diary_preview_style_enums.dart';

/// 预览页的阅读行为：不属于外观，不随内置预设、样式码与“我的样式”改变
/// （套用一个预设不该顺手关掉翻页之类的习惯）。与外观一起存在单键
/// `diaryPreviewStyleRaw` 的 `behavior` 里，逐字段容错、稀疏编码。
@immutable
class DiaryPreviewBehavior {
  const DiaryPreviewBehavior({
    this.swipeBetweenDiaries = true,
    this.swipeSensitivity = DiaryPreviewSwipeSensitivity.standard,
    this.hapticOnPage = false,
    this.todoToggle = true,
    this.textSelection = true,
    this.longImageMode = DiaryPreviewLongImageMode.fold,
    this.openInEditor = false,
    this.doubleTapToEdit = true,
    this.headingToc = true,
    this.rememberScrollPosition = true,
  });

  static const DiaryPreviewBehavior defaults = DiaryPreviewBehavior();

  factory DiaryPreviewBehavior.fromJson(Object? raw) {
    final json = StyleJson.map(raw);
    if (json == null) {
      return defaults;
    }
    return DiaryPreviewBehavior(
      swipeBetweenDiaries: StyleJson.boolean(
        json['swipeBetweenDiaries'],
        defaults.swipeBetweenDiaries,
      ),
      swipeSensitivity: StyleJson.enumByName(
        DiaryPreviewSwipeSensitivity.values,
        json['swipeSensitivity'],
        defaults.swipeSensitivity,
      ),
      hapticOnPage: StyleJson.boolean(
        json['hapticOnPage'],
        defaults.hapticOnPage,
      ),
      todoToggle: StyleJson.boolean(json['todoToggle'], defaults.todoToggle),
      textSelection: StyleJson.boolean(
        json['textSelection'],
        defaults.textSelection,
      ),
      longImageMode: StyleJson.enumByName(
        DiaryPreviewLongImageMode.values,
        json['longImageMode'],
        defaults.longImageMode,
      ),
      openInEditor: StyleJson.boolean(
        json['openInEditor'],
        defaults.openInEditor,
      ),
      doubleTapToEdit: StyleJson.boolean(
        json['doubleTapToEdit'],
        defaults.doubleTapToEdit,
      ),
      headingToc: StyleJson.boolean(json['headingToc'], defaults.headingToc),
      rememberScrollPosition: StyleJson.boolean(
        json['rememberScrollPosition'],
        defaults.rememberScrollPosition,
      ),
    );
  }

  /// 左右滑动切换到进入时所在列表的上一篇 / 下一篇。关闭后仍可用正文末尾的
  /// “上一篇 / 下一篇”与读屏动作翻页。
  final bool swipeBetweenDiaries;
  final DiaryPreviewSwipeSensitivity swipeSensitivity;

  /// 翻到新的一篇时轻震一次。
  final bool hapticOnPage;

  /// 允许在预览页直接勾选待办（勾选会自动保存）。
  final bool todoToggle;

  /// 允许长按选择、复制正文文字。
  final bool textSelection;

  /// 正文长图折叠还是完整显示。属于阅读习惯而非外观：套用预设或别人的
  /// 样式码不该改掉它。
  final DiaryPreviewLongImageMode longImageMode;

  /// 点开日记时跳过预览页、直接进入编辑页（见 `openDiaryPage`；未解封的
  /// 时间胶囊仍先显示封存页）。开关放在编辑器设置里，存在这里是因为它决定
  /// 预览页出不出现，与其他阅读习惯一样随备份导出、不随预设改变。
  final bool openInEditor;

  /// 双击正文进入编辑页，光标放在双击处（只在手机上；桌面双击仍是选词，
  /// 进入编辑用顶栏按钮或 Enter）。
  final bool doubleTapToEdit;

  /// 正文有多个标题时在侧边显示标题目录（预览页与阅读式编辑页共用；默认开）。
  /// 属于阅读习惯，不随预设与样式码改变，随 `diaryPreviewStyleRaw` 备份。
  final bool headingToc;

  /// 记住日记的滚动位置：再次打开以及在阅读与编辑页面之间切换时回到上次停留
  /// 的位置（默认开）。开关属于阅读习惯，不随预设与样式码改变，随
  /// `diaryPreviewStyleRaw` 备份；各篇具体的滚动位置另存于本机偏好。
  final bool rememberScrollPosition;

  bool get isDefault => this == defaults;

  Map<String, Object> toJson() {
    final json = <String, Object>{};
    StyleJson.put(
      json,
      'swipeBetweenDiaries',
      swipeBetweenDiaries,
      defaults.swipeBetweenDiaries,
    );
    StyleJson.putEnum(
      json,
      'swipeSensitivity',
      swipeSensitivity,
      defaults.swipeSensitivity,
    );
    StyleJson.put(json, 'hapticOnPage', hapticOnPage, defaults.hapticOnPage);
    StyleJson.put(json, 'todoToggle', todoToggle, defaults.todoToggle);
    StyleJson.put(json, 'textSelection', textSelection, defaults.textSelection);
    StyleJson.putEnum(
      json,
      'longImageMode',
      longImageMode,
      defaults.longImageMode,
    );
    StyleJson.put(json, 'openInEditor', openInEditor, defaults.openInEditor);
    StyleJson.put(
      json,
      'doubleTapToEdit',
      doubleTapToEdit,
      defaults.doubleTapToEdit,
    );
    StyleJson.put(json, 'headingToc', headingToc, defaults.headingToc);
    StyleJson.put(
      json,
      'rememberScrollPosition',
      rememberScrollPosition,
      defaults.rememberScrollPosition,
    );
    return json;
  }

  DiaryPreviewBehavior copyWith({
    bool? swipeBetweenDiaries,
    DiaryPreviewSwipeSensitivity? swipeSensitivity,
    bool? hapticOnPage,
    bool? todoToggle,
    bool? textSelection,
    DiaryPreviewLongImageMode? longImageMode,
    bool? openInEditor,
    bool? doubleTapToEdit,
    bool? headingToc,
    bool? rememberScrollPosition,
  }) {
    return DiaryPreviewBehavior(
      swipeBetweenDiaries: swipeBetweenDiaries ?? this.swipeBetweenDiaries,
      swipeSensitivity: swipeSensitivity ?? this.swipeSensitivity,
      hapticOnPage: hapticOnPage ?? this.hapticOnPage,
      todoToggle: todoToggle ?? this.todoToggle,
      textSelection: textSelection ?? this.textSelection,
      longImageMode: longImageMode ?? this.longImageMode,
      openInEditor: openInEditor ?? this.openInEditor,
      doubleTapToEdit: doubleTapToEdit ?? this.doubleTapToEdit,
      headingToc: headingToc ?? this.headingToc,
      rememberScrollPosition:
          rememberScrollPosition ?? this.rememberScrollPosition,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DiaryPreviewBehavior &&
        other.swipeBetweenDiaries == swipeBetweenDiaries &&
        other.swipeSensitivity == swipeSensitivity &&
        other.hapticOnPage == hapticOnPage &&
        other.todoToggle == todoToggle &&
        other.textSelection == textSelection &&
        other.longImageMode == longImageMode &&
        other.openInEditor == openInEditor &&
        other.doubleTapToEdit == doubleTapToEdit &&
        other.headingToc == headingToc &&
        other.rememberScrollPosition == rememberScrollPosition;
  }

  @override
  int get hashCode => Object.hash(
    swipeBetweenDiaries,
    swipeSensitivity,
    hapticOnPage,
    todoToggle,
    textSelection,
    longImageMode,
    openInEditor,
    doubleTapToEdit,
    headingToc,
    rememberScrollPosition,
  );
}
