package com.olaks.spraywall

import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    // Check for updates (lib/update/app_update_io.dart): hand a downloaded
    // APK to the system installer, which asks before it installs, and the
    // first time asks to let this app install apps; or open a page.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app_update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "install" -> {
                        val apk = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(
                            this, "$packageName.updates", apk)
                        startActivity(Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        result.success(null)
                    }
                    "view" -> {
                        startActivity(Intent(Intent.ACTION_VIEW,
                            Uri.parse(call.argument<String>("url")!!)))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}

/// Shares the cache's updates/ folder with the installer. A class of its
/// own: the manifest merger tells providers apart by class name, and
/// share_plus brings a FileProvider of its own.
class UpdateFileProvider : FileProvider()
