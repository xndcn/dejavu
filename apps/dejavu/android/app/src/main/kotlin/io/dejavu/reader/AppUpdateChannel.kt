package io.dejavu.reader

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.lifecycle.Lifecycle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.DigestInputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

/** One foreground installer. The method result remains pending through system confirmation. */
internal class AppUpdateChannel(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "io.dejavu.reader/app_update")
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var confirmation: Intent? = null
    private var foreground = activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
    @Volatile private var sessionId = -1

    companion object {
        internal var active: AppUpdateChannel? = null
            private set
    }

    init {
        active = this
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getSupportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                    "canRequestPackageInstalls" ->
                        result.success(activity.packageManager.canRequestPackageInstalls())
                    "openUnknownSourcesSettings" -> {
                        activity.startActivity(Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:${activity.packageName}"),
                        ))
                        result.success(null)
                    }
                    "installApk" -> {
                        val path = requireNotNull(call.argument<String>("filePath"))
                        val expected = requireNotNull(call.argument<String>("sha256"))
                        require(expected.matches(Regex("[0-9a-f]{64}")))
                        check(pending == null && activity.packageManager.canRequestPackageInstalls())
                        pending = result
                        worker.execute {
                            try {
                                commit(File(path), expected)
                            } catch (_: InvalidPackage) {
                                activity.runOnUiThread { finish("verifyFailed") }
                            } catch (_: Exception) {
                                activity.runOnUiThread { finish("failure") }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("update_unavailable", null, null)
            }
        }
    }

    private class InvalidPackage : Exception()

    private fun commit(file: File, expected: String) {
        val source = file.canonicalFile
        require(source.parentFile == File(activity.cacheDir, "updates").canonicalFile &&
            source.name.endsWith(".apk") && source.isFile)
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setSize(source.length())
        val id = installer.createSession(params)
        sessionId = id
        try {
            installer.openSession(id).use { session ->
                session.openWrite("base.apk", 0, source.length()).use { output ->
                    // The cache can change while the user is in Settings. Check the exact
                    // bytes sent to the session before letting Android install anything.
                    val digest = MessageDigest.getInstance("SHA-256")
                    DigestInputStream(source.inputStream(), digest).use { it.copyTo(output, 65536) }
                    val actual = digest.digest().joinToString("") { "%02x".format(it) }
                    if (actual != expected) throw InvalidPackage()
                    session.fsync(output)
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val callback = PendingIntent.getBroadcast(
                    activity, id, Intent(activity, AppUpdateReceiver::class.java), flags,
                )
                session.commit(callback.intentSender)
            }
        } catch (error: Exception) {
            runCatching { installer.abandonSession(id) }
            throw error
        }
    }

    fun receive(intent: Intent) {
        if (pending == null || sessionId < 0 ||
            intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1) != sessionId) return
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                confirmation = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                }
                if (confirmation == null) finish("failure") else showConfirmation()
            }
            PackageInstaller.STATUS_SUCCESS -> finish("success")
            PackageInstaller.STATUS_FAILURE_ABORTED -> finish("aborted")
            PackageInstaller.STATUS_FAILURE_CONFLICT -> finish("conflict")
            else -> finish("failure")
        }
    }

    fun setForeground(value: Boolean) {
        foreground = value
        if (value) showConfirmation()
    }

    private fun showConfirmation() {
        if (!foreground) return
        val intent = confirmation ?: return
        confirmation = null
        try {
            activity.startActivity(intent)
        } catch (_: Exception) {
            finish("failure")
        }
    }

    private fun finish(status: String) {
        sessionId = -1
        confirmation = null
        pending?.success(status)
        pending = null
    }

    fun dispose() {
        if (active === this) active = null
        channel.setMethodCallHandler(null)
        worker.shutdown()
        finish("aborted")
    }
}

class AppUpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AppUpdateChannel.active?.receive(intent)
    }
}
