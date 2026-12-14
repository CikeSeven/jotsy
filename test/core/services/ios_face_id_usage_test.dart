import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/l10n/app_languages.dart';
import 'package:xml/xml.dart';

const _key = 'NSFaceIDUsageDescription';

void main() {
  test('iOS has a Face ID purpose even without a matching localization', () {
    final plist = XmlDocument.parse(
      File('ios/Runner/Info.plist').readAsStringSync(),
    ).rootElement.getElement('dict')!;
    final usage = plist
        .findElements('key')
        .singleWhere((key) => key.innerText == _key)
        .nextElementSibling!;
    expect(usage.name.local, 'string');
    expect(usage.innerText.trim(), isNotEmpty);
    expect(usage.innerText, _localizedPurpose(appFallbackLanguageCode));
  });

  test('Runner includes a localized Face ID purpose for each app language', () {
    final project = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    final purposes = <String>{};
    for (final language in appLanguages) {
      final region = language.code == 'zh' ? 'zh-Hans' : language.code;
      expect(project, contains('$region.lproj/InfoPlist.strings'));
      final purpose = _localizedPurpose(region);
      expect(purpose, isNotEmpty, reason: region);
      expect(purposes.add(purpose), isTrue, reason: 'Duplicate text: $region');
    }
    expect(project, contains('InfoPlist.strings in Resources'));
  });
}

// 系统授权弹窗由 iOS 读取原生资源，不能用 Flutter 的 ARB 代替。
String _localizedPurpose(String region) {
  final file = File('ios/Runner/$region.lproj/InfoPlist.strings');
  final entry = RegExp(
    '"$_key"'
    r'\s*=\s*"([^"]*)"\s*;',
  );
  final matches = entry.allMatches(file.readAsStringSync());
  expect(matches, hasLength(1), reason: file.path);
  return matches.single.group(1)!.trim();
}
