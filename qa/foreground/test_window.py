"""Exercise the window binding with fake handles and entirely synthetic pixels."""
import ctypes as c
import hashlib
import json
from pathlib import Path
from typing import Any, Callable
import unittest
from unittest.mock import Mock, patch

import window as w


TOP, VIEW, OWNER = 0x100000001, 0x100000002, 0x100000003
IDENTITY = dict(schemaVersion=1, kind='ci', appVersion='1.2.3+4', commit='b' * 40,
                run='9999', runAttempt='1', flutterVersion='3.1.0', dartVersion='3.0.0',
                frameworkRevision='c' * 40, pubspecLockSha256='e' * 64, sourceTreeSha256='f' * 64)
SUMMARY = '\n'.join(['版本 1.2.3+4 · CI 构建', '公开提交 ' + 'b' * 40, '运行 9999 · 重跑 1',
                     'Flutter 3.1.0 · Dart 3.0.0', 'Framework ' + 'c' * 40,
                     '依赖锁 ' + 'e' * 64, '源码 ' + 'f' * 64])
DIGEST = hashlib.sha256(SUMMARY.encode('utf-8')).hexdigest()


class Windows:
    def __init__(self):
        self.qa, self.process, self.kernel, self.gdi = Mock(), Mock(), Mock(), Mock()
        self.user = u = self.qa.user
        self.process.pid, self.process._handle = 42, 12
        self.process.poll.return_value = None
        self.kernel.GetProcessId.return_value = self.process.pid
        self.kernel.QueryFullProcessImageNameW.side_effect = self.image
        self.path = Path('test-player.exe')
        self.qa.windows.side_effect = lambda proc, parent=None: [TOP] if parent is None else [VIEW]
        self.qa.owns.side_effect = lambda hwnd, proc: hwnd in (TOP, VIEW, OWNER) and proc is self.process
        self.size: tuple[int, int] = (1264, 681)
        u.GetAncestor.return_value = TOP
        u.GetForegroundWindow.return_value = TOP
        u.IsWindowVisible.return_value = True
        u.IsIconic.return_value = False
        u.GetDpiForWindow.return_value = 96
        u.GetClientRect.side_effect = self.client
        u.GetWindowRect.side_effect = self.frame
        u.SetWindowPos.return_value = True
        u.GetGUIThreadInfo.side_effect = self.focus
        u.GetClipboardSequenceNumber.side_effect = [10, 11, 11]
        u.GetClipboardOwner.return_value = OWNER
        u.OpenClipboard.return_value = u.CloseClipboard.return_value = True
        u.GetClipboardData.return_value = 77
        self.raw = c.create_string_buffer((SUMMARY + '\r\nextra private data\0').encode('utf-16-le'),
                                          2048)
        self.kernel.GlobalSize.return_value = c.sizeof(self.raw)
        self.kernel.GlobalLock.return_value = c.addressof(self.raw)
        u.SendInput.return_value = 4
        u.MapVirtualKeyW.return_value = 75
        u.GetDC.return_value = 15
        u.PrintWindow.return_value = True
        self.gdi.CreateCompatibleDC.return_value = 16
        self.gdi.CreateCompatibleBitmap.return_value = 17
        self.gdi.SelectObject.return_value = 18
        self.gdi.GetPixel.side_effect = lambda dc, x, y: x * y if u.PrintWindow.call_count in (1, 4) else 0

    def image(self, handle, flags, path, size):
        path.value = str(self.path)
        return True

    def focus(self, thread, target):
        info = c.cast(target, c.POINTER(w.GuiThread)).contents
        info.active, info.focus = TOP, VIEW
        return True

    def client(self, view, target):
        rect = c.cast(target, c.POINTER(w.Rect)).contents
        rect.right, rect.bottom = self.size
        return True

    def frame(self, view, target):
        rect = c.cast(target, c.POINTER(w.Rect)).contents
        rect.right, rect.bottom = self.size[0] + 16, self.size[1] + 39
        return True

    def open(self, record: Callable[..., Any] | None = None):
        with patch.object(w, 'os', name='fakeOS') as environment, patch.object(
                w.c, 'WinDLL', create=True, side_effect=[self.kernel, self.gdi]):
            environment.name = 'nt'
            environment.getenv.side_effect = {'GITHUB_ACTIONS': 'true',
                                              'FOREGROUND_RUNNER': 'github-hosted'}.get
            return w.Window(self.qa, self.process, Path('test-player.exe'), record=record)


class WindowTests(unittest.TestCase):
    def setUp(self):
        self.fake = Windows()
        self.user = self.fake.user
        wait = patch.object(w.Window, '_wait', autospec=True,
                            side_effect=lambda obj, seconds: obj.require_foreground())
        wait.start()
        self.addCleanup(wait.stop)

    def test_refuses_non_hosted_before_native_calls(self):
        with patch.dict(w.os.environ, {}, clear=True), patch.object(w.c, 'WinDLL', create=True) as dll:
            with self.assertRaisesRegex(w.WindowError, 'hostedWindowRequired'):
                w.Window(None, None, None)
            dll.assert_not_called()

    def test_pointer_width_and_diagnostic_evidence(self):
        window = self.fake.open()
        self.assertIs(self.user.GetClipboardOwner.restype, c.c_void_p)
        self.assertEqual((window.top, window.view), (TOP, VIEW))
        if c.sizeof(c.c_void_p) == 8:
            self.assertEqual((c.sizeof(w.Input), c.sizeof(w.GuiThread), c.sizeof(w.Memory)), (40, 72, 80))
        report = window.verify_diagnostic(IDENTITY)
        self.assertEqual(report, dict(pid=42, width=1264, height=681, diagnosticReviewed=True,
                                      diagnosticSha256=DIGEST, returnedToLocalHome=True,
                                      foregroundAfterReview=True))
        self.assertNotIn('private', json.dumps(report))
        self.fake.kernel.GlobalUnlock.assert_called_once_with(77)
        self.user.CloseClipboard.assert_called_once()
        self.assertEqual(self.user.PrintWindow.call_count, 4)
        self.assertEqual(self.user.ReleaseDC.call_count, 4)
        self.assertEqual(self.fake.gdi.DeleteObject.call_count, 4)
        self.assertEqual(self.fake.gdi.DeleteDC.call_count, 4)
        for call, key in zip(self.user.SendInput.call_args_list, (65, 67), strict=True):
            events = call.args[1]
            self.assertEqual([(v.data.keyboard.vk, v.data.keyboard.flags) for v in events],
                             [(17, 0), (key, 0), (key, 2), (17, 2)])
        self.user.SetForegroundWindow.assert_not_called()

    def test_diagnostic_requires_seven_exact_lines(self):
        self.assertEqual(w._diagnostic_digest(SUMMARY.replace('\n', '\r\n'), IDENTITY), DIGEST)
        for i in range(7):
            lines = SUMMARY.splitlines()
            lines[i] += ' private'
            with self.assertRaisesRegex(w.WindowError, '^diagnosticIdentityMismatch$'):
                w._diagnostic_digest('\n'.join(lines), IDENTITY)
        with self.assertRaisesRegex(w.WindowError, 'invalidIdentity'):
            w._diagnostic_digest(SUMMARY, dict(IDENTITY, kind='local'))

    def test_mismatch_releases_clipboard(self):
        with self.assertRaisesRegex(w.WindowError, 'diagnosticIdentityMismatch'):
            self.fake.open()._copy_digest(dict(IDENTITY, runAttempt='2'))
        self.fake.kernel.GlobalUnlock.assert_called_once()
        self.user.CloseClipboard.assert_called_once()

    def test_no_stale_or_foreign_clipboard_reads(self):
        self.user.GetClipboardSequenceNumber.side_effect = None
        self.user.GetClipboardSequenceNumber.return_value = 10
        with self.assertRaisesRegex(w.WindowError, 'diagnosticCopyUnavailable'):
            self.fake.open()._copy_digest(IDENTITY)
        self.user.GetClipboardSequenceNumber.side_effect = [10, 11]
        self.user.GetClipboardOwner.return_value = 1234
        with self.assertRaisesRegex(w.WindowError, 'clipboardOwnerMismatch'):
            self.fake.open()._copy_digest(IDENTITY)
        self.user.GetClipboardOwner.return_value = OWNER
        self.user.GetClipboardSequenceNumber.side_effect = [10, 11, 12]
        with self.assertRaisesRegex(w.WindowError, 'clipboardChanged'):
            self.fake.open()._copy_digest(IDENTITY)
        self.user.CloseClipboard.assert_called_once()
        self.user.GetClipboardData.assert_not_called()

    def test_refuses_app_mismatch_and_extra_views(self):
        self.fake.path = Path('other.exe')
        with self.assertRaisesRegex(w.WindowError, 'childImageMismatch'):
            self.fake.open()
        self.fake.path = Path('test-player.exe')
        self.fake.qa.windows.side_effect = lambda *args: [TOP] if len(args) == 1 else [VIEW, VIEW + 1]
        with self.assertRaisesRegex(w.WindowError, 'expectedOneFlutterView'):
            self.fake.open()
        self.fake.qa.post.assert_not_called()

    def test_foreground_loss_blocks_input_but_allows_close(self):
        window = self.fake.open()
        self.user.GetForegroundWindow.return_value = VIEW + 10
        with self.assertRaisesRegex(w.WindowError, 'foregroundLost'):
            window.rewind()
        self.user.SetForegroundWindow.assert_not_called()
        window.close()
        self.fake.qa.post.assert_called_once_with(TOP, self.fake.process, 0x10)
        self.fake.process.poll.return_value = 0
        with self.assertRaisesRegex(w.WindowError, 'closeTargetUnavailable'):
            window.close()

    def test_rewind_and_window_change(self):
        window = self.fake.open()
        window.rewind()
        self.assertEqual([call.args for call in self.fake.qa.post.call_args_list], [
            (VIEW, self.fake.process, 0x100, 37, 0x014b0001),
            (VIEW, self.fake.process, 0x101, 37, 0xc14b0001)])
        self.fake.size = (720, 400)
        with self.assertRaisesRegex(w.WindowError, 'targetViewChanged'):
            window.rewind()
        self.user.IsIconic.return_value = True
        with self.assertRaisesRegex(w.WindowError, 'targetViewUnavailable'):
            window.require_foreground()

    def test_rejects_unfocused_keyboard_and_blank_output(self):
        window = self.fake.open()
        self.user.GetGUIThreadInfo.side_effect = None
        self.user.GetGUIThreadInfo.return_value = True
        with self.assertRaisesRegex(w.WindowError, 'keyboardTargetMismatch'):
            window._shortcut(65)
        self.user.SendInput.assert_not_called()
        self.fake.gdi.GetPixel.side_effect = None
        self.fake.gdi.GetPixel.return_value = 0
        with self.assertRaisesRegex(w.WindowError, 'homeRenderUnavailable'):
            window.verify_diagnostic(IDENTITY)

    def test_home_requires_changed_then_restored_pixels(self):
        self.fake.gdi.GetPixel.side_effect = lambda dc, x, y: x * y if self.user.PrintWindow.call_count == 1 else 0
        with self.assertRaisesRegex(w.WindowError, 'homeNotRestored'):
            self.fake.open().verify_diagnostic(IDENTITY)
        self.assertEqual(self.fake.gdi.DeleteDC.call_count, 4)
        self.user.PrintWindow.return_value = False
        with self.assertRaisesRegex(w.WindowError, 'clientRenderFailed'):
            self.fake.open()._poster_region()
        self.assertEqual(self.fake.gdi.DeleteDC.call_count, 5)

    def test_resource_query(self):
        def memory(handle, target, size):
            stats = c.cast(target, c.POINTER(w.Memory)).contents
            stats.workingSet, stats.privateBytes = 4000, 8000
            return True

        def handles(handle, target):
            c.cast(target, c.POINTER(w.DWORD))[0] = 18
            return True

        window = self.fake.open()
        self.fake.kernel.K32GetProcessMemoryInfo.side_effect = memory
        self.fake.kernel.GetProcessHandleCount.side_effect = handles
        self.user.GetGuiResources.side_effect = [2, 8]
        self.assertEqual(window.metrics(), dict(workingSet=4000, privateBytes=8000, handles=18,
                                                gdi=2, user=8))
        self.fake.kernel.GetProcessHandleCount.side_effect = None
        self.fake.kernel.GetProcessHandleCount.return_value = 0
        with self.assertRaisesRegex(w.WindowError, 'resourceQueryFailed'):
            window.metrics()

    def preparation(self, on_wait=lambda _: None):
        clock = [0.0]
        events = []

        def wait(seconds):
            clock[0] += seconds
            on_wait(clock[0])

        def record(kind, **values):
            events.append(dict(kind=kind, **values))

        with patch.object(w.time, 'monotonic', side_effect=lambda: clock[0]), \
                patch.object(w.time, 'sleep', side_effect=wait):
            try:
                self.fake.open(record=record)
            except w.WindowError as error:
                return events, error.code, clock[0]
        return events, None, clock[0]

    def test_window_waits_for_exact_client_once_without_reactivation(self):
        self.fake.size = (1008, 729)
        events, error, elapsed = self.preparation(
            lambda t: setattr(self.fake, 'size', (1264, 681)) if t >= .3 else None)
        self.assertIsNone(error)
        self.assertAlmostEqual(elapsed, .3)
        self.user.SetWindowPos.assert_called_once_with(TOP, None, 0, 0, 1280, 720, 0x16)
        self.user.SetForegroundWindow.assert_not_called()
        self.assertEqual(events[0]['phase'], 'initial')
        self.assertEqual((events[0]['width'], events[0]['height'], events[0]['dpi']), (1008, 729, 96))
        self.assertFalse(events[0]['resizeRequested'])
        self.assertEqual(events[-1]['phase'], 'ready')
        self.assertTrue(all(row['resizeRequested'] for row in events[1:]))
        self.assertTrue(all(row['foreground'] and row['viewValid'] for row in events))

    def test_exact_window_records_ready_without_resize(self):
        events, error, elapsed = self.preparation()
        self.assertIsNone(error)
        self.assertEqual(elapsed, 0)
        self.assertEqual([r['phase'] for r in events], ['initial', 'waiting', 'ready'])
        self.assertTrue(all(not row['resizeRequested'] for row in events))
        self.user.SetWindowPos.assert_not_called()

    def test_window_timeout_is_bounded_and_records_actual_failed_size(self):
        self.fake.size = (1008, 729)
        events, error, elapsed = self.preparation()
        self.assertEqual(error, 'windowSizeTimeout')
        self.assertGreaterEqual(elapsed, 5)
        self.assertLess(elapsed, 5.2)
        self.assertEqual(events[-1]['phase'], 'failed')
        self.assertEqual((events[-1]['width'], events[-1]['height'], events[-1]['dpi']), (1008, 729, 96))
        self.assertNotIn('ready', [r['phase'] for r in events])
        self.user.SetWindowPos.assert_called_once()
        self.user.SetForegroundWindow.assert_not_called()

    def test_wrong_dpi_fails_with_numeric_diagnostic_before_resize(self):
        self.user.GetDpiForWindow.return_value = 120
        events, error, _ = self.preparation()
        self.assertEqual(error, 'unsupportedWindowDpi')
        self.assertEqual(events[-1]['dpi'], 120)
        self.assertEqual(events[-1]['phase'], 'failed')
        self.user.SetWindowPos.assert_not_called()

    def test_foreground_ownership_or_process_loss_ends_preparation(self):
        for cause in ('foreground', 'ownership', 'process', 'dpi'):
            self.fake = Windows()
            self.user = self.fake.user
            self.fake.size = (1008, 729)

            def lose(_):
                if cause == 'foreground':
                    self.user.GetForegroundWindow.return_value = TOP + 99
                elif cause == 'ownership':
                    self.fake.qa.owns.side_effect = lambda *args: False
                elif cause == 'process':
                    self.fake.process.poll.return_value = 0
                else:
                    self.user.GetDpiForWindow.return_value = 144

            events, error, elapsed = self.preparation(lose)
            with self.subTest(cause=cause):
                self.assertEqual(error, {'foreground': 'foregroundLost', 'dpi': 'unsupportedWindowDpi'}.get(
                    cause, 'targetViewUnavailable'))
                self.assertEqual(events[-1]['phase'], 'failed')
                self.assertNotIn('ready', [r['phase'] for r in events])
                self.assertLess(elapsed, 1)
                self.user.SetForegroundWindow.assert_not_called()
                if cause in ('ownership', 'process'):
                    self.assertEqual((events[-1]['width'], events[-1]['height'], events[-1]['dpi']), (-1, -1, 0))
                    self.assertFalse(events[-1]['viewValid'])

    def test_constructor_failure_is_sanitized_even_without_view(self):
        self.fake.path = Path('wrong.exe')
        events, error, _ = self.preparation()
        self.assertEqual(error, 'childImageMismatch')
        self.assertEqual(events, [dict(kind='windowPreparation', phase='failed', pid=42, width=-1,
                                       height=-1, dpi=0, foreground=False, viewValid=False, resizeRequested=False,
                                       clientSizeAvailable=False, dpiAvailable=False)])
        self.user.GetClientRect.assert_not_called()

    def test_native_loading_failure_preserves_error_and_unavailable_geometry(self):
        events = []
        original = OSError('private loader details')
        with patch.object(w, 'os') as environment, patch.object(
                w.c, 'WinDLL', create=True, side_effect=original):
            environment.name = 'nt'
            environment.getenv.side_effect = {'GITHUB_ACTIONS': 'true',
                                              'FOREGROUND_RUNNER': 'github-hosted'}.get
            with self.assertRaises(OSError) as caught:
                w.Window(self.fake.qa, self.fake.process, self.fake.path,
                         record=lambda kind, **fields: events.append(dict(kind=kind, **fields)))
        self.assertIs(caught.exception, original)
        self.assertEqual(events, [dict(kind='windowPreparation', phase='failed', pid=42, width=-1,
                                       height=-1, dpi=0, foreground=False, viewValid=False,
                                       resizeRequested=False, clientSizeAvailable=False, dpiAvailable=False)])
        self.assertNotIn('private', json.dumps(events))
        self.user.GetClientRect.assert_not_called()

    def test_failed_resize_request_is_never_repeated(self):
        self.fake.size = (1008, 729)
        self.user.SetWindowPos.return_value = False
        events, error, _ = self.preparation()
        self.assertEqual(error, 'frameResizeFailed')
        self.assertTrue(events[-1]['resizeRequested'])
        self.user.SetWindowPos.assert_called_once()

    def test_failed_geometry_queries_are_explicitly_unavailable(self):
        self.user.GetClientRect.side_effect = None
        self.user.GetClientRect.return_value = False
        events, error, _ = self.preparation()
        self.assertEqual(error, 'clientSizeUnavailable')
        self.assertTrue(events[-1]['viewValid'])
        self.assertFalse(events[-1]['clientSizeAvailable'])
        self.assertFalse(events[-1]['dpiAvailable'])
        self.fake = Windows()
        self.user = self.fake.user
        self.user.GetDpiForWindow.return_value = 0
        events, error, _ = self.preparation()
        self.assertEqual(error, 'unsupportedWindowDpi')
        self.assertTrue(events[-1]['clientSizeAvailable'])
        self.assertFalse(events[-1]['dpiAvailable'])
        self.assertEqual(events[-1]['dpi'], 0)

    def test_failed_diagnostic_write_keeps_constructor_primary_failure(self):
        self.fake.path = Path('wrong.exe')
        with self.assertRaisesRegex(w.WindowError, 'childImageMismatch'):
            self.fake.open(record=Mock(side_effect=RuntimeError('private details')))


    def copy_evidence(self, identity=IDENTITY, recorder=None):
        events = []
        target = self.fake.open(record=lambda kind, **fields: events.append(dict(kind=kind, **fields)))
        events.clear()
        if recorder is not None:
            target.record = recorder
        error = None
        result = None
        try:
            result = target._copy_digest(identity)
        except Exception as caught:
            error = caught
        return result, error, events

    def test_copy_terminal_success_is_closed_and_private(self):
        digest, error, events = self.copy_evidence()
        self.assertIsNone(error)
        self.assertEqual(digest, DIGEST)
        self.assertEqual(events, [dict(kind='diagnosticCopy', pid=42, phase='complete', outcome='accepted',
            selectAllSent=True, copySent=True, baselineSequenceAvailable=True, sequenceAvailable=True,
            sequenceChanged=True, polls=1, ownerChecks=1, ownerMatched=True, openAttempts=1,
            opened=True, sequenceStable=True, ownerStable=True, identityMatched=True, closeSucceeded=True)])
        text = json.dumps(events)
        for private in (SUMMARY, 'extra private data', str(OWNER), str(VIEW), str(TOP), str(c.addressof(self.fake.raw))):
            self.assertNotIn(private, text)

    def test_zero_and_stale_sequences_exhaust_original_thirty_polls(self):
        for sequence, available in ((0, False), (10, True)):
            self.fake = Windows()
            self.user = self.fake.user
            self.user.GetClipboardSequenceNumber.side_effect = None
            self.user.GetClipboardSequenceNumber.return_value = sequence
            _, error, events = self.copy_evidence()
            with self.subTest(sequence=sequence):
                self.assertEqual(str(error), 'diagnosticCopyUnavailable')
                self.assertEqual(len(events), 1)
                row = events[0]
                self.assertEqual(row['outcome'], 'noSequenceChange')
                self.assertEqual(row['polls'], 30)
                self.assertIs(row['sequenceAvailable'], available)
                self.assertIs(row['baselineSequenceAvailable'], available)
                self.assertIs(row['sequenceChanged'], False)
                self.assertEqual((row['ownerChecks'], row['openAttempts']), (0, 0))
                self.assertIsNone(row['ownerMatched'])
                self.assertIsNone(row['opened'])
                self.assertIsNone(row['identityMatched'])
                self.assertIsNone(row['closeSucceeded'])
                self.assertEqual(self.user.GetClipboardSequenceNumber.call_count, 31)
                self.user.GetClipboardOwner.assert_not_called()
                self.user.OpenClipboard.assert_not_called()
                self.user.GetClipboardData.assert_not_called()
                self.user.CloseClipboard.assert_not_called()

    def test_changed_sequence_open_exhaustion_does_not_add_attempts(self):
        self.user.GetClipboardSequenceNumber.side_effect = [10] + [11] * 30
        self.user.OpenClipboard.return_value = False
        _, error, events = self.copy_evidence()
        self.assertEqual(str(error), 'diagnosticCopyUnavailable')
        self.assertEqual(events[0]['outcome'], 'openUnavailable')
        self.assertEqual([events[0][key] for key in ('polls', 'ownerChecks', 'openAttempts')], [30, 30, 30])
        self.assertIs(events[0]['opened'], False)
        self.assertIs(events[0]['ownerMatched'], True)
        self.assertIsNone(events[0]['sequenceStable'])
        self.assertEqual(self.user.OpenClipboard.call_count, 30)
        self.user.GetClipboardData.assert_not_called()
        self.user.CloseClipboard.assert_not_called()

    def test_later_open_success_retains_actual_counts(self):
        self.user.GetClipboardSequenceNumber.side_effect = [0, 11, 11, 11, 11]
        self.user.OpenClipboard.side_effect = [False, False, True]
        digest, error, events = self.copy_evidence()
        self.assertIsNone(error)
        self.assertEqual(digest, DIGEST)
        self.assertIs(events[0]['baselineSequenceAvailable'], False)
        self.assertEqual([events[0][key] for key in ('polls', 'ownerChecks', 'openAttempts')], [3, 3, 3])
        self.assertEqual(self.user.GetClipboardData.call_count, 1)
        self.user.CloseClipboard.assert_called_once()

    def test_owner_mismatch_records_check_without_open_or_read(self):
        self.user.GetClipboardOwner.return_value = 1234
        _, error, events = self.copy_evidence()
        self.assertEqual(str(error), 'clipboardOwnerMismatch')
        self.assertEqual(events[0]['outcome'], 'ownerMismatch')
        self.assertEqual((events[0]['polls'], events[0]['ownerChecks'], events[0]['openAttempts']), (1, 1, 0))
        self.assertIs(events[0]['ownerMatched'], False)
        self.assertIsNone(events[0]['opened'])
        self.user.GetClipboardData.assert_not_called()
        self.user.CloseClipboard.assert_not_called()

    def test_post_open_sequence_change_skips_owner_and_data(self):
        self.user.GetClipboardSequenceNumber.side_effect = [10, 11, 12]
        _, error, events = self.copy_evidence()
        self.assertEqual(str(error), 'clipboardChanged')
        self.assertEqual(events[0]['phase'], 'verifySequence')
        self.assertIs(events[0]['sequenceStable'], False)
        self.assertIsNone(events[0]['ownerStable'])
        self.assertIs(events[0]['closeSucceeded'], True)
        self.user.GetClipboardOwner.assert_called_once()
        self.user.GetClipboardData.assert_not_called()

    def test_post_open_owner_change_never_reads_other_text(self):
        self.user.GetClipboardOwner.side_effect = [OWNER, 1234]
        _, error, events = self.copy_evidence()
        self.assertEqual(str(error), 'clipboardChanged')
        self.assertIs(events[0]['sequenceStable'], True)
        self.assertIs(events[0]['ownerStable'], False)
        self.assertIs(events[0]['closeSucceeded'], True)
        self.user.GetClipboardData.assert_not_called()

    def test_invalid_unicode_sizes_remain_bounded_and_close(self):
        for size in (0, 1, 3, 32770):
            self.fake = Windows()
            self.user = self.fake.user
            self.fake.kernel.GlobalSize.return_value = size
            _, error, events = self.copy_evidence()
            with self.subTest(size=size):
                self.assertEqual(str(error), 'invalidDiagnosticSize')
                self.assertEqual((events[0]['phase'], events[0]['outcome']), ('size', 'invalidSize'))
                self.assertIsNone(events[0]['identityMatched'])
                self.assertIs(events[0]['closeSucceeded'], True)
                self.fake.kernel.GlobalLock.assert_not_called()

    def test_lock_and_terminator_failures_keep_primary_when_close_fails(self):
        for kind in ('lock', 'terminator', 'identity'):
            self.fake = Windows()
            self.user = self.fake.user
            self.user.CloseClipboard.return_value = False
            identity = IDENTITY
            if kind == 'lock':
                self.fake.kernel.GlobalLock.return_value = None
            elif kind == 'terminator':
                self.fake.raw = c.create_string_buffer(b'A\0B\0', 4)
                self.fake.kernel.GlobalSize.return_value = 4
                self.fake.kernel.GlobalLock.return_value = c.addressof(self.fake.raw)
            else:
                identity = dict(IDENTITY, run='8888')
            _, error, events = self.copy_evidence(identity)
            with self.subTest(kind=kind):
                self.assertEqual(str(error), dict(lock='diagnosticLockFailed', terminator='invalidDiagnosticText',
                                                  identity='diagnosticIdentityMismatch')[kind])
                self.assertIs(events[0]['closeSucceeded'], False)
                self.assertEqual(events[0]['outcome'], dict(lock='lockFailed', terminator='invalidText',
                                                            identity='identityMismatch')[kind])
                self.user.CloseClipboard.assert_called_once()

    def test_successful_identity_cannot_hide_close_failure(self):
        self.user.CloseClipboard.return_value = False
        digest, error, events = self.copy_evidence()
        self.assertIsNone(digest)
        self.assertEqual(str(error), 'clipboardCloseFailed')
        self.assertIs(events[0]['identityMatched'], True)
        self.assertEqual((events[0]['phase'], events[0]['outcome']), ('close', 'closeFailed'))

    def test_unclassified_native_failure_is_sanitized_and_closed(self):
        self.user.GetClipboardData.side_effect = OSError('private-path-and-content')
        _, error, events = self.copy_evidence()
        self.assertIsInstance(error, OSError)
        self.assertEqual((events[0]['phase'], events[0]['outcome']), ('readData', 'operationFailed'))
        self.assertIs(events[0]['closeSucceeded'], True)
        self.assertNotIn('private', json.dumps(events))

    def test_copy_recorder_failure_refuses_and_preserves_prior_error(self):
        for invalid in (False, True):
            self.fake = Windows()
            self.user = self.fake.user
            write_error = OSError('private-write')
            recorder = Mock(side_effect=write_error)
            _, error, _ = self.copy_evidence(dict(IDENTITY, run='8888') if invalid else IDENTITY, recorder)
            with self.subTest(invalid=invalid):
                if invalid:
                    self.assertEqual(str(error), 'diagnosticIdentityMismatch')
                else:
                    self.assertIs(error, write_error)
                recorder.assert_called_once()
                self.user.CloseClipboard.assert_called_once()

    def test_navigation_stages_are_ordered_without_hit_claims(self):
        events = []
        target = self.fake.open(record=lambda kind, **fields: events.append(dict(kind=kind, **fields)))
        events.clear()
        target.verify_diagnostic(IDENTITY)
        expected = ['homePixelsChecked', 'settingsInputSent', 'settingsPixelsChanged',
                    'diagnosticInputSent', 'textFocusInputSent', 'dialogClosed', 'homeRestored']
        self.assertEqual([row['phase'] for row in events if row['kind'] == 'diagnosticNavigation'], expected)
        self.assertEqual([row['kind'] for row in events], ['diagnosticNavigation'] * 5 +
                         ['diagnosticCopy'] + ['diagnosticNavigation'] * 2)
        self.assertTrue(all(set(row) == {'kind', 'pid', 'phase'} for row in events if row['kind'] == 'diagnosticNavigation'))

    def test_navigation_write_failure_stops_before_copy(self):
        events = []
        def record(kind, **fields):
            events.append(dict(kind=kind, **fields))
            if kind == 'diagnosticNavigation' and fields['phase'] == 'textFocusInputSent':
                raise OSError('private-write')
        target = self.fake.open(record=record)
        with self.assertRaises(OSError):
            target.verify_diagnostic(IDENTITY)
        self.user.SendInput.assert_not_called()
        self.user.GetClipboardSequenceNumber.assert_not_called()
        self.user.SetForegroundWindow.assert_not_called()

    def test_copy_focus_failure_emits_unchecked_fields_and_no_copy(self):
        self.user.GetGUIThreadInfo.side_effect = None
        self.user.GetGUIThreadInfo.return_value = False
        _, error, events = self.copy_evidence()
        self.assertEqual(str(error), 'keyboardTargetMismatch')
        self.assertIs(events[0]['selectAllSent'], False)
        self.assertIs(events[0]['copySent'], False)
        self.assertIsNone(events[0]['baselineSequenceAvailable'])
        self.assertEqual(events[0]['polls'], 0)
        self.user.GetClipboardData.assert_not_called()


if __name__ == '__main__':
    unittest.main()
