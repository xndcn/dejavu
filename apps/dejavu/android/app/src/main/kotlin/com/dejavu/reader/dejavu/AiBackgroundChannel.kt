package com.dejavu.reader.dejavu

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Bidirectional MethodChannel (`dejavu/ai_background`) bridging Dart's
 * `AiTaskOrchestrator` with Android's `AiRunForegroundService`.
 */
internal class AiBackgroundChannel(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
) {
    private val context: Context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingNotificationTaskId: String? = null

    init {
        activeChannelRef = WeakReference(this)
        AiRunForegroundService.ensureChannels(context)
        captureLaunchIntent(activity.intent)

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "enterBackgroundKeepAlive" -> {
                    val taskId = call.argument<String>("taskId").orEmpty()
                    val title = call.argument<String>("title").orEmpty()
                    val detail = call.argument<String>("detail").orEmpty()
                    val completedSteps = call.argument<Int>("completedSteps") ?: 0
                    val totalSteps = call.argument<Int>("totalSteps") ?: 0
                    val indeterminate = call.argument<Boolean>("indeterminate") ?: true
                    startOrUpdateService(
                        taskId = taskId,
                        title = title,
                        detail = detail,
                        completedSteps = completedSteps,
                        totalSteps = totalSteps,
                        indeterminate = indeterminate,
                    )
                    result.success(null)
                }
                "updateProgress" -> {
                    val taskId = call.argument<String>("taskId").orEmpty()
                    val title = call.argument<String>("title").orEmpty()
                    val detail = call.argument<String>("detail").orEmpty()
                    val completedSteps = call.argument<Int>("completedSteps") ?: 0
                    val totalSteps = call.argument<Int>("totalSteps") ?: 0
                    val indeterminate = call.argument<Boolean>("indeterminate") ?: true
                    if (AiRunForegroundService.isServiceRunning) {
                        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        val notification = AiRunForegroundService.buildProgressNotification(
                            context = context,
                            taskId = taskId,
                            title = title.ifBlank { "Dejavu AI 研究进行中" },
                            detail = detail.ifBlank { "后台续跑中，返回应用查看实时进度" },
                            completedSteps = completedSteps,
                            totalSteps = totalSteps,
                            indeterminate = indeterminate,
                        )
                        runCatching {
                            nm?.notify(AiRunForegroundService.PROGRESS_NOTIFICATION_ID, notification)
                        }
                    } else {
                        // Service may still be spinning up right after startForegroundService;
                        // deliver the latest progress through onStartCommand so it is not dropped.
                        startOrUpdateService(
                            taskId = taskId,
                            title = title,
                            detail = detail,
                            completedSteps = completedSteps,
                            totalSteps = totalSteps,
                            indeterminate = indeterminate,
                        )
                    }
                    result.success(null)
                }
                "leaveBackgroundKeepAlive" -> {
                    stopBackgroundService()
                    result.success(null)
                }
                "notifyCompleted" -> {
                    val taskId = call.argument<String>("taskId").orEmpty()
                    val title = call.argument<String>("title") ?: "AI 研究已成稿"
                    val summary = call.argument<String>("summary") ?: "点击查看最新研究结果"
                    AiRunForegroundService.postCompletionNotification(
                        context = context,
                        taskId = taskId,
                        title = title,
                        summary = summary,
                    )
                    result.success(null)
                }
                "requestNotificationPermission" -> {
                    requestNotificationPermission(result)
                }
                "consumePendingNotificationTaskId" -> {
                    val id = pendingNotificationTaskId
                    pendingNotificationTaskId = null
                    result.success(id)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun handleNewIntent(intent: Intent?) {
        val taskId = intent?.getStringExtra(AiRunForegroundService.EXTRA_TASK_ID)?.trim()
        if (taskId.isNullOrEmpty()) return
        intent.removeExtra(AiRunForegroundService.EXTRA_TASK_ID)
        main.post {
            runCatching {
                channel.invokeMethod("onNotificationTapped", taskId)
            }
        }
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != NOTIFICATION_PERMISSION_REQUEST) return
        val callback = pendingPermissionResult
        pendingPermissionResult = null
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        callback?.success(granted)
    }

    private fun captureLaunchIntent(intent: Intent?) {
        val taskId = intent?.getStringExtra(AiRunForegroundService.EXTRA_TASK_ID)?.trim()
        if (!taskId.isNullOrEmpty()) {
            pendingNotificationTaskId = taskId
            intent.removeExtra(AiRunForegroundService.EXTRA_TASK_ID)
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        main.post {
            if (pendingPermissionResult != null) {
                result.success(false)
                return@post
            }
            pendingPermissionResult = result
            runCatching {
                activity.requestPermissions(
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    NOTIFICATION_PERMISSION_REQUEST,
                )
            }.onFailure {
                pendingPermissionResult = null
                result.success(false)
            }
        }
    }

    private fun startOrUpdateService(
        taskId: String,
        title: String,
        detail: String,
        completedSteps: Int,
        totalSteps: Int,
        indeterminate: Boolean,
    ) {
        val intent = Intent(context, AiRunForegroundService::class.java).apply {
            action = AiRunForegroundService.ACTION_START_OR_UPDATE
            putExtra(AiRunForegroundService.EXTRA_TASK_ID, taskId)
            putExtra(AiRunForegroundService.EXTRA_TITLE, title)
            putExtra(AiRunForegroundService.EXTRA_DETAIL, detail)
            putExtra(AiRunForegroundService.EXTRA_COMPLETED_STEPS, completedSteps)
            putExtra(AiRunForegroundService.EXTRA_TOTAL_STEPS, totalSteps)
            putExtra(AiRunForegroundService.EXTRA_INDETERMINATE, indeterminate)
        }
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }

    private fun stopBackgroundService() {
        runCatching {
            val stopIntent = Intent(context, AiRunForegroundService::class.java)
            context.stopService(stopIntent)
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(AiRunForegroundService.PROGRESS_NOTIFICATION_ID)
        }
    }

    private fun invokeOnMain(method: String, arguments: Any?) {
        main.post {
            runCatching {
                channel.invokeMethod(method, arguments)
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingPermissionResult?.success(false)
        pendingPermissionResult = null
        if (activeChannelRef?.get() === this) {
            activeChannelRef = null
        }
    }

    companion object {
        private const val CHANNEL_NAME = "dejavu/ai_background"
        private const val NOTIFICATION_PERMISSION_REQUEST = 5143

        @Volatile
        private var activeChannelRef: WeakReference<AiBackgroundChannel>? = null

        fun dispatchStopRequested(taskId: String): Boolean {
            val channel = activeChannelRef?.get() ?: return false
            channel.invokeOnMain("onStopRequested", taskId)
            return true
        }

        fun dispatchServiceTimedOut() {
            activeChannelRef?.get()?.invokeOnMain("onServiceTimedOut", null)
        }
    }
}
