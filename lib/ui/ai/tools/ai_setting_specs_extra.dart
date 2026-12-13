part of 'ai_setting_specs.dart';

// 扩充的 AI 可修改设置项（编辑器、日记列表、首页栏、预览行为、日历显示、
// 待办侧滑与专注节奏）。全部挂在 [aiSettingSpecs] 后段以保持既有顺序稳定。

AiSettingSpec _homeBar(
  String key,
  AiSchema schema, {
  required String Function(AppLocalizations l10n) name,
  required Object Function(HomeBarBehavior behavior) get,
  required HomeBarBehavior Function(HomeBarBehavior behavior, Object value) set,
  String? Function(AppLocalizations l10n, Object? value)? valueText,
}) {
  HomeBarSettings current(SettingsService settings) =>
      HomeBarSettings.decode(settings.homeBarStyleRawNotifier.value);
  return AiSettingSpec(
    key: key,
    page: AiSettingPage.homeBar,
    schema: schema,
    name: name,
    read: (settings) => get(current(settings).behavior),
    write: (settings, value) {
      final now = current(settings);
      return saveHomeBarSettings(
        settings,
        now.withBehavior(set(now.behavior, value!)),
      );
    },
    valueText: valueText,
  );
}

AiSettingSpec _focus(
  String key,
  AiSchema schema, {
  required String Function(AppLocalizations l10n) name,
  required Object Function(TodoFocusSettings focus) get,
  required TodoFocusSettings Function(TodoFocusSettings focus, Object value)
  set,
  bool Function()? onPlatform,
  String? Function(AppLocalizations l10n, Object? value)? valueText,
  String? Function(Object? value)? check,
}) {
  TodoSettings current(SettingsService settings) =>
      TodoSettings.decode(settings.todoSettingsRawNotifier.value);
  return AiSettingSpec(
    key: key,
    page: AiSettingPage.todos,
    schema: schema,
    name: name,
    read: (settings) => get(current(settings).focus),
    write: (settings, value) {
      final now = current(settings);
      return saveTodoSettings(
        settings,
        now.copyWith(focus: set(now.focus, value!)),
      );
    },
    feature: (features) => features.todoFocusEnabled,
    onPlatform: onPlatform,
    valueText: valueText,
    check: check,
  );
}

final List<AiSettingSpec> _extraSettingSpecs = <AiSettingSpec>[
  // 编辑器补充。
  AiSettingSpec(
    key: 'remember_scroll_position',
    page: AiSettingPage.editor,
    schema: const AiBooleanSchema(
      description:
          'Remember scroll position per diary when reopening or switching '
          'between preview and editor; turning it off clears saved positions.',
    ),
    name: (l10n) => l10n.diaryPreviewStyleRememberScrollPosition,
    read: (settings) => DiaryPreviewSettings.decode(
      settings.diaryPreviewStyleRawNotifier.value,
    ).behavior.rememberScrollPosition,
    write: (settings, value) async {
      final enabled = value! as bool;
      final now = DiaryPreviewSettings.decode(
        settings.diaryPreviewStyleRawNotifier.value,
      );
      await saveDiaryPreviewSettings(
        settings,
        now.withBehavior(
          now.behavior.copyWith(rememberScrollPosition: enabled),
        ),
      );
      if (!enabled) {
        await settings.setDiaryScrollPositionsRaw(null);
      }
    },
  ),
  AiSettingSpec(
    key: 'auto_location',
    page: AiSettingPage.editor,
    schema: const AiBooleanSchema(
      description:
          'Automatically fetch current location and weather for new entries.',
    ),
    name: (l10n) => l10n.settingsAutoLocation,
    onPlatform: () => AppPlatform.supportsAutoLocation,
    read: (settings) => DiaryCreatePrefs.decode(
      settings.diaryCreatePrefsRawNotifier.value,
    ).autoLocation,
    write: (settings, value) => saveDiaryCreatePrefs(
      settings,
      DiaryCreatePrefs.decode(
        settings.diaryCreatePrefsRawNotifier.value,
      ).copyWith(autoLocation: value == true),
    ),
  ),
  AiSettingSpec(
    key: 'toolbar_size',
    page: AiSettingPage.editor,
    schema: AiStringSchema(
      enumValues: [for (final s in DiaryToolbarSize.values) s.storageKey],
      description: 'Scale of the editor toolbar buttons.',
    ),
    name: (l10n) => l10n.diaryToolbarSizeTitle,
    read: (settings) =>
        DiaryToolbarSize.decode(settings.diaryToolbarSizeRaw).storageKey,
    write: (settings, value) =>
        settings.setDiaryToolbarSizeRaw(value! as String),
    valueText: (l10n, value) =>
        value is String ? DiaryToolbarSize.decode(value).label(l10n) : null,
  ),
  AiSettingSpec(
    key: 'pangu_spacing',
    page: AiSettingPage.editor,
    schema: const AiBooleanSchema(
      description:
          'Add subtle visual spacing between CJK characters and Latin '
          'letters/digits when displaying diary text.',
    ),
    name: (l10n) => l10n.diaryTypographyPanguSpacing,
    read: (settings) => settings.diaryTypography.panguSpacing,
    write: (settings, value) => settings.setDiaryTypography(
      settings.diaryTypography.copyWith(panguSpacing: value! as bool),
    ),
  ),
  AiSettingSpec(
    key: 'apply_font_to_app',
    page: AiSettingPage.editor,
    schema: const AiBooleanSchema(
      description:
          'Apply the selected diary font across the entire app interface.',
    ),
    name: (l10n) => l10n.diaryTypographyApplyToApp,
    read: (settings) => settings.diaryTypography.applyFontToApp,
    write: (settings, value) => settings.setDiaryTypography(
      settings.diaryTypography.copyWith(applyFontToApp: value! as bool),
    ),
  ),
  // 日记列表。
  AiSettingSpec(
    key: 'diary_layout_mode',
    page: AiSettingPage.diaries,
    schema: AiStringSchema(
      enumValues: [for (final m in DiaryLayoutMode.values) m.name],
      description: 'Home diary list layout: waterfall, list or timeline.',
    ),
    name: (l10n) => l10n.autoT0145,
    read: (settings) => DiaryViewPreferences.fromRaw(
      sortRaw: settings.diarySortModeRaw,
      layoutRaw: settings.diaryLayoutModeRaw,
    ).layoutMode.name,
    write: (settings, value) =>
        settings.setDiaryLayoutModeRaw(value! as String),
    valueText: (l10n, value) => switch (value) {
      'list' => l10n.autoT0146,
      'waterfall' => l10n.autoT0147,
      'timeline' => l10n.diaryLayoutTimeline,
      _ => null,
    },
  ),
  AiSettingSpec(
    key: 'diary_sort_mode',
    page: AiSettingPage.diaries,
    schema: AiStringSchema(
      enumValues: [for (final m in DiarySortMode.values) m.name],
      description: 'Default sort order for the diary list.',
    ),
    name: (l10n) => l10n.autoT0141,
    read: (settings) => DiaryViewPreferences.fromRaw(
      sortRaw: settings.diarySortModeRaw,
      layoutRaw: settings.diaryLayoutModeRaw,
    ).sortMode.name,
    write: (settings, value) => settings.setDiarySortModeRaw(value! as String),
    valueText: (l10n, value) =>
        switch (DiarySortMode.values.asNameMap()[value]) {
          DiarySortMode.updatedDesc => l10n.diarySortHintUpdatedDesc,
          DiarySortMode.updatedAsc => l10n.diarySortHintUpdatedAsc,
          DiarySortMode.createdDesc => l10n.diarySortHintPublishedDesc,
          DiarySortMode.createdAsc => l10n.diarySortHintPublishedAsc,
          DiarySortMode.titleAsc => l10n.diarySortHintTitleAsc,
          DiarySortMode.titleDesc => l10n.diarySortHintTitleDesc,
          null => null,
        },
  ),
  AiSettingSpec(
    key: 'tag_filter_memory',
    page: AiSettingPage.diaries,
    schema: const AiBooleanSchema(
      description: 'Remember selected tag filters across sessions.',
    ),
    name: (l10n) => l10n.settingsTagMemory,
    read: (settings) => settings.isTagFilterMemoryEnabled,
    write: (settings, value) =>
        settings.setTagFilterMemoryEnabled(value! as bool),
  ),
  // 首页导航栏行为。
  _homeBar(
    'home_bar_initial_tab',
    AiStringSchema(
      enumValues: [
        for (final tab in HomeTab.values)
          if (tab.canBeInitialTab) tab.name,
      ],
      description:
          'Default startup home tab: diaries, todos, calendar or explore. '
          'Falls back to diaries if the chosen tab is disabled in Features.',
    ),
    name: (l10n) => l10n.homeBarStyleInitialTab,
    get: (b) => b.initialTab.name,
    set: (b, v) => b.copyWith(initialTab: HomeTab.values.byName(v as String)),
    valueText: (l10n, value) => switch (HomeTab.values.asNameMap()[value]) {
      final tab? when tab.canBeInitialTab => tab.label(l10n),
      _ => null,
    },
  ),
  _homeBar(
    'home_bar_settings_placement',
    AiStringSchema(
      enumValues: [for (final p in HomeBarSettingsPlacement.values) p.name],
      description:
          'Where the Settings entry lives: "bar" (navigation bar tab) or '
          '"moreMenu" (diaries top bar more menu).',
    ),
    name: (l10n) => l10n.homeBarStyleSettingsEntry,
    get: (b) => b.settingsPlacement.name,
    set: (b, v) => b.copyWith(
      settingsPlacement: HomeBarSettingsPlacement.values.byName(v as String),
    ),
    valueText: (l10n, value) => switch (value) {
      'bar' => l10n.homeBarStyleSettingsInBar,
      'moreMenu' => l10n.homeBarStyleSettingsInMenu,
      _ => null,
    },
  ),
  _homeBar(
    'home_bar_hide_on_scroll',
    const AiBooleanSchema(
      description: 'Hide the bottom navigation bar while scrolling down.',
    ),
    name: (l10n) => l10n.homeBarStyleHideOnScroll,
    get: (b) => b.hideOnScroll,
    set: (b, v) => b.copyWith(hideOnScroll: v as bool),
  ),
  _homeBar(
    'home_bar_indicator_follows_swipe',
    const AiBooleanSchema(
      description:
          'Let the navigation bar active indicator track horizontal swipes.',
    ),
    name: (l10n) => l10n.homeBarStyleIndicatorFollows,
    get: (b) => b.indicatorFollowsSwipe,
    set: (b, v) => b.copyWith(indicatorFollowsSwipe: v as bool),
  ),
  // 预览页阅读行为补充。
  _previewBool(
    'preview_heading_toc',
    'Show the side heading table-of-contents when an entry has multiple '
        'headings.',
    name: (l10n) => l10n.diaryPreviewStyleHeadingToc,
    get: (b) => b.headingToc,
    set: (b, v) => b.copyWith(headingToc: v),
  ),
  AiSettingSpec(
    key: 'preview_long_image_mode',
    page: AiSettingPage.preview,
    schema: AiStringSchema(
      enumValues: [for (final m in DiaryPreviewLongImageMode.values) m.name],
      description:
          'How tall images (height >= 3x width) display in entry body: '
          '"fold" (cropped preview box) or "full" (full height).',
    ),
    name: (l10n) => l10n.diaryPreviewStyleLongImage,
    read: (settings) => DiaryPreviewSettings.decode(
      settings.diaryPreviewStyleRawNotifier.value,
    ).behavior.longImageMode.name,
    write: (settings, value) {
      final now = DiaryPreviewSettings.decode(
        settings.diaryPreviewStyleRawNotifier.value,
      );
      return saveDiaryPreviewSettings(
        settings,
        now.withBehavior(
          now.behavior.copyWith(
            longImageMode: DiaryPreviewLongImageMode.values.byName(
              value! as String,
            ),
          ),
        ),
      );
    },
    valueText: (l10n, value) => switch (value) {
      'fold' => l10n.diaryPreviewStyleLongImageFold,
      'full' => l10n.diaryPreviewStyleLongImageFull,
      _ => null,
    },
  ),
  AiSettingSpec(
    key: 'preview_swipe_sensitivity',
    page: AiSettingPage.preview,
    schema: AiStringSchema(
      enumValues: [for (final s in DiaryPreviewSwipeSensitivity.values) s.name],
      description:
          'Horizontal swipe threshold for paging between entries: sensitive, '
          'standard or strict.',
    ),
    name: (l10n) => l10n.diaryPreviewStyleSwipeSensitivity,
    read: (settings) => DiaryPreviewSettings.decode(
      settings.diaryPreviewStyleRawNotifier.value,
    ).behavior.swipeSensitivity.name,
    write: (settings, value) {
      final now = DiaryPreviewSettings.decode(
        settings.diaryPreviewStyleRawNotifier.value,
      );
      return saveDiaryPreviewSettings(
        settings,
        now.withBehavior(
          now.behavior.copyWith(
            swipeSensitivity: DiaryPreviewSwipeSensitivity.values.byName(
              value! as String,
            ),
          ),
        ),
      );
    },
    valueText: (l10n, value) => switch (value) {
      'sensitive' => l10n.diaryPreviewStyleSensitivitySensitive,
      'standard' => l10n.diaryPreviewStyleSensitivityStandard,
      'strict' => l10n.diaryPreviewStyleSensitivityStrict,
      _ => null,
    },
  ),
  _previewBool(
    'preview_haptic_on_page',
    'Light haptic feedback when swiping to another entry on preview.',
    name: (l10n) => l10n.diaryPreviewStyleHapticOnPage,
    get: (b) => b.hapticOnPage,
    set: (b, v) => b.copyWith(hapticOnPage: v),
  ),
  // 日历显示补充。
  _calendar(
    'calendar_cell_style',
    AiStringSchema(
      enumValues: [for (final s in CalendarCellStyle.values) s.name],
      description:
          'What each calendar day cell shows: dot, mood, heat, photo or tags.',
    ),
    name: (l10n) => l10n.calendarOptionsCellStyle,
    get: (o) => o.cellStyle.name,
    set: (o, v) =>
        o.copyWith(cellStyle: CalendarCellStyle.values.byName(v as String)),
    valueText: (l10n, value) => switch (value) {
      'dot' => l10n.calendarCellStyleDot,
      'mood' => l10n.calendarCellStyleMood,
      'heat' => l10n.calendarCellStyleHeat,
      'photo' => l10n.calendarCellStylePhoto,
      'tags' => l10n.calendarCellStyleTags,
      _ => null,
    },
  ),
  _calendar(
    'calendar_mood_aggregation',
    AiStringSchema(
      enumValues: [for (final m in CalendarMoodAggregation.values) m.name],
      description:
          'When a day has multiple entries in mood cell style: "average" or '
          '"each" (up to 3 side by side).',
    ),
    name: (l10n) => l10n.aiSettingCalendarMoodAggregation,
    get: (o) => o.moodAggregation.name,
    set: (o, v) => o.copyWith(
      moodAggregation: CalendarMoodAggregation.values.byName(v as String),
    ),
    valueText: (l10n, value) => switch (value) {
      'average' => l10n.calendarMoodAverage,
      'each' => l10n.calendarMoodEach,
      _ => null,
    },
  ),
  _calendar(
    'calendar_heat_basis',
    AiStringSchema(
      enumValues: [for (final b in CalendarHeatBasis.values) b.name],
      description: 'Basis for calendar heat cell shading: entries or words.',
    ),
    name: (l10n) => l10n.aiSettingCalendarHeatBasis,
    get: (o) => o.heatBasis.name,
    set: (o, v) =>
        o.copyWith(heatBasis: CalendarHeatBasis.values.byName(v as String)),
    valueText: (l10n, value) => switch (value) {
      'entries' => l10n.calendarHeatBasisEntries,
      'words' => l10n.calendarHeatBasisWords,
      _ => null,
    },
  ),
  _calendar(
    'calendar_show_count_badge',
    const AiBooleanSchema(),
    name: (l10n) => l10n.calendarBadgeCount,
    get: (o) => o.showCountBadge,
    set: (o, v) => o.copyWith(showCountBadge: v as bool),
  ),
  _calendar(
    'calendar_show_capsule_badge',
    const AiBooleanSchema(),
    name: (l10n) => l10n.calendarBadgeCapsule,
    get: (o) => o.showCapsuleBadge,
    set: (o, v) => o.copyWith(showCapsuleBadge: v as bool),
    feature: (f) => f.calendar && f.timeCapsules,
  ),
  _calendar(
    'calendar_show_weather_badge',
    const AiBooleanSchema(),
    name: (l10n) => l10n.calendarBadgeWeather,
    get: (o) => o.showWeatherBadge,
    set: (o, v) => o.copyWith(showWeatherBadge: v as bool),
  ),
  _calendar(
    'calendar_default_format',
    AiStringSchema(
      enumValues: [for (final f in CalendarDefaultFormat.values) f.name],
      description:
          'Grid format when opening Calendar: month, week or remember.',
    ),
    name: (l10n) => l10n.calendarOptionsDefaultFormat,
    get: (o) => o.defaultFormat.name,
    set: (o, v) => o.copyWith(
      defaultFormat: CalendarDefaultFormat.values.byName(v as String),
    ),
    valueText: (l10n, value) => switch (value) {
      'month' => l10n.calendarFormatMonth,
      'week' => l10n.calendarFormatWeek,
      'remember' => l10n.calendarFormatRemember,
      _ => null,
    },
  ),
  _calendar(
    'calendar_day_content_style',
    AiStringSchema(
      enumValues: [for (final s in CalendarDayContentStyle.values) s.name],
      description:
          'How the selected day\'s entries are displayed: timeline or cards.',
    ),
    name: (l10n) => l10n.calendarOptionsDayContent,
    get: (o) => o.dayContentStyle.name,
    set: (o, v) => o.copyWith(
      dayContentStyle: CalendarDayContentStyle.values.byName(v as String),
    ),
    valueText: (l10n, value) => switch (value) {
      'timeline' => l10n.calendarDayContentTimeline,
      'cards' => l10n.calendarDayContentCards,
      _ => null,
    },
  ),
  _calendar(
    'calendar_fixed_six_weeks',
    const AiBooleanSchema(
      description:
          'Always display 6 rows in month view so grid height stays fixed.',
    ),
    name: (l10n) => l10n.calendarFixedSixWeeks,
    get: (o) => o.fixedSixWeeks,
    set: (o, v) => o.copyWith(fixedSixWeeks: v as bool),
  ),
  // 待办里程碑、侧滑与专注计时。
  _todo(
    'todo_milestone_popup',
    const AiBooleanSchema(
      description:
          'Show a celebration dialog when a new achievement milestone unlocks.',
    ),
    name: (l10n) => l10n.todoMilestonePopupTitle,
    get: (s) => s.milestones.popup,
    set: (s, v) =>
        s.copyWith(milestones: s.milestones.copyWith(popup: v! as bool)),
  ),
  _todo(
    'todo_swipe_left',
    AiStringSchema(
      enumValues: [for (final a in TodoSwipeAction.values) a.name],
      description: 'Action when swiping a to-do left on mobile.',
    ),
    name: (l10n) => l10n.todoSettingsSwipeLeft,
    get: (s) => s.swipeLeft.name,
    set: (s, v) =>
        s.copyWith(swipeLeft: TodoSwipeAction.values.byName(v! as String)),
    onPlatform: () => !AppPlatform.isDesktop,
    valueText: (l10n, value) =>
        switch (TodoSwipeAction.values.asNameMap()[value]) {
          final action? => todoSwipeActionLabel(l10n, action),
          null => null,
        },
  ),
  _todo(
    'todo_swipe_right',
    AiStringSchema(
      enumValues: [for (final a in TodoSwipeAction.values) a.name],
      description: 'Action when swiping a to-do right on mobile.',
    ),
    name: (l10n) => l10n.todoSettingsSwipeRight,
    get: (s) => s.swipeRight.name,
    set: (s, v) =>
        s.copyWith(swipeRight: TodoSwipeAction.values.byName(v! as String)),
    onPlatform: () => !AppPlatform.isDesktop,
    valueText: (l10n, value) =>
        switch (TodoSwipeAction.values.asNameMap()[value]) {
          final action? => todoSwipeActionLabel(l10n, action),
          null => null,
        },
  ),
  _focus(
    'todo_focus_minutes',
    const AiIntegerSchema(
      minimum: TodoFocusSettings.minFocusMinutes,
      maximum: TodoFocusSettings.maxFocusMinutes,
      description: 'Focus session length in minutes (5–120, multiple of 5).',
    ),
    name: (l10n) => l10n.todoSettingsFocusLength,
    get: (f) => f.focusMinutes,
    set: (f, v) => f.copyWith(focusMinutes: v as int),
    check: (v) => v is int && TodoFocusSettings.isValidFocusMinutes(v)
        ? null
        : '`todo_focus_minutes` must be a multiple of '
              '${TodoFocusSettings.focusStepMinutes} between '
              '${TodoFocusSettings.minFocusMinutes} and '
              '${TodoFocusSettings.maxFocusMinutes}.',
    valueText: (l10n, v) => v is int ? l10n.todoFocusMinutes(v) : null,
  ),
  _focus(
    'todo_focus_short_break',
    AiIntegerSchema(
      minimum: TodoFocusSettings.shortBreakChoices.first,
      maximum: TodoFocusSettings.shortBreakChoices.last,
      description:
          'Short break minutes: ${TodoFocusSettings.shortBreakChoices.join(', ')}.',
    ),
    name: (l10n) => l10n.todoSettingsShortBreak,
    get: (f) => f.shortBreakMinutes,
    set: (f, v) => f.copyWith(shortBreakMinutes: v as int),
    check: (v) => TodoFocusSettings.shortBreakChoices.contains(v)
        ? null
        : '`todo_focus_short_break` must be one of '
              '${TodoFocusSettings.shortBreakChoices.join(', ')}.',
    valueText: (l10n, v) => v is int ? l10n.todoFocusMinutes(v) : null,
  ),
  _focus(
    'todo_focus_long_break',
    AiIntegerSchema(
      minimum: TodoFocusSettings.longBreakChoices.first,
      maximum: TodoFocusSettings.longBreakChoices.last,
      description:
          'Long break minutes: ${TodoFocusSettings.longBreakChoices.join(', ')}.',
    ),
    name: (l10n) => l10n.todoSettingsLongBreak,
    get: (f) => f.longBreakMinutes,
    set: (f, v) => f.copyWith(longBreakMinutes: v as int),
    check: (v) => TodoFocusSettings.longBreakChoices.contains(v)
        ? null
        : '`todo_focus_long_break` must be one of '
              '${TodoFocusSettings.longBreakChoices.join(', ')}.',
    valueText: (l10n, v) => v is int ? l10n.todoFocusMinutes(v) : null,
  ),
  _focus(
    'todo_focus_long_break_every',
    AiIntegerSchema(
      minimum: TodoFocusSettings.longBreakEveryChoices.first,
      maximum: TodoFocusSettings.longBreakEveryChoices.last,
      description:
          'Focus rounds before a long break: '
          '${TodoFocusSettings.longBreakEveryChoices.join(', ')}.',
    ),
    name: (l10n) => l10n.todoSettingsLongBreakEvery,
    get: (f) => f.longBreakEvery,
    set: (f, v) => f.copyWith(longBreakEvery: v as int),
    check: (v) => TodoFocusSettings.longBreakEveryChoices.contains(v)
        ? null
        : '`todo_focus_long_break_every` must be one of '
              '${TodoFocusSettings.longBreakEveryChoices.join(', ')}.',
    valueText: (l10n, v) => v is int ? l10n.todoFocusRounds(v) : null,
  ),
  _focus(
    'todo_focus_auto_start_break',
    const AiBooleanSchema(
      description: 'Automatically start break when a focus session finishes.',
    ),
    name: (l10n) => l10n.todoFocusAutoStartBreak,
    get: (f) => f.autoStartBreak,
    set: (f, v) => f.copyWith(autoStartBreak: v as bool),
  ),
  _focus(
    'todo_focus_auto_start_focus',
    const AiBooleanSchema(
      description:
          'Automatically start next focus session when a break finishes.',
    ),
    name: (l10n) => l10n.todoFocusAutoStartFocus,
    get: (f) => f.autoStartFocus,
    set: (f, v) => f.copyWith(autoStartFocus: v as bool),
  ),
  _focus(
    'todo_focus_hold_to_stop',
    const AiBooleanSchema(
      description: 'Require holding the stop button to end focus early.',
    ),
    name: (l10n) => l10n.todoFocusHoldToStop,
    get: (f) => f.holdToStop,
    set: (f, v) => f.copyWith(holdToStop: v as bool),
  ),
  _focus(
    'todo_focus_keep_screen_on',
    const AiBooleanSchema(
      description: 'Keep the screen awake while a focus timer is running.',
    ),
    name: (l10n) => l10n.todoFocusKeepScreenOn,
    get: (f) => f.keepScreenOn,
    set: (f, v) => f.copyWith(keepScreenOn: v as bool),
    onPlatform: () => AppPlatform.supportsKeepScreenOn,
  ),
];
