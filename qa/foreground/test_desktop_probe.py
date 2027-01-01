"""Exercise the desktop checks entirely against simulated native calls."""
import contextlib
import ctypes as c
import io
import json
import os
import unittest
from unittest.mock import Mock, patch

import desktop_probe as probe


STATION, THREAD, INPUT = (0x100000001, 0x100000002, 0x100000003)


def put(pointer, kind, value):
    c.cast(pointer, c.POINTER(kind))[0] = value


class FakeWindows:
    def __init__(self):
        self.session = 2
        self.state = c.c_int(0)
        self.length = c.sizeof(self.state)
        self.flags = 1
        self.names = {STATION: 'WinSta0', THREAD: 'default', INPUT: 'Default'}
        self.screen = {0: 1024, 1: 768, 80: 1}
        self.kernel, self.user, self.wts = Mock(), Mock(), Mock()
        self.kernel.ProcessIdToSessionId.side_effect = self.session_id
        self.kernel.GetCurrentThreadId.return_value = 42
        self.wts.WTSQuerySessionInformationW.side_effect = self.session_state
        self.user.GetProcessWindowStation.return_value = STATION
        self.user.GetThreadDesktop.return_value = THREAD
        self.user.OpenInputDesktop.return_value = INPUT
        self.user.CloseDesktop.return_value = True
        self.user.GetUserObjectInformationW.side_effect = self.info
        self.user.GetSystemMetrics.side_effect = self.screen.__getitem__

    def session_id(self, pid, result):
        if pid != os.getpid():
            raise AssertionError('unexpected process')
        put(result, probe.DWORD, self.session)
        return True

    def session_state(self, server, session, field, result, size):
        if (server, session, field) != (None, self.session, 8):
            raise AssertionError('unexpected session or field')
        put(result, c.c_void_p, c.addressof(self.state))
        put(size, probe.DWORD, self.length)
        return True

    def info(self, handle, field, buffer, capacity, size):
        if field == 1 and handle == STATION:
            data = bytes(probe._ObjectFlags(0, 0, self.flags))
        elif field == 2:
            data = (self.names[handle] + '\0').encode('utf-16-le')
        else:
            raise AssertionError('unexpected object query')
        put(size, probe.DWORD, len(data))
        if len(data) > capacity:
            return False
        c.memmove(buffer, data, len(data))
        return True

    def use(self):
        return patch.object(probe, '_libraries', return_value=(self.kernel, self.user, self.wts))


class DesktopProbeTest(unittest.TestCase):
    def reject(self, fake, reason):
        with fake.use(), self.assertRaises(probe.DesktopUnavailable) as caught:
            probe.require_interactive()
        self.assertEqual(str(caught.exception), reason)

    def test_active_guest_and_pointer_width(self):
        fake = FakeWindows()
        with fake.use():
            result = probe.require_interactive()
        self.assertEqual(result, dict(interactive=True, sessionActive=True, stationVisible=True,
                                      inputDesktop=True, monitorCount=1, width=1024, height=768))
        self.assertTrue(all(type(v) in (int, bool) for v in result.values()))
        self.assertEqual(c.sizeof(probe._ObjectFlags), 12)
        for func in (fake.user.GetProcessWindowStation, fake.user.GetThreadDesktop,
                     fake.user.OpenInputDesktop):
            self.assertIs(func.restype, c.c_void_p)
        self.assertIs(fake.user.CloseDesktop.argtypes[0], c.c_void_p)
        self.assertIs(fake.wts.WTSQuerySessionInformationW.argtypes[3], c.POINTER(c.c_void_p))
        fake.user.GetThreadDesktop.assert_called_once_with(42)
        fake.user.OpenInputDesktop.assert_called_once_with(0, False, 1)
        fake.user.CloseDesktop.assert_called_once_with(INPUT)
        fake.wts.WTSFreeMemory.assert_called_once()
        self.assertEqual(fake.wts.WTSFreeMemory.call_args.args[0].value, c.addressof(fake.state))

    def test_service_session_or_unresolved_session(self):
        for value in (0, 0xffffffff):
            fake = FakeWindows()
            fake.session = value
            self.reject(fake, 'nonInteractiveSession')
            fake.wts.WTSQuerySessionInformationW.assert_not_called()
        fake = FakeWindows()
        fake.kernel.ProcessIdToSessionId.side_effect = None
        fake.kernel.ProcessIdToSessionId.return_value = False
        self.reject(fake, 'sessionQueryFailed')
        fake.wts.WTSQuerySessionInformationW.assert_not_called()

    def test_inactive_and_invalid_state_buffers(self):
        for state, size, reason in [(4, 4, 'sessionInactive'), (1, 4, 'sessionInactive'),
                                    (0, 0, 'sessionStateUnavailable'), (0, 8, 'sessionStateUnavailable')]:
            fake = FakeWindows()
            fake.state.value, fake.length = state, size
            self.reject(fake, reason)
            fake.wts.WTSFreeMemory.assert_called_once()
            fake.user.GetProcessWindowStation.assert_not_called()
        fake = FakeWindows()
        fake.wts.WTSQuerySessionInformationW.side_effect = None
        fake.wts.WTSQuerySessionInformationW.return_value = False
        self.reject(fake, 'sessionStateUnavailable')
        fake.wts.WTSFreeMemory.assert_not_called()

    def test_station_name_visibility_and_thread(self):
        for handle, name, reason in [(STATION, 'WinSta1', 'stationUnavailable'),
                                     (STATION, 'WinSta0-extra', 'stationUnavailable'),
                                     (THREAD, 'Private', 'threadDesktopUnavailable')]:
            fake = FakeWindows()
            fake.names[handle] = name
            self.reject(fake, reason)
            fake.user.OpenInputDesktop.assert_not_called()
            fake.user.CloseDesktop.assert_not_called()
        fake = FakeWindows()
        fake.flags = 2
        self.reject(fake, 'stationNotVisible')
        fake.user.OpenInputDesktop.assert_not_called()

    def test_input_unavailable_or_different(self):
        fake = FakeWindows()
        fake.user.OpenInputDesktop.return_value = None
        self.reject(fake, 'inputDesktopUnavailable')
        fake.user.CloseDesktop.assert_not_called()
        for name in ('Winlogon', 'Another', 'Defaul', 'default\0extra'):
            fake = FakeWindows()
            fake.names[INPUT] = name
            self.reject(fake, 'inputDesktopMismatch')
            fake.user.CloseDesktop.assert_called_once_with(INPUT)

    def test_missing_monitor_or_unusable_dimensions(self):
        for metric, value in ((80, 0), (0, 0), (1, -1), (0, 749), (1, 403)):
            fake = FakeWindows()
            fake.screen[metric] = value
            self.reject(fake, 'displayUnavailable')
            fake.user.CloseDesktop.assert_called_once_with(INPUT)

    def test_close_failure_refuses_success(self):
        fake = FakeWindows()
        fake.user.CloseDesktop.return_value = False
        self.reject(fake, 'desktopCloseFailed')
        fake.user.CloseDesktop.assert_called_once_with(INPUT)

    def test_native_error_redacted_and_handle_released(self):
        fake = FakeWindows()
        fake.user.GetSystemMetrics.side_effect = OSError('sensitive error detail')
        output = io.StringIO()
        with fake.use(), contextlib.redirect_stdout(output):
            self.assertEqual(probe.main(), 1)
        self.assertEqual(json.loads(output.getvalue()),
                         dict(interactive=False, reason='nativeQueryFailed'))
        fake.user.CloseDesktop.assert_called_once_with(INPUT)
        fake.wts.WTSFreeMemory.assert_called_once()

    def test_non_windows_refused_without_loading_dll(self):
        with patch.object(probe.os, 'name', 'posix'), self.assertRaisesRegex(
                probe.DesktopUnavailable, '^windowsRequired$'):
            probe.require_interactive()


if __name__ == '__main__':
    unittest.main()
