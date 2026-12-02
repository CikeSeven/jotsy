import 'package:flutter/material.dart';

import '../../widgets/expressive_progress_bar.dart';

/// 下载与压缩进度条，复用公共 [ExpressiveProgressBar]。
class AppUpdateProgressBar extends StatelessWidget {
  const AppUpdateProgressBar({super.key, required this.value});

  /// 0–1。
  final double value;

  @override
  Widget build(BuildContext context) => ExpressiveProgressBar(value: value);
}
