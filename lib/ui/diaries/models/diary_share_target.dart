import 'package:flutter/foundation.dart';

import '../../../core/services/diary_share_channel.dart';
import '../../../core/services/system_share.dart';

/// 分享文字里标签的写法。
enum DiaryShareTagStyle {
  /// `#标签`：多数应用（含小红书、微信、QQ）把它当普通文字或话题。
  hashtag,

  /// `#标签#`：微博话题必须首尾都有 `#`，否则不会识别成话题。
  weiboTopic;

  String format(String tagName) => switch (this) {
    DiaryShareTagStyle.hashtag => '#$tagName',
    DiaryShareTagStyle.weiboTopic => '#$tagName#',
  };
}

/// 分享面板里的分享目标。
///
/// 指定应用的目标只在 Android 上、且已安装时出现：原生侧按包名发出
/// `ACTION_SEND(_MULTIPLE)`，应用内有多个分享入口（如微信的“发送给朋友 /
/// 收藏”）时交给系统列出该应用自己的入口；指定了 [activityName] 的目标
/// （朋友圈）直达该入口，且只有该入口能接收分享时才出现。[system] 走系统
/// 分享面板，所有平台都可用。
///
/// 带图分享时，这些应用普遍忽略随图片一起传入的文字（`EXTRA_TEXT`），所以
/// 文字改为复制到剪贴板、由用户在发布页粘贴（Diarium 分享到微博的做法）；
/// 只分享文字时直接把文字发给目标应用。
enum DiaryShareTarget {
  /// 微博的发布页实测能带超过 9 张图，不在这里截断，交给微博自己处理。
  weibo(
    packageName: 'com.sina.weibo',
    maxImages: null,
    tagStyle: DiaryShareTagStyle.weiboTopic,
  ),
  xiaohongshu(packageName: 'com.xingin.xhs', requiresImages: true),
  wechat(packageName: 'com.tencent.mm'),

  /// 微信朋友圈的发布入口。微信 7.0 起它经 Intent 只接收单张图片、不接收
  /// 纯文字，随图传入的文案（`Kdescription`）也被忽略——文字照常走剪贴板。
  wechatMoments(
    packageName: 'com.tencent.mm',
    activityName: 'com.tencent.mm.ui.tools.ShareToTimeLineUI',
    maxImages: 1,
    requiresImages: true,
  ),
  qq(packageName: 'com.tencent.mobileqq'),

  /// QQ 空间独立应用（只装了 QQ 时不出现）。
  qzone(packageName: 'com.qzone'),
  system(packageName: null, maxImages: null);

  const DiaryShareTarget({
    required this.packageName,
    this.activityName,
    this.maxImages = 9,
    this.tagStyle = DiaryShareTagStyle.hashtag,
    this.requiresImages = false,
  });

  /// 目标应用包名；null 表示系统分享面板。
  final String? packageName;

  /// 直达的分享入口（Activity 类名）；null 表示交给应用自己的入口。
  final String? activityName;

  /// 单次最多带几张图（小红书、微信、QQ 按 9 张算，朋友圈 1 张）；null 表示
  /// 不限制。
  final int? maxImages;

  final DiaryShareTagStyle tagStyle;

  /// 是否必须带图：小红书的分享入口只接收图片或视频，纯文字发不过去。
  final bool requiresImages;

  /// 原生侧定位这个目标的方式；null 表示系统分享面板。
  DiaryShareComponent? get component => packageName == null
      ? null
      : (packageName: packageName!, activityName: activityName);

  /// 需要原生侧检测是否安装的应用目标。
  static List<DiaryShareTarget> get appTargets => values
      .where((DiaryShareTarget target) => target.packageName != null)
      .toList(growable: false);
}

/// 分享面板的用户选择，交由预览页执行（执行期间显示动作等待遮罩）。
@immutable
class DiaryShareRequest {
  /// 分享到 [target]：[text] 为空时只发图片，[images] 为空时只发文字。
  const DiaryShareRequest.toTarget(
    DiaryShareTarget this.target, {
    required this.text,
    required this.images,
    this.anchor,
  }) : action = DiaryShareAction.target;

  /// 只把文字复制到剪贴板。
  const DiaryShareRequest.copyText(this.text)
    : anchor = null,
      action = DiaryShareAction.copyText,
      target = null,
      images = const <String>[];

  /// 把勾选的图片保存到文件（没有系统分享的平台，如 Linux）。
  const DiaryShareRequest.saveImages(this.images)
    : anchor = null,
      action = DiaryShareAction.saveImages,
      target = null,
      text = '';

  /// 截取预览页生成长图后交给系统分享（桌面改为弹出保存对话框）。
  const DiaryShareRequest.longImage({this.anchor})
    : action = DiaryShareAction.longImage,
      target = null,
      text = '',
      images = const <String>[];

  /// 截取预览页生成长图后存进系统相册（只在有相册的手机上提供）。
  const DiaryShareRequest.saveLongImage()
    : anchor = null,
      action = DiaryShareAction.saveLongImage,
      target = null,
      text = '',
      images = const <String>[];

  final ShareAnchor? anchor;
  final DiaryShareAction action;
  final DiaryShareTarget? target;
  final String text;

  /// 已勾选的图片来源（正文中的写法：本地路径、http(s) 或 data URI），按
  /// 面板中的顺序排列，尚未按目标上限截断。
  final List<String> images;
}

enum DiaryShareAction { target, copyText, saveImages, longImage, saveLongImage }
