package io.dejavu.reader

import android.content.Context
import android.os.BatteryManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Lets background indexing wait for a charger. */
fun registerPowerChannel(context: Context, messenger: BinaryMessenger) {
    val battery = context.getSystemService(BatteryManager::class.java)
    MethodChannel(messenger, "dejavu/power").setMethodCallHandler { call, result ->
        if (call.method == "isCharging") result.success(battery?.isCharging ?: true)
        else result.notImplemented()
    }
}
