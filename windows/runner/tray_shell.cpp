#include "tray_shell.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <utility>
#include <vector>

#include "resource.h"

namespace {

constexpr char kChannelName[] = "midibt_home/windows_shell";

constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayCallbackMessage = WM_APP + 102;

constexpr UINT kMenuStatus = 1;
constexpr UINT kMenuOpen = 2;
constexpr UINT kMenuQuit = 3;

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValueName[] = L"MIDIBT Home";
// The value the app used before it was renamed; removed whenever the setting changes.
constexpr wchar_t kLegacyRunValueName[] = L"MIDI Baton";

std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int length = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (length <= 0) return std::wstring();
  std::wstring utf16(static_cast<size_t>(length), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                        static_cast<int>(utf8.size()), utf16.data(), length);
  return utf16;
}

// Copies |source| into a fixed-size NOTIFYICONDATA field, truncating it.
template <size_t N>
void CopyField(wchar_t (&target)[N], const std::wstring& source) {
  const size_t count = source.size() < N - 1 ? source.size() : N - 1;
  wmemcpy(target, source.c_str(), count);
  target[count] = L'\0';
}

const flutter::EncodableValue* FindArg(const flutter::EncodableMap& args,
                                       const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  return it == args.end() ? nullptr : &it->second;
}

std::wstring StringArg(const flutter::EncodableMap& args, const char* key) {
  const auto* value = FindArg(args, key);
  if (value == nullptr) return std::wstring();
  const auto* str = std::get_if<std::string>(value);
  return str == nullptr ? std::wstring() : Utf16FromUtf8(*str);
}

bool BoolArg(const flutter::EncodableMap& args, const char* key,
             bool fallback) {
  const auto* value = FindArg(args, key);
  if (value == nullptr) return fallback;
  const auto* b = std::get_if<bool>(value);
  return b == nullptr ? fallback : *b;
}

std::wstring CurrentExePath() {
  std::vector<wchar_t> buffer(MAX_PATH);
  for (;;) {
    const DWORD length = ::GetModuleFileNameW(
        nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    if (length == 0) return std::wstring();
    if (length < buffer.size()) return std::wstring(buffer.data(), length);
    buffer.resize(buffer.size() * 2);
  }
}

}  // namespace

TrayShell::TrayShell(HWND hwnd, bool start_hidden) : hwnd_(hwnd) {
  taskbar_created_message_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  show_window_message_ = ::RegisterWindowMessageW(kShowWindowMessageName);
  icon_ = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_DEFAULTCOLOR));
  if (start_hidden) {
    close_to_tray_ = true;
    AddIcon();
  }
}

TrayShell::~TrayShell() {
  Invalidate();
  if (icon_ != nullptr) {
    ::DestroyIcon(icon_);
    icon_ = nullptr;
  }
}

void TrayShell::RegisterChannel(flutter::BinaryMessenger* messenger) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });
}

void TrayShell::Invalidate() {
  RemoveIcon();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
}

void TrayShell::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  static const flutter::EncodableMap kNoArgs;
  const auto* map = std::get_if<flutter::EncodableMap>(call.arguments());
  const flutter::EncodableMap& args = map != nullptr ? *map : kNoArgs;
  const std::string& method = call.method_name();

  if (method == "configure") {
    close_to_tray_ = BoolArg(args, "closeToTray", close_to_tray_);
    const std::wstring tooltip = StringArg(args, "tooltip");
    if (!tooltip.empty()) tooltip_ = tooltip;
    if (close_to_tray_) {
      if (icon_added_) {
        UpdateTooltip();
      } else {
        AddIcon();
      }
    } else {
      RemoveIcon();
      // Without a tray icon a hidden window could never come back.
      if (!::IsWindowVisible(hwnd_)) ShowMainWindow();
    }
    result->Success();
  } else if (method == "notify") {
    const std::wstring title = StringArg(args, "title");
    const std::wstring body = StringArg(args, "body");
    if (icon_added_) ShowBalloon(title, body);
    FlashIfInactive();
    result->Success();
  } else if (method == "getStartAtLogin") {
    result->Success(flutter::EncodableValue(GetStartAtLogin()));
  } else if (method == "setStartAtLogin") {
    const bool enabled = BoolArg(args, "enabled", false);
    if (SetStartAtLogin(enabled)) {
      result->Success();
    } else {
      result->Error("registry", "Could not update the Run key");
    }
  } else if (method == "showWindow") {
    ShowMainWindow();
    result->Success();
  } else {
    result->NotImplemented();
  }
}

bool TrayShell::HandleMessage(HWND hwnd, UINT message, WPARAM wparam,
                              LPARAM lparam, LRESULT* result) {
  if (message == kTrayCallbackMessage) {
    switch (LOWORD(lparam)) {
      case NIN_SELECT:
      case NIN_KEYSELECT:
      case NIN_BALLOONUSERCLICK:
        ShowMainWindow();
        break;
      case WM_CONTEXTMENU:
        ShowContextMenu();
        break;
    }
    *result = 0;
    return true;
  }

  if (message == show_window_message_ && show_window_message_ != 0) {
    ShowMainWindow();
    *result = 0;
    return true;
  }

  if (message == taskbar_created_message_ && taskbar_created_message_ != 0) {
    // Explorer restarted: the old icon is gone.
    if (icon_added_) {
      icon_added_ = false;
      AddIcon();
    }
    return false;
  }

  if (message == WM_CLOSE && close_to_tray_ && icon_added_ && !quitting_) {
    ::ShowWindow(hwnd, SW_HIDE);
    if (!hidden_hint_shown_) {
      hidden_hint_shown_ = true;
      ShowBalloon(L"MIDIBT Home is still running",
                  L"It keeps sharing the keyboard status from the tray. "
                  L"Right-click the icon to quit.");
    }
    *result = 0;
    return true;
  }

  return false;
}

void TrayShell::AddIcon() {
  if (icon_added_ || hwnd_ == nullptr) return;
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = hwnd_;
  data.uID = kTrayIconId;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kTrayCallbackMessage;
  data.hIcon = icon_;
  CopyField(data.szTip, tooltip_);
  if (!::Shell_NotifyIconW(NIM_ADD, &data)) return;
  data.uVersion = NOTIFYICON_VERSION_4;
  ::Shell_NotifyIconW(NIM_SETVERSION, &data);
  icon_added_ = true;
}

void TrayShell::RemoveIcon() {
  if (!icon_added_) return;
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = hwnd_;
  data.uID = kTrayIconId;
  ::Shell_NotifyIconW(NIM_DELETE, &data);
  icon_added_ = false;
}

void TrayShell::UpdateTooltip() {
  if (!icon_added_) return;
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = hwnd_;
  data.uID = kTrayIconId;
  data.uFlags = NIF_TIP | NIF_SHOWTIP;
  CopyField(data.szTip, tooltip_);
  ::Shell_NotifyIconW(NIM_MODIFY, &data);
}

void TrayShell::ShowBalloon(const std::wstring& title,
                            const std::wstring& body) {
  if (!icon_added_) return;
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = hwnd_;
  data.uID = kTrayIconId;
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_INFO;
  CopyField(data.szInfoTitle, title);
  CopyField(data.szInfo, body.empty() ? std::wstring(L" ") : body);
  ::Shell_NotifyIconW(NIM_MODIFY, &data);
}

void TrayShell::FlashIfInactive() {
  if (hwnd_ == nullptr || !::IsWindowVisible(hwnd_) ||
      ::GetForegroundWindow() == hwnd_) {
    return;
  }
  FLASHWINFO info = {};
  info.cbSize = sizeof(info);
  info.hwnd = hwnd_;
  info.dwFlags = FLASHW_ALL | FLASHW_TIMERNOFG;
  ::FlashWindowEx(&info);
}

void TrayShell::ShowMainWindow() {
  if (hwnd_ == nullptr) return;
  ::ShowWindow(hwnd_, ::IsIconic(hwnd_) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(hwnd_);
}

void TrayShell::ShowContextMenu() {
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) return;
  ::AppendMenuW(menu, MF_STRING | MF_GRAYED, kMenuStatus, tooltip_.c_str());
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"Open MIDIBT Home");
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kMenuOpen, FALSE);

  POINT cursor;
  ::GetCursorPos(&cursor);
  // Required so the menu closes when the user clicks elsewhere.
  ::SetForegroundWindow(hwnd_);
  const UINT command = static_cast<UINT>(::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, cursor.x,
      cursor.y, 0, hwnd_, nullptr));
  ::DestroyMenu(menu);

  if (command == kMenuOpen) {
    ShowMainWindow();
  } else if (command == kMenuQuit) {
    quitting_ = true;
    ::PostMessageW(hwnd_, WM_CLOSE, 0, 0);
  }
}

bool TrayShell::GetStartAtLogin() {
  DWORD size = 0;
  const LSTATUS status =
      ::RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunValueName, RRF_RT_REG_SZ,
                     nullptr, nullptr, &size);
  return status == ERROR_SUCCESS && size > sizeof(wchar_t);
}

bool TrayShell::SetStartAtLogin(bool enabled) {
  HKEY key = nullptr;
  if (::RegCreateKeyExW(HKEY_CURRENT_USER, kRunKey, 0, nullptr, 0,
                        KEY_SET_VALUE, nullptr, &key,
                        nullptr) != ERROR_SUCCESS) {
    return false;
  }
  ::RegDeleteValueW(key, kLegacyRunValueName);
  LSTATUS status;
  if (enabled) {
    const std::wstring command = L"\"" + CurrentExePath() + L"\" --tray";
    status = ::RegSetValueExW(
        key, kRunValueName, 0, REG_SZ,
        reinterpret_cast<const BYTE*>(command.c_str()),
        static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
  } else {
    status = ::RegDeleteValueW(key, kRunValueName);
    if (status == ERROR_FILE_NOT_FOUND) status = ERROR_SUCCESS;
  }
  ::RegCloseKey(key);
  return status == ERROR_SUCCESS;
}
