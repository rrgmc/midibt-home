#include "connection_channel.h"

#include "connection_midi_services.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <string>
#include <utility>

namespace {

constexpr char kChannelName[] = "midibt_home/connection";
constexpr uint32_t kDefaultTimeoutMs = 15000;

flutter::EncodableValue OutcomeValue(bool ok, const std::string& message) {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("ok")] = flutter::EncodableValue(ok);
  if (!message.empty()) {
    map[flutter::EncodableValue("message")] = flutter::EncodableValue(message);
  }
  return flutter::EncodableValue(std::move(map));
}

flutter::EncodableValue Names(std::initializer_list<const char*> names) {
  flutter::EncodableList list;
  for (const char* name : names) {
    list.push_back(flutter::EncodableValue(std::string(name)));
  }
  return flutter::EncodableValue(std::move(list));
}

}  // namespace

ConnectionChannel::ConnectionChannel(HWND hwnd) : hwnd_(hwnd) {}

ConnectionChannel::~ConnectionChannel() { Invalidate(); }

std::shared_ptr<ConnectionChannel> ConnectionChannel::Register(
    flutter::BinaryMessenger* messenger, HWND hwnd) {
  auto self = std::shared_ptr<ConnectionChannel>(new ConnectionChannel(hwnd));
  self->channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, kChannelName,
          &flutter::StandardMethodCodec::GetInstance());

  std::weak_ptr<ConnectionChannel> weak_self = self;
  self->channel_->SetMethodCallHandler(
      [weak_self](const flutter::MethodCall<flutter::EncodableValue>& call,
                  Result result) {
        if (auto locked = weak_self.lock()) {
          locked->HandleMethodCall(call, std::move(result));
        } else {
          result->Error("disposed", "Connection channel is disposed");
        }
      });
  return self;
}

void ConnectionChannel::Invalidate() {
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

void ConnectionChannel::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call, Result result) {
  const std::string& method = call.method_name();
  if (method == "getCapabilities") {
    flutter::EncodableMap map;
    if (MidiServicesAvailable()) {
      map[flutter::EncodableValue("actions")] =
          Names({"connect", "release", "forget", "openBluetoothSettings"});
      map[flutter::EncodableValue("needTarget")] =
          Names({"connect", "release", "forget"});
    } else {
      map[flutter::EncodableValue("actions")] =
          Names({"connect", "forget", "openBluetoothSettings"});
      map[flutter::EncodableValue("needTarget")] =
          Names({"connect", "forget"});
    }
    result->Success(flutter::EncodableValue(std::move(map)));
  } else if (method == "connect") {
    RunInBackground(Operation::kConnect, call.arguments(), std::move(result));
  } else if (method == "cancelConnect") {
    // Each Connect also cancels itself at the timeout Dart passed to it.
    std::lock_guard<std::mutex> lock(mutex_);
    if (connect_cancel_) connect_cancel_->store(true);
    result->Success(OutcomeValue(true, ""));
  } else if (method == "release") {
    if (!MidiServicesAvailable()) {
      result->Success(
          OutcomeValue(false, "Windows MIDI Services is not installed."));
      return;
    }
    RunInBackground(Operation::kRelease, call.arguments(), std::move(result));
  } else if (method == "forget") {
    RunInBackground(Operation::kUnpair, call.arguments(), std::move(result));
  } else if (method == "openBluetoothSettings") {
    const auto status = reinterpret_cast<INT_PTR>(
        ::ShellExecuteW(nullptr, L"open", L"ms-settings:bluetooth", nullptr,
                        nullptr, SW_SHOWNORMAL));
    result->Success(status > 32
                        ? OutcomeValue(true, "")
                        : OutcomeValue(false,
                                       "Could not open Bluetooth settings."));
  } else {
    result->NotImplemented();
  }
}

void ConnectionChannel::RunInBackground(
    Operation operation, const flutter::EncodableValue* arguments,
    Result result) {
  std::string remote_id;
  uint32_t timeout_ms = kDefaultTimeoutMs;
  if (const auto* args = std::get_if<flutter::EncodableMap>(arguments)) {
    const auto it = args->find(flutter::EncodableValue("remoteId"));
    if (it != args->end()) {
      if (const auto* value = std::get_if<std::string>(&it->second)) {
        remote_id = *value;
      }
    }
    const auto timeout = args->find(flutter::EncodableValue("timeoutMs"));
    if (timeout != args->end()) {
      if (const auto* value = std::get_if<int32_t>(&timeout->second)) {
        if (*value > 0) timeout_ms = static_cast<uint32_t>(*value);
      }
    }
  }
  const auto address = ParseBluetoothAddress(remote_id);
  if (!address) {
    result->Success(OutcomeValue(
        false, "The WIDI Uhost's address is not known yet. Scan while it is "
               "free."));
    return;
  }

  auto cancel = std::make_shared<std::atomic<bool>>(false);
  if (operation == Operation::kConnect) {
    std::lock_guard<std::mutex> lock(mutex_);
    connect_cancel_ = cancel;
  }
  auto* work = new WorkItem{weak_from_this(), operation, *address, timeout_ms,
                            cancel, std::move(result)};
  if (!::QueueUserWorkItem(&ConnectionChannel::WorkerProc, work,
                           WT_EXECUTEDEFAULT)) {
    Result failed = std::move(work->result);
    delete work;
    failed->Success(OutcomeValue(false, "Could not start the Windows call."));
  }
}

DWORD WINAPI ConnectionChannel::WorkerProc(LPVOID param) {
  std::unique_ptr<WorkItem> work(static_cast<WorkItem*>(param));
  ConnectionOutcome outcome;
  switch (work->operation) {
    case Operation::kConnect:
      outcome = MidiServicesAvailable()
                    ? ConnectWithMidiServices(work->address, work->timeout_ms,
                                              *work->cancel)
                    : PairBleDevice(work->address, work->timeout_ms);
      break;
    case Operation::kRelease:
      outcome = ReleaseWithMidiServices(work->address);
      break;
    case Operation::kUnpair:
      // Stop MIDI Services reconnecting it, so a later pairing does not take
      // the Uhost back on its own.
      if (MidiServicesAvailable()) MidiServicesDisconnect(work->address);
      outcome = UnpairBleDevice(work->address);
      break;
  }
  if (auto channel = work->channel.lock()) {
    channel->EnqueueCompletion(std::move(work->result), std::move(outcome));
  }
  return 0;
}

void ConnectionChannel::EnqueueCompletion(Result result,
                                          ConnectionOutcome outcome) {
  HWND target_hwnd = nullptr;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!alive_ || hwnd_ == nullptr) {
      return;
    }
    pending_.push(PendingReply{std::move(result), std::move(outcome)});
    target_hwnd = hwnd_;
  }
  ::PostMessage(target_hwnd, kConnectionCallbackMessage, 0, 0);
}

void ConnectionChannel::ProcessPendingCallbacks() {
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
    item.result->Success(OutcomeValue(item.outcome.ok, item.outcome.message));
  }
}
