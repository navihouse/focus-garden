#include "pinned_focus_window.h"

#include <algorithm>
#include <cmath>

namespace {
constexpr int kCompactWidth = 402;
constexpr int kCompactHeight = 358;
constexpr UINT kRefreshFrame = SWP_FRAMECHANGED | SWP_NOACTIVATE;
constexpr UINT kStartFocusDrag = WM_APP + 31;

bool ValidOpacity(double opacity) {
  return opacity >= 0.30 && opacity <= 1.0;
}

bool WriteStyle(HWND window, int index, LONG_PTR style) {
  SetLastError(ERROR_SUCCESS);
  return SetWindowLongPtr(window, index, style) != 0 ||
         GetLastError() == ERROR_SUCCESS;
}
}  // namespace

bool PinnedFocusWindow::SetOpacity(HWND window, double opacity) {
  if (!ValidOpacity(opacity)) return false;
  if (!compact_) return true;  // A preference change while the main view is open.
  const BYTE alpha = static_cast<BYTE>(std::lround(opacity * 255.0));
  return SetLayeredWindowAttributes(window, 0, alpha, LWA_ALPHA) != FALSE;
}

bool PinnedFocusWindow::SetPinned(HWND window, bool pinned, double opacity) {
  if (!pinned) return !original_ || Restore(window);
  if (!ValidOpacity(opacity)) return false;
  if (original_) return SetOpacity(window, opacity);

  WindowState state;
  state.placement.length = sizeof(WINDOWPLACEMENT);
  RECT bounds;
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(MONITORINFO);
  if (!GetWindowPlacement(window, &state.placement) ||
      !GetWindowRect(window, &bounds) ||
      !GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor)) {
    return false;
  }
  state.style = GetWindowLongPtr(window, GWL_STYLE);
  state.extended_style = GetWindowLongPtr(window, GWL_EXSTYLE);
  if ((state.extended_style & WS_EX_LAYERED) &&
      !GetLayeredWindowAttributes(window, &state.color_key, &state.alpha, &state.layer_flags)) {
    return false;
  }

  const UINT dpi = GetDpiForWindow(window);
  if (!dpi) return false;
  const RECT& work = monitor.rcWork;
  const LONG width = std::min<LONG>(MulDiv(kCompactWidth, dpi, 96), work.right - work.left);
  const LONG height = std::min<LONG>(MulDiv(kCompactHeight, dpi, 96), work.bottom - work.top);
  const LONG x = std::clamp(bounds.left + (bounds.right - bounds.left - width) / 2,
                            work.left, work.right - width);
  const LONG y = std::clamp(bounds.top + (bounds.bottom - bounds.top - height) / 2,
                            work.top, work.bottom - height);

  original_ = state;
  if (IsZoomed(window)) ShowWindow(window, SW_RESTORE);
  compact_ = true;
  const LONG_PTR style = (GetWindowLongPtr(window, GWL_STYLE) & ~WS_OVERLAPPEDWINDOW) | WS_POPUP;
  const LONG_PTR extended = (state.extended_style & ~(WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE |
                            WS_EX_STATICEDGE | WS_EX_DLGMODALFRAME)) | WS_EX_LAYERED;
  if (WriteStyle(window, GWL_STYLE, style) &&
      WriteStyle(window, GWL_EXSTYLE, extended) &&
      SetOpacity(window, opacity) &&
      SetWindowPos(window, HWND_TOPMOST, x, y, width, height, kRefreshFrame)) {
    return true;
  }
  Restore(window);
  return false;
}

bool PinnedFocusWindow::Restore(HWND window) {
  compact_ = false;  // The normal view's minimum size applies during restoration.
  const WindowState& state = *original_;
  const bool was_layered = (state.extended_style & WS_EX_LAYERED) != 0;
  const HWND order = (state.extended_style & WS_EX_TOPMOST) ? HWND_TOPMOST : HWND_NOTOPMOST;
  // SetWindowPlacement restores the maximize flag and the pre-maximize rectangle together.
  if (!WriteStyle(window, GWL_STYLE, state.style & ~(WS_MAXIMIZE | WS_MINIMIZE)) ||
      !WriteStyle(window, GWL_EXSTYLE, state.extended_style) ||
      (was_layered && !SetLayeredWindowAttributes(window, state.color_key, state.alpha, state.layer_flags)) ||
      !SetWindowPos(window, order, 0, 0, 0, 0, kRefreshFrame | SWP_NOMOVE | SWP_NOSIZE) ||
      !SetWindowPlacement(window, &state.placement)) {
    compact_ = true;
    return false;
  }
  original_.reset();
  RedrawWindow(window, nullptr, nullptr, RDW_ERASE | RDW_INVALIDATE | RDW_FRAME | RDW_ALLCHILDREN);
  return true;
}

bool PinnedFocusWindow::StartDrag(HWND window) {
  // Reply to the Flutter method call before Windows enters its move loop.
  return compact_ && PostMessage(window, kStartFocusDrag, 0, 0);
}

std::optional<LRESULT> PinnedFocusWindow::HandleMessage(
    HWND window, UINT message, WPARAM wparam, LPARAM lparam) const {
  if (message == kStartFocusDrag) {
    if (compact_ && (GetAsyncKeyState(VK_LBUTTON) & 0x8000)) {
      ReleaseCapture();
      DefWindowProc(window, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
    }
    return 0;
  }
  if (!compact_) return std::nullopt;
  if (message == WM_GETDPISCALEDSIZE) {
    // Supply the exact logical size before Windows sends WM_DPICHANGED. The
    // normal message path still updates Flutter and moves to the suggested rect.
    auto* size = reinterpret_cast<SIZE*>(lparam);
    const int dpi = static_cast<int>(wparam);
    size->cx = MulDiv(kCompactWidth, dpi, 96);
    size->cy = MulDiv(kCompactHeight, dpi, 96);
    return TRUE;
  }
  // window_manager imposes the full dashboard's minimum tracking size.
  if (message == WM_GETMINMAXINFO) return DefWindowProc(window, message, wparam, lparam);
  if (message == WM_SYSCOMMAND &&
      ((wparam & 0xfff0) == SC_MAXIMIZE || (wparam & 0xfff0) == SC_SIZE)) {
    return 0;
  }
  return std::nullopt;
}
