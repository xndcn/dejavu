package com.dejavu.reader.dejavu

import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

internal fun registerImageAlbumChannel(context: Context, messenger: BinaryMessenger) {
    MethodChannel(
        messenger, "dejavu/image_album", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue()
    ).setMethodCallHandler { call, result ->
        if (call.method != "matchingImages") {
            result.notImplemented()
            return@setMethodCallHandler
        }
        val name = call.argument<String>("name")
        val album = call.argument<String>("album")
        if (name == null || !name.matches(Regex("[a-zA-Z0-9_-]+\\.[a-zA-Z0-9]+")) ||
            album != "Dejavu"
        ) {
            result.error("invalid_image_name", null, null)
            return@setMethodCallHandler
        }
        try {
            result.success(matchingImages(context, name, album))
        } catch (_: Exception) {
            result.error("album_lookup_failed", null, null)
        }
    }
}

@Suppress("DEPRECATION")
private fun matchingImages(context: Context, name: String, album: String): Map<String, String> {
    val stem = name.substringBeforeLast('.')
    val ext = name.substringAfterLast('.')
    // Gal and MediaStore can both add a numeric suffix when the name is taken.
    val matchingName = Regex("${Regex.escape(stem)}[0-9]*(?: \\([0-9]+\\))?\\.${Regex.escape(ext)}")
    val pictures = Environment.DIRECTORY_PICTURES
    if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.Q) {
        // Gal uses the legacy public Pictures directory through API 29.
        val directory = File(Environment.getExternalStoragePublicDirectory(pictures), album)
        if (!directory.exists()) return emptyMap()
        return checkNotNull(directory.listFiles()).filter {
            matchingName.matches(it.name) && it.isFile
        }.associate { it.name to it.absolutePath }
    }

    val directory = "$pictures/$album/"
    val id = MediaStore.MediaColumns._ID
    val displayName = MediaStore.MediaColumns.DISPLAY_NAME
    val relativePath = MediaStore.MediaColumns.RELATIVE_PATH
    val owner = MediaStore.MediaColumns.OWNER_PACKAGE_NAME
    return buildMap {
        checkNotNull(context.contentResolver.query(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            arrayOf(id, displayName, relativePath),
            "$relativePath IN (?, ?) AND $owner = ? AND $displayName GLOB ?",
            arrayOf(directory, directory.trimEnd('/'), context.packageName, "$stem*"),
            null
        )).use { cursor ->
            while (cursor.moveToNext()) {
                val storedName = cursor.getString(1)
                if (matchingName.matches(storedName)) {
                    val path = cursor.getString(2).trimEnd('/') + "/" + storedName
                    put(cursor.getLong(0).toString(), path)
                }
            }
        }
    }
}
