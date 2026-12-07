package com.dejavu.reader.dejavu

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Android Foreground Service (`foregroundServiceType="dataSync"`) started ONLY
 * when the app enters background with active AI workflows, keeping SSE network
 * streams alive and stopping immediately when the user returns to foreground or
 * all tasks conclude.
 */
class AiRunForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannels(applicationContext)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                val taskId = intent.getStringExtra(EXTRA_TASK_ID).orEmpty()
                val dispatched = AiBackgroundChannel.dispatchStopRequested(taskId)
                // Only tear down the FGS directly when no live Flutter channel
                // exists to coordinate remaining concurrent tasks. When Dart is
                // alive, `AiTaskOrchestrator.cancel(taskId)` decides whether to
                // switch the notification to the next running task or stop the
                // service once `activeCount == 0`.
                if (!dispatched) {
                    releaseWakeLock()
                    stopForegroundCompat()
                    stopSelf()
                }
                return START_NOT_STICKY
            }
        }

        val taskId = intent?.getStringExtra(EXTRA_TASK_ID).orEmpty()
        val title = intent?.getStringExtra(EXTRA_TITLE)?.ifBlank { null }
            ?: "Dejavu AI 研究进行中"
        val detail = intent?.getStringExtra(EXTRA_DETAIL)?.ifBlank { null }
            ?: "后台续跑中，返回应用查看实时进度"
        val completedSteps = intent?.getIntExtra(EXTRA_COMPLETED_STEPS, 0) ?: 0
        val totalSteps = intent?.getIntExtra(EXTRA_TOTAL_STEPS, 0) ?: 0
        val indeterminate = intent?.getBooleanExtra(EXTRA_INDETERMINATE, true) ?: true

        acquireWakeLock()
        val notification = buildProgressNotification(
            context = this,
            taskId = taskId,
            title = title,
            detail = detail,
            completedSteps = completedSteps,
            totalSteps = totalSteps,
            indeterminate = indeterminate,
        )
        startForegroundCompat(notification)
        isServiceRunning = true
        return START_NOT_STICKY
    }

    /**
     * Mandatory Android 15 (API 35+) dataSync FGS timeout callback.
     * Prevents RemoteServiceException by immediately releasing resources,
     * notifying Dart to persist interrupted drafts, and calling stopSelf().
     */
    override fun onTimeout(startId: Int, fgsType: Int) {
        isServiceRunning = false
        AiBackgroundChannel.dispatchServiceTimedOut()
        releaseWakeLock()
        stopForegroundCompat()
        stopSelf(startId)
    }

    override fun onDestroy() {
        isServiceRunning = false
        releaseWakeLock()
        super.onDestroy()
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                PROGRESS_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(PROGRESS_NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        val lock = pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "dejavu:ai_background_sync",
        ).apply {
            setReferenceCounted(false)
        }
        runCatching {
            lock.acquire(WAKE_LOCK_TIMEOUT_MS)
            wakeLock = lock
        }
    }

    private fun releaseWakeLock() {
        val lock = wakeLock
        wakeLock = null
        if (lock != null && lock.isHeld) {
            runCatching { lock.release() }
        }
    }

    companion object {
        @Volatile
        var isServiceRunning: Boolean = false

        const val CHANNEL_PROGRESS_ID = "ai_research_progress"
        const val CHANNEL_DONE_ID = "ai_research_done"
        const val PROGRESS_NOTIFICATION_ID = 41001
        const val DONE_NOTIFICATION_BASE_ID = 42000

        const val ACTION_START_OR_UPDATE = "com.dejavu.reader.dejavu.AI_START_OR_UPDATE"
        const val ACTION_STOP = "com.dejavu.reader.dejavu.AI_STOP"

        const val EXTRA_TASK_ID = "ai_task_id"
        const val EXTRA_TITLE = "ai_title"
        const val EXTRA_DETAIL = "ai_detail"
        const val EXTRA_COMPLETED_STEPS = "ai_completed_steps"
        const val EXTRA_TOTAL_STEPS = "ai_total_steps"
        const val EXTRA_INDETERMINATE = "ai_indeterminate"

        private const val WAKE_LOCK_TIMEOUT_MS = 15L * 60L * 1000L

        fun ensureChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return

            val progressChannel = NotificationChannel(
                CHANNEL_PROGRESS_ID,
                "AI 研究后台进度",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "仅在应用切到后台且存在运行中的 AI 任务时显示"
                setShowBadge(false)
            }
            val doneChannel = NotificationChannel(
                CHANNEL_DONE_ID,
                "AI 研究成稿提醒",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "后台 AI 专题研究或单帖总结完成后发送可划除提醒"
            }
            nm.createNotificationChannel(progressChannel)
            nm.createNotificationChannel(doneChannel)
        }

        fun buildProgressNotification(
            context: Context,
            taskId: String,
            title: String,
            detail: String,
            completedSteps: Int,
            totalSteps: Int,
            indeterminate: Boolean,
        ): Notification {
            ensureChannels(context)
            val openIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                putExtra(EXTRA_TASK_ID, taskId)
            }
            val openPendingIntent = PendingIntent.getActivity(
                context,
                1001,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val stopIntent = Intent(context, AiRunForegroundService::class.java).apply {
                action = ACTION_STOP
                putExtra(EXTRA_TASK_ID, taskId)
            }
            val stopPendingIntent = PendingIntent.getService(
                context,
                1002,
                stopIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_PROGRESS_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }

            builder
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(detail)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setCategory(Notification.CATEGORY_PROGRESS)
                .setContentIntent(openPendingIntent)
                .addAction(
                    Notification.Action.Builder(
                        null,
                        "停止",
                        stopPendingIntent,
                    ).build(),
                )

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder.setForegroundServiceBehavior(
                    Notification.FOREGROUND_SERVICE_IMMEDIATE,
                )
            }

            val appliedProgressStyle = applyAndroid16ProgressStyleIfAvailable(
                builder = builder,
                completedSteps = completedSteps,
                totalSteps = totalSteps,
                indeterminate = indeterminate,
            )
            if (!appliedProgressStyle) {
                if (indeterminate || totalSteps <= 0) {
                    builder.setProgress(0, 0, true)
                } else {
                    val safeMax = totalSteps.coerceAtLeast(1)
                    val safeProgress = completedSteps.coerceIn(0, safeMax)
                    builder.setProgress(safeMax, safeProgress, false)
                }
            }
            return builder.build()
        }

        /**
         * Progressively adopts Android 16 (API 36) `Notification.ProgressStyle`
         * via reflection so the APK builds cleanly on compileSdk 34/35/36+
         * while lighting up segmented live progress on Android 16 devices.
         */
        private fun applyAndroid16ProgressStyleIfAvailable(
            builder: Notification.Builder,
            completedSteps: Int,
            totalSteps: Int,
            indeterminate: Boolean,
        ): Boolean {
            if (Build.VERSION.SDK_INT < 36 || indeterminate || totalSteps <= 0) {
                return false
            }
            return runCatching {
                val styleClass = Class.forName("android.app.Notification\$ProgressStyle")
                val segmentClass = Class.forName("android.app.Notification\$ProgressStyle\$Segment")
                val style = styleClass.getDeclaredConstructor().newInstance()
                val segCount = totalSteps.coerceIn(1, 24)
                val segCtor = segmentClass.getDeclaredConstructor(Int::class.javaPrimitiveType)
                val addSegment = styleClass.getMethod("addProgressSegment", segmentClass)
                for (i in 0 until segCount) {
                    addSegment.invoke(style, segCtor.newInstance(1))
                }
                val scaledProgress = if (totalSteps > segCount) {
                    ((completedSteps.toLong() * segCount) / totalSteps).toInt()
                } else {
                    completedSteps
                }.coerceIn(0, segCount)
                styleClass.getMethod("setProgress", Int::class.javaPrimitiveType)
                    .invoke(style, scaledProgress)
                builder.setStyle(style as Notification.Style)
                true
            }.getOrDefault(false)
        }

        fun postCompletionNotification(
            context: Context,
            taskId: String,
            title: String,
            summary: String,
        ) {
            ensureChannels(context)
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return
            val openIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                putExtra(EXTRA_TASK_ID, taskId)
            }
            val requestCode = (taskId.hashCode() and 0x7FFF) + 2000
            val openPendingIntent = PendingIntent.getActivity(
                context,
                requestCode,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_DONE_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            val notification = builder
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(summary)
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_STATUS)
                .setContentIntent(openPendingIntent)
                .build()

            val notifId = DONE_NOTIFICATION_BASE_ID + (taskId.hashCode() and 0x0FFF)
            runCatching { nm.notify(notifId, notification) }
        }
    }
}
