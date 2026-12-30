package dev.lattice.lattice_node

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterFragmentActivity() {
    private var networkChanges: NetworkChanges? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // Registers the plugins.
        super.configureFlutterEngine(flutterEngine)
        val handler = NetworkChanges(this)
        networkChanges = handler
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "lattice/network_changes")
            .setStreamHandler(handler)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        networkChanges?.onCancel(null)
        networkChanges = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
