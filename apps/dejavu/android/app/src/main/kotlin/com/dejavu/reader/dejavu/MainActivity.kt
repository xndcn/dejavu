package com.dejavu.reader.dejavu

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerImageAlbumChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }
}
