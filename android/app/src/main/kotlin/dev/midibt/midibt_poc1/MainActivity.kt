package dev.midibt.midibt_poc1

import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getDeviceName") {
                    val globalName = Settings.Global.getString(
                        contentResolver,
                        Settings.Global.DEVICE_NAME
                    )?.trim()
                    val name = if (!globalName.isNullOrEmpty()) globalName else Build.MODEL
                    result.success(name)
                } else {
                    result.notImplemented()
                }
            }
    }

    companion object {
        private const val CHANNEL = "midibt_poc1/android_device_info"
    }
}
