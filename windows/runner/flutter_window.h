#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "ble_system_devices_channel.h"
#include "connection_channel.h"
#include "tray_shell.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  // With |start_hidden| the window stays hidden in the tray after the first
  // frame (started at sign-in with `--tray`).
  FlutterWindow(const flutter::DartProject& project, bool start_hidden);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Passive WinRT channel for querying system-connected BLE MIDI devices.
  std::shared_ptr<BleSystemDevicesChannel> ble_system_devices_channel_;
  std::shared_ptr<ConnectionChannel> connection_channel_;

  // Tray icon, close-to-tray, notifications and start at sign-in.
  std::unique_ptr<TrayShell> tray_shell_;

  bool start_hidden_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
