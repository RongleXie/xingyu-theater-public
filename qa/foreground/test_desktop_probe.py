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


HOST = dict(GITHUB_ACTIONS='true', GITHUB_EVENT_NAME='push',
            GITHUB_REPOSITORY='RongleXie/xingyu-theater-public', GITHUB_REPOSITORY_ID='1498903163',
            GITHUB_REF='refs/heads/qa/v6-foreground-12-31', FOREGROUND_RUNNER='github-hosted',
            RUNNER_OS='Windows', RUNNER_ARCH='X64', GITHUB_SHA='a' * 40,
            GITHUB_RUN_ID='99', GITHUB_RUN_ATTEMPT='1')


def mode(width, height, *, bits=32, frequency=60):
    return probe.DisplayMode(size=c.sizeof(probe.DisplayMode), width=width, height=height,
                             bits=bits, frequency=frequency)


class DisplaySystem:
    def __init__(self):
        self.current = mode(1024, 768)
        self.modes = [self.current, mode(1920, 1080), mode(1280, 800), mode(1280, 800, frequency=75)]
        self.user = Mock()
        self.user.EnumDisplaySettingsW.side_effect = self.read
        self.user.ChangeDisplaySettingsExW.side_effect = self.change
        self.test_status = self.set_status = self.restore_status = 0
        self.apply = True
        self.set_count = 0
        self.events = []

    def read(self, device, index, output):
        if device is not None:
            raise AssertionError('unexpected device')
        target = self.current if index == 0xffffffff else self.modes[index] if index < len(self.modes) else None
        if target is None:
            return False
        c.memmove(output, c.byref(target), c.sizeof(target))
        return True

    def change(self, device, pointer, window, flags, parameter):
        if (device, window, parameter) != (None, None, None) or flags not in (2, 4):
            raise AssertionError('persistent or unexpected display operation')
        if flags == 2:
            return self.test_status
        self.set_count += 1
        status = self.set_status if self.set_count == 1 else self.restore_status
        if status == 0 and self.apply:
            self.current = probe.DisplayMode.from_buffer_copy(c.string_at(pointer, c.sizeof(probe.DisplayMode)))
        return status

    def record(self, kind, **fields):
        self.events.append(dict(kind=kind, **fields))

    def open(self):
        with patch.object(probe, '_require_hosted_display'), patch.object(
                probe, '_display_library', return_value=self.user):
            return probe.DisplayPreparation(self.record)


class DisplayPreparationTests(unittest.TestCase):
    def restored(self, display):
        result = display.restore()
        self.assertIsNotNone(result)
        assert result is not None
        return result

    def test_fixed_windows_layout_and_api_bindings(self):
        self.assertEqual(c.sizeof(probe.DisplayMode), 220)
        self.assertEqual([getattr(probe.DisplayMode, k).offset for k in
                          ('size', 'fields', 'x', 'form', 'logPixels', 'bits', 'width', 'frequency', 'panHeight')],
                         [68, 72, 76, 102, 166, 168, 172, 184, 216])
        user = Mock()
        with patch.object(probe, '_require_hosted_display'), patch.object(
                probe.c, 'WinDLL', create=True, return_value=user):
            self.assertIs(probe._display_library(), user)
        self.assertEqual(user.EnumDisplaySettingsW.argtypes, (c.c_wchar_p, probe.DWORD, c.POINTER(probe.DisplayMode)))
        self.assertIs(user.ChangeDisplaySettingsExW.restype, c.c_int32)
        self.assertIs(user.ChangeDisplaySettingsExW.argtypes[2], c.c_void_p)

    def test_complete_eligibility_precedes_native_loading(self):
        for key in HOST:
            with self.subTest(key=key), patch.dict(probe.os.environ, dict(HOST, **{key: 'wrong'}), clear=True), \
                    patch.object(probe.os, 'name', 'nt'), patch.object(probe.c, 'WinDLL', create=True) as dll:
                with self.assertRaisesRegex(probe.DesktopUnavailable, 'hostedDisplayRequired'):
                    probe.DisplayPreparation(lambda *args, **kwargs: None)
                dll.assert_not_called()
        for token in ('GH_TOKEN', 'GITHUB_TOKEN'):
            with patch.dict(probe.os.environ, dict(HOST, **{token: 'private'}), clear=True), \
                    patch.object(probe.os, 'name', 'nt'), patch.object(probe.c, 'WinDLL', create=True) as dll:
                with self.assertRaisesRegex(probe.DesktopUnavailable, 'hostedDisplayRequired'):
                    probe.DisplayPreparation(lambda *args, **kwargs: None)
                dll.assert_not_called()
        with patch.dict(probe.os.environ, HOST, clear=True), patch.object(probe.os, 'name', 'nt'):
            probe._require_hosted_display()
        with patch.dict(probe.os.environ, HOST, clear=True), patch.object(probe.os, 'name', 'posix'):
            with self.assertRaisesRegex(probe.DesktopUnavailable, 'hostedDisplayRequired'):
                probe._require_hosted_display()

    def test_smallest_available_mode_and_temporary_restore(self):
        fake = DisplaySystem()
        display = fake.open()
        result = display.prepare()
        self.assertEqual((result['prepared']['width'], result['prepared']['height']), (1280, 800))
        self.assertEqual(result['prepared']['frequency'], 60)
        self.assertFalse(result['restored'])
        self.assertTrue(self.restored(display)['restored'])
        self.assertEqual([call.args[3] for call in fake.user.ChangeDisplaySettingsExW.call_args_list], [2, 4, 4])
        self.assertEqual([event['phase'] for event in fake.events],
                         ['original', 'selected', 'test', 'set', 'ready', 'restore'])
        self.assertEqual((fake.current.width, fake.current.height), (1024, 768))
        self.assertTrue(all(type(v) in (int, bool, str) for row in fake.events for v in row.values()))

    def test_sufficient_current_mode_is_not_changed(self):
        fake = DisplaySystem()
        fake.current = mode(1920, 1080)
        display = fake.open()
        self.assertFalse(display.prepare()['changed'])
        self.assertTrue(self.restored(display)['restored'])
        fake.user.ChangeDisplaySettingsExW.assert_not_called()
        self.assertEqual([event['phase'] for event in fake.events], ['original', 'selected', 'ready', 'restore'])

    def test_missing_supported_mode_and_invalid_enumeration_fail(self):
        for modes, code in [([mode(1280, 720), mode(1920, 1080, bits=16)], 'targetDisplayModeUnavailable'),
                            ([], 'displayModesUnavailable'),
                            ([mode(0, 800)], 'invalidDisplayMode'),
                            ([mode(1280, 800)] * 512, 'displayEnumerationLimit')]:
            fake = DisplaySystem()
            fake.modes = modes
            display = fake.open()
            with self.subTest(code=code), self.assertRaisesRegex(probe.DesktopUnavailable, code):
                display.prepare()
            display.restore()
            fake.user.ChangeDisplaySettingsExW.assert_not_called()

    def test_failed_test_does_not_set_and_failed_set_is_restored(self):
        for field, code, flags in [('test_status', 'displayModeTestFailed', [2]),
                                   ('set_status', 'displayModeSetFailed', [2, 4, 4])]:
            fake = DisplaySystem()
            setattr(fake, field, -2)
            display = fake.open()
            with self.assertRaisesRegex(probe.DesktopUnavailable, code):
                display.prepare()
            self.assertTrue(self.restored(display)['restored'])
            self.assertEqual([call.args[3] for call in fake.user.ChangeDisplaySettingsExW.call_args_list], flags)

    def test_failed_readback_and_restore_never_claim_success(self):
        fake = DisplaySystem()
        fake.apply = False
        display = fake.open()
        with self.assertRaisesRegex(probe.DesktopUnavailable, 'displayModeNotApplied'):
            display.prepare()
        self.assertTrue(self.restored(display)['restored'])
        for mismatch in (False, True):
            fake = DisplaySystem()
            display = fake.open()
            display.prepare()
            fake.restore_status, fake.apply = (0, False) if mismatch else (-1, True)
            with self.assertRaisesRegex(probe.DesktopUnavailable, 'displayRestoreFailed'):
                display.restore()
            self.assertFalse(display.summary['restored'])

    def test_missing_restore_readback_is_explicitly_unavailable(self):
        fake = DisplaySystem()
        display = fake.open()
        display.prepare()
        fake.user.EnumDisplaySettingsW.side_effect = None
        fake.user.EnumDisplaySettingsW.return_value = False
        with self.assertRaisesRegex(probe.DesktopUnavailable, 'displayRestoreFailed'):
            display.restore()
        self.assertFalse(fake.events[-1]['modeAvailable'])
        self.assertEqual(fake.events[-1]['phase'], 'restore')
        self.assertFalse(display.summary['restored'])


if __name__ == '__main__':
    unittest.main()
