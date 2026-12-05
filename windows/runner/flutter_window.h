#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupDesktopWindowChannel();
  void SetupMemoryChannel();
  void TrimNativeMemory(bool trim_working_set);
  void NotifyDartMemoryPressure(const char* level);
  void ScheduleBackgroundTrim();
  void CancelBackgroundTrim();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Channel for desktop window state controls (e.g. borderless fullscreen).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      desktop_window_channel_;

  // Channel for bidirectional memory trimming and low-memory signaling.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      memory_channel_;

  bool background_trim_scheduled_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
