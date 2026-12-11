#ifndef RUNNER_PINNED_FOCUS_WINDOW_H_
#define RUNNER_PINNED_FOCUS_WINDOW_H_

#include <windows.h>

#include <optional>

class PinnedFocusWindow {
 public:
  bool SetPinned(HWND window, bool pinned, double opacity);
  bool SetOpacity(HWND window, double opacity);
  bool StartDrag(HWND window);
  bool HasGlass() const { return glass_available_; }
  std::optional<LRESULT> HandleMessage(HWND window, UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  struct WindowState {
    WINDOWPLACEMENT placement{};
    LONG_PTR style = 0;
    LONG_PTR extended_style = 0;
    COLORREF color_key = 0;
    BYTE alpha = 255;
    DWORD layer_flags = 0;
    int corner_preference = 0;
  };

  bool Restore(HWND window);
  bool ClipGlass(HWND window, int width, int height);
  RECT sizing_start_{};
  int preferred_width_dip_ = 402;
  SIZE clip_size_{};
  bool compositor_corners_ = false;
  bool glass_available_ = false;
  std::optional<WindowState> original_;
  bool compact_ = false;
};

#endif  // RUNNER_PINNED_FOCUS_WINDOW_H_
