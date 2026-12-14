"""Exercise the packaged Windows release with an isolated roaming profile."""
import ctypes
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
from ctypes import wintypes as win

user = ctypes.WinDLL('user32', use_last_error=True)
user.GetWindowThreadProcessId.argtypes = (win.HWND, ctypes.POINTER(win.DWORD))
user.PostMessageW.argtypes = (win.HWND, win.UINT, win.WPARAM, win.LPARAM)
user.GetClassNameW.argtypes = (win.HWND, win.LPWSTR, ctypes.c_int)
user.IsWindowVisible.argtypes = (win.HWND,)
enum_callback = ctypes.WINFUNCTYPE(win.BOOL, win.HWND, win.LPARAM)
user.EnumChildWindows.argtypes = (win.HWND, enum_callback, win.LPARAM)


def owns(window, process):
    pid = win.DWORD()
    user.GetWindowThreadProcessId(window, ctypes.byref(pid))
    return pid.value == process.pid and process.poll() is None


def windows(process, parent=None):
    found = []

    @enum_callback
    def collect(window, _):
        if owns(window, process) and user.IsWindowVisible(window):
            name = ctypes.create_unicode_buffer(128)
            user.GetClassNameW(window, name, len(name))
            if 'FLUTTER' in name.value.upper():
                found.append(window)
        return True

    if parent:
        user.EnumChildWindows(parent, collect, 0)
    else:
        user.EnumWindows(collect, 0)
    return found


def post(window, process, message, key=0, flags=0):
    if not owns(window, process) or not user.PostMessageW(window, message, key, flags):
        raise RuntimeError('Cannot send input to the release window')


def check(process, profile):
    library = profile / 'studio.xingyu' / '星屿剧场' / 'library.json'
    for _ in range(120):
        for parent in windows(process):
            views = windows(process, parent)
            if views:
                break
        else:
            time.sleep(.25)
            continue
        break
    else:
        raise RuntimeError('Release did not create a Flutter view')
    time.sleep(6)
    for _ in range(2):
        scan = user.MapVirtualKeyW(13, 0) << 16
        post(views[0], process, 0x100, 13, scan | 1)
        time.sleep(.15)
        post(views[0], process, 0x101, 13, scan | 0xc0000001)
        time.sleep(1.5)
    readings = []
    for _ in range(80):
        if process.poll() is not None:
            raise RuntimeError('Release exited during playback')
        if library.exists():
            seconds = json.loads(library.read_text(encoding='utf-8'))['progress'].get('lantern-1', 0)
            if seconds and (not readings or seconds > readings[-1]):
                readings.append(seconds)
                print('Release playback checkpoint', seconds, flush=True)
                if len(readings) >= 2:
                    return
        time.sleep(.35)
    raise RuntimeError(f'Release clock did not advance twice: {readings}')


def exercise(exe, legacy=None):
    with tempfile.TemporaryDirectory(prefix='xingyu-release-') as folder:
        library = Path(folder) / 'studio.xingyu' / '星屿剧场' / 'library.json'
        if legacy is not None:
            library.parent.mkdir(parents=True)
            library.write_text(json.dumps(legacy), encoding='utf-8')
        app = subprocess.Popen([str(exe)], cwd=exe.parent, env=dict(os.environ, APPDATA=folder))
        try:
            check(app, Path(folder))
        finally:
            for handle in windows(app):
                post(handle, app, 0x10)
            try:
                app.wait(timeout=10)
            except subprocess.TimeoutExpired:
                app.terminate()
                app.wait(timeout=5)
                raise
        if app.returncode:
            raise SystemExit(app.returncode)
        if legacy is not None:
            saved = json.loads(library.read_text(encoding='utf-8'))
            if saved['version'] != 2 or saved['progress'].get('tide-1') != 7:
                raise RuntimeError('Legacy progress lost during upgrade')
            for key in ('favorites', 'following', 'history', 'reserved'):
                if saved[key] != legacy[key]:
                    raise RuntimeError(f'Legacy {key} lost during upgrade')
            print('Release migrated version 1 and preserved existing library', flush=True)


if __name__ == '__main__':
    exe = Path('build/windows/x64/runner/Release/xingyu.exe').resolve(strict=True)
    exercise(exe)
    exercise(exe, {'version': 1, 'favorites': ['tide'], 'following': ['roof'],
                   'reserved': ['radio'], 'history': ['潮汐'], 'progress': {'tide-1': 7}})
