import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  test('iOS opens a single Flutter window scene from the main storyboard', () {
    final plist = XmlDocument.parse(
      File('ios/Runner/Info.plist').readAsStringSync(),
    ).rootElement.getElement('dict')!;
    final manifest = _value(plist, 'UIApplicationSceneManifest');
    expect(
      _value(manifest, 'UIApplicationSupportsMultipleScenes').name.local,
      'false',
    );

    final configurations = _value(manifest, 'UISceneConfigurations');
    final application = _value(
      configurations,
      'UIWindowSceneSessionRoleApplication',
    );
    final scene = application.findElements('dict').single;
    expect(_value(scene, 'UISceneClassName').innerText, 'UIWindowScene');
    expect(
      _value(scene, 'UISceneDelegateClassName').innerText,
      'FlutterSceneDelegate',
    );

    final storyboardName = _value(scene, 'UISceneStoryboardFile').innerText;
    final storyboard = XmlDocument.parse(
      File(
        'ios/Runner/Base.lproj/$storyboardName.storyboard',
      ).readAsStringSync(),
    ).rootElement;
    final initialViewId = storyboard.getAttribute('initialViewController');
    final initialView = storyboard
        .findAllElements('viewController')
        .singleWhere((view) => view.getAttribute('id') == initialViewId);
    expect(initialView.getAttribute('customClass'), 'FlutterViewController');
  });
}

XmlElement _value(XmlElement dictionary, String key) => dictionary
    .findElements('key')
    .singleWhere((entry) => entry.innerText == key)
    .nextElementSibling!;
