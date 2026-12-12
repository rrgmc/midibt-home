import CoreAudioKit
import CoreMIDI
import Darwin
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let deviceInfoChannel = FlutterMethodChannel(
      name: "midibt_home/ios_device_info",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    deviceInfoChannel.setMethodCallHandler { call, result in
      if call.method == "getDeviceName" {
        result(Self.defaultDeviceName())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    connectionChannel = ConnectionChannel(
      messenger: engineBridge.applicationRegistrar.messenger()
    )
  }

  private var connectionChannel: ConnectionChannel?

  private static func defaultDeviceName() -> String {
    let device = UIDevice.current
    let name = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let model = device.model.trimmingCharacters(in: .whitespacesAndNewlines)
    // On iOS 16+, UIDevice.current.name returns the generic model ("iPad" / "iPhone")
    // unless the app has the user-assigned-device-name entitlement.
    if !name.isEmpty && name.caseInsensitiveCompare(model) != .orderedSame {
      return name
    }

    let machine = hardwareMachineIdentifier()
    if let friendly = friendlyModelName(for: machine) {
      return friendly
    }
    if !machine.isEmpty {
      return machine
    }
    return name.isEmpty ? "iOS device" : name
  }

  private static func hardwareMachineIdentifier() -> String {
    var size = 0
    sysctlbyname("hw.machine", nil, &size, nil, 0)
    guard size > 0 else { return "" }
    var buffer = [CChar](repeating: 0, count: size)
    sysctlbyname("hw.machine", &buffer, &size, nil, 0)
    let machine = String(cString: buffer)
    if machine == "x86_64" || machine == "arm64",
       let simId = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"],
       !simId.isEmpty {
      return simId
    }
    return machine
  }

  private static func friendlyModelName(for id: String) -> String? {
    switch id {
    // iPad
    case "iPad7,5", "iPad7,6": return "iPad (6th gen)"
    case "iPad7,11", "iPad7,12": return "iPad (7th gen)"
    case "iPad11,6", "iPad11,7": return "iPad (8th gen)"
    case "iPad12,1", "iPad12,2": return "iPad (9th gen)"
    case "iPad13,18", "iPad13,19": return "iPad (10th gen)"
    case "iPad15,7", "iPad15,8": return "iPad (A16)"
    // iPad mini
    case "iPad11,1", "iPad11,2": return "iPad mini (5th gen)"
    case "iPad14,1", "iPad14,2": return "iPad mini (6th gen)"
    case "iPad16,1", "iPad16,2": return "iPad mini (A17 Pro)"
    // iPad Air
    case "iPad11,3", "iPad11,4": return "iPad Air (3rd gen)"
    case "iPad13,1", "iPad13,2": return "iPad Air (4th gen)"
    case "iPad13,16", "iPad13,17": return "iPad Air (5th gen)"
    case "iPad14,8", "iPad14,9": return "iPad Air 11\" (M2)"
    case "iPad14,10", "iPad14,11": return "iPad Air 13\" (M2)"
    case "iPad15,3", "iPad15,4": return "iPad Air 11\" (M3)"
    case "iPad15,5", "iPad15,6": return "iPad Air 13\" (M3)"
    // iPad Pro
    case "iPad7,1", "iPad7,2": return "iPad Pro 12.9\" (2nd gen)"
    case "iPad7,3", "iPad7,4": return "iPad Pro 10.5\""
    case "iPad8,1", "iPad8,2", "iPad8,3", "iPad8,4": return "iPad Pro 11\" (1st gen)"
    case "iPad8,5", "iPad8,6", "iPad8,7", "iPad8,8": return "iPad Pro 12.9\" (3rd gen)"
    case "iPad8,9", "iPad8,10": return "iPad Pro 11\" (2nd gen)"
    case "iPad8,11", "iPad8,12": return "iPad Pro 12.9\" (4th gen)"
    case "iPad13,4", "iPad13,5", "iPad13,6", "iPad13,7": return "iPad Pro 11\" (3rd gen)"
    case "iPad13,8", "iPad13,9", "iPad13,10", "iPad13,11": return "iPad Pro 12.9\" (5th gen)"
    case "iPad14,3", "iPad14,4": return "iPad Pro 11\" (4th gen)"
    case "iPad14,5", "iPad14,6": return "iPad Pro 12.9\" (6th gen)"
    case "iPad16,3", "iPad16,4": return "iPad Pro 11\" (M4)"
    case "iPad16,5", "iPad16,6": return "iPad Pro 13\" (M4)"
    // iPhone
    case "iPhone13,1": return "iPhone 12 mini"
    case "iPhone13,2": return "iPhone 12"
    case "iPhone13,3": return "iPhone 12 Pro"
    case "iPhone13,4": return "iPhone 12 Pro Max"
    case "iPhone14,4": return "iPhone 13 mini"
    case "iPhone14,5": return "iPhone 13"
    case "iPhone14,2": return "iPhone 13 Pro"
    case "iPhone14,3": return "iPhone 13 Pro Max"
    case "iPhone14,6": return "iPhone SE (3rd gen)"
    case "iPhone14,7": return "iPhone 14"
    case "iPhone14,8": return "iPhone 14 Plus"
    case "iPhone15,2": return "iPhone 14 Pro"
    case "iPhone15,3": return "iPhone 14 Pro Max"
    case "iPhone15,4": return "iPhone 15"
    case "iPhone15,5": return "iPhone 15 Plus"
    case "iPhone16,1": return "iPhone 15 Pro"
    case "iPhone16,2": return "iPhone 15 Pro Max"
    case "iPhone17,3": return "iPhone 16"
    case "iPhone17,4": return "iPhone 16 Plus"
    case "iPhone17,1": return "iPhone 16 Pro"
    case "iPhone17,2": return "iPhone 16 Pro Max"
    case "iPhone17,5": return "iPhone 16e"
    default: return nil
    }
  }
}

/// Connection actions on `midibt_home/connection` (see
/// `lib/connect/connection_manager.dart`). Every call comes from a user's tap.
///
/// - Connect shows Apple's Bluetooth MIDI picker (`CABTMIDICentralViewController`):
///   the user taps the Uhost there, and the OS pairs and connects it.
/// - Release asks Core MIDI to drop the link (`MIDIBluetoothDriverDisconnect`,
///   iOS 16+). iPadOS may reconnect on its own; see docs/test-matrix.md.
/// - Bluetooth settings opens Settings › Bluetooth through the undocumented
///   `App-prefs:Bluetooth` link, else this app's page in Settings. Forget
///   lives there: iPadOS keeps a paired Uhost connected after Release.
final class ConnectionChannel {
  private let channel: FlutterMethodChannel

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
      var actions = ["connect", "openBluetoothSettings"]
      if #available(iOS 16.0, *) { actions.append("release") }
      result(["actions": actions, "needTarget": ["release"]])
    case "connect":
      result(showPicker())
    case "cancelConnect":
      result(["ok": true])
    case "release":
      result(release(remoteId: args?["remoteId"] as? String))
    case "openBluetoothSettings":
      openBluetoothSettings(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  private func showPicker() -> [String: Any] {
    guard let top = topViewController() else {
      return ["ok": false, "message": "Could not show the Bluetooth MIDI picker."]
    }
    let picker = CABTMIDICentralViewController()
    let navigation = UINavigationController(rootViewController: picker)
    picker.navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .done,
      primaryAction: UIAction { [weak navigation] _ in
        navigation?.dismiss(animated: true)
      }
    )
    navigation.modalPresentationStyle = .formSheet
    top.present(navigation, animated: true)
    return ["ok": true, "message": "Tap the WIDI Uhost in the list, then Done."]
  }

  private func openBluetoothSettings(result: @escaping FlutterResult) {
    // Undocumented; fall back to this app's page in Settings.
    let targets = ["App-prefs:Bluetooth", UIApplication.openSettingsURLString]
      .compactMap { URL(string: $0) }
    func open(_ index: Int) {
      guard index < targets.count else {
        result(["ok": false, "message": "Could not open Settings."])
        return
      }
      UIApplication.shared.open(targets[index]) { opened in
        if opened {
          result(["ok": true])
        } else {
          open(index + 1)
        }
      }
    }
    open(0)
  }

  private func release(remoteId: String?) -> [String: Any] {
    guard #available(iOS 16.0, *) else {
      return ["ok": false, "message": "Needs iPadOS 16 or later."]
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
}
