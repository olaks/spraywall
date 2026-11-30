import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app_update_io.dart'
    if (dart.library.js_interop) 'app_update_web.dart' as platform;

// Check for updates: this build against the latest release on GitHub, and on
// Android the release's APK downloaded and handed to the system installer,
// which asks before it installs over this app (same id, same signing key, so
// the data stays). Nothing is sent anywhere until the user asks.

/// Where the releases are published (`release.sh`).
const releasesRepo = 'olaks/spraywall';

/// A published release: its version ("1.2.0"), its page, and its APK (null
/// when it has none).
typedef Release = ({String version, Uri page, Uri? apk});

/// This build: its version, and whether it can install a release over
/// itself. Only a released Android build can: the desktop and a preview
/// build (an app of its own, beside the released one) open the release page.
typedef ThisBuild = ({String version, bool installs});

/// What Check for updates talks to. Overridden in widget tests.
abstract interface class Updater {
  Future<ThisBuild> thisBuild();

  /// The newest release, drafts and pre-releases left out.
  Future<Release> latest();

  /// Downloads [release]'s APK, saying how far along it is (0–1, or null
  /// while the size is unknown), and hands it to the system installer.
  Future<void> install(Release release, void Function(double? done) progress);

  /// Opens [page] in the browser.
  Future<void> openPage(Uri page);
}

final updaterProvider = Provider<Updater>((ref) => platform.updater());

final thisBuildProvider =
    FutureProvider<ThisBuild>((ref) => ref.watch(updaterProvider).thisBuild());

/// GitHub's latest release, as its API answers
/// (`GET /repos/{repo}/releases/latest`).
Release parseRelease(String body) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  final tag  = json['tag_name'] as String;
  final apk  = [
    for (final a in json['assets'] as List<dynamic>)
      if ((a['name'] as String).endsWith('.apk'))
        a['browser_download_url'] as String,
  ];
  return (
    version: tag.startsWith('v') ? tag.substring(1) : tag,
    page:    Uri.parse(json['html_url'] as String),
    apk:     apk.isEmpty ? null : Uri.parse(apk.first),
  );
}

/// Whether [candidate] is a later version than [current], by their numbers
/// ("1.10.0" after "1.9.2"); a suffix ("-preview", "+6") doesn't count.
bool isNewer(String candidate, String current) {
  List<int> parts(String v) => [
    for (final p in v.split(RegExp('[-+]')).first.split('.'))
      int.tryParse(p) ?? 0,
  ];
  final a = parts(candidate), b = parts(current);
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}
