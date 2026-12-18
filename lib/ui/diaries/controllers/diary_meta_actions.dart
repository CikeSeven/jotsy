import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/diary_cover_storage_service.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/location_resolver_service.dart';
import 'package:node_diary/core/services/qweather_weather_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_location_preference.dart';
import 'package:node_diary/ui/diaries/models/diary_location.dart';
import 'package:node_diary/ui/diaries/models/location_resolve_hint.dart';
import 'package:node_diary/ui/diaries/models/weather_resolve_hint.dart';
import 'package:node_diary/ui/diaries/providers/diary_create_prefs_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_meta_draft_controller.dart';
import 'package:node_diary/ui/diaries/controllers/personal_weather_flow.dart';
import 'package:node_diary/ui/diaries/controllers/tag_create_flow.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';

/// 元数据面板的异步动作：选封面、新建标签、改地址层级、自动定位、选用用过
/// 的地点、取天气。
///
/// 发布页与编辑页共用。输入是用户操作与调用方页面的 [BuildContext]；
/// 结果写进 [draft]，进行中的状态经 [locating] / [weatherLoading] /
/// [importingCover] 暴露给面板。副作用：文件选择与复制、写标签表、地址
/// 层级偏好、定位与天气网络请求、轻提示。
///
/// 异步约束：
/// - 每个 await 之后先看 `context.mounted`：页面已销毁时不再读 ref、不写
///   草稿、不弹提示（导入的封面文件删掉，避免孤儿文件）；
/// - 提示一律不等待关闭，loading 在 finally 里立即复位；
/// - 同一动作进行中重复触发直接忽略。
class DiaryMetaActions {
  DiaryMetaActions(
    this._ref, {
    required this.draft,
    this.autoWeatherAfterLocate = false,
    bool Function()? isBusy,
  }) : _isBusy = isBusy ?? _never;

  static bool _never() => false;

  final WidgetRef _ref;
  final DiaryMetaDraftController draft;

  /// 定位成功且天气为空时顺带静默取一次天气。只在发布页开启：编辑旧日记
  /// 时重新定位，不该把今天的天气写进去。
  final bool autoWeatherAfterLocate;

  /// 页面忙碌（如正在写库）时不接受改层级等操作。
  final bool Function() _isBusy;

  final ValueNotifier<bool> locating = ValueNotifier<bool>(false);
  final ValueNotifier<bool> weatherLoading = ValueNotifier<bool>(false);
  final ValueNotifier<bool> importingCover = ValueNotifier<bool>(false);
  bool _disposed = false;

  /// 任一进行中状态变化时通知。
  late final Listenable activity = Listenable.merge(<Listenable>[
    locating,
    weatherLoading,
    importingCover,
  ]);

  /// 选择封面并拷贝到应用私有目录。
  ///
  /// 被替换的旧封面不在这里删除：它可能已写入草稿或数据库，进程在保存前
  /// 被杀会留下坏封面；无人引用后由 DiaryMediaCleanupService 回收。
  Future<void> pickCover(BuildContext context) async {
    if (importingCover.value) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    if (result == null || !context.mounted) return;

    final selectedPath = result.files.first.path?.trim();
    if (selectedPath == null || selectedPath.isEmpty) {
      _hint(context, context.l10n.autoT0088);
      return;
    }

    try {
      await setCoverFromFile(context, selectedPath);
    } finally {
      await DiaryMediaStorageService.discardPickerCopy(selectedPath);
    }
  }

  /// 把一张本地图片拷贝到封面私有目录并设为封面，成功返回 true。
  ///
  /// [sourcePath] 只读不删（可能是相册原图）；来源的临时副本由调用方清理。
  /// 正在导入另一张封面时直接返回 false。
  Future<bool> setCoverFromFile(BuildContext context, String sourcePath) async {
    if (importingCover.value) return false;
    _setFlag(importingCover, true);
    try {
      final importedPath = await DiaryCoverStorageService.importCover(
        sourcePath,
      );
      if (!context.mounted) {
        await DiaryCoverStorageService.deleteManagedCover(importedPath);
        return false;
      }
      draft.setCover(importedPath);
      return true;
    } catch (error) {
      debugPrint('Cover import failed: $error');
      if (context.mounted) {
        _hint(context, context.l10n.publishCoverImportFailed);
      }
      return false;
    } finally {
      _setFlag(importingCover, false);
    }
  }

  /// 清除封面；文件同样交给 DiaryMediaCleanupService 按引用回收。
  void clearCover() => draft.setCover(null);

  /// 内联新建标签（[runCreateTagFlow]），成功后自动选中；[initialName]
  /// 预填弹窗里的名称。
  Future<void> createTag(BuildContext context, {String? initialName}) async {
    final tagId = await runCreateTagFlow(
      context,
      _ref.read(appDatabaseProvider),
      initialName: initialName,
    );
    if (tagId == null || !context.mounted) return;
    draft.setTagSelected(tagId, true);
  }

  /// 改地址层级，同时记为新建日记的默认层级（必须在同步阶段读 ref）。
  void changePrecision(DiaryLocationPrecision precision) {
    if (locating.value || _isBusy()) return;
    unawaited(DiaryLocationPreference.remember(_ref, precision));
    draft.setPrecision(precision);
  }

  /// 平台支持且用户开启“自动获取地点与天气”时，才允许在定位或选用带坐标的
  /// 历史地点后静默请求实时天气。
  bool get _allowsAutoWeather =>
      AppPlatform.supportsAutoLocation &&
      _ref.read(diaryCreatePrefsProvider).autoLocation;

  /// 自动定位并逆地理解析，按当前层级回填地点。
  Future<void> resolveLocation(BuildContext context) async {
    if (_disposed ||
        !context.mounted ||
        locating.value ||
        !_allowsAutoWeather) {
      return;
    }
    // 用户可以在系统授权或地址解析期间改为手填或关闭自动查询。
    final previous = draft.locationText.text;
    bool current() =>
        !_disposed &&
        context.mounted &&
        _allowsAutoWeather &&
        draft.locationText.text == previous;
    _setFlag(locating, true);
    var located = false;
    try {
      final service = await _ref.read(locationResolverServiceProvider.future);
      if (!context.mounted || !current()) return;
      if (service == null) {
        throw LocationResolveException(
          type: LocationResolveErrorType.missingApiKey,
          message: context.l10n.autoT0204,
        );
      }
      final result = await service.resolveCurrentLocation();
      if (!current()) return;
      draft.applyResolvedLocation(result);
      located = true;
    } on LocationResolveException catch (error) {
      if (context.mounted && current()) {
        _hint(context, locationResolveHint(context.l10n, error.type));
      }
    } catch (error) {
      debugPrint('Location failed: ${error.runtimeType}');
      if (context.mounted && current()) {
        _hint(context, context.l10n.locationUnavailable);
      }
    } finally {
      _setFlag(locating, false);
    }
    if (located &&
        !_disposed &&
        context.mounted &&
        autoWeatherAfterLocate &&
        _allowsAutoWeather &&
        draft.value.weather == null) {
      await resolveWeather(context, silent: true);
    }
  }

  /// 选用一个用过的地点（[DiaryMetaDraftController.applyPlace]），代替一次
  /// 定位：带坐标的地点在发布页允许自动获取地点与天气、且天气还空着时顺带
  /// 静默取天气；关闭该开关后仍保留地点与坐标回填，但不发起天气网络请求。
  ///
  /// 正在定位时忽略：定位结果晚到会把刚选的地点覆盖掉。
  Future<void> selectPlace(BuildContext context, DiaryPlaceUsage place) async {
    if (locating.value) return;
    draft.applyPlace(place);
    if (place.hasCoordinates &&
        autoWeatherAfterLocate &&
        _allowsAutoWeather &&
        draft.value.weather == null) {
      await resolveWeather(context, silent: true);
    }
  }

  /// 按当前坐标请求实时天气并回填。
  ///
  /// [silent] 用于定位后的自动补天气：失败不打扰用户（手动点按钮时才提示）。
  Future<void> resolveWeather(
    BuildContext context, {
    bool silent = false,
  }) async {
    if (_disposed ||
        !context.mounted ||
        weatherLoading.value ||
        !_allowsAutoWeather) {
      return;
    }
    final latitude = draft.value.locationLatitude;
    final longitude = draft.value.locationLongitude;
    if (latitude == null || longitude == null) {
      if (!silent) _hint(context, context.l10n.autoT0092);
      return;
    }

    // 授权或网络回包期间可能切换历史地点、手输天气或离开编辑器。
    final previous = draft.weatherText.text;
    final place = draft.locationText.text;
    bool current() =>
        !_disposed &&
        context.mounted &&
        _allowsAutoWeather &&
        draft.value.locationLatitude == latitude &&
        draft.value.locationLongitude == longitude &&
        draft.locationText.text == place &&
        draft.weatherText.text == previous;
    _setFlag(weatherLoading, true);
    try {
      final service = await _ref.read(weatherServiceProvider.future);
      if (!context.mounted || !current()) return;
      if (service == null && AppPlatform.supportsPersonalWeather) {
        // 既有的定位后联动与选择历史地点都不能静默切换到另一家服务。
        if (silent) return;
        final weather = await requestPersonalWeather(
          context,
          latitude: latitude,
          longitude: longitude,
          stillCurrent: current,
        );
        if (weather != null && current()) draft.applyWeather(weather);
        return;
      }
      if (service == null) {
        throw QWeatherException(
          type: QWeatherErrorType.missingConfig,
          message: context.l10n.autoT0205,
        );
      }
      final settings = await _ref.read(settingsServiceProvider.future);
      if (!current()) return;
      final weather = await service.fetchNow(
        latitude: latitude,
        longitude: longitude,
        languageCode: settings.appLocaleCode,
      );
      if (current()) draft.applyWeather(weather);
    } on QWeatherException catch (error) {
      debugPrint('Weather fetch failed: ${error.type}');
      if (!silent && context.mounted && current()) {
        _hint(context, weatherResolveHint(context.l10n, error.type));
      }
    } catch (error) {
      debugPrint('Weather fetch failed: ${error.runtimeType}');
      if (!silent && context.mounted && current()) {
        _hint(context, context.l10n.weatherApiError);
      }
    } finally {
      _setFlag(weatherLoading, false);
    }
  }

  /// 页面销毁后异步收尾不再写已释放的通知器。
  void _setFlag(ValueNotifier<bool> flag, bool value) {
    if (!_disposed) flag.value = value;
  }

  /// 轻提示不等待关闭：等待会把 finally 里的 loading 复位拖后约 4 秒。
  void _hint(BuildContext context, String message) {
    if (!context.mounted) return;
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(content: Text(message)),
      ),
    );
  }

  void dispose() {
    _disposed = true;
    locating.dispose();
    weatherLoading.dispose();
    importingCover.dispose();
  }
}
