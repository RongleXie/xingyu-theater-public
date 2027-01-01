"""Check current Windows desktop eligibility before a visible playback test.

This read-only snapshot cannot establish isolation or sustained foreground use.
"""
import ctypes as c
import json
import os
import re
from typing import Any, Callable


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


class DisplayMode(c.Structure):
    # Fixed UTF-16 fields keep DEVMODEW layout independent of the test host.
    _fields_ = [('device', c.c_uint16 * 32), ('spec', c.c_uint16),
                ('driver', c.c_uint16), ('size', c.c_uint16), ('extra', c.c_uint16),
                ('fields', DWORD), ('x', c.c_int32), ('y', c.c_int32),
                ('orientation', DWORD), ('fixedOutput', DWORD),
                ('color', c.c_int16), ('duplex', c.c_int16), ('resolution', c.c_int16),
                ('tt', c.c_int16), ('collate', c.c_int16), ('form', c.c_uint16 * 32),
                ('logPixels', c.c_uint16), ('bits', DWORD), ('width', DWORD),
                ('height', DWORD), ('flags', DWORD), ('frequency', DWORD),
                ('icmMethod', DWORD), ('icmIntent', DWORD), ('media', DWORD),
                ('dither', DWORD), ('reserved1', DWORD), ('reserved2', DWORD),
                ('panWidth', DWORD), ('panHeight', DWORD)]


def _require_hosted_display():
    expected = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='push',
                    GITHUB_REPOSITORY='RongleXie/xingyu-theater-public',
                    GITHUB_REPOSITORY_ID='1498903163',
                    GITHUB_REF='refs/heads/qa/v6-foreground-12-31',
                    FOREGROUND_RUNNER='github-hosted', RUNNER_OS='Windows', RUNNER_ARCH='X64')
    _require(os.name == 'nt' and all(os.getenv(k) == v for k, v in expected.items())
             and re.fullmatch('[0-9a-f]{40}', os.getenv('GITHUB_SHA', ''))
             and all(re.fullmatch('[1-9][0-9]{0,19}', os.getenv(k, ''))
                     for k in ('GITHUB_RUN_ID', 'GITHUB_RUN_ATTEMPT'))
             and not os.getenv('GH_TOKEN') and not os.getenv('GITHUB_TOKEN'),
             'hostedDisplayRequired')


def _display_library():
    # Eligibility must be established before native display APIs are loaded.
    _require_hosted_display()
    user = c.WinDLL('user32')
    user.EnumDisplaySettingsW.argtypes = (c.c_wchar_p, DWORD, c.POINTER(DisplayMode))
    user.EnumDisplaySettingsW.restype = BOOL
    user.ChangeDisplaySettingsExW.argtypes = (
        c.c_wchar_p, c.POINTER(DisplayMode), HANDLE, DWORD, c.c_void_p)
    user.ChangeDisplaySettingsExW.restype = c.c_int32
    return user


def _mode_fields(mode: DisplayMode) -> dict[str, int]:
    return {key: int(getattr(mode, key)) for key in
            ('width', 'height', 'bits', 'frequency', 'orientation', 'flags')}


def _mode_matches(actual: DisplayMode, expected: DisplayMode) -> bool:
    if _mode_fields(actual) != _mode_fields(expected):
        return False
    # Verify settings explicitly requested by the reference mode. LogPixels is
    # a measurement, and panning members are reserved for system use.
    return all(not expected.fields & flag or actual.fields & flag
               and getattr(actual, name) == getattr(expected, name)
               for name, flag in (('x', 0x20), ('y', 0x20), ('fixedOutput', 0x20000000)))


DISPLAY_READ_VERSION = 1
# EnumDisplaySettingsW receives the full 220-byte allocation. The 188-byte
# declaration is also observed by the original ReactOS API compatibility test.
# Accept these two layouts only, with no driver-private tail.
_OUTPUT_SIZES = (188, 220)
_REQUIRED_FIELDS = 0x7c0000
_READ_FIELDS = (('x', 0x20), ('y', 0x20), ('orientation', 0x80),
                ('fixedOutput', 0x20000000), ('logPixels', 0x20000),
                ('bits', 0x40000), ('width', 0x80000), ('height', 0x100000),
                ('flags', 0x200000), ('frequency', 0x400000),
                ('panWidth', 0x8000000), ('panHeight', 0x10000000))
_KNOWN_FIELDS = 0x387e00a0
_MEMBER_END = {entry[0]: getattr(DisplayMode, entry[0]).offset + c.sizeof(entry[1])
               for entry in DisplayMode._fields_}


def _read_payload(mode: DisplayMode, succeeded: bool, native_failed: bool) -> dict[str, Any]:
    supported = succeeded and mode.size in _OUTPUT_SIZES
    usable = supported and mode.extra == 0
    # Buffer observations remain separate from members declared valid by dmFields.
    buffer_values = {name: int(getattr(mode, name)) if usable and _MEMBER_END[name] <= mode.size
                     else None for name, _ in _READ_FIELDS}
    values = {name: int(getattr(mode, name)) if usable and mode.fields & flag
              and _MEMBER_END[name] <= mode.size else None for name, flag in _READ_FIELDS}
    unflagged = int(mode.orientation) if usable and not mode.fields & 0x80 else None
    fixed_unflagged = int(mode.fixedOutput) if usable and not mode.fields & 0x20000000 else None
    reason = 'accepted'
    if not succeeded:
        reason = 'nativeQueryFailed' if native_failed else 'unavailable'
    elif not supported:
        reason = 'unsupportedHeader'
    elif mode.extra != 0:
        reason = 'driverExtraUnsupported'
    elif mode.fields & ~_KNOWN_FIELDS:
        reason = 'unsupportedFields'
    elif any(mode.fields & flag and _MEMBER_END[name] > mode.size for name, flag in _READ_FIELDS):
        reason = 'fieldsOutsideHeader'
    elif mode.fields & _REQUIRED_FIELDS != _REQUIRED_FIELDS:
        reason = 'requiredFieldsMissing'
    elif not 0 < mode.width <= 32768:
        reason = 'widthInvalid'
    elif not 0 < mode.height <= 32768:
        reason = 'heightInvalid'
    elif mode.bits not in (16, 24, 32):
        reason = 'bitsInvalid'
    elif mode.frequency > 1000:
        reason = 'frequencyInvalid'
    elif mode.fields & 0x80 and mode.orientation > 3:
        reason = 'orientationInvalid'
    elif unflagged not in (None, 0):
        reason = 'orientationUnflagged'
    elif mode.fields & 0x20000000 and mode.fixedOutput > 2:
        reason = 'fixedOutputInvalid'
    elif fixed_unflagged not in (None, 0):
        reason = 'fixedOutputUnflagged'
    # Header numbers are observations of the caller-owned buffer, even when
    # its declaration is unsupported. They do not establish valid output.
    # Failed queries expose none of the initialized header or graphics bytes.
    return dict(inputSize=c.sizeof(DisplayMode), querySucceeded=succeeded,
                returnedSize=int(mode.size) if succeeded else None,
                driverExtra=int(mode.extra) if succeeded else None,
                fields=int(mode.fields) if succeeded else None, headerSupported=supported,
                bufferValues=buffer_values, values=values, unflaggedOrientation=unflagged,
                unflaggedFixedOutput=fixed_unflagged, reason=reason)


class DisplayPreparation:
    """Temporarily use an existing mode on one verified hosted desktop."""

    def __init__(self, record: Callable[..., Any]):
        _require_hosted_display()
        self.user = _display_library()
        self.record = record
        self.original: DisplayMode | None = None
        self.selected: DisplayMode | None = None
        self.mode_count = 0
        self.attempted = False
        self.changed = False
        self.summary: dict[str, Any] = {}

    def _read(self, index, phase) -> DisplayMode | None:
        mode = DisplayMode(size=c.sizeof(DisplayMode))
        native_failed = False
        try:
            succeeded = bool(self.user.EnumDisplaySettingsW(None, index, c.byref(mode)))
        except (OSError, AttributeError, c.ArgumentError):
            succeeded, native_failed = False, True
        payload = _read_payload(mode, succeeded, native_failed)
        self.record('displayRead', phase=phase, index=int(index), **payload)
        reason = payload['reason']
        if reason == 'unavailable':
            return None
        code = {'nativeQueryFailed': 'displayModeQueryFailed',
                'unsupportedHeader': 'displayModeHeaderUnsupported',
                'driverExtraUnsupported': 'displayModeDriverExtraUnsupported',
                'unsupportedFields': 'displayModeFieldsInvalid',
                'fieldsOutsideHeader': 'displayModeFieldsInvalid',
                'requiredFieldsMissing': 'displayModeFieldsInvalid'}.get(reason, 'invalidDisplayMode')
        _require(reason == 'accepted', code)
        return mode

    def _event(self, phase, mode, status=0, *, available=True):
        self.record('displayMode', phase=phase, **_mode_fields(mode), status=int(status),
                    changed=self.changed, modeCount=self.mode_count, modeAvailable=available)

    def prepare(self):
        original = self._read(0xffffffff, 'original')  # ENUM_CURRENT_SETTINGS
        if original is None:
            raise DesktopUnavailable('currentDisplayUnavailable')
        self.original = original
        self.summary['original'] = _mode_fields(original)
        self._event('original', original)
        modes = []
        for index in range(512):
            mode = self._read(index, 'enumerate')
            if mode is None:
                break
            modes.append(mode)
        else:
            raise DesktopUnavailable('displayEnumerationLimit')
        self.mode_count = len(modes)
        _require(self.mode_count > 0, 'displayModesUnavailable')
        # Leave room for the existing 1264x681 client and its frame/taskbar.
        def suitable(mode: DisplayMode):
            return mode.width >= 1280 and mode.height >= 800 and mode.bits == original.bits

        if suitable(original):
            selected = original
        else:
            choices = [mode for mode in modes if suitable(mode)]
            _require(choices, 'targetDisplayModeUnavailable')
            selected = min(choices, key=lambda mode: (
                mode.width * mode.height, mode.width, mode.height,
                abs(mode.frequency - original.frequency), mode.frequency))
        self.selected = selected
        self.changed = _mode_fields(selected) != _mode_fields(original)
        self.summary.update(prepared=_mode_fields(selected), changed=self.changed,
                            modeCount=self.mode_count, restored=False)
        self._event('selected', selected)
        if self.changed:
            status = self.user.ChangeDisplaySettingsExW(None, c.byref(selected), None, 2, None)
            self._event('test', selected, status)  # CDS_TEST, no writes
            _require(status == 0, 'displayModeTestFailed')
            self.attempted = True
            status = self.user.ChangeDisplaySettingsExW(None, c.byref(selected), None, 4, None)
            self._event('set', selected, status)  # CDS_FULLSCREEN, no registry persistence
            _require(status == 0, 'displayModeSetFailed')
        current = self._read(0xffffffff, 'ready')
        _require(current is not None and _mode_matches(current, selected),
                 'displayModeNotApplied')
        self._event('ready', current)
        return dict(self.summary)

    def restore(self):
        if self.original is None:
            return None
        status = 0
        if self.attempted:
            status = self.user.ChangeDisplaySettingsExW(None, c.byref(self.original), None, 4, None)
        current = self._read(0xffffffff, 'restore')
        self._event('restore', current if current is not None else self.original,
                    status if current is not None else -1, available=current is not None)
        _require(status == 0 and current is not None
                 and _mode_matches(current, self.original), 'displayRestoreFailed')
        self.summary['restored'] = True
        return dict(self.summary)


if __name__ == '__main__':
    raise SystemExit(main())
