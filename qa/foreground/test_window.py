"""Exercise the window binding with fake handles and entirely synthetic pixels."""
import ctypes as c
import hashlib
import json
from pathlib import Path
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
        self.size = (1264, 681)
        u.GetAncestor.return_value = TOP
        u.GetForegroundWindow.return_value = TOP
        u.IsWindowVisible.return_value = True
        u.IsIconic.return_value = False
        u.GetDpiForWindow.return_value = 96
        u.GetClientRect.side_effect = self.client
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

    def open(self):
        with patch.object(w, 'os', name='fakeOS') as environment, patch.object(
                w.c, 'WinDLL', create=True, side_effect=[self.kernel, self.gdi]):
            environment.name = 'nt'
            environment.getenv.side_effect = {'GITHUB_ACTIONS': 'true',
                                              'FOREGROUND_RUNNER': 'github-hosted'}.get
            return w.Window(self.qa, self.process, Path('test-player.exe'))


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


if __name__ == '__main__':
    unittest.main()
