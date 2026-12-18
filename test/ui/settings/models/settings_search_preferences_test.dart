import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/settings/models/settings_search_preferences.dart';

void main() {
  group('SettingsSearchPreferences', () {
    test('decodes null, empty, corrupt, and wrong-typed payloads safely', () {
      expect(
        SettingsSearchPreferences.decode(null),
        SettingsSearchPreferences.defaults,
      );
      expect(
        SettingsSearchPreferences.decode('   '),
        SettingsSearchPreferences.defaults,
      );
      expect(
        SettingsSearchPreferences.decode('{not-json'),
        SettingsSearchPreferences.defaults,
      );
      expect(
        SettingsSearchPreferences.decode('["array"]'),
        SettingsSearchPreferences.defaults,
      );
      expect(
        SettingsSearchPreferences.decode(
          '{"recent":[123,null,"  ","外观"]}',
        ).recent,
        const <String>['外观'],
      );
    });

    test(
      'remembers queries case-insensitively, deduplicates, and caps count',
      () {
        var prefs = SettingsSearchPreferences.defaults;
        prefs = prefs.remember('   ');
        expect(prefs.recent, isEmpty);

        for (var i = 1; i <= 10; i++) {
          prefs = prefs.remember('term $i');
        }
        expect(prefs.recent.length, SettingsSearchPreferences.maxRecent);
        expect(prefs.recent.first, 'term 10');
        expect(prefs.recent.last, 'term 3');

        prefs = prefs.remember('TERM 5');
        expect(prefs.recent.first, 'TERM 5');
        expect(
          prefs.recent.where((String q) => q.toLowerCase() == 'term 5').length,
          1,
        );
      },
    );

    test(
      'forgets a single query, clears all, and round-trips through JSON',
      () {
        final prefs = SettingsSearchPreferences.defaults
            .remember('玻璃')
            .remember('应用锁');
        final decoded = SettingsSearchPreferences.decode(prefs.encode());
        expect(decoded, prefs);

        final afterForget = decoded.forget('玻璃');
        expect(afterForget.recent, const <String>['应用锁']);
        expect(afterForget.clearRecent().recent, isEmpty);
      },
    );

    test('truncates overly long entries by runes safely', () {
      final longQuery = '字' * 100;
      final prefs = SettingsSearchPreferences.defaults.remember(longQuery);
      expect(
        prefs.recent.single.runes.length,
        SettingsSearchPreferences.maxEntryLength,
      );
    });
  });
}
