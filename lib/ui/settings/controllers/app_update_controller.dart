import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/settings_service.dart';
import '../models/app_update_state.dart';

/// 当前时间；测试覆盖它来验证自动检查间隔。
final appUpdateClockProvider = Provider<DateTime Function()>(
  (Ref ref) => DateTime.now,
);

/// 应用更新流程，全局单例：离开更新页后下载继续，关于页与设置页的入口
/// 随时显示进度与“有新版本”标记。
final appUpdateControllerProvider =
    NotifierProvider<AppUpdateController, AppUpdateState>(
      AppUpdateController.new,
    );

/// 应用更新的业务编排（不构建 UI）。
///
/// 输入：[AppUpdateService] 的单步操作与 [SettingsService] 里的本机偏好；
/// 输出：[AppUpdateState]；副作用：读写偏好、缓存目录里的安装包、拉起系统
/// 安装器与设置页。
///
/// 流程（阶段见 [AppUpdatePhase]）：
/// - 检查：按偏好排好线路后查询最新版本，记下检查时间与可用线路；有新版本
///   时挑选本机 ABI 的安装包，若之前已下载并校验过则直接进入待安装；随后
///   清理已安装版本留下的旧安装包；
/// - 下载：自动线路先测速择优，指定线路则不测速；进度节流后写入状态；取消
///   回到“有新版本”并保留进度（`.part` 留着，下次续传）；下载完成后校验
///   SHA-256 与签名，通过即拉起系统安装器；
/// - 安装：Android 8+ 未允许“安装未知应用”时停在待授权，用户从系统设置
///   返回（[handleAppResumed]）后自动继续，不需要再点一次。
/// - 桌面（Windows / Linux，[AppUpdateState.desktopTarget]）：检查同上，有新
///   版本时只挑出本平台的安装包（[AppUpdateRelease.desktopAssetFor]），不下载、
///   不安装；界面经 [desktopDownloadUri] 在浏览器里打开它的下载地址。
/// 所有异步回调写状态前检查 `ref.mounted`。同一时间只允许一个检查或下载，
/// 忙碌时的重复调用直接忽略。
/// 自动检查一次执行的网络结果，供调度器决定是否安排退避重试或保留冷启动补查。
enum AppUpdateAutoCheckOutcome {
  /// 已成功完成检查，或无需检查（开关关闭、平台不支持、未到间隔、正在下载等）。
  settled,

  /// 静默网络检查失败（超时 / 断网 / 镜像异常），应安排有限次退避重试。
  failed,

  /// 静默检查被取消（例如应用切到后台），不安排当前重试，下次回到前台可再查。
  cancelled,
}

class AppUpdateController extends Notifier<AppUpdateState> {
  /// 检测到新版本已发布但安装包仍在 CI 上传中时，允许更快再次自动检查的间隔。
  static const Duration uploadingRecheckInterval = Duration(minutes: 10);

  AppUpdateCancelToken? _checkToken;
  AppUpdateCancelToken? _downloadToken;
  bool _checkIsSilent = false;
  bool _preferencesLoaded = false;
  bool _checkedInSession = false;
  DateTime? _uploadingDetectedAt;
  AppUpdateAutoCheckOutcome _lastAutoCheckOutcome =
      AppUpdateAutoCheckOutcome.settled;

  /// 本次进程内已弹过提示或在更新页查看过的版本：“以后再说”之后不再反复
  /// 弹出，下次冷启动再提示。
  final Set<String> _promptedVersions = <String>{};

  /// 最近一次 [autoCheck] 的网络执行结果。
  AppUpdateAutoCheckOutcome get lastAutoCheckOutcome => _lastAutoCheckOutcome;

  @override
  AppUpdateState build() {
    // 重建时状态回到默认偏好，须重新从设置读取并清空会话内临时标记。
    _preferencesLoaded = false;
    _checkIsSilent = false;
    _checkedInSession = false;
    _uploadingDetectedAt = null;
    _lastAutoCheckOutcome = AppUpdateAutoCheckOutcome.settled;
    _promptedVersions.clear();
    ref.onDispose(() {
      _checkToken?.cancel();
      _downloadToken?.cancel();
    });
    final supportsInAppInstall =
        AppPlatform.supportsInAppInstall && _service.supportsInAppInstall;
    return AppUpdateState(
      supportsInAppInstall: supportsInAppInstall,
      desktopTarget: supportsInAppInstall ? null : _desktopTargetOf(),
    );
  }

  /// 按目标平台（`AppPlatform`，测试可经 `debugDefaultTargetPlatformOverride`
  /// 切换）推出桌面平台；macOS 等没有发布安装包的平台为 null。
  static AppUpdateDesktopTarget? _desktopTargetOf() => AppPlatform.isWindows
      ? AppUpdateDesktopTarget.windows
      : AppPlatform.isLinux
      ? AppUpdateDesktopTarget.linux
      : null;

  /// 桌面平台“前往下载”打开的地址：本平台安装包经首选线路（自动时即本次
  /// 检查最先响应的线路，见 [AppUpdateSource.ordered]）的下载地址；新版本里
  /// 没有本平台安装包时为它的发布页面。浏览器自己下载，所以不测速、不续传。
  Uri desktopDownloadUri() {
    final asset = state.desktopAsset;
    if (asset == null) {
      return state.release?.pageUrl ?? AppUpdateEndpoints.latestReleasePage;
    }
    return AppUpdateSource.ordered(state.preferences).first.wrap(asset.url);
  }

  AppUpdateService get _service => ref.read(appUpdateServiceProvider);

  DateTime _now() => ref.read(appUpdateClockProvider)();

  Future<AppUpdatePreferences> loadPreferences() async {
    final settings = await ref.read(settingsServiceProvider.future);
    final preferences = AppUpdatePreferences.decode(
      settings.appUpdatePreferencesRaw,
    );
    _preferencesLoaded = true;
    if (ref.mounted && preferences != state.preferences) {
      state = state.copyWith(preferences: preferences);
    }
    return preferences;
  }

  Future<AppUpdatePreferences> _ensurePreferences() async =>
      _preferencesLoaded ? state.preferences : loadPreferences();

  /// 以状态里的最新偏好为基础修改并保存，避免并发的修改（下载中记录可用
  /// 线路、用户同时切换开关）互相覆盖。保存失败只影响下次启动，不打断流程。
  Future<void> _updatePreferences(
    AppUpdatePreferences Function(AppUpdatePreferences current) change,
  ) async {
    final next = change(await _ensurePreferences());
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(preferences: next);
    try {
      final settings = await ref.read(settingsServiceProvider.future);
      await settings.setAppUpdatePreferencesRaw(next.encode());
    } catch (_) {
      // 偏好写入失败（存储异常）时保留内存中的值，下次修改再写。
    }
  }

  /// 检查更新。[silent] 用于自动检查：过程不切到“检查中”（更新页开着时
  /// 不闪烁、操作按钮不消失），失败时保持原状态，不在入口上显示“检查失败”
  /// 打扰用户；只有拿到结果才更新状态。
  ///
  /// 手动检查（`silent: false`）到来时若正有静默检查卡在半路，立即取消
  /// 静默检查并由手动检查接管，避免设置页无响应。
  Future<void> check({
    required String languageCode,
    bool silent = false,
  }) async {
    await _runCheck(languageCode: languageCode, silent: silent);
  }

  /// 取消进行中的静默自动检查（例如应用切到后台时断开可能挂起的连接，避免
  /// 回到前台后阻挡新一轮检查）。绝不影响用户手动检查或下载。
  void cancelSilentCheck() {
    if (_checkToken != null && _checkIsSilent) {
      _checkToken!.cancel();
    }
  }

  Future<AppUpdateAutoCheckOutcome> _runCheck({
    required String languageCode,
    required bool silent,
  }) async {
    if (!silent && _checkToken != null && _checkIsSilent) {
      // 用户主动发起检查：直接接管挂起中的静默检查。
      _checkToken!.cancel();
      _checkToken = null;
      _checkIsSilent = false;
    }
    if (state.busy || _checkToken != null) {
      return AppUpdateAutoCheckOutcome.settled;
    }
    final previous = state;
    final token = _checkToken = AppUpdateCancelToken();
    _checkIsSilent = silent;
    if (!silent) {
      state = state.copyWith(
        phase: AppUpdatePhase.checking,
        failure: () => null,
      );
    }
    try {
      final service = _service;
      final installed = await service.installedApp();
      // 只查版本的平台即使首次检查断网，也应能看到本机版本。
      if (!silent && !previous.supportsPackageUpdates && ref.mounted) {
        state = state.copyWith(installed: installed);
      }
      final preferences = await _ensurePreferences();
      final outcome = await service.fetchLatest(
        sources: AppUpdateSource.ordered(preferences),
        languageCode: languageCode,
        cancelToken: token,
      );
      final checkedAt = _now();
      await _updatePreferences(
        (current) => current.copyWith(
          lastCheckedAt: checkedAt,
          lastGoodSourceId: outcome.source.id,
        ),
      );
      final release = outcome.release;
      if (release == null) {
        _uploadingDetectedAt = checkedAt;
      } else {
        _checkedInSession = true;
        _uploadingDetectedAt = null;
      }
      // 静默检查期间用户已经开始了别的操作（如点了下载）：不覆盖其状态。
      bool superseded() => silent && state.phase != previous.phase;
      // release 为 null：最新的 Release 刚发布、安装包还没传完，等到能下载
      // 才算新版本，此前与已是最新相同。
      if (release == null || !release.version.isNewerThan(installed.version)) {
        if (!ref.mounted || superseded()) {
          return AppUpdateAutoCheckOutcome.settled;
        }
        state = state.copyWith(
          phase: AppUpdatePhase.upToDate,
          installed: installed,
          release: () => release,
          asset: () => null,
          desktopAsset: () => null,
          progress: () => null,
          apkPath: () => null,
          checkedAt: checkedAt,
          pendingAutoPrompt: false,
        );
        unawaited(service.cleanUp(installed: installed.version));
        return AppUpdateAutoCheckOutcome.settled;
      }
      // 空 ABI 也可能匹配通用 APK，非 Android 不应查找缓存或进入待安装阶段。
      final asset = previous.supportsInAppInstall
          ? release.assetFor(await service.supportedAbis())
          : null;
      final downloaded = asset == null
          ? null
          : await service.findDownloaded(release, asset);
      if (!ref.mounted || superseded()) {
        return AppUpdateAutoCheckOutcome.settled;
      }
      if (!silent) {
        // 手动检查已在更新页直接呈现新版本，返回首页后不再重复弹自动提示。
        _promptedVersions.add(release.version.toString());
      }
      final sameDownload =
          previous.release?.version == release.version &&
          previous.asset?.name == asset?.name;
      state = state.copyWith(
        phase: downloaded == null
            ? AppUpdatePhase.available
            : AppUpdatePhase.readyToInstall,
        installed: installed,
        release: () => release,
        asset: () => asset,
        desktopAsset: () {
          final target = state.desktopTarget;
          return target == null ? null : release.desktopAssetFor(target);
        },
        progress: () => sameDownload ? previous.progress : null,
        apkPath: () => downloaded?.path,
        checkedAt: checkedAt,
        pendingAutoPrompt: silent ? state.pendingAutoPrompt : false,
      );
      unawaited(service.cleanUp(installed: installed.version, keep: release));
      return AppUpdateAutoCheckOutcome.settled;
    } catch (error) {
      final kind = error is AppUpdateException
          ? error.kind
          : AppUpdateFailureKind.network;
      final cancelled =
          kind == AppUpdateFailureKind.cancelled || token.isCancelled;
      // 静默检查没有改动过状态，失败或取消时保持原样。
      if (!ref.mounted || silent) {
        return cancelled
            ? AppUpdateAutoCheckOutcome.cancelled
            : AppUpdateAutoCheckOutcome.failed;
      }
      if (cancelled) {
        state = previous.copyWith(preferences: state.preferences);
        return AppUpdateAutoCheckOutcome.cancelled;
      }
      state = state.copyWith(
        phase: AppUpdatePhase.failed,
        failure: () => AppUpdateFailure(kind, AppUpdateStage.check),
      );
      return AppUpdateAutoCheckOutcome.failed;
    } finally {
      if (identical(_checkToken, token)) {
        _checkToken = null;
        _checkIsSilent = false;
      }
    }
  }

  /// 当前状态是否包含一个可自动提示的新版本（未被跳过且本进程尚未提示）。
  bool _canAutoPrompt(AppUpdateState current) =>
      current.hasUpdate &&
      !current.isSkipped &&
      !_promptedVersions.contains(current.release!.version.toString()) &&
      (current.phase == AppUpdatePhase.available ||
          current.phase == AppUpdatePhase.readyToInstall);

  Future<void> _cleanUpQuietly() async {
    try {
      final service = _service;
      final installed = await service.installedApp();
      await service.cleanUp(installed: installed.version);
    } catch (_) {
      // 清理只是回收缓存，读不到本机版本时下次再清。
    }
  }

  /// 自动检查（冷启动、回到前台与前台定时）：
  /// - [coldStart] 为 true 且本进程尚未成功完成检查时，只要用户开启了自动
  ///   检查即发起请求，不被上次进程的检查间隔挡住；
  /// - 非冷启动（或本进程已检查过）时，距上次成功检查不足
  ///   [AppUpdatePreferences.autoCheckInterval] 不重复请求（若上次发现新版本
  ///   安装包仍在上传中，则按 [uploadingRecheckInterval] 更快重试）；
  /// - 正在下载、校验或已有待安装安装包时不打扰；
  /// - 发现（或内存里已有）未被跳过且本次进程尚未提示的新版本时，置
  ///   [AppUpdateState.pendingAutoPrompt] 为 true 并返回该版本，由首页宿主
  ///   在首页位于栈顶且未上锁时弹出提示面板。
  ///
  /// 只在 Android 与桌面（Windows / Linux）进行：Release 发布这几个平台的
  /// 安装包，其他平台提示了也无从更新。桌面的提示改为“前往下载”。
  Future<AppUpdateRelease?> autoCheck({
    required String languageCode,
    bool coldStart = false,
  }) async {
    _lastAutoCheckOutcome = AppUpdateAutoCheckOutcome.settled;
    if (!state.supportsPackageUpdates) {
      return null;
    }
    final preferences = await _ensurePreferences();
    if (!preferences.autoCheck) {
      if (ref.mounted && state.pendingAutoPrompt) {
        state = state.copyWith(pendingAutoPrompt: false);
      }
      await _cleanUpQuietly();
      return null;
    }
    if (state.busy ||
        _checkToken != null ||
        state.phase == AppUpdatePhase.readyToInstall) {
      await _cleanUpQuietly();
      return null;
    }
    final now = _now();
    final uploadingAt = _uploadingDetectedAt;
    final uploadingDue =
        uploadingAt != null &&
        (now.difference(uploadingAt) >= uploadingRecheckInterval ||
            uploadingAt.isAfter(now));
    final shouldFetch =
        (coldStart && !_checkedInSession) ||
        uploadingDue ||
        preferences.shouldAutoCheck(now);
    if (!shouldFetch) {
      await _cleanUpQuietly();
      if (ref.mounted && _canAutoPrompt(state)) {
        if (!state.pendingAutoPrompt) {
          state = state.copyWith(pendingAutoPrompt: true);
        }
        return state.release;
      }
      return null;
    }
    _lastAutoCheckOutcome = await _runCheck(
      languageCode: languageCode,
      silent: true,
    );
    final current = state;
    if (!ref.mounted || !_canAutoPrompt(current)) {
      return null;
    }
    if (!current.pendingAutoPrompt) {
      state = current.copyWith(pendingAutoPrompt: true);
    }
    return current.release;
  }

  /// 记下已为 [release] 弹出过提示或在更新页查看过（本次进程内不再自动提示）。
  void markPrompted(AppUpdateRelease release) {
    _promptedVersions.add(release.version.toString());
    if (ref.mounted && state.pendingAutoPrompt) {
      state = state.copyWith(pendingAutoPrompt: false);
    }
  }

  Future<void> download() async {
    final release = state.release;
    final asset = state.asset;
    final installed = state.installed;
    if (release == null || asset == null || installed == null || state.busy) {
      return;
    }
    final preferences = await _ensurePreferences();
    final token = _downloadToken = AppUpdateCancelToken();
    _promptedVersions.add(release.version.toString());
    state = state.copyWith(
      phase: AppUpdatePhase.downloading,
      failure: () => null,
      awaitingInstallPermission: false,
      pendingAutoPrompt: false,
    );
    try {
      final service = _service;
      final file = await service.download(
        release: release,
        asset: asset,
        sources: AppUpdateSource.ordered(preferences),
        // 用户指定了线路就照用，不再测速改顺序。
        probe: preferences.sourceId == AppUpdatePreferences.autoSource,
        cancelToken: token,
        onProgress: (progress) {
          if (ref.mounted && state.phase == AppUpdatePhase.downloading) {
            state = state.copyWith(progress: () => progress);
          }
        },
        onSourceSucceeded: (source) => unawaited(
          _updatePreferences(
            (current) => current.copyWith(lastGoodSourceId: source.id),
          ),
        ),
      );
      if (!ref.mounted) return;
      state = state.copyWith(phase: AppUpdatePhase.verifying);
      await service.verifyInstallable(file, installed);
      if (!ref.mounted) return;
      state = state.copyWith(
        phase: AppUpdatePhase.readyToInstall,
        apkPath: () => file.path,
      );
      await install();
    } catch (error) {
      if (!ref.mounted) return;
      final kind = error is AppUpdateException
          ? error.kind
          : AppUpdateFailureKind.network;
      if (kind == AppUpdateFailureKind.cancelled) {
        state = state.copyWith(phase: AppUpdatePhase.available);
        return;
      }
      // 校验或签名不符时已删除文件，进度不再有意义。
      final discarded =
          kind == AppUpdateFailureKind.integrity ||
          kind == AppUpdateFailureKind.signatureMismatch ||
          kind == AppUpdateFailureKind.notNewer;
      state = state.copyWith(
        phase: AppUpdatePhase.failed,
        failure: () => AppUpdateFailure(kind, AppUpdateStage.download),
        progress: discarded ? () => null : null,
      );
    } finally {
      if (identical(_downloadToken, token)) {
        _downloadToken = null;
      }
    }
  }

  void cancelDownload() => _downloadToken?.cancel();

  /// 打开系统安装器；未授权“安装未知应用”时停在待授权。
  Future<void> install() async {
    final path = state.apkPath;
    if (path == null || state.phase != AppUpdatePhase.readyToInstall) {
      return;
    }
    final service = _service;
    if (!await service.canRequestPackageInstalls()) {
      if (ref.mounted) {
        state = state.copyWith(awaitingInstallPermission: true);
      }
      return;
    }
    try {
      final opened = await service.install(path);
      if (!ref.mounted) return;
      state = opened
          ? state.copyWith(awaitingInstallPermission: false)
          : _installFailed();
    } on PlatformException catch (error) {
      if (!ref.mounted) return;
      state = error.code == 'permission_required'
          ? state.copyWith(awaitingInstallPermission: true)
          : _installFailed();
    }
  }

  AppUpdateState _installFailed() => state.copyWith(
    phase: AppUpdatePhase.failed,
    failure: () => const AppUpdateFailure(
      AppUpdateFailureKind.installUnavailable,
      AppUpdateStage.install,
    ),
  );

  /// 打开“安装未知应用”设置；打不开时返回 false（界面提示手动前往）。
  Future<bool> openInstallPermissionSettings() =>
      _service.openInstallPermissionSettings();

  /// 应用回到前台：若正等待安装授权且用户已允许，自动继续安装。
  Future<void> handleAppResumed() async {
    if (!state.awaitingInstallPermission ||
        state.phase != AppUpdatePhase.readyToInstall) {
      return;
    }
    if (await _service.canRequestPackageInstalls() && ref.mounted) {
      state = state.copyWith(awaitingInstallPermission: false);
      await install();
    }
  }

  /// 按失败所在的步骤重试。
  Future<void> retry({required String languageCode}) async {
    switch (state.failure?.stage) {
      case AppUpdateStage.download:
        await download();
      case AppUpdateStage.install:
        state = state.copyWith(
          phase: AppUpdatePhase.readyToInstall,
          failure: () => null,
        );
        await install();
      case AppUpdateStage.check || null:
        await check(languageCode: languageCode);
    }
  }

  Future<void> skipCurrentVersion() async {
    final release = state.release;
    if (release == null) {
      return;
    }
    if (ref.mounted && state.pendingAutoPrompt) {
      state = state.copyWith(pendingAutoPrompt: false);
    }
    await _updatePreferences(
      (current) =>
          current.copyWith(skippedVersion: () => release.version.toString()),
    );
  }

  Future<void> setAutoCheck(bool enabled) async {
    if (!enabled) {
      cancelSilentCheck();
      if (ref.mounted && state.pendingAutoPrompt) {
        state = state.copyWith(pendingAutoPrompt: false);
      }
    }
    await _updatePreferences((current) => current.copyWith(autoCheck: enabled));
  }

  /// 设置下载线路；[customMirror] 为新填写的自定义镜像前缀（已校验），为
  /// null 时保留原值，切到其他线路后还能切回来。
  Future<void> setSource(String sourceId, {String? customMirror}) =>
      _updatePreferences(
        (current) => current.copyWith(
          sourceId: sourceId,
          customMirror: () => customMirror ?? current.customMirror,
        ),
      );
}
