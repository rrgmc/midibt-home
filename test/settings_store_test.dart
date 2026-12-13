import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/app/settings_store.dart';
import 'package:midibt_home/detect/midi_signals.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SharedPreferencesSettingsStore Bud Pro name match', () {
    test('defaults to WIDI Bud Pro, also when stored blank', () async {
      SharedPreferences.setMockInitialValues({'midibt.device_name': 'Desk'});
      final store = SharedPreferencesSettingsStore();
      expect((await store.load()).budProNameMatch, kDefaultBudProName);

      SharedPreferences.setMockInitialValues({
        'midibt.device_name': 'Desk',
        'midibt.budpro_name_match': '  ',
      });
      expect((await store.load()).budProNameMatch, kDefaultBudProName);
    });

    test('round-trips a custom value', () async {
      SharedPreferences.setMockInitialValues({'midibt.device_name': 'Desk'});
      final store = SharedPreferencesSettingsStore();
      final loaded = await store.load();
      await store.save(loaded.copyWith(budProNameMatch: 'Acme Dongle'));
      expect((await store.load()).budProNameMatch, 'Acme Dongle');
    });
  });

  group('sanitizeDefaultHostname', () {
    test('rejects null, empty, and loopback placeholders', () {
      expect(sanitizeDefaultHostname(null), isNull);
      expect(sanitizeDefaultHostname(''), isNull);
      expect(sanitizeDefaultHostname('   '), isNull);
      expect(sanitizeDefaultHostname('localhost'), isNull);
      expect(sanitizeDefaultHostname('LOCALHOST'), isNull);
      expect(sanitizeDefaultHostname('localhost.local'), isNull);
      expect(sanitizeDefaultHostname('localhost.localdomain'), isNull);
      expect(sanitizeDefaultHostname('127.0.0.1'), isNull);
      expect(sanitizeDefaultHostname('::1'), isNull);
    });

    test('strips trailing .local and preserves real hostnames', () {
      expect(sanitizeDefaultHostname('Studio-Mac.local'), 'Studio-Mac');
      expect(sanitizeDefaultHostname('Studio-Mac.LOCAL'), 'Studio-Mac');
      expect(sanitizeDefaultHostname('  Workstation  '), 'Workstation');
      expect(sanitizeDefaultHostname('iPad'), 'iPad');
    });
  });
}
