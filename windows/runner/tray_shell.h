#ifndef RUNNER_TRAY_SHELL_H_
#define RUNNER_TRAY_SHELL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

// Window title and class shared with main.cpp's single-instance check.
constexpr wchar_t kMainWindowTitle[] = L"MIDIBT Home";

// Registered (cross-process) message a second instance posts to the first
// one to bring its window back from the tray.
constexpr wchar_t kShowWindowMessageName[] = L"MidiBaton.ShowWindow";

// Notification-area integration for the Windows host: tray icon and menu,
// close-to-tray, balloon notifications (shown as toasts), and start at
// sign-in through the HKCU Run key. Dart talks to it on the
// `midibt_home/windows_shell` method channel.
class TrayShell {
 public:
  // With |start_hidden| (the `--tray` argument from the Run key) the tray icon
  // is added at once, since the window is never shown.
  TrayShell(HWND hwnd, bool start_hidden);
  ~TrayShell();

  TrayShell(const TrayShell&) = delete;
  TrayShell& operator=(const TrayShell&) = delete;

  void RegisterChannel(flutter::BinaryMessenger* messenger);

  // Removes the tray icon and detaches the channel during window teardown.
  void Invalidate();

  // Handles tray, close and show-window messages. Returns true and sets
  // |result| when the message was consumed.
  bool HandleMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam,
                     LRESULT* result);

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void AddIcon();
  void RemoveIcon();
  void UpdateTooltip();
  void ShowMainWindow();
  void ShowContextMenu();
  void ShowBalloon(const std::wstring& title, const std::wstring& body);
  void FlashIfInactive();

  static bool GetStartAtLogin();
  static bool SetStartAtLogin(bool enabled);

  HWND hwnd_;
  bool icon_added_ = false;
  bool close_to_tray_ = false;
  bool quitting_ = false;
  bool hidden_hint_shown_ = false;
  std::wstring tooltip_ = kMainWindowTitle;
  UINT taskbar_created_message_ = 0;
  UINT show_window_message_ = 0;
  HICON icon_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_TRAY_SHELL_H_
