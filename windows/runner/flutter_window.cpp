#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <dwmapi.h>

#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

#ifndef EVENT_OBJECT_CLOAKED
#define EVENT_OBJECT_CLOAKED 0x8017
#endif
#ifndef EVENT_OBJECT_UNCLOAKED
#define EVENT_OBJECT_UNCLOAKED 0x8018
#endif
#ifndef DWMWA_CLOAKED
#define DWMWA_CLOAKED 14
#endif

namespace {

constexpr char kDesktopWindowChannelName[] = "com.jotsy.diary/desktop_window";
constexpr char kMemoryChannelName[] = "com.jotsy.diary/memory";
constexpr char kLanSyncChannelName[] = "com.jotsy.diary/lan_sync";
constexpr UINT_PTR kBackgroundTrimTimerId = 0x4A54;
constexpr UINT kBackgroundTrimDelayMs = 3000;
constexpr UINT kLanSyncNetworkChangedMessage = WM_APP + 0x4A;
constexpr UINT kLanSyncWindowCloakedChangedMessage = WM_APP + 0x4B;

HWND g_lan_sync_hwnd = nullptr;

VOID CALLBACK OnUnicastIpAddressChange(
    PVOID caller_context,
    PMIB_UNICASTIPADDRESS_ROW row,
    MIB_NOTIFICATION_TYPE notification_type) {
  (void)row;
  if (notification_type == MibInitialNotification) {
    return;
  }
  HWND hwnd = reinterpret_cast<HWND>(caller_context);
  if (hwnd != nullptr) {
    PostMessage(hwnd, kLanSyncNetworkChangedMessage, 0, 0);
  }
}

VOID CALLBACK OnWindowCloakEvent(HWINEVENTHOOK hook,
                                 DWORD event,
                                 HWND hwnd,
                                 LONG id_object,
                                 LONG id_child,
                                 DWORD event_thread,
                                 DWORD event_time) {
  (void)hook;
  (void)event;
  (void)id_child;
  (void)event_thread;
  (void)event_time;
  if (id_object != OBJID_WINDOW || hwnd == nullptr ||
      hwnd != g_lan_sync_hwnd) {
    return;
  }
  PostMessage(hwnd, kLanSyncWindowCloakedChangedMessage, 0, 0);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupDesktopWindowChannel();
  SetupMemoryChannel();
  SetupLanSyncChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupDesktopWindowChannel() {
  desktop_window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kDesktopWindowChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  desktop_window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setFullScreen") {
          const auto* args =
              call.arguments() != nullptr
                  ? std::get_if<flutter::EncodableMap>(call.arguments())
                  : nullptr;
          if (args == nullptr) {
            result->Error("INVALID_ARGS",
                          "Expected a map with boolean 'enabled'.");
            return;
          }
          const auto it = args->find(flutter::EncodableValue("enabled"));
          const bool* enabled =
              it != args->end() ? std::get_if<bool>(&it->second) : nullptr;
          if (enabled == nullptr) {
            result->Error("INVALID_ARGS",
                          "Missing boolean 'enabled' argument.");
            return;
          }
          SetFullScreen(*enabled);
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::SetupMemoryChannel() {
  memory_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kMemoryChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  memory_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "trimMemory") {
          bool trim_working_set = false;
          if (const auto* args =
                  call.arguments() != nullptr
                      ? std::get_if<flutter::EncodableMap>(call.arguments())
                      : nullptr) {
            const auto it = args->find(flutter::EncodableValue("level"));
            if (it != args->end()) {
              if (const auto* level = std::get_if<std::string>(&it->second)) {
                trim_working_set = (*level == "background" ||
                                    *level == "pressure" ||
                                    *level == "relocation");
              }
            }
          }
          TrimNativeMemory(trim_working_set);
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::TrimNativeMemory(bool trim_working_set) {
  HeapCompact(GetProcessHeap(), 0);
  if (trim_working_set) {
    SetProcessWorkingSetSizeEx(GetCurrentProcess(), static_cast<SIZE_T>(-1),
                               static_cast<SIZE_T>(-1), 0);
  }
}

void FlutterWindow::NotifyDartMemoryPressure(const char* level) {
  if (!memory_channel_) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("level")] =
      flutter::EncodableValue(std::string(level));
  memory_channel_->InvokeMethod(
      "onMemoryPressure",
      std::make_unique<flutter::EncodableValue>(std::move(args)));
}

void FlutterWindow::ScheduleBackgroundTrim() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  SetTimer(hwnd, kBackgroundTrimTimerId, kBackgroundTrimDelayMs, nullptr);
  background_trim_scheduled_ = true;
}

void FlutterWindow::CancelBackgroundTrim() {
  if (!background_trim_scheduled_) {
    return;
  }
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    KillTimer(hwnd, kBackgroundTrimTimerId);
  }
  background_trim_scheduled_ = false;
}

void FlutterWindow::SetupLanSyncChannel() {
  lan_sync_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kLanSyncChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  lan_sync_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setBackgroundKeepAlive") {
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() == "updateBackgroundNotice") {
          result->Success();
          return;
        }
        if (call.method_name() == "setTransferActive") {
          bool active = false;
          if (const auto* args =
                  call.arguments() != nullptr
                      ? std::get_if<flutter::EncodableMap>(call.arguments())
                      : nullptr) {
            const auto it = args->find(flutter::EncodableValue("active"));
            if (it != args->end()) {
              if (const bool* value = std::get_if<bool>(&it->second)) {
                active = *value;
              }
            }
          }
          SetTransferExecutionState(active);
          result->Success();
          return;
        }
        result->NotImplemented();
      });

  HWND hwnd = GetHandle();
  if (hwnd != nullptr && ip_notify_handle_ == nullptr) {
    NotifyUnicastIpAddressChange(AF_INET, OnUnicastIpAddressChange,
                                 reinterpret_cast<PVOID>(hwnd), FALSE,
                                 &ip_notify_handle_);
  }
  if (hwnd != nullptr && cloak_event_hook_ == nullptr) {
    g_lan_sync_hwnd = hwnd;
    cloak_event_hook_ = SetWinEventHook(
        EVENT_OBJECT_CLOAKED, EVENT_OBJECT_UNCLOAKED, nullptr,
        OnWindowCloakEvent, 0, 0, WINEVENT_OUTOFCONTEXT);
    UpdateWindowCloakState();
  }
}

void FlutterWindow::TeardownLanSyncChannel() {
  if (cloak_event_hook_ != nullptr) {
    UnhookWinEvent(cloak_event_hook_);
    cloak_event_hook_ = nullptr;
  }
  if (g_lan_sync_hwnd == GetHandle()) {
    g_lan_sync_hwnd = nullptr;
  }
  window_cloaked_ = false;
  if (ip_notify_handle_ != nullptr) {
    CancelMibChangeNotify2(ip_notify_handle_);
    ip_notify_handle_ = nullptr;
  }
  SetTransferExecutionState(false);
  if (lan_sync_channel_) {
    lan_sync_channel_->SetMethodCallHandler(nullptr);
    lan_sync_channel_.reset();
  }
}

void FlutterWindow::NotifyDartLanSync(const char* method) {
  if (!lan_sync_channel_) {
    return;
  }
  lan_sync_channel_->InvokeMethod(method, nullptr);
}

void FlutterWindow::UpdateWindowCloakState() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  DWORD cloaked = 0;
  const HRESULT hr =
      DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked));
  const bool next_cloaked = SUCCEEDED(hr) && (cloaked != 0);
  if (next_cloaked == window_cloaked_) {
    return;
  }
  window_cloaked_ = next_cloaked;
  if (!lan_sync_channel_) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("cloaked")] =
      flutter::EncodableValue(window_cloaked_);
  lan_sync_channel_->InvokeMethod(
      "onWindowVisibilityChanged",
      std::make_unique<flutter::EncodableValue>(std::move(args)));
}

void FlutterWindow::SetTransferExecutionState(bool active) {
  if (active == transfer_wake_active_) {
    return;
  }
  transfer_wake_active_ = active;
  if (active) {
    SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED);
  } else {
    SetThreadExecutionState(ES_CONTINUOUS);
  }
}

void FlutterWindow::OnDestroy() {
  CancelBackgroundTrim();
  TeardownLanSyncChannel();
  if (memory_channel_) {
    memory_channel_->SetMethodCallHandler(nullptr);
    memory_channel_.reset();
  }
  if (desktop_window_channel_) {
    desktop_window_channel_->SetMethodCallHandler(nullptr);
    desktop_window_channel_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Observe close/shutdown before Flutter's lifecycle handler intercepts
  // WM_CLOSE for DesktopExitGuard, without consuming the message.
  if (message == WM_CLOSE || (message == WM_ENDSESSION && wparam != 0)) {
    FlushWindowState();
  }

  // Observe minimize/restore and system memory compaction without consuming.
  if (message == WM_SIZE) {
    if (wparam == SIZE_MINIMIZED) {
      ScheduleBackgroundTrim();
    } else if (wparam == SIZE_RESTORED || wparam == SIZE_MAXIMIZED) {
      CancelBackgroundTrim();
    }
  } else if (message == WM_TIMER && wparam == kBackgroundTrimTimerId) {
    CancelBackgroundTrim();
    if (IsIconic(hwnd)) {
      NotifyDartMemoryPressure("background");
      TrimNativeMemory(true);
    }
    return 0;
  } else if (message == WM_COMPACTING) {
    NotifyDartMemoryPressure("pressure");
    TrimNativeMemory(true);
  } else if (message == kLanSyncNetworkChangedMessage) {
    NotifyDartLanSync("onNetworkChanged");
    return 0;
  } else if (message == kLanSyncWindowCloakedChangedMessage) {
    UpdateWindowCloakState();
    return 0;
  } else if (message == WM_ACTIVATEAPP || message == WM_SHOWWINDOW) {
    UpdateWindowCloakState();
  } else if (message == WM_POWERBROADCAST &&
             (wparam == PBT_APMRESUMEAUTOMATIC ||
              wparam == PBT_APMRESUMESUSPEND)) {
    NotifyDartLanSync("onSystemWake");
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
