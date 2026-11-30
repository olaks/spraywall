import 'app_update.dart';

// The web app is always the latest; Settings leaves Check for updates out.

Updater updater() => _WebUpdater();

class _WebUpdater implements Updater {
  @override
  Future<ThisBuild> thisBuild() async => (version: '', installs: false);

  @override
  Future<Release> latest() => throw UnsupportedError('No updates on the web');

  @override
  Future<void> install(Release release, void Function(double? done) progress) =>
      throw UnsupportedError('No updates on the web');

  @override
  Future<void> openPage(Uri page) async {}
}
