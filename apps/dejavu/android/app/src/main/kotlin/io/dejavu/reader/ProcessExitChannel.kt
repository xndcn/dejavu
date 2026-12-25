package io.dejavu.reader

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Reports why an earlier process of this app ended, as [reason, status]. */
fun registerProcessExitChannel(context: Context, messenger: BinaryMessenger) {
    MethodChannel(messenger, "dejavu/process_exit").setMethodCallHandler { call, result ->
        val pid = call.arguments as? Int
        when {
            call.method != "reason" -> result.notImplemented()
            // Android 10 and older keep no record.
            pid == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.R -> result.success(null)
            else -> {
                val record = runCatching {
                    context.getSystemService(ActivityManager::class.java)
                        ?.getHistoricalProcessExitReasons(null, pid, 1)?.firstOrNull()
                }.getOrNull()
                result.success(record?.let { listOf(it.reason, it.status) })
            }
        }
    }
}
