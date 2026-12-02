#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>

#include "pinned_focus_window.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project, bool start_hidden = false);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> focus_channel_;
  PinnedFocusWindow pinned_window_;
  bool suspend_pending_ = false;
  bool start_hidden_ = false;
  bool music_hotkey_ = false;
  bool timer_hotkey_ = false;
  bool previous_hotkey_ = false, next_hotkey_ = false;
  UINT music_modifiers_ = MOD_CONTROL | MOD_SHIFT;
  UINT timer_modifiers_ = MOD_CONTROL | MOD_ALT;
  UINT music_key_ = VK_SPACE, timer_key_ = VK_SPACE;
  UINT previous_modifiers_ = MOD_CONTROL | MOD_SHIFT;
  UINT next_modifiers_ = MOD_CONTROL | MOD_SHIFT;
  UINT previous_key_ = VK_RIGHT, next_key_ = VK_LEFT;
  void ReleaseHotkeys();
  flutter::EncodableMap AcquireHotkeys();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
