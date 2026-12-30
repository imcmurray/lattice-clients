package dev.lattice.lattice_node

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/** Sends one event each time the default network may have changed. */
class NetworkChanges(context: Context) : EventChannel.StreamHandler {
    // From the application context, so that the activity is not retained.
    private val manager =
        context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val mainHandler = Handler(Looper.getMainLooper())

    // The registered callback. Read and written on the main thread only.
    private var registered: ConnectivityManager.NetworkCallback? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        onCancel(null)
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = report()

            override fun onLost(network: Network) = report()

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) =
                report()

            // Callbacks arrive on another thread. An event of a callback that is
            // no longer registered when the posted block runs is dropped.
            private fun report() {
                val source = this
                mainHandler.post {
                    if (registered === source) events.success(null)
                }
            }
        }
        manager.registerDefaultNetworkCallback(callback)
        // Set after registration, so that a failure leaves nothing to unregister.
        registered = callback
    }

    override fun onCancel(arguments: Any?) {
        val callback = registered ?: return
        registered = null
        manager.unregisterNetworkCallback(callback)
    }
}
