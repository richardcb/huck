from __future__ import annotations

import ctypes
import os
import sys
from ctypes import wintypes
from pathlib import Path

from companion.service import Stopper, WatcherStatus

WM_DESTROY = 0x0002
WM_COMMAND = 0x0111
WM_TIMER = 0x0113
WM_USER = 0x0400
WM_LBUTTONUP = 0x0202
WM_LBUTTONDBLCLK = 0x0203
WM_RBUTTONUP = 0x0205
NIM_ADD = 0
NIM_MODIFY = 1
NIM_DELETE = 2
NIF_MESSAGE = 1
NIF_ICON = 2
NIF_TIP = 4
IDI_APPLICATION = 32512
IMAGE_ICON = 1
LR_DEFAULTSIZE = 0x0040
LR_SHARED = 0x8000
MF_STRING = 0x0000
MF_GRAYED = 0x0001
MF_SEPARATOR = 0x0800
TPM_RIGHTBUTTON = 0x0002
TPM_RETURNCMD = 0x0100
CW_USEDEFAULT = -0x80000000
WS_OVERLAPPED = 0x00000000
HWND_MESSAGE = -3
ERROR_CLASS_ALREADY_EXISTS = 1410
ID_OPEN_LOG = 1
ID_QUIT = 2
TRAY_CALLBACK = WM_USER + 20
TRAY_TIMER_ID = 1
TRAY_TIMER_MS = 4000


def _win_handle(name: str):
    return getattr(wintypes, name, wintypes.HANDLE)


# ctypes.wintypes omits some HANDLE aliases (HCURSOR on every CPython,
# HICON/HBRUSH on older versions). Fall back to HANDLE when absent.
HWND = _win_handle("HWND")
HINSTANCE = _win_handle("HINSTANCE")
HMODULE = _win_handle("HMODULE")
HICON = _win_handle("HICON")
HCURSOR = _win_handle("HCURSOR")
HBRUSH = _win_handle("HBRUSH")
HMENU = _win_handle("HMENU")

WPARAM = ctypes.c_size_t
LPARAM = ctypes.c_ssize_t
LRESULT = ctypes.c_ssize_t
UINT_PTR = ctypes.c_size_t
ATOM = getattr(wintypes, "ATOM", wintypes.WORD)

# WINFUNCTYPE is Windows-only; CFUNCTYPE is enough to size the field on Linux.
_FUNCTYPE = getattr(ctypes, "WINFUNCTYPE", ctypes.CFUNCTYPE)
WNDPROC = _FUNCTYPE(LRESULT, HWND, wintypes.UINT, WPARAM, LPARAM)


class WNDCLASSW(ctypes.Structure):
    _fields_ = [
        ("style", wintypes.UINT),
        ("lpfnWndProc", WNDPROC),
        ("cbClsExtra", ctypes.c_int),
        ("cbWndExtra", ctypes.c_int),
        ("hInstance", HINSTANCE),
        ("hIcon", HICON),
        ("hCursor", HCURSOR),
        ("hbrBackground", HBRUSH),
        ("lpszMenuName", wintypes.LPCWSTR),
        ("lpszClassName", wintypes.LPCWSTR),
    ]


class NOTIFYICONDATAW(ctypes.Structure):
    _fields_ = [
        ("cbSize", wintypes.DWORD),
        ("hWnd", HWND),
        ("uID", wintypes.UINT),
        ("uFlags", wintypes.UINT),
        ("uCallbackMessage", wintypes.UINT),
        ("hIcon", HICON),
        ("szTip", wintypes.WCHAR * 128),
        ("dwState", wintypes.DWORD),
        ("dwStateMask", wintypes.DWORD),
        ("szInfo", wintypes.WCHAR * 256),
        ("uVersion", wintypes.UINT),
        ("szInfoTitle", wintypes.WCHAR * 64),
        ("dwInfoFlags", wintypes.DWORD),
        ("guidItem", ctypes.c_byte * 16),
        ("hBalloonIcon", HICON),
    ]


class POINT(ctypes.Structure):
    _fields_ = [("x", wintypes.LONG), ("y", wintypes.LONG)]


def _bind_winapi(user32, shell32, kernel32) -> None:
    user32.DefWindowProcW.argtypes = [HWND, wintypes.UINT, WPARAM, LPARAM]
    user32.DefWindowProcW.restype = LRESULT
    user32.GetMessageW.argtypes = [
        ctypes.POINTER(wintypes.MSG),
        HWND,
        wintypes.UINT,
        wintypes.UINT,
    ]
    user32.GetMessageW.restype = wintypes.BOOL
    user32.TranslateMessage.argtypes = [ctypes.POINTER(wintypes.MSG)]
    user32.TranslateMessage.restype = wintypes.BOOL
    user32.DispatchMessageW.argtypes = [ctypes.POINTER(wintypes.MSG)]
    user32.DispatchMessageW.restype = LRESULT
    user32.CreatePopupMenu.argtypes = []
    user32.CreatePopupMenu.restype = HMENU
    user32.AppendMenuW.argtypes = [HMENU, wintypes.UINT, UINT_PTR, wintypes.LPCWSTR]
    user32.AppendMenuW.restype = wintypes.BOOL
    user32.GetCursorPos.argtypes = [ctypes.POINTER(POINT)]
    user32.GetCursorPos.restype = wintypes.BOOL
    user32.SetForegroundWindow.argtypes = [HWND]
    user32.SetForegroundWindow.restype = wintypes.BOOL
    user32.TrackPopupMenu.argtypes = [
        HMENU,
        wintypes.UINT,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        HWND,
        ctypes.c_void_p,
    ]
    user32.TrackPopupMenu.restype = ctypes.c_int
    user32.DestroyMenu.argtypes = [HMENU]
    user32.DestroyMenu.restype = wintypes.BOOL
    user32.PostMessageW.argtypes = [HWND, wintypes.UINT, WPARAM, LPARAM]
    user32.PostMessageW.restype = wintypes.BOOL
    user32.KillTimer.argtypes = [HWND, UINT_PTR]
    user32.KillTimer.restype = wintypes.BOOL
    user32.PostQuitMessage.argtypes = [ctypes.c_int]
    user32.PostQuitMessage.restype = None
    user32.RegisterClassW.argtypes = [ctypes.POINTER(WNDCLASSW)]
    user32.RegisterClassW.restype = ATOM
    user32.CreateWindowExW.argtypes = [
        wintypes.DWORD,
        wintypes.LPCWSTR,
        wintypes.LPCWSTR,
        wintypes.DWORD,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        HWND,
        HMENU,
        HINSTANCE,
        ctypes.c_void_p,
    ]
    user32.CreateWindowExW.restype = HWND
    # MAKEINTRESOURCE IDs are integer pointers, not strings.
    user32.LoadImageW.argtypes = [
        HINSTANCE,
        ctypes.c_void_p,
        wintypes.UINT,
        ctypes.c_int,
        ctypes.c_int,
        wintypes.UINT,
    ]
    user32.LoadImageW.restype = HICON
    user32.LoadIconW.argtypes = [HINSTANCE, ctypes.c_void_p]
    user32.LoadIconW.restype = HICON
    user32.SetTimer.argtypes = [HWND, UINT_PTR, wintypes.UINT, ctypes.c_void_p]
    user32.SetTimer.restype = UINT_PTR
    kernel32.GetModuleHandleW.argtypes = [wintypes.LPCWSTR]
    kernel32.GetModuleHandleW.restype = HMODULE
    shell32.Shell_NotifyIconW.argtypes = [wintypes.DWORD, ctypes.POINTER(NOTIFYICONDATAW)]
    shell32.Shell_NotifyIconW.restype = wintypes.BOOL


def tray_supported() -> bool:
    return sys.platform == "win32"


def run_tray(status: WatcherStatus, stopper: Stopper, log_path: Path) -> None:
    if sys.platform != "win32":
        raise RuntimeError("tray icon is Windows only")

    user32 = ctypes.WinDLL("user32", use_last_error=True)
    shell32 = ctypes.WinDLL("shell32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _bind_winapi(user32, shell32, kernel32)

    nid = NOTIFYICONDATAW()

    def fill_tip() -> None:
        tip = status.tooltip()
        nid.szTip = tip

    def notify(action: int) -> None:
        fill_tip()
        shell32.Shell_NotifyIconW(action, ctypes.byref(nid))

    def open_log() -> None:
        log_path.parent.mkdir(parents=True, exist_ok=True)
        if not log_path.exists():
            log_path.write_text("", encoding="utf-8")
        startfile = getattr(os, "startfile", None)
        if startfile is None:
            return
        try:
            startfile(str(log_path))
        except OSError as err:
            print(f"could not open log: {err}", flush=True)

    def popup_menu(hwnd: int) -> None:
        text, wrote, published = status.snapshot()
        menu = user32.CreatePopupMenu()
        user32.AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, "Huck")
        user32.AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, text[:80] or "starting")
        user32.AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, f"Last wrote: {wrote}"[:80])
        user32.AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, f"Last published: {published}"[:80])
        user32.AppendMenuW(menu, MF_SEPARATOR, 0, None)
        user32.AppendMenuW(menu, MF_STRING, ID_OPEN_LOG, "Open log")
        user32.AppendMenuW(menu, MF_STRING, ID_QUIT, "Quit")
        pt = POINT()
        user32.GetCursorPos(ctypes.byref(pt))
        user32.SetForegroundWindow(hwnd)
        chosen = user32.TrackPopupMenu(
            menu,
            TPM_RIGHTBUTTON | TPM_RETURNCMD,
            pt.x,
            pt.y,
            0,
            hwnd,
            None,
        )
        user32.DestroyMenu(menu)
        if chosen == ID_OPEN_LOG:
            open_log()
        elif chosen == ID_QUIT:
            stopper.stop()
            user32.PostMessageW(hwnd, WM_DESTROY, 0, 0)

    def handle_tray(hwnd: int, lparam: int) -> None:
        code = lparam & 0xFFFF
        if code in (WM_RBUTTONUP, WM_LBUTTONUP):
            popup_menu(hwnd)
        elif code == WM_LBUTTONDBLCLK:
            open_log()

    @WNDPROC
    def wnd_proc(hwnd, message, wparam, lparam):
        if message == TRAY_CALLBACK:
            handle_tray(hwnd, int(lparam))
            return 0
        if message == WM_TIMER:
            notify(NIM_MODIFY)
            if stopper.should_stop():
                user32.PostMessageW(hwnd, WM_DESTROY, 0, 0)
            return 0
        if message == WM_DESTROY:
            notify(NIM_DELETE)
            user32.KillTimer(hwnd, TRAY_TIMER_ID)
            user32.PostQuitMessage(0)
            return 0
        if message == WM_COMMAND:
            return 0
        return user32.DefWindowProcW(hwnd, message, wparam, lparam)

    class_name = "HuckTray"
    hinst = kernel32.GetModuleHandleW(None)
    wndclass = WNDCLASSW()
    wndclass.lpfnWndProc = wnd_proc
    wndclass.hInstance = hinst
    wndclass.lpszClassName = class_name
    atom = user32.RegisterClassW(ctypes.byref(wndclass))
    if not atom:
        err = ctypes.get_last_error()
        if err not in (0, ERROR_CLASS_ALREADY_EXISTS):
            raise ctypes.WinError(err)

    hwnd = user32.CreateWindowExW(
        0,
        class_name,
        "Huck",
        WS_OVERLAPPED,
        CW_USEDEFAULT,
        CW_USEDEFAULT,
        CW_USEDEFAULT,
        CW_USEDEFAULT,
        HWND_MESSAGE,
        None,
        hinst,
        None,
    )
    if not hwnd:
        raise ctypes.WinError(ctypes.get_last_error())

    icon = user32.LoadImageW(
        None,
        IDI_APPLICATION,
        IMAGE_ICON,
        0,
        0,
        LR_DEFAULTSIZE | LR_SHARED,
    )
    if not icon:
        icon = user32.LoadIconW(None, IDI_APPLICATION)

    nid.cbSize = ctypes.sizeof(NOTIFYICONDATAW)
    nid.hWnd = hwnd
    nid.uID = 1
    nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP
    nid.uCallbackMessage = TRAY_CALLBACK
    nid.hIcon = icon
    fill_tip()
    if not shell32.Shell_NotifyIconW(NIM_ADD, ctypes.byref(nid)):
        raise ctypes.WinError(ctypes.get_last_error())
    user32.SetTimer(hwnd, TRAY_TIMER_ID, TRAY_TIMER_MS, None)

    msg = wintypes.MSG()
    while user32.GetMessageW(ctypes.byref(msg), None, 0, 0) > 0:
        user32.TranslateMessage(ctypes.byref(msg))
        user32.DispatchMessageW(ctypes.byref(msg))

    stopper.stop()
