package com.example.exm1

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "file_manager/storage"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAllFilesAccess" -> {
                        result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.R ||
                            Environment.isExternalStorageManager())
                    }
                    "requestAllFilesAccess" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                            !Environment.isExternalStorageManager()) {
                            try {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            } catch (_: Exception) {
                                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                            }
                        }
                        result.success(null)
                    }
                    "getStorageRoots" -> result.success(getStorageRoots())
                    "openFile" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success(false)
                        } else {
                            result.success(openFile(path))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getStorageRoots(): List<Map<String, Any>> {
        val roots = mutableListOf<Map<String, Any>>()
        val seen = mutableSetOf<String>()
        val marker = "/Android/data/$packageName/files"
        for (directory in getExternalFilesDirs(null)) {
            if (directory == null) continue
            val absolute = directory.absolutePath
            val markerIndex = absolute.indexOf(marker)
            val rootPath = if (markerIndex >= 0) {
                absolute.substring(0, markerIndex)
            } else {
                Environment.getExternalStorageDirectory().absolutePath
            }
            val canonical = try { File(rootPath).canonicalPath } catch (_: Exception) { rootPath }
            if (!seen.add(canonical)) continue
            val removable = try { Environment.isExternalStorageRemovable(directory) } catch (_: Exception) { false }
            roots.add(
                mapOf(
                    "path" to canonical,
                    "label" to if (removable) "کارت حافظه SD" else "حافظه داخلی",
                    "removable" to removable
                )
            )
        }
        if (roots.isEmpty()) {
            val path = Environment.getExternalStorageDirectory().absolutePath
            roots.add(mapOf("path" to path, "label" to "حافظه داخلی", "removable" to false))
        }
        return roots
    }

    private fun openFile(path: String): Boolean {
        return try {
            val file = File(path)
            if (!file.exists() || !file.isFile) return false
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val extension = file.extension.lowercase()
            val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "*/*"
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            if (intent.resolveActivity(packageManager) == null) return false
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }
}
