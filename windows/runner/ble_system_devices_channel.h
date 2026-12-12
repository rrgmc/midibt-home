#ifndef RUNNER_BLE_SYSTEM_DEVICES_CHANNEL_H_
#define RUNNER_BLE_SYSTEM_DEVICES_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <vector>

#include "ble_system_devices_winrt.h"

// Custom Win32 message posted to the FlutterWindow HWND when a background
// WinRT query completes and is ready to reply on the Flutter platform thread.
constexpr UINT kBleSystemDevicesCallbackMessage = WM_APP + 101;

class BleSystemDevicesChannel
    : public std::enable_shared_from_this<BleSystemDevicesChannel> {
 public:
  static std::shared_ptr<BleSystemDevicesChannel> Register(
      flutter::BinaryMessenger* messenger, HWND hwnd);

  ~BleSystemDevicesChannel();

  // Drains completed background query replies on the UI thread.
  void ProcessPendingCallbacks();

  // Marks the channel inactive during window teardown so in-flight worker
  // threads do not post to a destroyed HWND or reply to a torn-down engine.
  void Invalidate();

 private:
  struct PendingReply {
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
    BleSystemDevicesQueryResult query;
  };

  struct WorkItem {
    std::weak_ptr<BleSystemDevicesChannel> channel;
    std::vector<std::string> service_uuids;
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
  };

  explicit BleSystemDevicesChannel(HWND hwnd);

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void EnqueueCompletion(
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
      BleSystemDevicesQueryResult query);

  static DWORD WINAPI WorkerProc(LPVOID param);

  HWND hwnd_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::mutex mutex_;
  bool alive_ = true;
  std::queue<PendingReply> pending_;
};

#endif  // RUNNER_BLE_SYSTEM_DEVICES_CHANNEL_H_
