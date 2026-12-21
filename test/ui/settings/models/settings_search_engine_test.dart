import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/controllers/settings_search_catalog.dart';
import 'package:node_diary/ui/settings/models/settings_search_engine.dart';
import 'package:node_diary/ui/settings/models/settings_search_entry.dart';
import 'package:node_diary/ui/settings/models/settings_spotlight_ids.dart';

void main() {
  const androidCaps = SettingsSearchPlatformCaps(
    isDesktop: false,
    isAndroid: true,
    supportsIosLiquidGlass: false,
    supportsPackageUpdates: true,
    supportsHomeWidgets: true,
    supportsLanSync: true,
    supportsLanSyncDiscovery: true,
    supportsLanSyncBackground: true,
    supportsMcp: true,
    supportsAutoLocation: true,
    supportsReminders: true,
    supportsSystemCalendarSync: true,
    supportsCalendarIcsExport: false,
    supportsNotificationVisibility: true,
    supportsCustomDataDirectory: false,
    supportsMediaCompression: true,
    supportsDeviceAuth: true,
    supportsBiometricOnly: true,
    supportsScreenOffLock: true,
    supportsIdleLock: false,
    supportsSecureScreen: true,
  );

  const linuxCaps = SettingsSearchPlatformCaps(
    isDesktop: true,
    isAndroid: false,
    supportsIosLiquidGlass: false,
    supportsPackageUpdates: true,
    supportsHomeWidgets: false,
    supportsLanSync: true,
    supportsLanSyncDiscovery: true,
    supportsLanSyncBackground: true,
    supportsMcp: true,
    supportsAutoLocation: false,
    supportsReminders: true,
    supportsSystemCalendarSync: false,
    supportsCalendarIcsExport: true,
    supportsNotificationVisibility: false,
    supportsCustomDataDirectory: true,
    supportsMediaCompression: false,
    supportsDeviceAuth: false,
    supportsBiometricOnly: false,
    supportsScreenOffLock: false,
    supportsIdleLock: true,
    supportsSecureScreen: false,
  );

  const iosCaps = SettingsSearchPlatformCaps(
    isDesktop: false,
    isAndroid: false,
    supportsIosLiquidGlass: false,
    supportsPackageUpdates: false,
    supportsHomeWidgets: false,
    supportsLanSync: true,
    supportsLanSyncDiscovery: false,
    supportsLanSyncBackground: false,
    supportsMcp: true,
    supportsAutoLocation: true,
    supportsReminders: true,
    supportsSystemCalendarSync: true,
    supportsCalendarIcsExport: false,
    supportsNotificationVisibility: false,
    supportsCustomDataDirectory: false,
    supportsMediaCompression: true,
    supportsDeviceAuth: true,
    supportsBiometricOnly: true,
    supportsScreenOffLock: false,
    supportsIdleLock: false,
    supportsSecureScreen: false,
  );

  const webCaps = SettingsSearchPlatformCaps(
    isDesktop: false,
    isAndroid: false,
    supportsIosLiquidGlass: false,
    supportsPackageUpdates: false,
    supportsHomeWidgets: false,
    supportsLanSync: false,
    supportsLanSyncDiscovery: false,
    supportsLanSyncBackground: false,
    supportsMcp: false,
    supportsAutoLocation: false,
    supportsReminders: false,
    supportsSystemCalendarSync: false,
    supportsCalendarIcsExport: false,
    supportsNotificationVisibility: false,
    supportsCustomDataDirectory: false,
    supportsMediaCompression: false,
    supportsDeviceAuth: false,
    supportsBiometricOnly: false,
    supportsScreenOffLock: false,
    supportsIdleLock: false,
    supportsSecureScreen: false,
  );

  const allFeaturesOn = AppFeatures(
    calendar: true,
    anniversaries: true,
    todos: true,
    todoFocus: true,
    explore: true,
    notebooks: true,
    templates: true,
    mindMaps: true,
    timeCapsules: true,
    comments: true,
    ai: true,
    mcp: true,
    swipeArchive: true,
  );

  group('SettingsSearchCatalog & SettingsSearchEngine', () {
    test('builds unique entry IDs across all supported locales', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        final catalog = buildSettingsSearchCatalog(
          l10n: l10n,
          features: allFeaturesOn,
          platform: androidCaps,
        );
        final ids = catalog.map((e) => e.id).toSet();
        expect(catalog.length, ids.length, reason: 'Duplicate ID in $locale');
        expect(catalog.length, greaterThan(50));
      }
    });

    test(
      'matches Chinese title, full pinyin, pinyin initials, and synonyms',
      () {
        final l10n = lookupAppLocalizations(const Locale('zh'));
        final catalog = buildSettingsSearchCatalog(
          l10n: l10n,
          features: allFeaturesOn,
          platform: androidCaps,
        );

        final exact = SettingsSearchEngine.search(
          entries: catalog,
          query: '外观',
        );
        expect(exact, isNotEmpty);
        expect(exact.first.entry.id, 'appearance');

        final fullPinyin = SettingsSearchEngine.search(
          entries: catalog,
          query: 'waiguan',
        );
        expect(fullPinyin.first.entry.id, 'appearance');

        final initials = SettingsSearchEngine.search(
          entries: catalog,
          query: 'yys',
        );
        expect(initials.any((m) => m.entry.id == 'app_lock'), isTrue);

        final glassSynonym = SettingsSearchEngine.search(
          entries: catalog,
          query: '毛玻璃',
        );
        expect(
          glassSynonym.any((m) => m.entry.id == 'appearance_surface_glass'),
          isTrue,
        );

        final fullWidthKeyword = SettingsSearchEngine.search(
          entries: catalog,
          query: 'ＷｅｂＤＡＶ',
        );
        expect(
          fullWidthKeyword.any((m) => m.entry.id == 'cloud_backup'),
          isTrue,
        );
      },
    );

    test('enforces multi-word AND semantics and category filtering', () {
      final l10n = lookupAppLocalizations(const Locale('zh'));
      final catalog = buildSettingsSearchCatalog(
        l10n: l10n,
        features: allFeaturesOn,
        platform: androidCaps,
      );

      final multi = SettingsSearchEngine.search(
        entries: catalog,
        query: '外观 玻璃',
      );
      expect(multi, isNotEmpty);
      expect(
        multi.every((m) => m.entry.category == SettingsSearchCategory.general),
        isTrue,
      );

      final mismatch = SettingsSearchEngine.search(
        entries: catalog,
        query: '外观 网盘不存在词',
      );
      expect(mismatch, isEmpty);

      final scoped = SettingsSearchEngine.search(
        entries: catalog,
        query: '密码',
        category: SettingsSearchCategory.writing,
      );
      expect(scoped, isEmpty);

      final dataScoped = SettingsSearchEngine.search(
        entries: catalog,
        query: '密码',
        category: SettingsSearchCategory.dataSecurity,
      );
      expect(dataScoped, isNotEmpty);
    });

    test(
      'respects AppFeatures toggles while keeping feature switches searchable',
      () {
        final l10n = lookupAppLocalizations(const Locale('zh'));
        const minimalFeatures = AppFeatures(
          calendar: false,
          anniversaries: false,
          todos: false,
          todoFocus: false,
          explore: false,
          notebooks: false,
          templates: false,
          mindMaps: false,
          timeCapsules: false,
          comments: false,
          ai: false,
          mcp: false,
          swipeArchive: false,
        );
        final catalog = buildSettingsSearchCatalog(
          l10n: l10n,
          features: minimalFeatures,
          platform: androidCaps,
        );
        final ids = catalog.map((e) => e.id).toSet();

        // 关闭功能的专属设置页应隐藏。
        expect(ids.contains('todo_settings'), isFalse);
        expect(ids.contains('ai_settings'), isFalse);
        expect(ids.contains('mcp_settings'), isFalse);
        expect(ids.contains('notebooks'), isFalse);
        expect(ids.contains('diary_templates'), isFalse);
        expect(ids.contains('appearance_explore_layout'), isFalse);

        // 依附于已关闭页面的从属开关也应隐藏。
        expect(ids.contains('feature_anniversaries'), isFalse);
        expect(ids.contains('feature_todo_focus'), isFalse);

        // 但功能管理里用来重新开启该功能的开关项必须能搜到。
        expect(ids.contains('feature_todos'), isTrue);
        expect(ids.contains('feature_ai'), isTrue);
        expect(ids.contains('feature_mcp'), isTrue);
        expect(ids.contains('feature_notebooks'), isTrue);
      },
    );

    test(
      'respects platform capabilities on Android, Linux desktop, and iOS',
      () {
        final l10n = lookupAppLocalizations(const Locale('en'));

        final androidIds = buildSettingsSearchCatalog(
          l10n: l10n,
          features: allFeaturesOn,
          platform: androidCaps,
        ).map((e) => e.id).toSet();
        expect(androidIds.contains('home_widgets'), isTrue);
        expect(androidIds.contains('app_lock_secure_screen'), isTrue);
        expect(androidIds.contains('storage_location'), isFalse);
        expect(androidIds.contains('todo_system_calendar'), isTrue);
        expect(androidIds.contains('todo_calendar_ics'), isFalse);

        final linuxIds = buildSettingsSearchCatalog(
          l10n: l10n,
          features: allFeaturesOn,
          platform: linuxCaps,
        ).map((e) => e.id).toSet();
        expect(linuxIds.contains('home_widgets'), isFalse);
        expect(linuxIds.contains('app_lock_secure_screen'), isFalse);
        expect(linuxIds.contains('storage_location'), isTrue);
        expect(linuxIds.contains('editor_toolbar_always_visible'), isFalse);
        expect(linuxIds.contains('feature_swipe_archive'), isFalse);
        expect(linuxIds.contains('todo_calendar_ics'), isTrue);
        expect(linuxIds.contains('todo_system_calendar'), isFalse);

        final iosIds = buildSettingsSearchCatalog(
          l10n: l10n,
          features: allFeaturesOn,
          platform: iosCaps,
        ).map((e) => e.id).toSet();
        expect(iosIds.contains('lan_sync'), isTrue);
        expect(iosIds.contains('mcp_settings'), isTrue);
        expect(iosIds.contains('feature_mcp'), isTrue);
        expect(iosIds.contains('editor_auto_location'), isTrue);
        expect(iosIds.contains('home_widgets'), isFalse);
        expect(iosIds.contains('app_lock_secure_screen'), isFalse);

        final webIds = buildSettingsSearchCatalog(
          l10n: l10n,
          features: allFeaturesOn,
          platform: webCaps,
        ).map((e) => e.id).toSet();
        expect(webIds.contains('mcp_settings'), isFalse);
        expect(webIds.contains('feature_mcp'), isFalse);
      },
    );

    test(
      'filters platform-specific app lock and storage keywords accurately',
      () {
        final zh = lookupAppLocalizations(const Locale('zh'));
        final en = lookupAppLocalizations(const Locale('en'));

        final linuxZh = buildSettingsSearchCatalog(
          l10n: zh,
          features: allFeaturesOn,
          platform: linuxCaps,
        );
        final linuxEn = buildSettingsSearchCatalog(
          l10n: en,
          features: allFeaturesOn,
          platform: linuxCaps,
        );
        expect(
          SettingsSearchEngine.search(entries: linuxZh, query: '防截屏'),
          isEmpty,
        );
        expect(
          SettingsSearchEngine.search(entries: linuxZh, query: '指纹'),
          isEmpty,
        );
        expect(
          SettingsSearchEngine.search(entries: linuxZh, query: '面容'),
          isEmpty,
        );
        expect(
          SettingsSearchEngine.search(entries: linuxZh, query: '锁屏'),
          isEmpty,
        );
        expect(
          SettingsSearchEngine.search(entries: linuxEn, query: 'screenshot'),
          isEmpty,
        );
        expect(
          SettingsSearchEngine.search(entries: linuxEn, query: 'fingerprint'),
          isEmpty,
        );
        expect(
          SettingsSearchEngine.search(entries: linuxZh, query: '密码'),
          isNotEmpty,
        );
        final linuxMethod = linuxZh.firstWhere(
          (e) => e.id == 'app_lock_method',
        );
        expect(linuxMethod.subtitle, zh.appLockMethodPasscode);

        final androidZh = buildSettingsSearchCatalog(
          l10n: zh,
          features: allFeaturesOn,
          platform: androidCaps,
        );
        final secureHits = SettingsSearchEngine.search(
          entries: androidZh,
          query: '防截屏',
        );
        expect(secureHits.first.entry.id, 'app_lock_secure_screen');
        final bioHits = SettingsSearchEngine.search(
          entries: androidZh,
          query: '指纹',
        );
        expect(bioHits.any((m) => m.entry.id == 'app_lock_method'), isTrue);

        final iosZh = buildSettingsSearchCatalog(
          l10n: zh,
          features: allFeaturesOn,
          platform: iosCaps,
        );
        expect(
          iosZh.singleWhere((entry) => entry.id == 'lan_sync_options').subtitle,
          zh.lanSyncSyncSettings,
        );
        expect(
          SettingsSearchEngine.search(
            entries: iosZh,
            query: zh.storageMgmtCompress,
          ).any((m) => m.entry.id == 'storage_media'),
          isTrue,
        );
        expect(
          SettingsSearchEngine.search(entries: iosZh, query: '防截屏'),
          isEmpty,
        );
        expect(
          SettingsSearchEngine.search(
            entries: iosZh,
            query: '指纹',
          ).any((m) => m.entry.id == 'app_lock_method'),
          isTrue,
        );
      },
    );

    test(
      'maps each to-do display setting to its own entry and spotlight target',
      () {
        final zh = lookupAppLocalizations(const Locale('zh'));
        final catalog = buildSettingsSearchCatalog(
          l10n: zh,
          features: allFeaturesOn,
          platform: androidCaps,
        );

        final showCompleted = SettingsSearchEngine.search(
          entries: catalog,
          query: '显示已完成',
        );
        expect(showCompleted, isNotEmpty);
        expect(showCompleted.first.entry.id, 'todo_show_completed');
        expect(
          showCompleted.first.entry.destination.spotlightId,
          SettingsSpotlightIds.todoShowCompleted,
        );

        final defaultView = SettingsSearchEngine.search(
          entries: catalog,
          query: zh.todoSettingsDefaultView,
        );
        expect(defaultView.first.entry.id, 'todo_default_view');
        expect(
          defaultView.first.entry.destination.spotlightId,
          SettingsSpotlightIds.todoDefaultView,
        );

        final repeatLead = SettingsSearchEngine.search(
          entries: catalog,
          query: '重复待办',
        );
        expect(repeatLead.first.entry.id, 'todo_repeat_lead');
        expect(
          repeatLead.first.entry.destination.spotlightId,
          SettingsSpotlightIds.todoRepeatLead,
        );

        final defaultList = SettingsSearchEngine.search(
          entries: catalog,
          query: zh.todoSettingsDefaultList,
        );
        expect(defaultList.first.entry.id, 'todo_default_list');
        expect(
          defaultList.first.entry.destination.spotlightId,
          SettingsSpotlightIds.todoDefaultList,
        );
      },
    );

    for (final (platform, expected) in [
      (TargetPlatform.android, androidCaps),
      (TargetPlatform.linux, linuxCaps),
      (TargetPlatform.iOS, iosCaps),
    ]) {
      testWidgets('platform snapshot matches $platform', (tester) async {
        expect(
          SettingsSearchPlatformCaps.current(
            supportsIosLiquidGlass: false,
            supportsPackageUpdates: expected.supportsPackageUpdates,
          ),
          expected,
        );
      }, variant: TargetPlatformVariant.only(platform));
    }

    test('merges overlapping highlight ranges case-insensitively', () {
      final ranges = SettingsSearchEngine.matchRanges(
        'WebDAV Backup',
        const <String>['web', 'dav', 'BACK'],
      );
      expect(ranges, const <TextRange>[
        TextRange(start: 0, end: 6),
        TextRange(start: 7, end: 11),
      ]);

      final spans = SettingsSearchEngine.highlightSpans(
        'WebDAV Backup',
        const <String>['webdav'],
        const TextStyle(fontWeight: FontWeight.w600),
      );
      expect(spans.length, 2);
      expect((spans.first as TextSpan).text, 'WebDAV');
      expect((spans.first as TextSpan).style?.fontWeight, FontWeight.w600);
      expect((spans.last as TextSpan).text, ' Backup');
    });
  });
}
