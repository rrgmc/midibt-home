package dev.rrgmc.midibt.home

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.midi.MidiDevice
import android.media.midi.MidiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.annotation.StringRes
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The link this app opened with Connect. Process-wide, so it survives the
 * activity being recreated; it drops when the process ends.
 */
private object OwnLink {
    var device: MidiDevice? = null
    var address: String? = null

    fun close() {
        try {
            device?.close()
        } catch (_: Exception) {
        }
        device = null
        address = null
    }
}

/**
 * Connection actions on channel `midibt_home/connection` (see
 * `lib/connect/connection_manager.dart`). Every call comes from a user's tap
 * in the app; nothing here runs on its own.
 *
 * - Connect: `MidiManager.openBluetoothDevice()`, so the MIDI service holds the
 *   link and every MIDI app sees the Uhost. This app keeps the `MidiDevice`
 *   open while it holds the Uhost.
 * - Release: closes that `MidiDevice` (only a link this app opened).
 * - Pair: `BluetoothDevice.createBond()`. Forget: the hidden `removeBond()`,
 *   falling back to Bluetooth settings when Android blocks it.
 */
class ConnectionChannel(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    /** The connect attempt waiting for the MIDI service, if any. */
    private var pending: PendingConnect? = null

    private class PendingConnect(val result: MethodChannel.Result, val timeout: Runnable) {
        var done = false
    }

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        cancelPending(R.string.connect_cancelled)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> result.success(capabilities())
            "connect" -> connect(
                call.argument<String>("remoteId"),
                call.argument<Int>("timeoutMs") ?: DEFAULT_TIMEOUT_MS,
                result,
            )
            "cancelConnect" -> {
                cancelPending(R.string.connect_cancelled)
                result.success(ok())
            }
            "release" -> release(result)
            "pair" -> pair(call.argument<String>("remoteId"), result)
            "forget" -> forget(call.argument<String>("remoteId"), result)
            "openBluetoothSettings" -> result.success(openBluetoothSettings())
            else -> result.notImplemented()
        }
    }

    private fun hasMidi(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_MIDI)

    private fun adapter(): BluetoothAdapter? =
        (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private fun capabilities(): Map<String, Any> {
        val actions = mutableListOf("openBluetoothSettings")
        if (adapter() != null) {
            if (hasMidi()) actions += "connect"
            actions += listOf("pair", "forget")
        }
        // Android 16 and older can drop only a link this app opened.
        if (OwnLink.device != null) actions += "release"
        return mapOf(
            "actions" to actions,
            "needTarget" to listOf("connect", "pair", "forget"),
        )
    }

    private fun ok(@StringRes message: Int? = null): Map<String, Any?> =
        mapOf("ok" to true, "message" to message?.let(context::getString))

    private fun failed(@StringRes message: Int): Map<String, Any?> =
        mapOf("ok" to false, "message" to context.getString(message))

    private fun canConnectBluetooth(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED

    /** The Uhost's [BluetoothDevice], or the reason it is not available. */
    private fun device(remoteId: String?): Pair<BluetoothDevice?, Int?> {
        val adapter = adapter() ?: return null to R.string.no_bluetooth
        if (!canConnectBluetooth()) return null to R.string.no_bluetooth_permission
        if (!adapter.isEnabled) return null to R.string.bluetooth_off
        if (remoteId == null || !BluetoothAdapter.checkBluetoothAddress(remoteId)) {
            return null to R.string.no_uhost_address
        }
        return adapter.getRemoteDevice(remoteId) to null
    }

    private fun connect(remoteId: String?, timeoutMs: Int, result: MethodChannel.Result) {
        if (pending != null) {
            result.success(failed(R.string.connect_busy))
            return
        }
        if (!hasMidi() || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            result.success(failed(R.string.no_midi))
            return
        }
        val (device, error) = device(remoteId)
        if (device == null) {
            result.success(failed(error ?: R.string.no_uhost_address))
            return
        }
        val midiManager = context.getSystemService(Context.MIDI_SERVICE) as? MidiManager
        if (midiManager == null) {
            result.success(failed(R.string.no_midi))
            return
        }

        val attempt = PendingConnect(result, Runnable { cancelPending(R.string.connect_timeout) })
        pending = attempt
        mainHandler.postDelayed(attempt.timeout, timeoutMs.toLong())
        // There is no way to cancel openBluetoothDevice: a late answer after a
        // timeout or a cancel closes the device at once, which drops the link.
        midiManager.openBluetoothDevice(device, { midiDevice: MidiDevice? ->
            if (attempt.done || pending !== attempt) {
                try {
                    midiDevice?.close()
                } catch (_: Exception) {
                }
                return@openBluetoothDevice
            }
            attempt.done = true
            pending = null
            mainHandler.removeCallbacks(attempt.timeout)
            if (midiDevice == null) {
                attempt.result.success(failed(R.string.connect_failed))
                return@openBluetoothDevice
            }
            OwnLink.close()
            OwnLink.device = midiDevice
            OwnLink.address = remoteId
            attempt.result.success(ok())
        }, mainHandler)
    }

    private fun cancelPending(@StringRes reason: Int) {
        val attempt = pending ?: return
        pending = null
        mainHandler.removeCallbacks(attempt.timeout)
        if (attempt.done) return
        attempt.done = true
        attempt.result.success(failed(reason))
    }

    private fun release(result: MethodChannel.Result) {
        if (OwnLink.device == null) {
            result.success(failed(R.string.release_not_own))
            return
        }
        OwnLink.close()
        result.success(ok())
    }

    @SuppressLint("MissingPermission") // checked in device()
    private fun pair(remoteId: String?, result: MethodChannel.Result) {
        val (device, error) = device(remoteId)
        if (device == null) {
            result.success(failed(error ?: R.string.no_uhost_address))
            return
        }
        when {
            device.bondState == BluetoothDevice.BOND_BONDED ->
                result.success(ok(R.string.pair_already))
            device.createBond() -> result.success(ok(R.string.pair_started))
            else -> result.success(failed(R.string.pair_failed))
        }
    }

    @SuppressLint("MissingPermission", "DiscouragedPrivateApi") // checked in device()
    private fun forget(remoteId: String?, result: MethodChannel.Result) {
        val (device, error) = device(remoteId)
        if (device == null) {
            result.success(failed(error ?: R.string.no_uhost_address))
            return
        }
        if (OwnLink.address.equals(remoteId, ignoreCase = true)) OwnLink.close()
        if (device.bondState != BluetoothDevice.BOND_BONDED) {
            result.success(ok(R.string.forget_not_paired))
            return
        }
        // The public CompanionDeviceManager.removeBond() (Android 16+) needs an
        // association made once with the user's approval; until that exists,
        // try the hidden method and fall back to settings.
        val removed = try {
            device.javaClass.getMethod("removeBond").invoke(device) as? Boolean ?: false
        } catch (_: Exception) {
            false
        }
        if (removed) {
            result.success(ok(R.string.forget_done))
        } else {
            openBluetoothSettings()
            result.success(failed(R.string.forget_blocked))
        }
    }

    private fun openBluetoothSettings(): Map<String, Any?> = try {
        context.startActivity(
            Intent(Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        ok()
    } catch (_: Exception) {
        failed(R.string.settings_failed)
    }

    companion object {
        const val CHANNEL = "midibt_home/connection"
        private const val DEFAULT_TIMEOUT_MS = 15_000
    }
}
