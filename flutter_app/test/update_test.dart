import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spraywall/database/database.dart';
import 'package:spraywall/update/app_update.dart';

import 'helpers/app.dart';
import 'helpers/test_db.dart';

/// Check for updates: reading GitHub's answer, comparing versions, and the
/// Settings tile over a fake GitHub and installer.
void main() {
  group('isNewer', () {
    test('compares by numbers, not as text', () {
      expect(isNewer('1.10.0', '1.9.2'), isTrue);
      expect(isNewer('1.2.1',  '1.2.0'), isTrue);
      expect(isNewer('2.0.0',  '1.99.99'), isTrue);
      expect(isNewer('1.2.0',  '1.2.0'), isFalse);
      expect(isNewer('1.1.3',  '1.2.0'), isFalse);
    });

    test('a missing part is a zero, and a suffix does not count', () {
      expect(isNewer('1.2',    '1.2.0'), isFalse);
      expect(isNewer('1.2.1',  '1.2'),   isTrue);
      expect(isNewer('1.2.0',  '1.2.0-preview'), isFalse);
      expect(isNewer('1.2.1',  '1.2.0-preview'), isTrue);
      expect(isNewer('1.2.0+7', '1.2.0+6'), isFalse);
    });
  });

  group('parseRelease', () {
    const body = '''
      {"tag_name": "v1.3.0",
       "html_url": "https://github.com/olaks/spraywall/releases/tag/v1.3.0",
       "assets": [
         {"name": "spraywall-linux-v1.3.0.zip",
          "browser_download_url": "https://example.com/linux.zip"},
         {"name": "spraywall-v1.3.0.apk",
          "browser_download_url": "https://example.com/app.apk"}]}''';

    test('takes the version from the tag, and the APK among the assets', () {
      final r = parseRelease(body);
      expect(r.version, '1.3.0');
      expect(r.page.toString(),
          'https://github.com/olaks/spraywall/releases/tag/v1.3.0');
      expect(r.apk.toString(), 'https://example.com/app.apk');
    });

    test('a release without an APK has none', () {
      final r = parseRelease(
          '{"tag_name": "1.3.0", "html_url": "https://x", "assets": []}');
      expect(r.version, '1.3.0');
      expect(r.apk, isNull);
    });
  });

  group('Settings', () {
    late AppDatabase db;
    setUp(() => db = openTestDb());
    tearDown(() => db.close());

    final tile = find.byKey(const ValueKey('check-for-updates'));
    final offer = find.byKey(const ValueKey('update-available'));

    Future<void> check(WidgetTester tester, FakeUpdater updater) async {
      await pumpApp(tester, db, updater: updater);
      await goTo(tester, '/settings');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(find.text('Version ${updater.build.version}'), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    testApp('on the latest version it says so and offers nothing',
        (tester) async {
      final updater = FakeUpdater();
      await check(tester, updater);
      expect(find.text('Version 1.2.0 is the latest'), findsOneWidget);
      expect(offer, findsNothing);
    });

    testApp('a newer release is downloaded and installed on Update',
        (tester) async {
      final updater = FakeUpdater(release: fakeRelease('1.3.0'));
      await check(tester, updater);
      expect(find.text('Version 1.3.0 is available'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(updater.installed.single.version, '1.3.0');
      expect(find.text('Updating'), findsNothing);
      expect(updater.opened, isEmpty);
    });

    testApp('Later leaves it be', (tester) async {
      final updater = FakeUpdater(release: fakeRelease('1.3.0'));
      await check(tester, updater);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(offer, findsNothing);
      expect(updater.installed, isEmpty);
    });

    testApp('a build that cannot install over itself opens the release page',
        (tester) async {
      final updater = FakeUpdater(
        build:   (version: '1.2.0', installs: false),
        release: fakeRelease('1.3.0'),
      );
      await check(tester, updater);
      await tester.tap(find.text('Open release page'));
      await tester.pumpAndSettle();
      expect(updater.opened.single, fakeRelease('1.3.0').page);
      expect(updater.installed, isEmpty);
    });

    testApp('a release without an APK opens its page', (tester) async {
      final updater = FakeUpdater(release: fakeRelease('1.3.0', apk: false));
      await check(tester, updater);
      await tester.tap(find.text('Open release page'));
      await tester.pumpAndSettle();
      expect(updater.opened, hasLength(1));
    });

    testApp('no connection says the check failed', (tester) async {
      final updater = FakeUpdater()..error = Exception('no network');
      await check(tester, updater);
      expect(find.textContaining("Couldn't check for updates"), findsOneWidget);
      expect(offer, findsNothing);
    });
  });
}
