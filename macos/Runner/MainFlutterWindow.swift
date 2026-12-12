import Cocoa
import CoreAudioKit
import CoreMIDI
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var connectionChannel: ConnectionChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    connectionChannel = ConnectionChannel(
      messenger: flutterViewController.engine.binaryMessenger
    )

    super.awakeFromNib()
  }
}

/// Connection actions on `midibt_home/connection` (see
/// `lib/connect/connection_manager.dart`). Every call comes from a user's tap.
///
/// - Connect shows the Bluetooth window of Audio MIDI Setup
///   (`CABTLEMIDIWindowController`): the user clicks Connect next to the Uhost.
/// - Release asks Core MIDI to drop the link (`MIDIBluetoothDriverDisconnect`).
///   macOS may reconnect on its own; see docs/test-matrix.md.
/// - Bluetooth settings and Audio MIDI Setup open the OS screens.
final class ConnectionChannel {
  private let channel: FlutterMethodChannel
  private var bluetoothWindow: CABTLEMIDIWindowController?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "midibt_home/connection", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "getCapabilities":
      var actions = ["connect", "openBluetoothSettings", "openMidiSetup"]
      if #available(macOS 13.0, *) { actions.append("release") }
      result(["actions": actions, "needTarget": ["release"]])
    case "connect":
      result(showBluetoothWindow())
    case "cancelConnect":
      result(["ok": true])
    case "release":
      result(release(remoteId: args?["remoteId"] as? String))
    case "openBluetoothSettings":
      result(openBluetoothSettings())
    case "openMidiSetup":
      result(openMidiSetup())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func showBluetoothWindow() -> [String: Any] {
    let controller = bluetoothWindow ?? CABTLEMIDIWindowController()
    bluetoothWindow = controller
    controller.showWindow(nil)
    controller.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    return ["ok": true, "message": "Click Connect next to the WIDI Uhost."]
  }

  private func release(remoteId: String?) -> [String: Any] {
    guard #available(macOS 13.0, *) else {
      return ["ok": false, "message": "Needs macOS 13 or later."]
    }
    guard let remoteId, !remoteId.isEmpty else {
      return ["ok": false, "message": "The WIDI Uhost's identifier is not known yet."]
    }
    let status = MIDIBluetoothDriverDisconnect(remoteId as CFString)
    if status == noErr {
      return ["ok": true]
    }
    return ["ok": false, "message": "Core MIDI did not release it (error \(status))."]
  }

  private func openBluetoothSettings() -> [String: Any] {
    // Undocumented, works through Sequoia; fall back to System Settings.
    let targets = [
      "x-apple.systempreferences:com.apple.BluetoothSettings",
      "x-apple.systempreferences:",
    ]
    for target in targets {
      if let url = URL(string: target), NSWorkspace.shared.open(url) {
        return ["ok": true]
      }
    }
    return ["ok": false, "message": "Could not open System Settings."]
  }

  private func openMidiSetup() -> [String: Any] {
    guard let url = NSWorkspace.shared.urlForApplication(
      withBundleIdentifier: "com.apple.audio.AudioMIDISetup"
    ) else {
      return ["ok": false, "message": "Audio MIDI Setup was not found."]
    }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    return ["ok": true]
  }
}
