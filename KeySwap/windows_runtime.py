"""Windows hotkeys and explicit, verified US/Kedmanee layout switching."""
import ctypes as C
from ctypes import wintypes as W
import os
from pathlib import Path
import queue
import subprocess
import sys
import threading
import time
import logging
from logging.handlers import RotatingFileHandler, QueueHandler, QueueListener

diagnostics = logging.getLogger("SmartThaiLayout")
diagnostics.addHandler(logging.NullHandler())


def start_diagnostics():
    folder = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "SmartThaiLayout"
    folder.mkdir(parents=True, exist_ok=True)
    handler = RotatingFileHandler(folder / "switch.log", maxBytes=1024 * 1024,
                                  backupCount=2, encoding="utf-8")
    handler.setFormatter(logging.Formatter("%(asctime)s %(message)s"))
    events = queue.Queue()
    diagnostics.addHandler(QueueHandler(events))
    diagnostics.setLevel(logging.INFO)
    listener = QueueListener(events, handler)
    listener.start()
    return listener


class LeftChord:
    """Recognize a bare left Alt/Shift chord once, when both keys are released."""
    def __init__(self):
        self.down = set()
        self.suppressed = set()
        self.armed = False
        self.dirty = False

    def feed(self, key, down):
        trigger = False
        swallow = key in self.suppressed
        if key not in (0xA0, 0xA4):
            if down:
                self.dirty = True
                self.armed = False
            return False, False
        if down:
            if not self.down:
                self.dirty = False
            fresh = key not in self.down
            self.down.add(key)
            if fresh and len(self.down) == 2 and not self.dirty:
                self.armed = True
                self.suppressed.add(key)
                swallow = True
        else:
            self.down.discard(key)
            self.suppressed.discard(key)
            if not self.down:
                trigger = self.armed
                self.armed = False
        return swallow, trigger


def set_startup(enabled):
    import winreg
    command = ([sys.executable] if getattr(sys, "frozen", False) else
               [sys.executable, str(Path(__file__).with_name("smart_layout.py"))])
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER,
                          r"Software\Microsoft\Windows\CurrentVersion\Run") as key:
        if enabled:
            winreg.SetValueEx(key, "SmartThaiLayout", 0, winreg.REG_SZ,
                             subprocess.list2cmdline(command + ["--hotkey"]))
        else:
            try:
                winreg.DeleteValue(key, "SmartThaiLayout")
            except FileNotFoundError:
                pass


def log_failure(message):
    diagnostics.error(message)
    folder = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "SmartThaiLayout"
    folder.mkdir(parents=True, exist_ok=True)
    # One most-recent diagnostic, never typed text.
    (folder / "last_error.txt").write_text(message, encoding="utf-8")


class Windows:
    def __init__(self):
        self.u = C.WinDLL("user32", use_last_error=True)
        self.k = C.WinDLL("kernel32", use_last_error=True)
        self.callback_type = C.WINFUNCTYPE(C.c_ssize_t, C.c_int, W.WPARAM, W.LPARAM)
        signatures = {
            "GetGUIThreadInfo": ([W.DWORD, C.c_void_p], W.BOOL),
            "GetForegroundWindow": ([], W.HWND),
            "GetWindowThreadProcessId": ([W.HWND, C.POINTER(W.DWORD)], W.DWORD),
            "GetKeyboardLayout": ([W.DWORD], W.HANDLE),
            "LoadKeyboardLayoutW": ([W.LPCWSTR, W.UINT], W.HANDLE),
            "PostMessageW": ([W.HWND, W.UINT, W.WPARAM, W.LPARAM], W.BOOL),
            "SetWindowsHookExW": ([C.c_int, self.callback_type, W.HINSTANCE, W.DWORD], W.HANDLE),
            "CallNextHookEx": ([W.HANDLE, C.c_int, W.WPARAM, W.LPARAM], C.c_ssize_t),
            "UnhookWindowsHookEx": ([W.HANDLE], W.BOOL),
            "RegisterHotKey": ([W.HWND, C.c_int, W.UINT, W.UINT], W.BOOL),
            "UnregisterHotKey": ([W.HWND, C.c_int], W.BOOL),
            "GetMessageW": ([C.POINTER(W.MSG), W.HWND, W.UINT, W.UINT], C.c_int),
            "GetAsyncKeyState": ([C.c_int], C.c_short),
        }
        for name, (args, result) in signatures.items():
            fn = getattr(self.u, name)
            fn.argtypes, fn.restype = args, result
        self.k.GetModuleHandleW.argtypes = [W.LPCWSTR]
        self.k.GetModuleHandleW.restype = W.HMODULE
        self.k.OpenProcess.argtypes = [W.DWORD, W.BOOL, W.DWORD]
        self.k.OpenProcess.restype = W.HANDLE
        self.k.QueryFullProcessImageNameW.argtypes = [W.HANDLE, W.DWORD, W.LPWSTR, C.POINTER(W.DWORD)]
        self.k.QueryFullProcessImageNameW.restype = W.BOOL
        self.k.CloseHandle.argtypes = [W.HANDLE]
        self.en = self.u.LoadKeyboardLayoutW("00000409", 0)
        self.th = self.u.LoadKeyboardLayoutW("0000041E", 0)
        if not self.en or not self.th:
            raise RuntimeError("Cannot load English US and Thai Kedmanee layouts")

    def switch(self, window):
        started = time.monotonic()
        pid = W.DWORD()
        thread = self.u.GetWindowThreadProcessId(window, C.byref(pid))
        if not window or not thread:
            diagnostics.warning("switch_abort reason=no_window hwnd=%s", window)
            return False
        class GuiInfo(C.Structure):
            _fields_ = [("cbSize", W.DWORD), ("flags", W.DWORD),
                        ("hwndActive", W.HWND), ("hwndFocus", W.HWND),
                        ("hwndCapture", W.HWND), ("hwndMenuOwner", W.HWND),
                        ("hwndMoveSize", W.HWND), ("hwndCaret", W.HWND),
                        ("rcCaret", W.RECT)]
        info = GuiInfo()
        info.cbSize = C.sizeof(info)
        recipient = window
        if self.u.GetGUIThreadInfo(thread, C.byref(info)) and info.hwndFocus:
            focused_thread = self.u.GetWindowThreadProcessId(info.hwndFocus, None)
            if focused_thread:
                recipient = info.hwndFocus
                thread = focused_thread
        diagnostics.info("switch_focus root=%s recipient=%s tid=%s", window, recipient, thread)
        current = self.u.GetKeyboardLayout(thread)
        target = self.en if (current & 0xffff) == 0x41e else self.th
        app = "unknown"
        handle = self.k.OpenProcess(0x1000, False, pid.value)
        if handle:
            try:
                buffer = C.create_unicode_buffer(32768)
                size = W.DWORD(len(buffer))
                if self.k.QueryFullProcessImageNameW(handle, 0, buffer, C.byref(size)):
                    app = Path(buffer.value).name
            finally:
                self.k.CloseHandle(handle)
        diagnostics.info("switch_begin app=%s hwnd=%s pid=%s tid=%s current=%s target=%s",
                         app, window, pid.value, thread, hex(current), hex(target))
        # Retries always request the SAME target, never toggle a second time.
        for attempt in range(3):
            if self.u.GetForegroundWindow() != window:
                diagnostics.warning("switch_abort reason=foreground_changed attempt=%s", attempt + 1)
                return False
            C.set_last_error(0)
            if not self.u.PostMessageW(recipient, 0x0050, 0, target):
                diagnostics.warning("request_rejected attempt=%s winerror=%s", attempt + 1, C.get_last_error())
                break
            deadline = time.monotonic() + 0.20
            while time.monotonic() < deadline:
                if self.u.GetKeyboardLayout(thread) == target:
                    diagnostics.info("switch_ok attempt=%s elapsed_ms=%s", attempt + 1,
                                     round((time.monotonic() - started) * 1000))
                    return True
                time.sleep(0.01)
            diagnostics.warning("request_timeout attempt=%s observed=%s target=%s",
                                attempt + 1, hex(self.u.GetKeyboardLayout(thread)), hex(target))
        log_failure(f"Layout switch failed: pid={pid.value}, target={target:#x}, observed={self.u.GetKeyboardLayout(thread):#x}")
        self.u.MessageBeep(0x10)
        return False


def run(convert):
    if sys.platform != "win32":
        return 2
    listener = start_diagnostics()
    diagnostics.info("service_start pid=%s executable=%s", os.getpid(), sys.executable)
    api = Windows()
    # MOD_NOREPEAT prevents conversion from repeating when held down.
    hotkeys = [(1, 0x4002, 0x79), (2, 0x4006, 0x79),
               (3, 0x4003, 0x79), (4, 0x4003, 0x7B)]
    registered = []
    hook = None
    tasks = queue.Queue(maxsize=8)
    switch_pending = threading.Event()
    def worker():
        while True:
            mode, window = tasks.get()
            try:
                if mode == "switch":
                    api.switch(window)
                else:
                    deadline = time.monotonic() + 1.5
                    while any(api.u.GetAsyncKeyState(k) & 0x8000 for k in (0x10, 0x11, 0x12, 0x79)):
                        if time.monotonic() >= deadline:
                            break
                        time.sleep(0.01)
                    else:
                        if api.u.GetForegroundWindow() == window:
                            convert(mode)
            except Exception as exc:
                log_failure(f"Operation failed: {type(exc).__name__}")
                api.u.MessageBeep(0x10)
            finally:
                if mode == "switch":
                    switch_pending.clear()
                tasks.task_done()

    def enqueue(mode):
        if mode == "switch":
            if switch_pending.is_set():
                diagnostics.info("switch_coalesced reason=request_pending")
                return
            switch_pending.set()
        try:
            tasks.put_nowait((mode, api.u.GetForegroundWindow()))
        except queue.Full:
            if mode == "switch":
                switch_pending.clear()
            diagnostics.warning("queue_full mode=%s", mode)
            api.u.MessageBeep(0x10)

    class KeyboardData(C.Structure):
        _fields_ = [("vkCode", W.DWORD), ("scanCode", W.DWORD),
                    ("flags", W.DWORD), ("time", W.DWORD), ("extra", C.c_size_t)]

    chord = LeftChord()
    @api.callback_type
    def callback(code, message, pointer):
        if code >= 0:
            data = C.cast(pointer, C.POINTER(KeyboardData)).contents
            if not data.flags & 0x10:  # Ignore injected copy/paste events.
                was_armed = chord.armed
                swallow, trigger = chord.feed(data.vkCode, message in (0x100, 0x104))
                if data.vkCode in (0xA0, 0xA4):
                    diagnostics.info("modifier key=%s down=%s armed=%s trigger=%s swallowed=%s",
                                     "LShift" if data.vkCode == 0xA0 else "LAlt",
                                     message in (0x100, 0x104), chord.armed, trigger, swallow)
                elif was_armed and not chord.armed:
                    diagnostics.info("chord_cancelled reason=other_key")
                if trigger:
                    enqueue("switch")
                if swallow:
                    return 1
        return api.u.CallNextHookEx(None, code, message, pointer)

    try:
        for identifier, modifiers, key in hotkeys:
            if not api.u.RegisterHotKey(None, identifier, modifiers, key):
                raise RuntimeError("Smart Layout is already running or a hotkey is in use")
            registered.append(identifier)
        hook = api.u.SetWindowsHookExW(13, callback, api.k.GetModuleHandleW(None), 0)
        if not hook:
            raise C.WinError(C.get_last_error())
        diagnostics.info("hook_ready")
        threading.Thread(target=worker, daemon=True).start()
        message = W.MSG()
        while True:
            status = api.u.GetMessageW(C.byref(message), None, 0, 0)
            if status == -1:
                raise C.WinError(C.get_last_error())
            if status == 0:
                break
            if message.message == 0x0312:
                if message.wParam == 4:
                    break
                enqueue({1: "smart", 2: "en-th", 3: "th-en"}[message.wParam])
        return 0
    except Exception as exc:
        log_failure(str(exc))
        api.u.MessageBoxW(None, str(exc), "Smart Thai Layout", 0x10)
        return 1
    finally:
        if hook:
            api.u.UnhookWindowsHookEx(hook)
        for identifier in registered:
            api.u.UnregisterHotKey(None, identifier)
        diagnostics.info("service_stop")
        listener.stop()
