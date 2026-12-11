#include "pinned_focus_window.h"

#include <algorithm>
#include <cmath>
#include <dwmapi.h>

namespace {
constexpr int kCompactWidth = 402;
constexpr int kCompactHeight = 358;
constexpr int kMinimumWidthDip = 240;

LONG HeightForWidth(LONG width) {
  return MulDiv(width, kCompactHeight, kCompactWidth);
}

LONG FitWidth(LONG width, UINT dpi, const RECT& work) {
  // Floor the height-derived limit so rounding never exceeds the usable area.
  const LONG max_width = std::max<LONG>(1, std::min<LONG>(work.right - work.left,
      static_cast<LONG>((work.bottom - work.top) * 1LL * kCompactWidth / kCompactHeight)));
  return std::clamp(width, std::min<LONG>(MulDiv(kMinimumWidthDip, dpi, 96), max_width), max_width);
}

void SizeFromEdge(WPARAM edge, const RECT& start, const RECT& work, UINT dpi, RECT* rect) {
  const bool left = edge == WMSZ_LEFT || edge == WMSZ_TOPLEFT || edge == WMSZ_BOTTOMLEFT;
  const bool right = edge == WMSZ_RIGHT || edge == WMSZ_TOPRIGHT || edge == WMSZ_BOTTOMRIGHT;
  const bool top = edge == WMSZ_TOP || edge == WMSZ_TOPLEFT || edge == WMSZ_TOPRIGHT;
  const bool bottom = edge == WMSZ_BOTTOM || edge == WMSZ_BOTTOMLEFT || edge == WMSZ_BOTTOMRIGHT;
  const LONG start_width = start.right - start.left;
  const LONG from_x = left ? start.right - rect->left : rect->right - start.left;
  const LONG dragged_height = top ? start.bottom - rect->top : rect->bottom - start.top;
  const LONG from_y = MulDiv(dragged_height, kCompactWidth, kCompactHeight);
  const bool use_y = !(left || right) || ((top || bottom) &&
      std::abs(from_y - start_width) > std::abs(from_x - start_width));
  const LONG width = FitWidth(use_y ? from_y : from_x, dpi, work);
  const LONG height = HeightForWidth(width);
  // Keep the opposite corner (or the opposite edge's midpoint) stationary.
  rect->left = left ? start.right - width : right ? start.left :
      start.left + (start_width - width) / 2;
  rect->top = top ? start.bottom - height : bottom ? start.top :
      start.top + (start.bottom - start.top - height) / 2;
  rect->right = rect->left + width;
  rect->bottom = rect->top + height;
}
constexpr UINT kRefreshFrame = SWP_FRAMECHANGED | SWP_NOACTIVATE;
constexpr UINT kStartFocusDrag = WM_APP + 31;
constexpr int kCornerRadiusDip = 8;
constexpr DWORD kCornerPreference = 33;  // DWMWA_WINDOW_CORNER_PREFERENCE

// Windows 10's desktop acrylic composition policy. Load dynamically because
// the SDK does not expose an import library for SetWindowCompositionAttribute.
enum class AccentState : int { disabled = 0, blur = 3, acrylic = 4 };
struct AccentPolicy {
  AccentState state;
  DWORD flags;
  DWORD tint_abgr;
  DWORD animation;
};

bool ApplyAccent(HWND window, AccentState state, DWORD tint) {
  struct CompositionAttributeData {
    int attribute;
    void* data;
    SIZE_T bytes;
  };
  using SetAttribute = BOOL(WINAPI*)(HWND, CompositionAttributeData*);
  static const auto set_attribute = reinterpret_cast<SetAttribute>(
      GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetWindowCompositionAttribute"));
  // The modern recipe flag (0x2) replaces the requested tint opacity with a
  // system-defined one on Windows 11. Use the explicit ABGR acrylic tint.
  AccentPolicy policy{state, 0, tint, 0};
  CompositionAttributeData data{19 /* WCA_ACCENT_POLICY */, &policy, sizeof(policy)};
  return set_attribute && set_attribute(window, &data);
}

bool ValidOpacity(double opacity) {
  return opacity >= 0.30 && opacity <= 1.0;
}

bool SystemAllowsGlass() {
  HIGHCONTRASTW contrast{};
  contrast.cbSize = sizeof(contrast);
  if (SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0) &&
      (contrast.dwFlags & HCF_HIGHCONTRASTON)) return false;
  DWORD transparency = 1;
  DWORD size = sizeof(transparency);
  const auto read = RegGetValueW(HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"EnableTransparency",
      RRF_RT_REG_DWORD, nullptr, &transparency, &size);
  return read != ERROR_SUCCESS || transparency != 0;
}

bool WriteStyle(HWND window, int index, LONG_PTR style) {
  SetLastError(ERROR_SUCCESS);
  return SetWindowLongPtr(window, index, style) != 0 ||
         GetLastError() == ERROR_SUCCESS;
}
}  // namespace

bool PinnedFocusWindow::ClipGlass(HWND window, int width, int height) {
  if (compositor_corners_) return true;
  if (clip_size_.cx == width && clip_size_.cy == height) return true;
  const int diameter = MulDiv(2 * kCornerRadiusDip, GetDpiForWindow(window), 96);
  HRGN region = CreateRoundRectRgn(0, 0, width + 1, height + 1, diameter, diameter);
  if (!region) return false;
  // Changing a region can synchronously send another WM_SIZE.
  clip_size_ = {width, height};
  if (SetWindowRgn(window, region, TRUE)) return true;  // Owned by the window.
  DeleteObject(region);
  clip_size_ = {};
  return false;
}

bool PinnedFocusWindow::SetOpacity(HWND window, double opacity) {
  if (!ValidOpacity(opacity)) return false;
  if (!compact_) return true;  // A preference change while the main view is open.
  // Tint the blurred backdrop alone: the Flutter child supplies premultiplied
  // RGBA controls over it, so digits and buttons retain their full contrast.
  const DWORD alpha = static_cast<DWORD>(std::lround(opacity * 255.0));
  const DWORD tint = (alpha << 24) | RGB(39, 39, 39);
  const bool was_available = glass_available_;
  glass_available_ = SystemAllowsGlass() &&
      (ApplyAccent(window, AccentState::acrylic, tint) ||
       ApplyAccent(window, AccentState::blur, tint));
  if (!glass_available_ && was_available) ApplyAccent(window, AccentState::disabled, 0);
  // Pinning and controls remain available if Windows disables the material.
  // Flutter paints a solid neutral panel when HasGlass() is false.
  return true;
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
  const bool supports_corners = SUCCEEDED(DwmGetWindowAttribute(
      window, kCornerPreference, &state.corner_preference, sizeof(state.corner_preference)));
  if ((state.extended_style & WS_EX_LAYERED) &&
      !GetLayeredWindowAttributes(window, &state.color_key, &state.alpha, &state.layer_flags)) {
    return false;
  }

  const UINT dpi = GetDpiForWindow(window);
  if (!dpi) return false;
  const RECT& work = monitor.rcWork;
  const LONG width = FitWidth(MulDiv(preferred_width_dip_, dpi, 96), dpi, work);
  const LONG height = HeightForWidth(width);
  const LONG x = std::clamp(bounds.left + (bounds.right - bounds.left - width) / 2,
                            work.left, work.right - width);
  const LONG y = std::clamp(bounds.top + (bounds.bottom - bounds.top - height) / 2,
                            work.top, work.bottom - height);

  original_ = state;
  if (IsZoomed(window)) ShowWindow(window, SW_RESTORE);
  compact_ = true;
  // A window region clips Flutter, but recent DWM versions paint their acrylic
  // outside it. Ask the compositor to clip the actual backdrop as well.
  const int rounded = 2;  // DWMWCP_ROUND
  compositor_corners_ = supports_corners && SUCCEEDED(
      DwmSetWindowAttribute(window, kCornerPreference, &rounded, sizeof(rounded)));
  const LONG_PTR style = (GetWindowLongPtr(window, GWL_STYLE) & ~WS_OVERLAPPEDWINDOW) | WS_POPUP | WS_THICKFRAME;
  const LONG_PTR extended = state.extended_style & ~(WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE |
                            WS_EX_STATICEDGE | WS_EX_DLGMODALFRAME | WS_EX_LAYERED);
  if (WriteStyle(window, GWL_STYLE, style) &&
      WriteStyle(window, GWL_EXSTYLE, extended) &&
      SetWindowPos(window, HWND_TOPMOST, x, y, width, height, kRefreshFrame) &&
      SetOpacity(window, opacity) &&
      ClipGlass(window, width, height)) {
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
  ApplyAccent(window, AccentState::disabled, 0);
  glass_available_ = false;
  if (compositor_corners_) {
    DwmSetWindowAttribute(window, kCornerPreference, &state.corner_preference,
                          sizeof(state.corner_preference));
    compositor_corners_ = false;
  } else {
    SetWindowRgn(window, nullptr, TRUE);
  }
  clip_size_ = {};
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
    HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == kStartFocusDrag) {
    if (compact_ && (GetAsyncKeyState(VK_LBUTTON) & 0x8000)) {
      ReleaseCapture();
      DefWindowProc(window, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
    }
    return 0;
  }
  if (!compact_) return std::nullopt;
  // Keep Windows' native sizing loop but give the entire borderless surface to Flutter.
  if (message == WM_NCCALCSIZE) return 0;
  if (message == WM_ENTERSIZEMOVE) GetWindowRect(window, &sizing_start_);
  if (message == WM_SIZING) {
    MONITORINFO monitor{};
    monitor.cbSize = sizeof(monitor);
    const UINT dpi = GetDpiForWindow(window);
    if (dpi && GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor)) {
      auto* rect = reinterpret_cast<RECT*>(lparam);
      SizeFromEdge(wparam, sizing_start_, monitor.rcWork, dpi, rect);
      return TRUE;
    }
  }
  if (message == WM_EXITSIZEMOVE) {
    RECT rect;
    const UINT dpi = GetDpiForWindow(window);
    if (dpi && GetWindowRect(window, &rect))
      preferred_width_dip_ = MulDiv(rect.right - rect.left, 96, dpi);
  }
  if (message == WM_SIZE && wparam != SIZE_MINIMIZED) {
    ClipGlass(window, LOWORD(lparam), HIWORD(lparam));
  }
  if (message == WM_GETDPISCALEDSIZE) {
    // Supply the exact logical size before Windows sends WM_DPICHANGED. The
    // normal message path still updates Flutter and moves to the suggested rect.
    auto* size = reinterpret_cast<SIZE*>(lparam);
    const int dpi = static_cast<int>(wparam);
    size->cx = MulDiv(preferred_width_dip_, dpi, 96);
    size->cy = HeightForWidth(size->cx);
    return TRUE;
  }
  // window_manager imposes the full dashboard's minimum tracking size.
  if (message == WM_GETMINMAXINFO) return DefWindowProc(window, message, wparam, lparam);
  if (message == WM_SYSCOMMAND &&
      (wparam & 0xfff0) == SC_MAXIMIZE) {
    return 0;
  }
  return std::nullopt;
}
