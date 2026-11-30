// M3 Expressive 有机多瓣形（9 瓣饼干盾牌 + 12 瓣缓转太阳完成徽章与心情彩纸）。
//
// 彩纸颜色取自 `DiaryMoodPalette` 与 `colorScheme`，不硬编码颜色或渐变；
// 系统开启“减少动画”时太阳不循环旋转、彩纸直接静止。

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/launch_brand_mark.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../diaries/models/diary_mood_palette.dart';

/// 9 瓣饼干形容器 + 居中图标（协议页顶部盾牌）。
class OnboardingCookieBadge extends StatelessWidget {
  const OnboardingCookieBadge({
    super.key,
    required this.icon,
    this.size = 68,
    this.iconSize = 26,
  });

  final FaIconData icon;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(
            size: Size.square(size),
            painter: _BlobPainter(
              lobes: 9,
              amplitude: 0.075,
              color: scheme.primaryContainer,
            ),
          ),
          FaIcon(icon, size: iconSize, color: scheme.onPrimaryContainer),
        ],
      ),
    );
  }
}

/// 完成页顶部的 12 瓣缓转太阳形 + 品牌笔记本图形 + 对勾徽章 + 心情彩纸迸发。
class OnboardingCelebrationBadge extends StatefulWidget {
  const OnboardingCelebrationBadge({super.key});

  @override
  State<OnboardingCelebrationBadge> createState() =>
      _OnboardingCelebrationBadgeState();
}

class _OnboardingCelebrationBadgeState extends State<OnboardingCelebrationBadge>
    with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.focusOrbitLoop,
  );
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.onboardingConfetti,
  );
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.onboardingBlobEntrance,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = ExpressiveMotion.reduceMotion(context);
    if (reduce) {
      _spin.stop();
      _entrance.value = 1;
      _burst.value = 1;
    } else {
      if (!_spin.isAnimating) {
        _spin.repeat();
      }
      if (!_entrance.isAnimating && !_entrance.isCompleted) {
        _entrance.forward();
      }
      if (!_burst.isAnimating && !_burst.isCompleted) {
        _burst.forward();
      }
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _burst.dispose();
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final palette = DiaryMoodPalette.defaults;
    final confettiColors = <Color>[
      scheme.primary,
      palette.accentForSlot(4, brightness),
      palette.accentForSlot(6, brightness),
      palette.accentForSlot(2, brightness),
      scheme.tertiary,
      palette.accentForSlot(1, brightness),
      palette.accentForSlot(7, brightness),
      palette.accentForSlot(3, brightness),
    ];

    return SizedBox(
      width: 170,
      height: 170,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedBuilder(
            animation: _burst,
            builder: (BuildContext context, Widget? child) {
              if (_burst.value >= 0.99) return const SizedBox.shrink();
              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: _buildConfetti(confettiColors, _burst.value),
              );
            },
          ),
          AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[_entrance, _spin]),
            builder: (BuildContext context, Widget? child) {
              final scale = Curves.easeOutBack.transform(_entrance.value);
              return Transform.scale(
                scale: scale.clamp(0.0, 1.2),
                child: Transform.rotate(
                  angle: _spin.value * math.pi * 2,
                  child: child,
                ),
              );
            },
            child: CustomPaint(
              size: const Size.square(150),
              painter: _BlobPainter(
                lobes: 12,
                amplitude: 0.045,
                color: scheme.primaryContainer,
              ),
            ),
          ),
          const LaunchBrandMark(),
          Positioned(
            right: 14,
            bottom: 14,
            child: ScaleTransition(
              scale: CurvedAnimation(
                parent: _entrance,
                curve: const Interval(0.45, 1.0, curve: Curves.easeOutBack),
              ),
              child: Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surface, width: 4),
                ),
                child: FaIcon(
                  FontAwesomeIcons.check,
                  size: 18,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildConfetti(List<Color> colors, double rawT) {
    final posT = Curves.easeOutCubic.transform(rawT);
    final opacity = rawT < 0.55 ? 1.0 : (1 - (rawT - 0.55) / 0.45);
    return List<Widget>.generate(18, (int i) {
      final ang = (i / 18) * math.pi * 2 + ((i * 7) % 5) * 0.06;
      final dist = (108 + ((i * 37) % 56)) * posT;
      final shape = i % 3;
      final w = shape == 2 ? 14.0 : (shape == 1 ? 10.0 : 9.0);
      final h = shape == 2 ? 6.0 : w;
      return Transform.translate(
        offset: Offset(math.cos(ang) * dist, math.sin(ang) * dist * 0.85 + 16),
        child: Transform.rotate(
          angle: (3.2 + i * 0.55) * posT,
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Container(
              width: w,
              height: h,
              decoration: BoxDecoration(
                color: colors[i % colors.length],
                shape: shape == 0 ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: shape == 0 ? null : BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _BlobPainter extends CustomPainter {
  const _BlobPainter({
    required this.lobes,
    required this.amplitude,
    required this.color,
  });

  final int lobes;
  final double amplitude;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final path = Path();
    const steps = 160;
    for (var i = 0; i <= steps; i += 1) {
      final a = (i / steps) * math.pi * 2;
      final r =
          radius * (1 - amplitude) + radius * amplitude * math.cos(lobes * a);
      final x = center.dx + r * math.cos(a - math.pi / 2);
      final y = center.dy + r * math.sin(a - math.pi / 2);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BlobPainter oldDelegate) =>
      oldDelegate.lobes != lobes ||
      oldDelegate.amplitude != amplitude ||
      oldDelegate.color != color;
}
