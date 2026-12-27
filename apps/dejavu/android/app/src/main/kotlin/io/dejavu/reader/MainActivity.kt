package io.dejavu.reader

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var defaultNetwork: DefaultNetworkChannel? = null
    private var appUpdate: AppUpdateChannel? = null
    private var attachments: AttachmentChannel? = null
    private var externalAiHandoff: ExternalAiHandoffChannel? = null
    private var aiBackground: AiBackgroundChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        registerImageAlbumChannel(applicationContext, messenger)
        registerImageRegionChannel(messenger)
        registerPowerChannel(applicationContext, messenger)
        registerProcessExitChannel(applicationContext, messenger)
        defaultNetwork = DefaultNetworkChannel(applicationContext, messenger)
        appUpdate = AppUpdateChannel(this, messenger)
        attachments = AttachmentChannel(this, messenger)
        externalAiHandoff = ExternalAiHandoffChannel(this, messenger)
        aiBackground = AiBackgroundChannel(this, messenger)
    }

    override fun onResume() {
        super.onResume()
        appUpdate?.setForeground(true)
    }

    override fun onPause() {
        appUpdate?.setForeground(false)
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        aiBackground?.handleNewIntent(intent)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        attachments?.onPermissionResult(requestCode, grantResults)
        aiBackground?.onPermissionResult(requestCode, grantResults)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        aiBackground?.dispose()
        aiBackground = null
        externalAiHandoff?.dispose()
        externalAiHandoff = null
        defaultNetwork?.dispose()
        defaultNetwork = null
        appUpdate?.dispose()
        appUpdate = null
        attachments?.dispose()
        attachments = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
