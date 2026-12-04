#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr char kDesktopWindowChannelName[] = "com.jotsy.diary/desktop_window";
constexpr char kMemoryChannelName[] = "com.jotsy.diary/memory";
constexpr UINT_PTR kBackgroundTrimTimerId = 0x4A54;
constexpr UINT kBackgroundTrimDelayMs = 3000;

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

void FlutterWindow::OnDestroy() {
  CancelBackgroundTrim();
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
