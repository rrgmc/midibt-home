#include "connection_midi_services.h"

#include <windows.h>

#include <cstdio>
#include <optional>
#include <string>

namespace {

// The console cannot hang for long, but a stuck one must not block the tap.
constexpr DWORD kConsoleTimeoutMs = 10000;

std::optional<std::wstring> MidiConsolePath() {
  wchar_t path[MAX_PATH];
  const DWORD length = ::ExpandEnvironmentStringsW(
      L"%ProgramFiles%\\Windows MIDI Services\\Tools\\midi.exe", path,
      MAX_PATH);
  if (length == 0 || length > MAX_PATH) return std::nullopt;
  const DWORD attributes = ::GetFileAttributesW(path);
  if (attributes == INVALID_FILE_ATTRIBUTES ||
      (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    return std::nullopt;
  }
  return std::wstring(path);
}

// MIDI Services names a Bluetooth device by its address: 12 hex digits.
std::wstring DeviceId(uint64_t address) {
  wchar_t id[13];
  std::swprintf(id, 13, L"%012llX", static_cast<unsigned long long>(address));
  return id;
}

// The last non-empty line of the console's output, for an error message.
std::string LastLine(const std::string& output) {
  size_t end = output.find_last_not_of(" \r\n\t");
  if (end == std::string::npos) return {};
  size_t start = output.find_last_of("\r\n", end);
  start = start == std::string::npos ? 0 : start + 1;
  return output.substr(start, end - start + 1);
}

ConnectionOutcome RunBluetoothCommand(const wchar_t* verb, uint64_t address) {
  const auto console = MidiConsolePath();
  if (!console) {
    return {false, "Windows MIDI Services is not installed."};
  }

  SECURITY_ATTRIBUTES inherit{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
  HANDLE read_end = nullptr;
  HANDLE write_end = nullptr;
  // Large enough for the console's few lines, so it never blocks on a full
  // pipe while we wait for it to exit.
  if (!::CreatePipe(&read_end, &write_end, &inherit, 64 * 1024)) {
    return {false, "Could not start Windows MIDI Services."};
  }
  ::SetHandleInformation(read_end, HANDLE_FLAG_INHERIT, 0);

  std::wstring command = L"\"" + *console + L"\" bluetooth " + verb + L" " +
                         DeviceId(address);
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  startup.dwFlags = STARTF_USESTDHANDLES;
  startup.hStdInput = nullptr;
  startup.hStdOutput = write_end;
  startup.hStdError = write_end;
  PROCESS_INFORMATION process{};
  const BOOL started = ::CreateProcessW(
      console->c_str(), command.data(), nullptr, nullptr, TRUE,
      CREATE_NO_WINDOW, nullptr, nullptr, &startup, &process);
  ::CloseHandle(write_end);
  if (!started) {
    ::CloseHandle(read_end);
    return {false, "Could not start Windows MIDI Services."};
  }

  const DWORD wait = ::WaitForSingleObject(process.hProcess, kConsoleTimeoutMs);
  DWORD exit_code = 1;
  if (wait == WAIT_OBJECT_0) {
    ::GetExitCodeProcess(process.hProcess, &exit_code);
  } else {
    ::TerminateProcess(process.hProcess, 1);
  }
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);

  std::string output;
  char buffer[4096];
  DWORD available = 0;
  while (::PeekNamedPipe(read_end, nullptr, 0, nullptr, &available, nullptr) &&
         available > 0) {
    DWORD read = 0;
    if (!::ReadFile(read_end, buffer, sizeof(buffer), &read, nullptr) ||
        read == 0) {
      break;
    }
    output.append(buffer, read);
  }
  ::CloseHandle(read_end);

  if (wait != WAIT_OBJECT_0) {
    return {false, "Windows MIDI Services did not answer in time."};
  }
  if (exit_code != 0) {
    const std::string detail = LastLine(output);
    return {false, "Windows MIDI Services: " +
                       (detail.empty() ? "exit code " + std::to_string(exit_code)
                                       : detail)};
  }
  return {true, ""};
}

}  // namespace

bool MidiServicesAvailable() { return MidiConsolePath().has_value(); }

ConnectionOutcome MidiServicesConnect(uint64_t address) {
  return RunBluetoothCommand(L"connect", address);
}

ConnectionOutcome MidiServicesDisconnect(uint64_t address) {
  return RunBluetoothCommand(L"disconnect", address);
}
