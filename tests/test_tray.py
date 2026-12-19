from __future__ import annotations

import ctypes
import unittest
from ctypes import wintypes

from companion import tray


class _FakeFunc:
    def __init__(self) -> None:
        self.argtypes = None
        self.restype = ctypes.c_int


class _FakeDll:
    def __getattr__(self, name: str) -> _FakeFunc:
        func = _FakeFunc()
        setattr(self, name, func)
        return func


class TrayTypeTests(unittest.TestCase):
    def test_handle_types_exist_without_windows(self) -> None:
        pointer_size = ctypes.sizeof(ctypes.c_void_p)
        for name in ("HCURSOR", "HICON", "HBRUSH", "HINSTANCE", "HWND", "HMENU", "HMODULE"):
            with self.subTest(name=name):
                ctype = getattr(tray, name)
                self.assertEqual(ctypes.sizeof(ctype), pointer_size)

    def test_missing_handle_types_fall_back_to_handle(self) -> None:
        self.assertIs(tray._win_handle("NotARealHandleType"), wintypes.HANDLE)
        self.assertIs(tray._win_handle("HWND"), wintypes.HWND)

    def test_message_types_are_pointer_sized(self) -> None:
        pointer_size = ctypes.sizeof(ctypes.c_void_p)
        self.assertEqual(ctypes.sizeof(tray.WPARAM), pointer_size)
        self.assertEqual(ctypes.sizeof(tray.LPARAM), pointer_size)
        self.assertEqual(ctypes.sizeof(tray.LRESULT), pointer_size)
        self.assertEqual(ctypes.sizeof(tray.UINT_PTR), pointer_size)

    def test_structs_instantiate_without_windll(self) -> None:
        wnd = tray.WNDCLASSW()
        nid = tray.NOTIFYICONDATAW()
        pt = tray.POINT()
        self.assertGreater(ctypes.sizeof(wnd), 0)
        self.assertGreater(ctypes.sizeof(nid), 0)
        self.assertEqual(ctypes.sizeof(pt), ctypes.sizeof(wintypes.LONG) * 2)
        wnd_fields = [entry[0] for entry in tray.WNDCLASSW._fields_]
        self.assertEqual(
            wnd_fields,
            [
                "style",
                "lpfnWndProc",
                "cbClsExtra",
                "cbWndExtra",
                "hInstance",
                "hIcon",
                "hCursor",
                "hbrBackground",
                "lpszMenuName",
                "lpszClassName",
            ],
        )
        wnd_types = {entry[0]: entry[1] for entry in tray.WNDCLASSW._fields_}
        self.assertIs(wnd_types["hCursor"], tray.HCURSOR)
        self.assertIs(wnd_types["hIcon"], tray.HICON)
        self.assertIs(wnd_types["hbrBackground"], tray.HBRUSH)
        nid_fields = [entry[0] for entry in tray.NOTIFYICONDATAW._fields_]
        self.assertIn("hIcon", nid_fields)
        self.assertIn("hBalloonIcon", nid_fields)

    def test_bind_winapi_sets_prototypes(self) -> None:
        user32 = _FakeDll()
        shell32 = _FakeDll()
        kernel32 = _FakeDll()
        tray._bind_winapi(user32, shell32, kernel32)
        self.assertEqual(
            user32.DefWindowProcW.argtypes,
            [tray.HWND, wintypes.UINT, tray.WPARAM, tray.LPARAM],
        )
        self.assertIs(user32.DefWindowProcW.restype, tray.LRESULT)
        self.assertEqual(
            user32.CreateWindowExW.restype,
            tray.HWND,
        )
        self.assertEqual(
            user32.LoadImageW.argtypes,
            [
                tray.HINSTANCE,
                ctypes.c_void_p,
                wintypes.UINT,
                ctypes.c_int,
                ctypes.c_int,
                wintypes.UINT,
            ],
        )
        self.assertIs(kernel32.GetModuleHandleW.restype, tray.HMODULE)
        self.assertEqual(
            shell32.Shell_NotifyIconW.argtypes,
            [wintypes.DWORD, ctypes.POINTER(tray.NOTIFYICONDATAW)],
        )
        self.assertIs(shell32.Shell_NotifyIconW.restype, wintypes.BOOL)
        self.assertIs(user32.CreatePopupMenu.restype, tray.HMENU)
        self.assertIs(user32.SetTimer.restype, tray.UINT_PTR)
        self.assertIsNone(user32.PostQuitMessage.restype)


if __name__ == "__main__":
    unittest.main()
