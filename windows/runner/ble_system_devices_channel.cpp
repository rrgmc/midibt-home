#include "ble_system_devices_channel.h"

#include <flutter/standard_method_codec.h>

#include <utility>

namespace {

constexpr char kChannelName[] = "midibt_poc1/windows_ble_system_devices";
constexpr char kMethodGetConnectedDevices[] = "getConnectedDevices";

}  // namespace

BleSystemDevicesChannel::BleSystemDevicesChannel(HWND hwnd) : hwnd_(hwnd) {}

BleSystemDevicesChannel::~BleSystemDevicesChannel() { Invalidate(); }

std::shared_ptr<BleSystemDevicesChannel> BleSystemDevicesChannel::Register(
    flutter::BinaryMessenger* messenger, HWND hwnd) {
  auto self = std::shared_ptr<BleSystemDevicesChannel>(
      new BleSystemDevicesChannel(hwnd));
  self->channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, kChannelName,
          &flutter::StandardMethodCodec::GetInstance());

  std::weak_ptr<BleSystemDevicesChannel> weak_self = self;
  self->channel_->SetMethodCallHandler(
      [weak_self](const flutter::MethodCall<flutter::EncodableValue>& call,
                  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                      result) {
        if (auto locked = weak_self.lock()) {
          locked->HandleMethodCall(call, std::move(result));
        } else {
          result->Error("disposed", "BLE system devices channel is disposed");
        }
      });

  return self;
}

void BleSystemDevicesChannel::Invalidate() {
  std::queue<PendingReply> dropped;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    alive_ = false;
    hwnd_ = nullptr;
    std::swap(dropped, pending_);
  }
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
}

void BleSystemDevicesChannel::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != kMethodGetConnectedDevices) {
    result->NotImplemented();
    return;
  }

  std::vector<std::string> service_uuids;
  if (const auto* args =
          std::get_if<flutter::EncodableMap>(call.arguments())) {
    const auto it = args->find(flutter::EncodableValue("serviceUuids"));
    if (it != args->end()) {
      if (const auto* list =
              std::get_if<flutter::EncodableList>(&it->second)) {
        for (const auto& item : *list) {
          if (const auto* uuid = std::get_if<std::string>(&item)) {
            service_uuids.push_back(*uuid);
          }
        }
      }
    }
  }

  auto* work = new WorkItem{
      weak_from_this(),
      std::move(service_uuids),
      std::move(result),
  };

  if (!::QueueUserWorkItem(&BleSystemDevicesChannel::WorkerProc, work,
                           WT_EXECUTEDEFAULT)) {
    auto failed_result = std::move(work->result);
    delete work;
    failed_result->Error("thread_pool_error",
                         "Failed to queue WinRT BLE query on thread pool");
  }
}

DWORD WINAPI BleSystemDevicesChannel::WorkerProc(LPVOID param) {
  std::unique_ptr<WorkItem> work(static_cast<WorkItem*>(param));
  BleSystemDevicesQueryResult query =
      QueryConnectedBleDevicesByServiceUuids(work->service_uuids);

  if (auto channel = work->channel.lock()) {
    channel->EnqueueCompletion(std::move(work->result), std::move(query));
  }
  return 0;
}

void BleSystemDevicesChannel::EnqueueCompletion(
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
    BleSystemDevicesQueryResult query) {
  HWND target_hwnd = nullptr;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!alive_ || hwnd_ == nullptr) {
      return;
    }
    pending_.push(PendingReply{std::move(result), std::move(query)});
    target_hwnd = hwnd_;
  }
  ::PostMessage(target_hwnd, kBleSystemDevicesCallbackMessage, 0, 0);
}

void BleSystemDevicesChannel::ProcessPendingCallbacks() {
  std::queue<PendingReply> ready;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!alive_) {
      return;
    }
    std::swap(ready, pending_);
  }

  while (!ready.empty()) {
    PendingReply item = std::move(ready.front());
    ready.pop();

    if (!item.query.ok) {
      item.result->Error("winrt_error", item.query.error);
      continue;
    }

    flutter::EncodableList list;
    list.reserve(item.query.devices.size());
    for (const auto& dev : item.query.devices) {
      flutter::EncodableMap map;
      map[flutter::EncodableValue("remoteId")] =
          flutter::EncodableValue(dev.remote_id);
      map[flutter::EncodableValue("name")] = flutter::EncodableValue(dev.name);
      map[flutter::EncodableValue("platformName")] =
          flutter::EncodableValue(dev.name);
      list.push_back(flutter::EncodableValue(std::move(map)));
    }
    item.result->Success(flutter::EncodableValue(std::move(list)));
  }
}
