"""Windows compositor regression probe. Requires pywin32 and an interactive desktop.

Build test_support/pinned_window_probe.dart; pass that executable and an empty
results directory. Only the isolated probe and our own solid test window are used.
"""
import argparse
import ctypes
import json
import os
from pathlib import Path
import subprocess
import time
import tkinter

import win32con as con
import win32gui as gui
import win32process


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def screen_samples(point, width=1, height=1):
    # Capture only the measured probe region, including layered windows.
    screen = gui.GetDC(0)
    memory = gui.CreateCompatibleDC(screen)
    bitmap = gui.CreateCompatibleBitmap(screen, width, height)
    previous = gui.SelectObject(memory, bitmap)
    try:
        gui.BitBlt(memory, 0, 0, width, height, screen, *point, con.SRCCOPY | 0x40000000)
        values = []
        for y in range(0, height, 3):
            for x in range(0, width, 3):
                pixel = gui.GetPixel(memory, x, y)
                values.append(sum((pixel >> shift) & 255 for shift in (0, 8, 16)) / 3)
        return values
    finally:
        gui.SelectObject(memory, previous)
        gui.DeleteObject(bitmap)
        gui.DeleteDC(memory)
        gui.ReleaseDC(0, screen)


def backdrop_difference(window, fixture):
    left, top, right, bottom = gui.GetWindowRect(window)
    width, height = right - left, bottom - top
    point = (left + width // 10, top + height // 2)
    fixture.deiconify()
    fixture.update()
    handle = gui.GetAncestor(fixture.winfo_id(), con.GA_ROOT)
    gui.SetWindowPos(handle, window, left, top, width, height, con.SWP_NOACTIVATE)
    samples = []
    try:
        for color in ('black', 'white'):
            fixture.configure(background=color)
            fixture.update()
            ctypes.windll.dwmapi.DwmFlush()
            time.sleep(.2)
            check(gui.GetAncestor(gui.WindowFromPoint(point), con.GA_ROOT) == window,
                  'Probe is occluded at the measurement point')
            samples.append(screen_samples(point)[0])
        # A blank layered rectangle also responds to background changes. Check
        # that the Flutter countdown itself remains visible through composition.
        origin = (left + int(width * .34), top + int(height * .37))
        clock_width, clock_height = int(width * .32), int(height * .10)
        for dx in (0, clock_width // 2, clock_width - 1):
            for dy in (0, clock_height // 2, clock_height - 1):
                above = gui.WindowFromPoint((origin[0] + dx, origin[1] + dy))
                check(gui.GetAncestor(above, con.GA_ROOT) == window,
                      'Countdown region occluded during verification')
        clock = screen_samples(origin, clock_width, clock_height)
        clock_contrast = round(max(clock) - min(clock))
    finally:
        fixture.withdraw()
        fixture.update()
    return round(samples[1] - samples[0]), clock_contrast


def verify(executable, folder):
    folder.mkdir(parents=True, exist_ok=True)
    check(not any(folder.iterdir()), 'Use an empty results directory')
    ctypes.windll.user32.SetThreadDpiAwarenessContext(ctypes.c_void_p(-4))
    fixture = tkinter.Tk()
    fixture.withdraw()
    fixture.overrideredirect(True)
    env = dict(os.environ, FOCUS_NATIVE_PROBE='1', FOCUS_PIN_PROBE_DIR=str(folder))
    process = subprocess.Popen([str(executable)], cwd=executable.parent, env=env)
    title = f'Focus Garden glass probe {process.pid}'
    differences = {}
    clock_contrast = {}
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
                check(abs(width - 402 * dpi / 96) <= 1 and abs(height - 358 * dpi / 96) <= 1,
                      f'Incorrect compact size at {dpi} DPI: {rect}')
                check(extended & con.WS_EX_TOPMOST, 'Pinned window lost topmost style')
                check(not style & (con.WS_CAPTION | con.WS_THICKFRAME), 'Pinned window has a frame')
                if stage != 'from-maximized':
                    differences[stage], clock_contrast[stage] = backdrop_difference(window, fixture)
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
        check(abs(differences['opaque']) < 8, f'Opaque window leaked backdrop: {differences}')
        check(differences['pinned'] > 12, f'Default glass hid the backdrop: {differences}')
        check(differences['transparent'] > differences['pinned'] + 35,
              f'Glass transparency did not increase: {differences}')
        check(clock_contrast['opaque'] > 50 and min(clock_contrast.values()) > 12,
              f'Flutter countdown not visible on the composited desktop: {clock_contrast}')
        result = {'dpi': dpi, 'compactPixels': [width, height], 'backdropDifferences': differences,
                  'countdownContrast': clock_contrast, 'restoredNormalAndMaximized': True,
                  'focusContinued': True}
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
