"""Bind a hosted Windows test to the visible Flutter view of one child."""
import ctypes as c
import hashlib
import os
from pathlib import Path
import time
from typing import Any, Callable


WIDTH, HEIGHT = 1264, 681
DWORD, WORD, INT, HANDLE = c.c_uint32, c.c_uint16, c.c_int32, c.c_void_p
SIZE = c.c_size_t


class WindowError(RuntimeError):
    def __init__(self, code):
        super().__init__(code)
        self.code = code


def require(ok, code):
    if not ok:
        raise WindowError(code)


class Rect(c.Structure):
    _fields_ = [(k, INT) for k in ('left', 'top', 'right', 'bottom')]


class GuiThread(c.Structure):
    _fields_ = [('size', DWORD), ('flags', DWORD)] + [
        (k, HANDLE) for k in ('active', 'focus', 'capture', 'menu', 'move', 'caret')
    ] + [('rect', Rect)]


class Memory(c.Structure):
    _fields_ = [('size', DWORD), ('faults', DWORD)] + [
        (k, SIZE) for k in ('peak', 'workingSet', 'peakPaged', 'paged', 'peakNonPaged',
                            'nonPaged', 'pagefile', 'peakPagefile', 'privateBytes')]


class Keyboard(c.Structure):
    _fields_ = [('vk', WORD), ('scan', WORD), ('flags', DWORD), ('time', DWORD), ('extra', SIZE)]


class Mouse(c.Structure):
    _fields_ = [('x', INT), ('y', INT), ('data', DWORD), ('flags', DWORD), ('time', DWORD),
                ('extra', SIZE)]


class InputData(c.Union):
    _fields_ = [('keyboard', Keyboard), ('mouse', Mouse)]


class Input(c.Structure):
    _fields_ = [('kind', DWORD), ('data', InputData)]


def _bind(user, kernel, gdi):
    for function, result, *args in (
        (user.GetAncestor, HANDLE, HANDLE, DWORD),
        (user.GetForegroundWindow, HANDLE),
        (user.SetForegroundWindow, INT, HANDLE),
        (user.IsIconic, INT, HANDLE),
        (user.GetDpiForWindow, DWORD, HANDLE),
        (user.GetGUIThreadInfo, INT, DWORD, c.POINTER(GuiThread)),
        (user.GetClientRect, INT, HANDLE, c.POINTER(Rect)),
        (user.GetWindowRect, INT, HANDLE, c.POINTER(Rect)),
        (user.SetWindowPos, INT, HANDLE, HANDLE, INT, INT, INT, INT, DWORD),
        (user.GetGuiResources, DWORD, HANDLE, DWORD),
        (user.GetDC, HANDLE, HANDLE),
        (user.ReleaseDC, INT, HANDLE, HANDLE),
        (user.PrintWindow, INT, HANDLE, HANDLE, DWORD),
        (user.MapVirtualKeyW, DWORD, DWORD, DWORD),
        (user.SendInput, DWORD, DWORD, c.POINTER(Input), INT),
        (user.GetClipboardSequenceNumber, DWORD),
        (user.GetClipboardOwner, HANDLE),
        (user.OpenClipboard, INT, HANDLE),
        (user.CloseClipboard, INT),
        (user.GetClipboardData, HANDLE, DWORD),
        (kernel.GlobalSize, SIZE, HANDLE),
        (kernel.GlobalLock, HANDLE, HANDLE),
        (kernel.GlobalUnlock, INT, HANDLE),
        (kernel.GetProcessId, DWORD, HANDLE),
        (kernel.QueryFullProcessImageNameW, INT, HANDLE, DWORD, c.c_wchar_p, c.POINTER(DWORD)),
        (kernel.K32GetProcessMemoryInfo, INT, HANDLE, c.POINTER(Memory), DWORD),
        (kernel.GetProcessHandleCount, INT, HANDLE, c.POINTER(DWORD)),
        (gdi.CreateCompatibleDC, HANDLE, HANDLE),
        (gdi.CreateCompatibleBitmap, HANDLE, HANDLE, INT, INT),
        (gdi.SelectObject, HANDLE, HANDLE, HANDLE),
        (gdi.GetPixel, DWORD, HANDLE, INT, INT),
        (gdi.DeleteObject, INT, HANDLE),
        (gdi.DeleteDC, INT, HANDLE),
    ):
        function.argtypes, function.restype = args, result


def _diagnostic_digest(text, identity):
    # The caller already validated the packaged identity and candidate archive.
    require(identity.get('kind') == 'ci' and type(identity.get('schemaVersion')) is int
            and identity['schemaVersion'] == 1, 'invalidIdentity')
    expected = [
        '版本 {appVersion} · CI 构建', '公开提交 {commit}', '运行 {run} · 重跑 {runAttempt}',
        'Flutter {flutterVersion} · Dart {dartVersion}', 'Framework {frameworkRevision}',
        '依赖锁 {pubspecLockSha256}', '源码 {sourceTreeSha256}',
    ]
    actual = text.replace('\r\n', '\n').split('\n', len(expected))[:len(expected)]
    require(actual == [line.format_map(identity) for line in expected], 'diagnosticIdentityMismatch')
    return hashlib.sha256('\n'.join(actual).encode('utf-8')).hexdigest()


def _matches(left, right):
    # Ignore small compositing differences and the occasional hover highlight.
    def similar(a, b):
        return all(abs(((a >> shift) & 255) - ((b >> shift) & 255)) <= 8 for shift in (0, 8, 16))

    return bool(left) and len(left) == len(right) and sum(
        similar(a, b) for a, b in zip(left, right)) >= len(left) * .9


class Window:
    def __init__(self, qa, process, executable, *, record: Callable[..., Any] | None = None):
        require(os.name == 'nt' and os.getenv('GITHUB_ACTIONS') == 'true'
                and os.getenv('FOREGROUND_RUNNER') == 'github-hosted', 'hostedWindowRequired')
        self.qa, self.process = qa, process
        self.record = record
        self.resize_requested = False
        self.user = qa.user
        try:
            self.kernel, self.gdi = c.WinDLL('kernel32'), c.WinDLL('gdi32')
            _bind(self.user, self.kernel, self.gdi)
            self._initialize(executable)
        except Exception as error:
            try:
                self._preparation_event('failed')
            except Exception:
                raise error from None
            raise

    def _initialize(self, executable):
        qa, process = self.qa, self.process
        self._verify_image(executable)
        views = []
        for _ in range(120):
            require(process.poll() is None, 'processExitedBeforeReady')
            views = [(top, child) for top in qa.windows(process) for child in qa.windows(process, top)]
            if views:
                break
            time.sleep(.25)
        require(len(views) == 1, 'expectedOneFlutterView')
        self.top, self.view = views[0]
        self._check_view()
        # Foreground acquisition is limited to this initial preparation step.
        if self.user.GetForegroundWindow() != self.top:
            self.user.SetForegroundWindow(self.top)
            time.sleep(.15)
        self._prepare_size()
        self.require_foreground()

    def _verify_image(self, executable):
        handle = self.process._handle
        path = c.create_unicode_buffer(32768)
        length = DWORD(len(path))
        require(self.kernel.GetProcessId(handle) == self.process.pid
                and self.kernel.QueryFullProcessImageNameW(handle, 0, path, c.byref(length))
                and Path(path.value).resolve() == Path(executable).resolve(), 'childImageMismatch')

    def _check_view(self):
        require(self.process.poll() is None and self.qa.owns(self.top, self.process)
                and self.qa.owns(self.view, self.process)
                and self.user.GetAncestor(self.view, 2) == self.top
                and self.user.IsWindowVisible(self.top) and self.user.IsWindowVisible(self.view)
                and not self.user.IsIconic(self.top), 'targetViewUnavailable')

    def _size(self):
        rect = Rect()
        require(self.user.GetClientRect(self.view, c.byref(rect)), 'clientSizeUnavailable')
        return rect.right - rect.left, rect.bottom - rect.top

    def _prepare_size(self):
        self._preparation_event('initial')
        self._check_view()
        require(self.user.GetForegroundWindow() == self.top, 'initialForegroundUnavailable')
        require(self.user.GetDpiForWindow(self.view) == 96, 'unsupportedWindowDpi')
        width, height = self._size()
        if (width, height) != (WIDTH, HEIGHT):
            frame = Rect()
            require(self.user.GetWindowRect(self.top, c.byref(frame)), 'frameSizeUnavailable')
            # Resize only the child application's frame, without activating or moving it.
            self.resize_requested = True
            require(self.user.SetWindowPos(self.top, None, 0, 0,
                                           frame.right - frame.left + WIDTH - width,
                                           frame.bottom - frame.top + HEIGHT - height,
                                           0x16), 'frameResizeFailed')
        deadline = time.monotonic() + 5
        while True:
            self._check_view()
            sample = self._preparation_event('waiting')
            require(sample['foreground'], 'foregroundLost')
            require(sample['dpi'] == 96, 'unsupportedWindowDpi')
            require(time.monotonic() <= deadline, 'windowSizeTimeout')
            if (sample['width'], sample['height']) == (WIDTH, HEIGHT):
                self._preparation_event('ready')
                return
            require(time.monotonic() < deadline, 'windowSizeTimeout')
            time.sleep(.1)

    def _preparation_event(self, phase):
        values = dict(pid=self.process.pid, width=-1, height=-1, dpi=0,
                      foreground=False, viewValid=False, clientSizeAvailable=False, dpiAvailable=False,
                      resizeRequested=self.resize_requested)
        try:
            self._check_view()
            values['viewValid'] = True
            width, height = self._size()
            values.update(width=width, height=height, clientSizeAvailable=True)
            dpi = int(self.user.GetDpiForWindow(self.view))
            values.update(dpi=dpi, dpiAvailable=dpi > 0,
                          foreground=self.user.GetForegroundWindow() == self.top)
        except Exception:
            # Never query another process's view or include native exception text.
            if phase != 'failed':
                raise
        if self.record is not None:
            self.record('windowPreparation', phase=phase, **values)
        return values

    def require_foreground(self):
        self._check_view()
        require(self._size() == (WIDTH, HEIGHT) and self.user.GetDpiForWindow(self.view) == 96,
                'targetViewChanged')
        require(self.user.GetForegroundWindow() == self.top, 'foregroundLost')

    def _wait(self, seconds):
        end = time.monotonic() + seconds
        while True:
            self.require_foreground()
            remaining = end - time.monotonic()
            if remaining <= 0:
                return
            time.sleep(min(.1, remaining))

    def _post(self, message, key, flags):
        self.require_foreground()
        self.qa.post(self.view, self.process, message, key, flags)
        self.require_foreground()

    def _click(self, x, y):
        require(0 <= x < WIDTH and 0 <= y < HEIGHT, 'invalidClientPoint')
        point = x | (y << 16)
        self._post(0x200, 0, point)
        self._post(0x201, 1, point)
        self._wait(.08)
        self._post(0x202, 0, point)
        self._wait(.8)

    def _shortcut(self, key):
        # Send a complete Ctrl+A or Ctrl+C chord only to the focused test view.
        require(key in (65, 67), 'invalidShortcut')
        entries = (Input * 4)()
        for event, vk, flags in zip(entries, (17, key, key, 17), (0, 0, 2, 2)):
            event.kind = 1
            event.data.keyboard = Keyboard(vk=vk, flags=flags)
        self.require_foreground()
        info = GuiThread(size=c.sizeof(GuiThread))
        require(self.user.GetGUIThreadInfo(0, c.byref(info)) and info.active == self.top
                and info.focus == self.view, 'keyboardTargetMismatch')
        require(self.user.SendInput(len(entries), entries, c.sizeof(Input)) == len(entries),
                'shortcutFailed')
        self._wait(.35)

    def _copy_digest(self, identity):
        values: dict[str, Any] = dict(pid=self.process.pid, phase='selectAllInput', outcome='operationFailed',
                      selectAllSent=False, copySent=False, baselineSequenceAvailable=None,
                      sequenceAvailable=None, sequenceChanged=None, polls=0, ownerChecks=0,
                      ownerMatched=None, openAttempts=0, opened=None, sequenceStable=None,
                      ownerStable=None, identityMatched=None, closeSucceeded=None)
        primary = None
        digest = None
        locked = False
        opened = False
        block = None
        try:
            self._shortcut(65)
            values.update(selectAllSent=True, phase='baselineSequence')
            before = self.user.GetClipboardSequenceNumber()
            values.update(baselineSequenceAvailable=bool(before), phase='copyInput')
            self._shortcut(67)
            values['copySent'] = True
            for _ in range(30):
                values['phase'] = 'pollSequence'
                self.require_foreground()
                values['polls'] += 1
                sequence = self.user.GetClipboardSequenceNumber()
                values.update(sequenceAvailable=bool(sequence), sequenceChanged=bool(sequence and sequence != before))
                if sequence and sequence != before:
                    # Flutter writes through a message-only window of this PID.
                    values['phase'] = 'pollOwner'
                    values['ownerChecks'] += 1
                    owner = self.user.GetClipboardOwner()
                    values['ownerMatched'] = bool(owner and self.qa.owns(owner, self.process))
                    require(values['ownerMatched'], 'clipboardOwnerMismatch')
                    values['phase'] = 'open'
                    values['openAttempts'] += 1
                    opened = bool(self.user.OpenClipboard(None))
                    values['opened'] = opened
                    if opened:
                        break
                self._wait(.1)
            else:
                raise WindowError('diagnosticCopyUnavailable')
            values['phase'] = 'verifySequence'
            self.require_foreground()
            values['sequenceStable'] = self.user.GetClipboardSequenceNumber() == sequence
            require(values['sequenceStable'], 'clipboardChanged')
            values['phase'] = 'verifyOwner'
            values['ownerStable'] = bool(self.user.GetClipboardOwner() == owner and self.qa.owns(owner, self.process))
            require(values['ownerStable'], 'clipboardChanged')
            values['phase'] = 'readData'
            block = self.user.GetClipboardData(13)  # CF_UNICODETEXT
            values['phase'] = 'size'
            size = self.kernel.GlobalSize(block) if block else 0
            require(2 <= size <= 32768 and size % 2 == 0, 'invalidDiagnosticSize')
            values['phase'] = 'lock'
            pointer = self.kernel.GlobalLock(block)
            require(pointer, 'diagnosticLockFailed')
            locked = True
            values['phase'] = 'text'
            raw = c.string_at(pointer, size).decode('utf-16-le', 'surrogatepass')
            text, terminator, _ = raw.partition('\0')
            require(terminator, 'invalidDiagnosticText')
            values['phase'] = 'identity'
            try:
                digest = _diagnostic_digest(text, identity)
                values['identityMatched'] = True
            except WindowError:
                values['identityMatched'] = False
                raise
        except Exception as error:
            primary = error
        finally:
            if locked:
                try:
                    if primary is None:
                        values['phase'] = 'unlock'
                    self.kernel.GlobalUnlock(block)
                except Exception as error:
                    if primary is None:
                        primary = error
            if opened:
                try:
                    if primary is None:
                        values['phase'] = 'close'
                    values['closeSucceeded'] = bool(self.user.CloseClipboard())
                    require(values['closeSucceeded'], 'clipboardCloseFailed')
                except Exception as error:
                    values['closeSucceeded'] = False
                    if primary is None:
                        primary = error
            if primary is None:
                values.update(phase='complete', outcome='accepted')
            elif isinstance(primary, WindowError):
                outcomes = dict(diagnosticCopyUnavailable='openUnavailable' if values['openAttempts'] else 'noSequenceChange',
                                clipboardOwnerMismatch='ownerMismatch', clipboardChanged='clipboardChanged',
                                invalidDiagnosticSize='invalidSize', diagnosticLockFailed='lockFailed',
                                invalidDiagnosticText='invalidText', diagnosticIdentityMismatch='identityMismatch',
                                invalidIdentity='invalidIdentity', clipboardCloseFailed='closeFailed',
                                foregroundLost='foregroundLost', targetViewChanged='targetViewChanged',
                                targetViewUnavailable='targetViewUnavailable', keyboardTargetMismatch='keyboardTargetMismatch',
                                shortcutFailed='shortcutFailed')
                values['outcome'] = outcomes.get(primary.code, 'operationFailed')
            try:
                if self.record is not None:
                    self.record('diagnosticCopy', **values)
            except Exception:
                if primary is None:
                    raise
            if primary is not None:
                raise primary from None
        return digest

    def _navigation(self, phase):
        if self.record is not None:
            self.record('diagnosticNavigation', pid=self.process.pid, phase=phase)

    def _poster_region(self):
        # Read a sparse grid inside the middle posters. Never capture the desktop,
        # save a bitmap, or expose any pixel values in the evidence.
        self.require_foreground()
        user, gdi = self.user, self.gdi
        source = user.GetDC(self.view)
        require(source, 'clientDcUnavailable')
        dc = bitmap = previous = None
        try:
            dc = gdi.CreateCompatibleDC(source)
            bitmap = gdi.CreateCompatibleBitmap(source, WIDTH, HEIGHT)
            require(dc and bitmap, 'clientBitmapUnavailable')
            previous = gdi.SelectObject(dc, bitmap)
            require(previous and user.PrintWindow(self.view, dc, 3), 'clientRenderFailed')
            pixels = tuple(gdi.GetPixel(dc, x + dx, y) for x in (260, 450, 644, 835)
                           for dx in (20, 53, 86, 119) for y in range(460, 560, 15))
            require(0xffffffff not in pixels, 'clientPixelUnavailable')
            self.require_foreground()
            return pixels
        finally:
            if previous:
                gdi.SelectObject(dc, previous)
            if bitmap:
                gdi.DeleteObject(bitmap)
            if dc:
                gdi.DeleteDC(dc)
            user.ReleaseDC(self.view, source)

    def verify_diagnostic(self, identity):
        self._wait(6)
        home = self._poster_region()
        require(len(set(home)) >= 24, 'homeRenderUnavailable')
        self._navigation('homePixelsChecked')
        self._click(1183, 60)  # Settings
        self._click(1259, 625)  # Page down via the scrollbar track
        self._navigation('settingsInputSent')
        settings = self._poster_region()
        require(not _matches(home, settings), 'settingsNotOpened')
        self._navigation('settingsPixelsChanged')
        self._click(124, 501)  # Diagnostics
        self._navigation('diagnosticInputSent')
        self._click(380, 235)  # Focus SelectableText
        self._navigation('textFocusInputSent')
        digest = self._copy_digest(identity)
        self._click(20, 515)  # Dismiss the dialog using its modal barrier
        require(_matches(settings, self._poster_region()), 'diagnosticNotDismissed')
        self._navigation('dialogClosed')
        self._click(128, 631)  # Return to Discover
        require(_matches(home, self._poster_region()), 'homeNotRestored')
        self.require_foreground()
        self._navigation('homeRestored')
        return dict(pid=self.process.pid, width=WIDTH, height=HEIGHT, diagnosticReviewed=True,
                    diagnosticSha256=digest, returnedToLocalHome=True, foregroundAfterReview=True)

    def metrics(self):
        self.require_foreground()
        handle = self.process._handle
        memory, handles = Memory(size=c.sizeof(Memory)), DWORD()
        require(self.kernel.K32GetProcessMemoryInfo(handle, c.byref(memory), memory.size)
                and self.kernel.GetProcessHandleCount(handle, c.byref(handles)), 'resourceQueryFailed')
        result = dict(workingSet=memory.workingSet, privateBytes=memory.privateBytes,
                      handles=handles.value, gdi=self.user.GetGuiResources(handle, 0),
                      user=self.user.GetGuiResources(handle, 1))
        require(all(result.values()), 'invalidResourceQuery')
        self.require_foreground()
        return result

    def rewind(self):
        flags = (self.user.MapVirtualKeyW(0x25, 0) << 16) | 0x01000001
        self._post(0x100, 0x25, flags)
        self._wait(.06)
        self._post(0x101, 0x25, flags | 0xc0000000)

    def close(self):
        require(self.process.poll() is None and self.qa.owns(self.top, self.process),
                'closeTargetUnavailable')
        self.qa.post(self.top, self.process, 0x10)
