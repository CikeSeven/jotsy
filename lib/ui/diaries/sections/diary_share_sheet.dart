import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/system_share.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../models/diary_share_content.dart';
import '../models/diary_share_options.dart';
import '../models/diary_share_target.dart';
import '../viewmodels/diary_share_messages.dart';
import '../widgets/diary_share_widgets.dart';
import '../widgets/diary_sheet_controls.dart';

/// 打开分享面板，返回用户选定的分享动作；关闭面板返回 null。
///
/// 面板只负责挑选：内容开关、勾选图片、选目标。真正的暂存图片、复制文字
/// 与拉起应用由预览页交给 `DiaryShareController` 执行，并在执行期间显示
/// 动作等待遮罩——面板关闭后才开始，遮罩与提示都落在预览页上。
///
/// [availableTargets] 为已安装的应用目标（检测完成前只显示系统分享与
/// 复制）；内容开关变化经 [onOptionsChanged] 交给调用方保存。
///
/// 没有系统分享的平台（Linux，[AppPlatform.supportsSystemFileShare] 为
/// false）不显示系统分享，改为“复制文字”与“保存图片…”；桌面的长图一项
/// 生成后弹出保存对话框，名称相应改为“保存为长图…”。有相册的手机
/// （[AppPlatform.savesImagesToGallery]）在长图下面另有“长图存到相册”，
/// 生成同一张长图直接存进系统相册，不经系统分享面板。
Future<DiaryShareRequest?> showDiaryShareSheet(
  BuildContext context, {
  required DiaryShareContent content,
  required DiaryShareOptions initialOptions,
  required ValueChanged<DiaryShareOptions> onOptionsChanged,
  required Future<Set<DiaryShareTarget>> availableTargets,
  bool longImage = true,
}) {
  return showAppModalBottomSheet<DiaryShareRequest>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    // 预览、开关、图片条与目标加起来常超过默认 9/16 屏高，按内容撑高，
    // 仍放不下时面板内滚动。
    isScrollControlled: true,
    // 底部面板默认滑入不读取系统“减少动态效果”；该模式下直接出现。
    sheetAnimationStyle: ExpressiveMotion.reduceMotion(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (BuildContext sheetContext) => DiaryShareSheet(
      content: content,
      initialOptions: initialOptions,
      onOptionsChanged: onOptionsChanged,
      availableTargets: availableTargets,
      longImage: longImage,
    ),
  );
}

class DiaryShareSheet extends StatefulWidget {
  const DiaryShareSheet({
    super.key,
    required this.content,
    required this.initialOptions,
    required this.onOptionsChanged,
    required this.availableTargets,
    this.longImage = true,
  });

  final DiaryShareContent content;
  final DiaryShareOptions initialOptions;
  final ValueChanged<DiaryShareOptions> onOptionsChanged;
  final Future<Set<DiaryShareTarget>> availableTargets;

  /// 是否提供“长图”与“长图存到相册”（“更多”一组）。阅读式编辑页没有可
  /// 截取的整页阅读视图，传 false 时整组不出现。
  final bool longImage;

  @override
  State<DiaryShareSheet> createState() => _DiaryShareSheetState();
}

class _DiaryShareSheetState extends State<DiaryShareSheet> {
  late DiaryShareOptions _options = widget.initialOptions;

  /// 默认勾选前 9 张：正好是微信、QQ 等应用的单次上限，多数情况下不用再调。
  late final Set<int> _selectedImages = <int>{
    for (var i = 0; i < widget.content.images.length && i < 9; i++) i,
  };

  DiaryShareContent get _content => widget.content;

  List<String> get _imagesToSend => !_options.includeImages
      ? const <String>[]
      : <String>[
          for (var i = 0; i < _content.images.length; i++)
            if (_selectedImages.contains(i)) _content.images[i],
        ];

  String _composeText(DiaryShareTagStyle tagStyle) {
    final l10n = context.l10n;
    return _content.composeText(
      _options,
      dateLabel: DateFormat.yMMMEd(
        l10n.localeName,
      ).format(_content.createdAt.toLocal()),
      tagStyle: tagStyle,
    );
  }

  void _updateOptions(DiaryShareOptions next) {
    if (next == _options) {
      return;
    }
    setState(() => _options = next);
    widget.onOptionsChanged(next);
  }

  void _toggleImage(int index) {
    setState(() {
      if (!_selectedImages.remove(index)) {
        _selectedImages.add(index);
      }
    });
  }

  void _shareTo(DiaryShareTarget target, {ShareAnchor? anchor}) {
    Navigator.of(context).pop(
      DiaryShareRequest.toTarget(
        target,
        anchor: anchor,
        text: _composeText(target.tagStyle),
        images: _imagesToSend,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final previewText = _composeText(DiaryShareTagStyle.hashtag);
    final images = _imagesToSend;
    final hasText = previewText.isNotEmpty;
    final hasImages = images.isNotEmpty;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.l,
          0,
          AppSpacing.l,
          AppSpacing.l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.diaryShareSheetTitle,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.m),
            DiaryShareTextPreview(text: previewText),
            const SizedBox(height: AppSpacing.l),
            DiarySheetSectionHeader(
              icon: FontAwesomeIcons.sliders,
              label: l10n.diaryShareContentSection,
            ),
            const SizedBox(height: AppSpacing.s),
            _buildOptionChips(l10n),
            AnimatedSize(
              duration: ExpressiveMotion.durationNonZero(
                context,
                ExpressiveMotion.medium,
              ),
              curve: ExpressiveMotion.effects,
              alignment: Alignment.topCenter,
              child: _options.includeImages && _content.images.isNotEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.m),
                      child: DiaryShareImagePicker(
                        images: _content.images,
                        selected: _selectedImages,
                        onToggle: _toggleImage,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            const SizedBox(height: AppSpacing.xl),
            DiarySheetSectionHeader(
              icon: FontAwesomeIcons.shareNodes,
              label: l10n.diaryShareTargetsSection,
            ),
            const SizedBox(height: AppSpacing.m),
            FutureBuilder<Set<DiaryShareTarget>>(
              future: widget.availableTargets,
              builder: (context, snapshot) => _buildTargets(
                l10n,
                installed: snapshot.data ?? const <DiaryShareTarget>{},
                hasText: hasText,
                hasImages: hasImages,
              ),
            ),
            if (widget.longImage) ...<Widget>[
              const SizedBox(height: AppSpacing.l),
              DiarySheetSectionHeader(
                icon: FontAwesomeIcons.ellipsis,
                label: l10n.diaryShareMoreSection,
              ),
              const SizedBox(height: AppSpacing.xs),
              Builder(
                builder: (tile) => ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s,
                  ),
                  leading: const FaIcon(FontAwesomeIcons.image, size: 16),
                  title: Text(
                    AppPlatform.isDesktop
                        ? l10n.diaryShareLongImageSave
                        : l10n.diaryShareLongImage,
                  ),
                  subtitle: Text(l10n.diaryShareLongImageSubtitle),
                  onTap: () => Navigator.of(context).pop(
                    DiaryShareRequest.longImage(
                      anchor: ShareAnchor.capture(tile),
                    ),
                  ),
                ),
              ),
              if (AppPlatform.savesImagesToGallery)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s,
                  ),
                  leading: const FaIcon(FontAwesomeIcons.download, size: 16),
                  title: Text(l10n.diaryShareLongImageToGallery),
                  subtitle: Text(l10n.diaryShareLongImageToGallerySubtitle),
                  onTap: () => Navigator.of(
                    context,
                  ).pop(const DiaryShareRequest.saveLongImage()),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// 只列出这篇日记里有内容的开关：没有标签就不显示“标签”，避免点了没反应。
  Widget _buildOptionChips(AppLocalizations l10n) {
    Widget chip(String label, bool value, DiaryShareOptions Function(bool) on) {
      return FilterChip(
        label: Text(label),
        selected: value,
        onSelected: (bool selected) => _updateOptions(on(selected)),
      );
    }

    return Wrap(
      spacing: AppSpacing.s,
      runSpacing: AppSpacing.s,
      children: <Widget>[
        if (_content.title.isNotEmpty)
          chip(
            l10n.diaryShareOptionTitle,
            _options.includeTitle,
            (v) => _options.copyWith(includeTitle: v),
          ),
        if (_content.body.isNotEmpty)
          chip(
            l10n.diaryShareOptionBody,
            _options.includeBody,
            (v) => _options.copyWith(includeBody: v),
          ),
        chip(
          l10n.diaryShareOptionDate,
          _options.includeDate,
          (v) => _options.copyWith(includeDate: v),
        ),
        if (_content.hasMoodWeather)
          chip(
            l10n.diaryShareOptionMoodWeather,
            _options.includeMoodWeather,
            (v) => _options.copyWith(includeMoodWeather: v),
          ),
        if (_content.location != null)
          chip(
            l10n.diaryShareOptionLocation,
            _options.includeLocation,
            (v) => _options.copyWith(includeLocation: v),
          ),
        if (_content.tagNames.isNotEmpty)
          chip(
            l10n.diaryShareOptionTags,
            _options.includeTags,
            (v) => _options.copyWith(includeTags: v),
          ),
        if (_content.images.isNotEmpty)
          chip(
            l10n.diaryShareOptionImages,
            _options.includeImages,
            (v) => _options.copyWith(includeImages: v),
          ),
      ],
    );
  }

  Widget _buildTargets(
    AppLocalizations l10n, {
    required Set<DiaryShareTarget> installed,
    required bool hasText,
    required bool hasImages,
  }) {
    final hasContent = hasText || hasImages;
    VoidCallback? tapFor(DiaryShareTarget target) {
      if (!hasContent || (target.requiresImages && !hasImages)) {
        return null;
      }
      return () => _shareTo(target);
    }

    final appTargets = DiaryShareTarget.appTargets.where(installed.contains);
    final needsImage = appTargets
        .where((DiaryShareTarget target) => target.requiresImages)
        .toList(growable: false);
    // 一行说明，按优先级取一条：为什么全部不可点 > 为什么某些目标不可点 >
    // 带图分享时文字去哪了。
    final String? hint;
    if (!hasContent) {
      hint = l10n.diaryShareNothingSelected;
    } else if (needsImage.isNotEmpty && !hasImages) {
      hint = needsImage.length == 1
          ? l10n.diaryShareRequiresImage(
              diaryShareTargetLabel(l10n, needsImage.single),
            )
          : l10n.diaryShareRequiresImageSeveral;
    } else if (hasText && hasImages && AppPlatform.supportsSystemFileShare) {
      // “带图时文字已复制”只对分享出去的情况成立；保存图片不动剪贴板。
      hint = l10n.diaryShareClipboardHint;
    } else {
      hint = null;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.m,
          children: <Widget>[
            for (final target in appTargets)
              DiaryShareTargetButton.forTarget(
                l10n,
                target,
                onTap: tapFor(target),
              ),
            if (AppPlatform.supportsSystemFileShare)
              Builder(
                builder: (button) => DiaryShareTargetButton.forTarget(
                  l10n,
                  DiaryShareTarget.system,
                  onTap: hasContent
                      ? () => _shareTo(
                          DiaryShareTarget.system,
                          anchor: ShareAnchor.capture(button),
                        )
                      : null,
                ),
              )
            else
              DiaryShareTargetButton(
                label: l10n.diaryShareSaveImages,
                icon: FontAwesomeIcons.download,
                onTap: hasImages
                    ? () => Navigator.of(
                        context,
                      ).pop(DiaryShareRequest.saveImages(_imagesToSend))
                    : null,
              ),
            DiaryShareTargetButton(
              label: l10n.diaryShareCopyText,
              icon: FontAwesomeIcons.copy,
              onTap: hasText
                  ? () => Navigator.of(context).pop(
                      DiaryShareRequest.copyText(
                        _composeText(DiaryShareTagStyle.hashtag),
                      ),
                    )
                  : null,
            ),
          ],
        ),
        AnimatedSwitcher(
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          switchInCurve: ExpressiveMotion.effects,
          switchOutCurve: ExpressiveMotion.exit,
          child: hint == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: ValueKey<String>(hint),
                  padding: const EdgeInsets.only(top: AppSpacing.m),
                  child: Text(
                    hint,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
