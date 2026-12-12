import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/app/settings_store.dart';

void main() {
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
