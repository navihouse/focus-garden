"""Windows compositor regression probe. Requires pywin32, Pillow and an interactive desktop.

Build test_support/pinned_window_probe.dart; pass that executable and an empty
results directory. Only the isolated probe and our own patterned test window are used.
"""
import argparse
import ctypes
import json
import os
from pathlib import Path
import subprocess
import time
import struct
import tkinter

from PIL import Image, ImageChops, ImageStat

import win32con as con
import win32gui as gui
import win32process


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def capture(rect):
    left, top, right, bottom = rect
    w, h = right - left, bottom - top
    screen = gui.GetDC(0)
    memory = gui.CreateCompatibleDC(screen)
    bitmap = gui.CreateCompatibleBitmap(screen, w, h)
    previous = gui.SelectObject(memory, bitmap)
    try:
        try:
            gui.BitBlt(memory, 0, 0, w, h, screen, left, top, con.SRCCOPY | 0x40000000)
        finally:
            gui.SelectObject(memory, previous)
        # A negative height returns top-down BGRX pixels. Only this test rectangle
        # is transferred; no full screen capture or clipboard is involved.
        header = ctypes.create_string_buffer(
            struct.pack('<IiiHHIIiiII4x', 40, w, -h, 1, 32, 0, 0, 0, 0, 0, 0))
        pixels = ctypes.create_string_buffer(4 * w * h)
        lines = ctypes.windll.gdi32.GetDIBits(ctypes.c_void_p(int(memory)), ctypes.c_void_p(int(bitmap)),
                                               0, h, pixels, header, 0)
        check(lines == h, 'Could not capture the compositor test rectangle')
        return Image.frombytes('RGB', (w, h), pixels.raw, 'raw', 'BGRX')
    finally:
        gui.DeleteObject(bitmap)
        gui.DeleteDC(memory)
        gui.ReleaseDC(0, screen)


def intersects(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def visible_over(rect):
    # Enumerate in Z order and exclude virtual-desktop cloaked surfaces.
    visible = []

    def visit(hwnd, _):
        if gui.IsWindowVisible(hwnd) and intersects(gui.GetWindowRect(hwnd), rect):
            cloaked = ctypes.c_uint()
            ctypes.windll.dwmapi.DwmGetWindowAttribute(ctypes.c_void_p(hwnd), 14,
                                                       ctypes.byref(cloaked), 4)
            if not cloaked.value:
                visible.append(hwnd)
        return True

    gui.EnumWindows(visit, None)
    return visible


def sample_material(window, fixture, canvas, stage, folder):
    rect = gui.GetWindowRect(window)
    left, top, right, bottom = rect
    w, h = right - left, bottom - top
    pad = max(160, w // 3)  # Surround the blur kernel with controlled colors too.
    width, height = w + 2 * pad, h + 2 * pad
    pid = win32process.GetWindowThreadProcessId(window)[1]
    fixture.geometry(f'{width}x{height}')
    fixture.deiconify()
    fixture.update()
    back = gui.GetAncestor(fixture.winfo_id(), con.GA_ROOT)
    owned = [hwnd for hwnd in visible_over(rect)
             if win32process.GetWindowThreadProcessId(hwnd)[1] == pid]
    check(window in owned, 'Cannot locate visible probe before measurement')
    gui.SetWindowPos(back, owned[-1], left - pad, top - pad, width, height, con.SWP_NOACTIVATE)
    fixture.update()

    def verify_coverage(crop):
        x, y = gui.ClientToScreen(canvas.winfo_id(), (0, 0))
        cw, ch = canvas.winfo_width(), canvas.winfo_height()
        check(x <= crop[0] and y <= crop[1] and x + cw >= crop[2] and y + ch >= crop[3],
              'Test backdrop does not cover the capture bounds')
        stack = visible_over(crop)
        check(back in stack and window in stack[:stack.index(back)],
              'Test fixture and glass are not in the expected Z order')
        check(all(win32process.GetWindowThreadProcessId(hwnd)[1] == pid
                  for hwnd in stack[:stack.index(back)]), 'Another window overlaps the test fixture')

    def snap(crop=rect):
        fixture.update()
        ctypes.windll.dwmapi.DwmFlush()
        time.sleep(.45)
        ctypes.windll.dwmapi.DwmFlush()
        verify_coverage(crop)
        frame = capture(crop)
        verify_coverage(crop)
        return frame

    def solid(color):
        canvas.delete('all')
        canvas.configure(background=color)
        return snap()

    def pattern(step, phase):
        canvas.delete('all')
        canvas.configure(background='black')
        for x in range(phase - 2 * step, width, 2 * step):
            canvas.create_rectangle(x, 0, x + step, height, outline='', fill='white')
        return snap()

    # Measure the same clear patch left of the dial in each frame. Subtract
    # complementary patterns so fixed tint, grain and edge lighting cancel.
    patch = (w * 7 // 100, h * 42 // 100, w * 12 // 100, h * 55 // 100)

    def difference(first, second):
        return ImageStat.Stat(ImageChops.difference(first.crop(patch), second.crop(patch))
                              .convert('L')).mean[0]

    try:
        dark, bright = solid('black'), solid('white')
        response = difference(dark, bright)
        # Measure the outermost pixels and a second inset closer to the
        # antialiased arc. The corner radius varies with Windows/DPI.
        # Compare a pair of solid fixtures to allow for the desktop shadow.
        delta = ImageChops.difference(dark, bright).convert('L')
        inset = max(1, round(2 * w / 402))
        outer_corner = [
            round(ImageStat.Stat(delta.crop((x, y, x+2, y+2))).mean[0], 1)
            for x in (0, w-2) for y in (0, h-2)
        ]
        inner_corner = [
            round(ImageStat.Stat(delta.crop((x-1, y-1, x+2, y+2))).mean[0], 1)
            for x in (inset, w-1-inset) for y in (inset, h-1-inset)
        ]
        # A neutral fixture must not acquire the old theme's green accent.
        red, green, blue = dark.split()
        lightest = ImageChops.lighter(red, ImageChops.lighter(green, blue))
        darkest = ImageChops.darker(red, ImageChops.darker(green, blue))
        chroma = ImageChops.subtract(lightest, darkest).histogram()
        colored_fraction = sum(chroma[25:]) / (w*h)
        clock = (w * 34 // 100, h * 37 // 100, w * 66 // 100, h * 47 // 100)
        ink = dark.crop(clock).convert('L').getextrema()[1]
        lo, hi = bright.crop(clock).convert('L').getextrema()
        measurement = dict(backdropChange=round(response, 1), cornerResponse=outer_corner,
                           cornerInsetResponse=inner_corner,
                           clockInk=ink, clockContrast=hi-lo,
                           tintedFraction=round(colored_fraction, 4))
        if stage != 'opaque':
            # Place our sample in the middle of a broad stripe, then reverse the
            # black and white. Uniform alpha transfers broad and fine detail
            # equally; real blur transfers broad fields while averaging fine bars.
            wide_step = w // 2
            center = pad + (patch[0] + patch[2]) // 2
            phase = (center - wide_step // 2) % (2 * wide_step)
            broad = difference(pattern(wide_step, phase), pattern(wide_step, phase + wide_step))
            fine_step = max(2, round(w / 160))
            fine = difference(pattern(fine_step, 0), pattern(fine_step, fine_step))
            measurement.update(coarseContrast=round(broad, 1), fineContrast=round(fine, 1))
        if stage in ('pinned', 'transparent'):
            # Test art deliberately has hard edges; all softening inside the
            # card must come from the running application. The fixture extends
            # past the rounded corners and the screenshot border.
            canvas.delete('all')
            canvas.configure(background='#283346')
            canvas.create_polygon(0, height, width, 0, width, height, fill='#708093', outline='')
            canvas.create_oval(pad-w//2, pad+h//2, pad+w*3//4, pad+h*3//2,
                               fill='#b08393', outline='')
            canvas.create_oval(pad+w*2//3, pad-h//2, pad+w*4//3, pad+h//2,
                               fill='#738b81', outline='')
            margin = 12
            preview = snap((left-margin, top-margin, right+margin, bottom+margin))
            name = 'default-frosted-preview.png' if stage == 'pinned' else 'frosted-preview.png'
            preview.save(folder / name)
        return measurement
    finally:
        fixture.withdraw()
        fixture.update()


def verify_mouse_resize(window):
    user = ctypes.windll.user32
    pid = win32process.GetWindowThreadProcessId(window)[1]
    saved_cursor = gui.GetCursorPos()
    dpi = user.GetDpiForWindow(ctypes.c_void_p(window))
    inset = max(3, round(5 * dpi / 96))
    results = []
    try:
        for x, y, delta in [(1, 0, 42), (-1, 0, -35), (0, 1, 40), (0, -1, -35),
                            (1, 1, 44), (-1, 1, -38), (1, -1, 38), (-1, -1, -30)]:
            left, top, right, bottom = gui.GetWindowRect(window)
            width = right - left
            px = left + inset if x < 0 else right - inset if x > 0 else (left + right) // 2
            py = top + inset if y < 0 else bottom - inset if y > 0 else (top + bottom) // 2
            target = gui.WindowFromPoint((px, py))
            check(target and win32process.GetWindowThreadProcessId(target)[1] == pid,
                  'Resize handle is obscured')
            user.SetCursorPos(px, py)
            time.sleep(.15)
            check(gui.GetCursorPos() == (px, py), f'Cursor did not reach test window at {(px, py)}')
            user.mouse_event(con.MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
            try:
                time.sleep(.15)
                check(user.GetAsyncKeyState(con.VK_LBUTTON) & 0x8000, 'Interactive desktop rejected mouse input')
                for step in range(1, 9):
                    user.SetCursorPos(px + x * delta * step // 8, py + y * delta * step // 8)
                    time.sleep(.04)
            finally:
                user.mouse_event(con.MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
            time.sleep(.15)
            nl, nt, nr, nb = gui.GetWindowRect(window)
            w, h = nr - nl, nb - nt
            print(f'Resize {(x,y)}: {width} -> {w} x {h}', flush=True)
            check((w - width) * (1 if delta > 0 else -1) > 10,
                  f'Handle {(x,y)} failed to resize: {width} -> {w}')
            check(abs(h - w * 358 / 402) <= 1, f'Aspect drift: {w} x {h}')
            if x:
                check(abs((nl-left) if x > 0 else (nr-right)) <= 1, 'Horizontal anchor moved')
            if y:
                check(abs((nt-top) if y > 0 else (nb-bottom)) <= 1, 'Vertical anchor moved')
            check(gui.GetWindowLong(window, con.GWL_EXSTYLE) & con.WS_EX_TOPMOST,
                  'Resizing removed topmost')
            results.append([w, h])
    finally:
        user.SetCursorPos(*saved_cursor)
    return results


def verify(executable, folder):
    folder.mkdir(parents=True, exist_ok=True)
    check(not any(folder.iterdir()), 'Use an empty results directory')
    ctypes.windll.user32.SetThreadDpiAwarenessContext(ctypes.c_void_p(-4))
    fixture = tkinter.Tk()
    fixture.withdraw()
    fixture.overrideredirect(True)
    canvas = tkinter.Canvas(fixture, highlightthickness=0, borderwidth=0)
    canvas.pack(fill='both', expand=True)
    env = dict(os.environ, FOCUS_NATIVE_PROBE='1', FOCUS_PIN_PROBE_DIR=str(folder))
    process = subprocess.Popen([str(executable)], cwd=executable.parent, env=env)
    title = f'Focus Garden glass probe {process.pid}'
    material = {}
    try:
        for stage in ('normal', 'pinned', 'opaque', 'transparent', 'restored',
                      'maximized', 'from-maximized', 'restored-maximized', 'normal-again'):
            deadline = time.monotonic() + 35
            while not (folder / (stage + '.ready')).exists():
                if (folder / 'error.json').exists():
                    raise RuntimeError((folder / 'error.json').read_text(encoding='utf-8'))
                check(process.poll() is None, f'Probe exited before {stage}')
                check(time.monotonic() < deadline, f'Timed out waiting for {stage}')
                time.sleep(.05)
            window = gui.FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', title)
            check(window and win32process.GetWindowThreadProcessId(window)[1] == process.pid,
                  'Cannot locate the isolated probe window')
            rect = gui.GetWindowRect(window)
            style = gui.GetWindowLong(window, con.GWL_STYLE)
            extended = gui.GetWindowLong(window, con.GWL_EXSTYLE)
            placement = gui.GetWindowPlacement(window)
            if stage == 'normal':
                original_rect = rect
                original_frame = style & (con.WS_CAPTION | con.WS_THICKFRAME)
                original_extended = extended & (con.WS_EX_TOPMOST | con.WS_EX_LAYERED)
                check(original_frame, 'Baseline window has no frame')
            elif stage in ('pinned', 'opaque', 'transparent', 'from-maximized'):
                dpi = ctypes.windll.user32.GetDpiForWindow(ctypes.c_void_p(window))
                width, height = rect[2] - rect[0], rect[3] - rect[1]
                expected = resized[-1] if stage == 'from-maximized' else (402 * dpi / 96, 358 * dpi / 96)
                check(abs(width - expected[0]) <= 1 and abs(height - expected[1]) <= 1,
                      f'Incorrect compact size at {dpi} DPI: {rect}')
                check(extended & con.WS_EX_TOPMOST, 'Pinned window lost topmost style')
                check(not style & con.WS_CAPTION and gui.GetClientRect(window) == (0, 0, width, height),
                      'Pinned glass no longer fills the borderless window')
                if stage != 'from-maximized':
                    material[stage] = sample_material(window, fixture, canvas, stage, folder)
                    if stage == 'transparent':
                        resized = verify_mouse_resize(window)
                else:
                    check(placement[1] != con.SW_SHOWMAXIMIZED, 'Pinned window still maximized')
            else:
                check(style & (con.WS_CAPTION | con.WS_THICKFRAME) == original_frame,
                      f'{stage}: window frame differs from baseline')
                check(extended & (con.WS_EX_TOPMOST | con.WS_EX_LAYERED) == original_extended,
                      f'{stage}: original window styles not restored')
                if stage in ('maximized', 'restored-maximized'):
                    check(placement[1] == con.SW_SHOWMAXIMIZED, f'{stage}: not maximized')
                else:
                    check(rect == original_rect, f'{stage}: {rect} differs from {original_rect}')
            (folder / (stage + '.ack')).touch()
        check(process.wait(timeout=10) == 0, 'Probe timer or cleanup failed')
        print(json.dumps(material, indent=2), flush=True)
        check(material['opaque']['backdropChange'] < 10, f'Opaque tint leaked background: {material}')
        check(material['pinned']['backdropChange'] > 8, f'Default glass hid the backdrop: {material}')
        check(material['transparent']['backdropChange'] > material['pinned']['backdropChange'] + 15,
              f'Slider did not increase backdrop visibility: {material}')
        for mode in ('pinned', 'transparent'):
            m = material[mode]
            check(m['coarseContrast'] > 8 and m['fineContrast'] < max(3, .35 * m['coarseContrast']),
                  f'{mode}: fine pattern not softened relative to broad pattern: {m}')
        check(all(m['clockContrast'] > 25 and m['clockInk'] >= 180 for m in material.values()),
              f'Flutter countdown lost foreground contrast: {material}')
        check(all(m['tintedFraction'] < .01 for m in material.values()),
              f'Unexpected accent color over the neutral test canvas: {material}')
        for mode in ('opaque', 'pinned'):
            m = material[mode]
            check(min(m['cornerResponse']) > max(155, m['backdropChange'] + 25),
                  f'{mode}: backdrop still covered outside the rounded corners: {m}')
        result = {'dpi': dpi, 'compactPixels': [width, height], 'material': material,
                  'resizedPixels': resized, 'restoredNormalAndMaximized': True, 'focusContinued': True}
        (folder / 'verification.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
        print(json.dumps(result, indent=2))
    finally:
        fixture.destroy()
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=10)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path)
    parser.add_argument('results', type=Path)
    args = parser.parse_args()
    verify(args.executable.resolve(), args.results.resolve())
