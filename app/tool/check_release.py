"""Exercise the packaged Windows release with an isolated roaming profile."""
import ctypes
import json
import os
from pathlib import Path
import re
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


def library_file(profile):
    root = profile / 'studio.xingyu' / '星屿剧场'
    legacy = root / 'library.json'
    profiles = root / 'profiles.json'
    if profiles.exists():
        value = json.loads(profiles.read_text(encoding='utf-8'))
        current = value.get('currentId') if isinstance(value, dict) else None
        if isinstance(current, str) and re.fullmatch(r'[a-z0-9][a-z0-9_-]*', current):
            active = root / 'profiles' / current / 'library.json'
            if active.exists():
                return active
    return legacy


def check(process, profile, previous_owner=0, resume=0):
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
        selected_at = time.monotonic()
        scan = user.MapVirtualKeyW(13, 0) << 16
        post(views[0], process, 0x100, 13, scan | 1)
        time.sleep(.15)
        post(views[0], process, 0x101, 13, scan | 0xc0000001)
        time.sleep(1.5)
    readings = []
    for _ in range(80):
        if process.poll() is not None:
            raise RuntimeError('Release exited during playback')
        library = library_file(profile)
        if library.exists():
            saved = json.loads(library.read_text(encoding='utf-8'))
            owner = saved.get('progressSessionOwners', {}).get('lantern-1', 0)
            if owner <= previous_owner:
                time.sleep(.25)
                continue
            seconds = saved['progress'].get('lantern-1', 0)
            if seconds < resume:
                raise RuntimeError(f'Release progress regressed from {resume} to {seconds}')
            if seconds > resume and (not readings or seconds > readings[-1]):
                readings.append(seconds)
                print('Release playback checkpoint', seconds, flush=True)
                if previous_owner:
                    # A player restarted at zero cannot reach this checkpoint
                    # in the elapsed time at the fixture's normal playback rate.
                    if seconds - resume < 5 or seconds <= time.monotonic() - selected_at + 1:
                        raise RuntimeError(f'Cannot verify resume from {resume} to {seconds}')
                    return owner, seconds
                if len(readings) >= 1:
                    # Request a normal close after a persisted checkpoint.
                    time.sleep(1.8)
                    return owner, seconds
        time.sleep(.25)
    raise RuntimeError(f'Release clock failed to advance from {resume}: {readings}')


def play_and_close(exe, profile, previous_owner=0, resume=0):
    # Exercise the same bundled episode even when public rankings are reachable.
    app = subprocess.Popen([str(exe), '--local'], cwd=exe.parent,
                           env=dict(os.environ, APPDATA=str(profile)))
    try:
        owner, checkpoint = check(app, profile, previous_owner, resume)
    finally:
        try:
            for handle in windows(app):
                post(handle, app, 0x10)
            app.wait(timeout=10)
        finally:
            if app.poll() is None:
                app.terminate()
                app.wait(timeout=5)
    if app.returncode:
        raise SystemExit(app.returncode)
    library = library_file(profile)
    saved = json.loads(library.read_text(encoding='utf-8'))
    if saved['version'] != 2 or saved['progressSessionOwners']['lantern-1'] != owner:
        raise RuntimeError('Lost playback session on exit')
    final = saved['progress']['lantern-1']
    if previous_owner:
        if final < checkpoint:
            raise RuntimeError('Lost resumed progress on exit')
        print('Release resumed across processes', resume, 'to', final, flush=True)
    else:
        if not 1 <= final - checkpoint <= 3:
            raise RuntimeError(f'Expected close after checkpoint, got {checkpoint} to {final}')
        print('Release saved on close', checkpoint, 'to', final, flush=True)
    return saved


def exercise(exe, legacy=None):
    with tempfile.TemporaryDirectory(prefix='xingyu-release-') as folder:
        profile = Path(folder)
        library = profile / 'studio.xingyu' / '星屿剧场' / 'library.json'
        if legacy is not None:
            library.parent.mkdir(parents=True)
            library.write_text(json.dumps(legacy), encoding='utf-8')
        first = play_and_close(exe, profile)
        # One persisted checkpoint per process is enough for the short fixture.
        saved = play_and_close(exe, profile, first['progressSessionOwners']['lantern-1'],
                               first['progress']['lantern-1'])
        if legacy is not None:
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
