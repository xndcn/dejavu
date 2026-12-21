package io.dejavu.reader

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/** Only send change notifications. Network handles never leave this callback. */
class DefaultNetworkChannel(context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val manager = context.getSystemService(ConnectivityManager::class.java)
    private val channel = EventChannel(messenger, "io.dejavu.reader/default_network")
    private var callback: ConnectivityManager.NetworkCallback? = null

    init {
        channel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        onCancel(null)
        val monitor = object : ConnectivityManager.NetworkCallback() {
            private var current = manager.activeNetwork

            override fun onAvailable(network: Network) {
                if (current == network) return
                current = network
                events.success(true)
            }

            override fun onLost(network: Network) {
                if (current != network) return
                current = null
                events.success(true)
            }
        }
        try {
            manager.registerDefaultNetworkCallback(monitor, Handler(Looper.getMainLooper()))
            callback = monitor
        } catch (_: RuntimeException) {
            events.endOfStream()
        }
    }

    override fun onCancel(arguments: Any?) {
        callback?.let { manager.unregisterNetworkCallback(it) }
        callback = null
    }

    fun dispose() {
        onCancel(null)
        channel.setStreamHandler(null)
    }
}
