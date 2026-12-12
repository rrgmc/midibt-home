#ifndef RUNNER_CONNECTION_CHANNEL_H_
#define RUNNER_CONNECTION_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <memory>
#include <mutex>
#include <queue>

#include "connection_winrt.h"

// Posted to the FlutterWindow HWND when a background pairing call is done.
constexpr UINT kConnectionCallbackMessage = WM_APP + 103;

// Connection actions on channel `midibt_home/connection` (see
// lib/connect/connection_manager.dart): Pair, Forget and Open Bluetooth
// settings. Every call comes from a user's tap in the app. Connect and Release
// wait for the phase 6 spike on Windows (see docs/plan.md).
class ConnectionChannel
    : public std::enable_shared_from_this<ConnectionChannel> {
 public:
  static std::shared_ptr<ConnectionChannel> Register(
      flutter::BinaryMessenger* messenger, HWND hwnd);

  ~ConnectionChannel();

  // Replies to finished background calls, on the UI thread.
  void ProcessPendingCallbacks();

  // Stops replying during window teardown.
  void Invalidate();

 private:
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  enum class Operation { kPair, kUnpair };

  struct PendingReply {
    Result result;
    ConnectionOutcome outcome;
  };

  struct WorkItem {
    std::weak_ptr<ConnectionChannel> channel;
    Operation operation;
    uint64_t address;
    Result result;
  };

  explicit ConnectionChannel(HWND hwnd);

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call, Result result);
  void RunInBackground(Operation operation,
                       const flutter::EncodableValue* arguments, Result result);
  void EnqueueCompletion(Result result, ConnectionOutcome outcome);

  static DWORD WINAPI WorkerProc(LPVOID param);

  HWND hwnd_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::mutex mutex_;
  bool alive_ = true;
  std::queue<PendingReply> pending_;
};

#endif  // RUNNER_CONNECTION_CHANNEL_H_
