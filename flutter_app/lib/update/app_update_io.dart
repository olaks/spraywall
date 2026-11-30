import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'app_update.dart';

// Android and the desktop. The APK goes to the cache's updates/ folder,
// which MainActivity's file provider shares with the installer; each
// download clears what the last one left.

Updater updater() => _IoUpdater();

/// MainActivity's half: `install` an APK by path, `view` a URL.
const _android = MethodChannel('app_update');

class _IoUpdater implements Updater {
  @override
  Future<ThisBuild> thisBuild() async {
    final info = await PackageInfo.fromPlatform();
    return (
      version:  info.version,
      installs: Platform.isAndroid && !info.packageName.endsWith('.preview'),
    );
  }

  @override
  Future<Release> latest() async {
    final res = await http.get(
      Uri.https('api.github.com', '/repos/$releasesRepo/releases/latest'),
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw HttpException('GitHub answered ${res.statusCode}');
    }
    return parseRelease(res.body);
  }

  @override
  Future<void> install(Release release, void Function(double? done) progress) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file   = File('${dir.path}/update.apk');
    final client = http.Client();
    try {
      final res = await client
          .send(http.Request('GET', release.apk!))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw HttpException('The download failed (${res.statusCode})');
      }
      final total = res.contentLength;
      final sink  = file.openWrite();
      var   got   = 0;
      try {
        // A stalled download fails rather than holding the dialog forever.
        await for (final chunk
            in res.stream.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          got += chunk.length;
          progress(total == null || total == 0 ? null : got / total);
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
    await _android.invokeMethod<void>('install', {'path': file.path});
  }

  @override
  Future<void> openPage(Uri page) async {
    if (Platform.isAndroid) {
      await _android.invokeMethod<void>('view', {'url': '$page'});
    } else {
      await Process.start('xdg-open', ['$page'], mode: ProcessStartMode.detached);
    }
  }
}
