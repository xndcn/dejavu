package com.dejavu.reader.dejavu

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var attachments: AttachmentChannel? = null
    private var externalAiHandoff: ExternalAiHandoffChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        registerImageAlbumChannel(applicationContext, messenger)
        attachments = AttachmentChannel(this, messenger)
        externalAiHandoff = ExternalAiHandoffChannel(this, messenger)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        attachments?.onPermissionResult(requestCode, grantResults)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        externalAiHandoff?.dispose()
        externalAiHandoff = null
        attachments?.dispose()
        attachments = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
