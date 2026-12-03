package com.dejavu.reader.dejavu

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.util.concurrent.Executors

internal class ExternalAiHandoffChannel(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
) {
    private val context: Context = activity.applicationContext
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private val channel = MethodChannel(
        messenger,
        CHANNEL_NAME,
        StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue(),
    )

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "listInstalledAiTargets" -> runSafely(result) {
                    result.success(queryInstalledAiTargets())
                }
                "shareTextToApp" -> {
                    val text = call.argument<String>("text")
                    val packageName = call.argument<String>("packageName")?.trim().orEmpty()
                    val chooserTitle = call.argument<String>("chooserTitle") ?: "发送给外部 AI"
                    if (text.isNullOrEmpty()) {
                        result.error("invalid_text", null, null)
                        return@setMethodCallHandler
                    }
                    main.post {
                        runSafely(result) {
                            launchTextShare(text, packageName.ifEmpty { null }, chooserTitle)
                            result.success(null)
                        }
                    }
                }
                "shareMarkdownFileToApp" -> {
                    val content = call.argument<String>("content")
                    val rawName = call.argument<String>("fileName") ?: "dejavu_thread.md"
                    val packageName = call.argument<String>("packageName")?.trim().orEmpty()
                    val chooserTitle = call.argument<String>("chooserTitle") ?: "发送帖子文档给外部 AI"
                    val promptText = call.argument<String>("promptText")?.trim().orEmpty()
                    if (content.isNullOrEmpty()) {
                        result.error("invalid_content", null, null)
                        return@setMethodCallHandler
                    }
                    val safeName = sanitizeName(rawName)
                    worker.execute {
                        runSafely(result) {
                            val handoffDir = File(context.cacheDir, HANDOFF_DIR_NAME)
                            if (!handoffDir.isDirectory) {
                                check(handoffDir.mkdirs())
                            }
                            cleanupStaleFiles(handoffDir)
                            val targetFile = File(handoffDir, safeName)
                            targetFile.writeText(content, Charsets.UTF_8)
                            val uri = FileProvider.getUriForFile(
                                context,
                                "${context.packageName}.attachments",
                                targetFile,
                            )
                            main.post {
                                runSafely(result) {
                                    launchFileShare(
                                        uri = uri,
                                        packageName = packageName.ifEmpty { null },
                                        chooserTitle = chooserTitle,
                                        promptText = promptText.ifEmpty { null },
                                    )
                                    result.success(null)
                                }
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun queryInstalledAiTargets(): List<Map<String, String>> {
        val pm = context.packageManager
        val probe = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
        }
        val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(
                probe,
                PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(probe, PackageManager.MATCH_DEFAULT_ONLY)
        }
        val installedPackages = HashSet<String>(resolved.size)
        for (info in resolved) {
            val pkg = info.activityInfo?.packageName
            if (!pkg.isNullOrEmpty()) {
                installedPackages.add(pkg)
            }
        }
        val targets = ArrayList<Map<String, String>>()
        for ((pkg, displayName) in KNOWN_AI_APPS) {
            if (installedPackages.contains(pkg)) {
                targets.add(
                    mapOf(
                        "packageName" to pkg,
                        "displayName" to displayName,
                    ),
                )
            }
        }
        return targets
    }

    private fun launchTextShare(
        text: String,
        packageName: String?,
        chooserTitle: String,
    ) {
        val baseIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (packageName != null) {
            val direct = Intent(baseIntent).apply { setPackage(packageName) }
            try {
                activity.startActivity(direct)
                return
            } catch (_: ActivityNotFoundException) {
                // Fall back to system chooser cleanly.
            } catch (_: SecurityException) {
                // Fall back to system chooser cleanly.
            }
        }
        val chooser = Intent.createChooser(baseIntent, chooserTitle).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(chooser)
    }

    private fun launchFileShare(
        uri: android.net.Uri,
        packageName: String?,
        chooserTitle: String,
        promptText: String?,
    ) {
        val baseIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            if (!promptText.isNullOrEmpty()) {
                putExtra(Intent.EXTRA_TEXT, promptText)
            }
            clipData = ClipData.newUri(context.contentResolver, "Dejavu AI Handoff", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (packageName != null) {
            val direct = Intent(baseIntent).apply { setPackage(packageName) }
            try {
                activity.startActivity(direct)
                return
            } catch (_: ActivityNotFoundException) {
                // Fall back to system chooser cleanly.
            } catch (_: SecurityException) {
                // Fall back to system chooser cleanly.
            }
        }
        val chooser = Intent.createChooser(baseIntent, chooserTitle).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(chooser)
    }

    private fun cleanupStaleFiles(dir: File) {
        val cutoff = System.currentTimeMillis() - STALE_FILE_TTL_MS
        dir.listFiles()?.forEach { file ->
            if (file.isFile && file.lastModified() < cutoff) {
                runCatching { file.delete() }
            }
        }
    }

    private fun sanitizeName(raw: String): String {
        val sb = StringBuilder(raw.length)
        for (ch in raw) {
            if (ch == '/' || ch == '\\' || ch == ':' || ch == '*' || ch == '?' ||
                ch == '"' || ch == '<' || ch == '>' || ch == '|' || ch.isISOControl()
            ) {
                sb.append('_')
            } else {
                sb.append(ch)
            }
        }
        val cleaned = sb.toString()
            .replace("..", "_")
            .trim('_', '.', ' ')
        val stem = if (cleaned.isEmpty()) "dejavu_thread.md" else cleaned
        return if (stem.endsWith(".md", ignoreCase = true)) stem else "$stem.md"
    }

    private inline fun runSafely(result: MethodChannel.Result, action: () -> Unit) {
        try {
            action()
        } catch (_: ActivityNotFoundException) {
            result.error("no_handler", null, null)
        } catch (_: Exception) {
            result.error("handoff_io", null, null)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    private companion object {
        const val CHANNEL_NAME = "dejavu/external_ai_handoff"
        const val HANDOFF_DIR_NAME = "ai_handoff"
        const val STALE_FILE_TTL_MS = 24L * 60L * 60L * 1000L

        val KNOWN_AI_APPS: List<Pair<String, String>> = listOf(
            "com.deepseek.chat" to "DeepSeek",
            "com.larus.nova" to "豆包",
            "com.moonshot.kimichat" to "Kimi",
            "com.tencent.hunyuan.app.chat" to "腾讯元宝",
            "com.aliyun.tongyi" to "通义千问",
            "com.openai.chatgpt" to "ChatGPT",
            "com.anthropic.claude" to "Claude",
            "com.google.android.apps.bard" to "Gemini",
            "ai.perplexity.app.android" to "Perplexity",
        )
    }
}
