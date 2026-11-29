import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// R8 full mode 守卫：Jetpack Glance 的 `ActionCallback` 通过反射调用无参构造，
/// `glance-appwidget` 自带规则缺少成员块，导致发布包里 `<init>()` 被裁掉、桌面
/// 小组件交互静默失效；`GlanceAppWidget` 子类名也会被 `GlanceAppWidgetManager`
/// 持久化在 DataStore 中。确保 `android/app/proguard-rules.pro` 保留这两条规则。
void main() {
  test('proguard rules keep Glance ActionCallback constructors and widget names', () {
    final file = File('android/app/proguard-rules.pro');
    expect(file.existsSync(), isTrue);
    final raw = file.readAsStringSync();
    final activeLines = raw
        .split('\n')
        .map((String line) => line.trim())
        .where((String line) => line.isNotEmpty && !line.startsWith('#'))
        .join('\n');

    expect(
      activeLines,
      matches(
        RegExp(
          r'-keep\b[^\n]*androidx\.glance\.appwidget\.action\.ActionCallback\s*\{[^}]*public\s+<init>\(\)\s*;',
          multiLine: true,
        ),
      ),
      reason:
          'R8 full mode strips ActionCallback.<init>() unless kept explicitly.',
    );
    expect(
      activeLines,
      matches(
        RegExp(
          r'-keepnames\b[^\n]*androidx\.glance\.appwidget\.GlanceAppWidget\b',
          multiLine: true,
        ),
      ),
      reason:
          'GlanceAppWidgetManager persists GlanceAppWidget canonical names across upgrades.',
    );
  });
}
