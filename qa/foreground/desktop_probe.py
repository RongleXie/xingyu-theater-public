"""Check current Windows desktop eligibility before a visible playback test.

This read-only snapshot cannot establish isolation or sustained foreground use.
"""
import ctypes as c
import json
import os


DWORD = c.c_uint32
BOOL = c.c_int32
HANDLE = c.c_void_p
PDWORD = c.POINTER(DWORD)
WTS_CONNECT_STATE = 8
WTS_ACTIVE = 0
UOI_FLAGS = 1
UOI_NAME = 2
WSF_VISIBLE = 1
DESKTOP_READOBJECTS = 1
SM_CXSCREEN, SM_CYSCREEN, SM_CMONITORS = 0, 1, 80


class DesktopUnavailable(RuntimeError):
    """A closed failure code that is safe to include in test results."""


class _ObjectFlags(c.Structure):
    _fields_ = [('inherit', BOOL), ('reserved', BOOL), ('flags', DWORD)]


def _require(value, code):
    if not value:
        raise DesktopUnavailable(code)


def _libraries():
    _require(os.name == 'nt', 'windowsRequired')
    return c.WinDLL('kernel32'), c.WinDLL('user32'), c.WinDLL('wtsapi32')


def _bind(kernel, user, wts):
    # Handles and returned buffers are pointer-sized on both Windows ABIs.
    for function, result, parameters in (
        (kernel.ProcessIdToSessionId, BOOL, (DWORD, PDWORD)),
        (kernel.GetCurrentThreadId, DWORD, ()),
        (wts.WTSQuerySessionInformationW, BOOL, (HANDLE, DWORD, c.c_int, c.POINTER(c.c_void_p), PDWORD)),
        (wts.WTSFreeMemory, None, (c.c_void_p,)),
        (user.GetProcessWindowStation, HANDLE, ()),
        (user.GetThreadDesktop, HANDLE, (DWORD,)),
        (user.OpenInputDesktop, HANDLE, (DWORD, BOOL, DWORD)),
        (user.CloseDesktop, BOOL, (HANDLE,)),
        (user.GetUserObjectInformationW, BOOL, (HANDLE, c.c_int, c.c_void_p, DWORD, PDWORD)),
        (user.GetSystemMetrics, c.c_int, (c.c_int,)),
    ):
        function.restype = result
        function.argtypes = parameters


def _check_session(kernel, wts):
    session = DWORD()
    _require(kernel.ProcessIdToSessionId(os.getpid(), c.byref(session)), 'sessionQueryFailed')
    _require(0 < session.value < 0xffffffff, 'nonInteractiveSession')
    data = c.c_void_p()
    count = DWORD()
    ok = wts.WTSQuerySessionInformationW(
        None, session.value, WTS_CONNECT_STATE, c.byref(data), c.byref(count))
    try:
        _require(ok and data and count.value == c.sizeof(c.c_int), 'sessionStateUnavailable')
        state = c.cast(data, c.POINTER(c.c_int)).contents.value
        _require(state == WTS_ACTIVE, 'sessionInactive')
    finally:
        if data:
            wts.WTSFreeMemory(data)


def _check_object(user, handle, expected, code):
    # Only the exact expected name and terminator fit. Never log object names.
    wanted = (expected + '\0').encode('utf-16-le')
    name = c.create_string_buffer(len(wanted))
    needed = DWORD()
    _require(handle and user.GetUserObjectInformationW(
        handle, UOI_NAME, name, len(name), c.byref(needed)), code)
    _require(needed.value == len(wanted) and name.raw.lower() == wanted.lower(), code)


def require_interactive():
    """Return numeric and boolean desktop checks or raise DesktopUnavailable."""
    try:
        kernel, user, wts = _libraries()
        _bind(kernel, user, wts)
        _check_session(kernel, wts)
        # The station and thread desktop are borrowed handles.
        station = user.GetProcessWindowStation()
        _check_object(user, station, 'WinSta0', 'stationUnavailable')
        flags, needed = _ObjectFlags(), DWORD()
        _require(user.GetUserObjectInformationW(station, UOI_FLAGS, c.byref(flags),
                                                c.sizeof(flags), c.byref(needed))
                 and needed.value == c.sizeof(flags) and flags.flags & WSF_VISIBLE,
                 'stationNotVisible')
        thread = user.GetThreadDesktop(kernel.GetCurrentThreadId())
        _check_object(user, thread, 'Default', 'threadDesktopUnavailable')
        desktop = user.OpenInputDesktop(0, False, DESKTOP_READOBJECTS)
        _require(desktop, 'inputDesktopUnavailable')
        try:
            _check_object(user, desktop, 'Default', 'inputDesktopMismatch')
            monitors = user.GetSystemMetrics(SM_CMONITORS)
            width = user.GetSystemMetrics(SM_CXSCREEN)
            height = user.GetSystemMetrics(SM_CYSCREEN)
            _require(monitors > 0 and width >= 750 and height >= 404, 'displayUnavailable')
        finally:
            _require(user.CloseDesktop(desktop), 'desktopCloseFailed')
    except (OSError, AttributeError, c.ArgumentError):
        raise DesktopUnavailable('nativeQueryFailed') from None
    return dict(interactive=True, sessionActive=True, stationVisible=True,
                inputDesktop=True, monitorCount=monitors, width=width, height=height)


def main():
    try:
        result = require_interactive()
    except DesktopUnavailable as error:
        print(json.dumps(dict(interactive=False, reason=str(error))))
        return 1
    print(json.dumps(result))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
