package dev.rrgmc.midibt.home

import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var connectionChannel: ConnectionChannel? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        connectionChannel?.dispose()
        connectionChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        connectionChannel = ConnectionChannel(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getDeviceName") {
                    val globalName = Settings.Global.getString(
                        contentResolver,
                        Settings.Global.DEVICE_NAME
                    )?.trim()
                    val name = if (
                        !globalName.isNullOrEmpty() &&
                        !globalName.equals("localhost", ignoreCase = true)
                    ) {
                        globalName
                    } else {
                        val manufacturer = Build.MANUFACTURER?.trim().orEmpty()
                        val model = Build.MODEL?.trim().orEmpty()
                        when {
                            model.isEmpty() -> manufacturer
                            manufacturer.isEmpty() ||
                                model.startsWith(manufacturer, ignoreCase = true) -> model
                            else -> "${manufacturer.replaceFirstChar { it.uppercase() }} $model"
                        }
                    }
                    result.success(name)
                } else {
                    result.notImplemented()
                }
            }
    }

    companion object {
        private const val CHANNEL = "midibt_home/android_device_info"
    }
}
