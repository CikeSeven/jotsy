import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/widgets/qweather_icon.dart';

class _CountingAssetBundle extends CachingAssetBundle {
  _CountingAssetBundle(this._delegate);

  final AssetBundle _delegate;
  final Map<String, int> loadCounts = <String, int>{};

  @override
  Future<ByteData> load(String key) {
    loadCounts[key] = (loadCounts[key] ?? 0) + 1;
    return _delegate.load(key);
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('weather icons follow the theme color (${brightness.name})', (
      tester,
    ) async {
      final theme = ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1E6586),
        brightness: brightness,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: QWeatherIcon(iconCode: '100')),
        ),
      );

      // 图标 SVG 保持固定默认解析主题，通过绘制阶段 ColorFilter 着色，
      // 既保证明暗主题下可见，又避免动态插值颜色反复触发 SVG 重载。
      final svgPicture = tester.widget<SvgPicture>(find.byType(SvgPicture));
      expect(
        svgPicture.colorFilter,
        ColorFilter.mode(theme.colorScheme.onSurfaceVariant, BlendMode.srcIn),
      );
      expect((svgPicture.bytesLoader as SvgAssetLoader).theme, isNull);
    });
  }

  testWidgets('an explicit color tints the icon via colorFilter', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: QWeatherIcon(iconCode: '100', fallbackColor: Color(0xFF123456)),
        ),
      ),
    );

    final svgPicture = tester.widget<SvgPicture>(find.byType(SvgPicture));
    expect(
      svgPicture.colorFilter,
      const ColorFilter.mode(Color(0xFF123456), BlendMode.srcIn),
    );
  });

  testWidgets(
    'interpolating icon color and shadows across frames loads the SVG only once',
    (tester) async {
      svg.cache.clear();
      final bundle = _CountingAssetBundle(rootBundle);
      const assetKey = 'assets/weather_icons/qweather/100.svg';

      for (var step = 0; step <= 12; step++) {
        final t = step / 12;
        final color = Color.lerp(const Color(0xFF334455), Colors.white, t)!;
        final shadows = t <= 0
            ? null
            : <Shadow>[
                Shadow(
                  color: Colors.black.withValues(alpha: 0.6 * t),
                  blurRadius: 1.5,
                ),
              ];
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: bundle,
            child: MaterialApp(
              home: Scaffold(
                body: QWeatherIcon(
                  iconCode: '100',
                  fallbackColor: color,
                  shadows: shadows,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(bundle.loadCounts[assetKey], 1);
    },
  );
}
