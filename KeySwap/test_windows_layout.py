"""Real layout requests to a hidden native window; foreground identity simulated."""
import ctypes as C
from ctypes import wintypes as W
import sys
import threading
import unittest
from windows_runtime import Windows


@unittest.skipUnless(sys.platform == "win32", "Windows only")
class NativeLayoutTests(unittest.TestCase):
    def test_actual_layout_changes_both_directions(self):
        api = Windows()
        ready = threading.Event()
        window = []
        api.u.CreateWindowExW.argtypes = [W.DWORD, W.LPCWSTR, W.LPCWSTR, W.DWORD,
                                         C.c_int, C.c_int, C.c_int, C.c_int,
                                         W.HWND, W.HMENU, W.HINSTANCE, C.c_void_p]
        api.u.CreateWindowExW.restype = W.HWND
        api.u.DestroyWindow.argtypes = [W.HWND]
        api.u.DispatchMessageW.argtypes = [C.POINTER(W.MSG)]
        api.u.DispatchMessageW.restype = W.LPARAM
        def pump():
            hwnd = api.u.CreateWindowExW(0, "EDIT", "Layout test", 0,
                                         0, 0, 100, 40, None, None, None, None)
            window.append(hwnd)
            ready.set()
            msg = W.MSG()
            while api.u.GetMessageW(C.byref(msg), None, 0, 0) > 0:
                if msg.message == 0x8001:
                    break
                api.u.DispatchMessageW(C.byref(msg))
            api.u.DestroyWindow(hwnd)
        thread = threading.Thread(target=pump, daemon=True)
        thread.start()
        self.assertTrue(ready.wait(5))
        hwnd = window[0]
        self.assertTrue(hwnd)
        api.u.GetForegroundWindow = lambda: hwnd
        try:
            tid = api.u.GetWindowThreadProcessId(hwnd, None)
            for _ in range(6):
                before = api.u.GetKeyboardLayout(tid)
                expected = api.en if before & 0xffff == 0x41e else api.th
                self.assertTrue(api.switch(hwnd))
                self.assertEqual(api.u.GetKeyboardLayout(tid), expected)
        finally:
            api.u.PostMessageW(hwnd, 0x8001, 0, 0)
            thread.join(3)


if __name__ == "__main__":
    unittest.main()
