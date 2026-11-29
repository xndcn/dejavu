package com.dejavu.reader.dejavu

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.FileNotFoundException
import java.util.Locale

class AttachmentFileProvider : FileProvider()

private class AttachmentFailure(val code: String) : Exception()

internal class AttachmentChannel(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
) {
    private val context = activity.applicationContext
    private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingSave: Runnable? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    private val channel = MethodChannel(
        messenger, "dejavu/attachments", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue(),
    )

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> {
                    val path = call.argument<String>("tempPath")
                    val name = call.argument<String>("fileName")
                    if (path == null || name.isNullOrBlank() || name.contains("..") ||
                        name.any { it == '/' || it == '\\' || it.isISOControl() }
                    ) {
                        result.error("invalid_name", null, null)
                        return@setMethodCallHandler
                    }
                    val mime = chooseMime(name, call.argument<String>("mimeType"))
                    val save = Runnable {
                        runSafely(result) {
                            val source = File(path).canonicalFile
                            if (!source.path.startsWith(context.cacheDir.canonicalPath + File.separator)) {
                                throw AttachmentFailure("invalid_temp_path")
                            }
                            result.success(
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    saveToMediaStore(context, source, name, mime)
                                } else {
                                    saveLegacy(context, source, name, mime)
                                }
                            )
                        }
                    }
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                        context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        main.post {
                            if (worker.isShutdown || pendingSave != null) {
                                result.error("permission_denied", null, null)
                            } else {
                                pendingSave = save
                                pendingPermissionResult = result
                                activity.requestPermissions(
                                    arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), permissionRequest,
                                )
                            }
                        }
                    } else {
                        runSafely(result) { worker.execute(save) }
                    }
                }
                "openFile", "shareFile" -> runSafely(result) {
                    val uri = Uri.parse(call.argument<String>("uriOrPath") ?: "")
                    if (uri.scheme != "content") throw AttachmentFailure("missing_file")
                    try {
                        context.contentResolver.openFileDescriptor(uri, "r")?.use { }
                            ?: throw AttachmentFailure("missing_file")
                    } catch (_: FileNotFoundException) {
                        throw AttachmentFailure("missing_file")
                    } catch (_: SecurityException) {
                        throw AttachmentFailure("missing_file")
                    }

                    val mime = call.argument<String>("mimeType") ?: "application/octet-stream"
                    val share = call.method == "shareFile"
                    val intent = Intent(if (share) Intent.ACTION_SEND else Intent.ACTION_VIEW).apply {
                        if (share) {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                        } else {
                            setDataAndType(uri, mime)
                        }
                        clipData = ClipData.newUri(context.contentResolver, "Dejavu", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    val launched = if (share) {
                        Intent.createChooser(intent, call.argument<String>("title"))
                    } else {
                        intent
                    }
                    launched.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    main.post {
                        runSafely(result) {
                            context.startActivity(launched)
                            result.success(null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != permissionRequest) return
        val save = pendingSave
        val result = pendingPermissionResult
        pendingSave = null
        pendingPermissionResult = null
        if (save != null && result != null &&
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        ) {
            runSafely(result) { worker.execute(save) }
        } else {
            result?.error("permission_denied", null, null)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingPermissionResult?.error("permission_denied", null, null)
        pendingPermissionResult = null
        pendingSave = null
        worker.shutdown()
    }

    private companion object {
        const val permissionRequest = 5142
    }
}

private inline fun runSafely(result: MethodChannel.Result, action: () -> Unit) {
    try {
        action()
    } catch (error: AttachmentFailure) {
        result.error(error.code, null, null)
    } catch (_: ActivityNotFoundException) {
        result.error("no_handler", null, null)
    } catch (_: Exception) {
        result.error("attachment_io", null, null)
    }
}

private fun chooseMime(name: String, mime: String?): String {
    val extension = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
    return if (!mime.isNullOrEmpty() && mime != "application/octet-stream") mime
        else MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "application/octet-stream"
}

@Suppress("DEPRECATION")
private fun downloadsDirectory() =
    File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "Dejavu")

@android.annotation.TargetApi(Build.VERSION_CODES.Q)
private fun saveToMediaStore(context: Context, source: File, name: String, mime: String): Map<String, String> {
    val resolver = context.contentResolver
    val downloads = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    val relative = "${Environment.DIRECTORY_DOWNLOADS}/Dejavu/"
    val uri = checkNotNull(resolver.insert(downloads, ContentValues().apply {
        put(MediaStore.MediaColumns.DISPLAY_NAME, name)
        put(MediaStore.MediaColumns.MIME_TYPE, mime)
        put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
        put(MediaStore.MediaColumns.IS_PENDING, 1)
    }))
    try {
        source.inputStream().use { input ->
            checkNotNull(resolver.openOutputStream(uri, "w")).use { output -> input.copyTo(output) }
        }
        // MediaStore owns collision resolution. Query the committed row for its actual name.
        check(resolver.update(uri, ContentValues().apply {
            put(MediaStore.MediaColumns.IS_PENDING, 0)
        }, null, null) == 1)
        val actualName = checkNotNull(resolver.query(
            uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null,
        )?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null })
        return savedDestination(File(downloadsDirectory(), actualName), uri, mime)
    } catch (error: Exception) {
        runCatching { resolver.delete(uri, null, null) }
        throw error
    }
}

private fun saveLegacy(context: Context, source: File, name: String, mime: String): Map<String, String> {
    val directory = downloadsDirectory()
    check(directory.isDirectory || directory.mkdirs())
    val extensionIndex = name.lastIndexOf('.').takeIf { it > 0 } ?: name.length
    val stem = name.substring(0, extensionIndex)
    val extension = name.substring(extensionIndex)
    val stage = File.createTempFile(".dejavu-", ".part", directory)
    try {
        source.copyTo(stage, overwrite = true)
        var candidate = File(directory, name)
        var suffix = 1
        while (!candidate.createNewFile()) {
            candidate = File(directory, "$stem ($suffix)$extension")
            suffix++
        }
        try {
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.attachments", candidate)
            check(stage.renameTo(candidate))
            return savedDestination(candidate, uri, mime)
        } catch (error: Exception) {
            candidate.delete()
            throw error
        }
    } finally {
        stage.delete()
    }
}

private fun savedDestination(file: File, uri: Uri, mime: String): Map<String, String> = mapOf(
    "path" to file.absolutePath,
    "uri" to uri.toString(),
    "fileName" to file.name,
    "directory" to checkNotNull(file.parent),
    "mimeType" to mime,
)
