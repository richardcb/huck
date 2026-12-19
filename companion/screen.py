from __future__ import annotations

import ctypes
import struct
import sys
import zlib
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Protocol

MAX_CAPTURE_BYTES = 4 * 1024 * 1024
DEFAULT_MAX_WIDTH = 1920
MIN_MAX_WIDTH = 640
MAX_MAX_WIDTH = 3840
WOW_PROCESS_NAMES = ("wow.exe", "wowclassic.exe", "wowforever.exe")
PW_CLIENTONLY = 0x00000001
PW_RENDERFULLCONTENT = 0x00000002
PW_CLIENT_FULL = PW_CLIENTONLY | PW_RENDERFULLCONTENT
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
HALFTONE = 4
SM_XVIRTUALSCREEN = 76
SM_YVIRTUALSCREEN = 77
SM_CXVIRTUALSCREEN = 78
SM_CYVIRTUALSCREEN = 79
BI_RGB = 0
DIB_RGB_COLORS = 0
SRCCOPY = 0x00CC0020
DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
PNG_SIG = b"\x89PNG\r\n\x1a\n"
_JPEG_MARKERS = {0xC0, 0xC1, 0xC2}


class CaptureError(Exception):
    def __init__(self, code: str, reason: str | None = None) -> None:
        self.code = code
        self.reason = reason or code
        super().__init__(self.reason)


@dataclass(frozen=True)
class CaptureResult:
    image: bytes
    mime_type: str
    width: int
    height: int
    source_width: int
    source_height: int
    method: str
    captured_at: datetime
    age_seconds: float | None = None
    warnings: tuple[str, ...] = ()


class ScreenCapturer(Protocol):
    def capture(self, *, max_width: int) -> CaptureResult: ...


def clamp_max_width(value: int) -> int:
    if value < MIN_MAX_WIDTH:
        return MIN_MAX_WIDTH
    if value > MAX_MAX_WIDTH:
        return MAX_MAX_WIDTH
    return value


def encode_png_rgb(width: int, height: int, rgb_bytes: bytes) -> bytes:
    expected = width * height * 3
    if width <= 0 or height <= 0 or len(rgb_bytes) != expected:
        raise ValueError("rgb size")
    rows = bytearray()
    view = memoryview(rgb_bytes)
    stride = width * 3
    for y in range(height):
        start = y * stride
        rows.append(0)
        rows.extend(view[start : start + stride])
    return _png_from_scanlines(width, height, bytes(rows))


def encode_png_bgra(width: int, height: int, bgra_bytes: bytes) -> bytes:
    return encode_png_rgb(width, height, bgra_to_rgb(width, height, bgra_bytes))


def is_blank_rgb(width: int, height: int, rgb_bytes: bytes) -> bool:
    expected = width * height * 3
    if width <= 0 or height <= 0 or len(rgb_bytes) != expected:
        return False
    return not any(rgb_bytes)


def bgra_to_rgb(width: int, height: int, bgra_bytes: bytes) -> bytes:
    expected = width * height * 4
    if width <= 0 or height <= 0 or len(bgra_bytes) != expected:
        raise ValueError("bgra size")
    rgb = bytearray(width * height * 3)
    src = memoryview(bgra_bytes)
    dst = memoryview(rgb)
    dst[0::3] = src[2::4]
    dst[1::3] = src[1::4]
    dst[2::3] = src[0::4]
    return bytes(rgb)


def _png_chunk(tag: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(tag)
    crc = zlib.crc32(data, crc) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)


def _png_from_scanlines(width: int, height: int, scanlines: bytes) -> bytes:
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    compressed = zlib.compress(scanlines, 9)
    return PNG_SIG + _png_chunk(b"IHDR", ihdr) + _png_chunk(b"IDAT", compressed) + _png_chunk(b"IEND", b"")


def png_dimensions(data: bytes) -> tuple[int, int]:
    if len(data) < 24 or data[:8] != PNG_SIG:
        raise CaptureError("screenshot_unsupported_format")
    width, height = struct.unpack(">II", data[16:24])
    if width <= 0 or height <= 0:
        raise CaptureError("screenshot_unsupported_format")
    return width, height


def jpeg_dimensions(data: bytes) -> tuple[int, int]:
    if len(data) < 4 or data[:2] != b"\xff\xd8":
        raise CaptureError("screenshot_unsupported_format")
    i = 2
    while i + 9 < len(data):
        if data[i] != 0xFF:
            i += 1
            continue
        marker = data[i + 1]
        i += 2
        if marker in (0xD8, 0xD9) or marker == 0x01 or 0xD0 <= marker <= 0xD7:
            continue
        if i + 2 > len(data):
            break
        length = struct.unpack(">H", data[i : i + 2])[0]
        if marker in _JPEG_MARKERS and length >= 7:
            height, width = struct.unpack(">HH", data[i + 3 : i + 7])
            if width <= 0 or height <= 0:
                raise CaptureError("screenshot_unsupported_format")
            return width, height
        i += length
    raise CaptureError("screenshot_unsupported_format")


def read_latest_client_screenshot(
    wow_root: Path,
    *,
    max_age_seconds: int,
    now: Callable[[], datetime],
    max_bytes: int = MAX_CAPTURE_BYTES,
) -> CaptureResult:
    root = wow_root.resolve()
    forever_dir = wow_root / "_forever_"
    folder = forever_dir / "Screenshots"
    if forever_dir.is_symlink() or folder.is_symlink():
        raise CaptureError("screenshot_stale")
    try:
        resolved = folder.resolve()
        resolved.relative_to(root)
    except (OSError, ValueError) as err:
        raise CaptureError("screenshot_stale") from err
    if not resolved.is_dir():
        raise CaptureError("screenshot_stale")
    images: list[Path] = []
    tgas: list[Path] = []
    for path in resolved.iterdir():
        if path.is_symlink():
            continue
        if not path.is_file():
            continue
        try:
            path.resolve().relative_to(resolved)
        except (OSError, ValueError):
            continue
        suffix = path.suffix.lower()
        if suffix in {".png", ".jpg", ".jpeg"}:
            images.append(path)
        elif suffix == ".tga":
            tgas.append(path)
    if not images:
        if tgas:
            raise CaptureError("screenshot_unsupported_format")
        raise CaptureError("screenshot_stale")
    newest = max(images, key=lambda item: item.stat().st_mtime)
    if tgas:
        newest_tga = max(tgas, key=lambda item: item.stat().st_mtime)
        if newest_tga.stat().st_mtime > newest.stat().st_mtime:
            raise CaptureError("screenshot_unsupported_format")
    stamp = newest.stat().st_mtime
    captured_at = datetime.fromtimestamp(stamp, tz=timezone.utc)
    age = (now() - captured_at).total_seconds()
    if age > max_age_seconds:
        raise CaptureError("screenshot_stale")
    size = newest.stat().st_size
    if size > max_bytes:
        raise CaptureError("image_too_large")
    data = newest.read_bytes()
    if len(data) > max_bytes:
        raise CaptureError("image_too_large")
    suffix = newest.suffix.lower()
    if suffix == ".png":
        width, height = png_dimensions(data)
        mime = "image/png"
    else:
        width, height = jpeg_dimensions(data)
        mime = "image/jpeg"
    return CaptureResult(
        image=data,
        mime_type=mime,
        width=width,
        height=height,
        source_width=width,
        source_height=height,
        method="client_screenshot",
        captured_at=captured_at,
        age_seconds=age,
    )


def _win_handle(name: str):
    from ctypes import wintypes

    return getattr(wintypes, name, wintypes.HANDLE)


class _RECT(ctypes.Structure):
    _fields_ = [
        ("left", ctypes.c_long),
        ("top", ctypes.c_long),
        ("right", ctypes.c_long),
        ("bottom", ctypes.c_long),
    ]


class _BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ("biSize", ctypes.c_uint32),
        ("biWidth", ctypes.c_int32),
        ("biHeight", ctypes.c_int32),
        ("biPlanes", ctypes.c_uint16),
        ("biBitCount", ctypes.c_uint16),
        ("biCompression", ctypes.c_uint32),
        ("biSizeImage", ctypes.c_uint32),
        ("biXPelsPerMeter", ctypes.c_int32),
        ("biYPelsPerMeter", ctypes.c_int32),
        ("biClrUsed", ctypes.c_uint32),
        ("biClrImportant", ctypes.c_uint32),
    ]


class _BITMAPINFO(ctypes.Structure):
    _fields_ = [("bmiHeader", _BITMAPINFOHEADER), ("bmiColors", ctypes.c_uint32 * 3)]


class _POINT(ctypes.Structure):
    _fields_ = [("x", ctypes.c_long), ("y", ctypes.c_long)]


class Win32WindowCapturer:
    def __init__(self, api: Any | None = None) -> None:
        self._api = api

    def capture(self, *, max_width: int) -> CaptureResult:
        width_cap = clamp_max_width(max_width)
        api = self._api if self._api is not None else _real_win32()
        if api is None:
            raise CaptureError("wow_not_running")
        _try_dpi(api)
        window = _select_wow_window(api)
        client = _RECT()
        if not api.GetClientRect(window.hwnd, ctypes.byref(client)):
            raise CaptureError("capture_blank")
        source_width = int(client.right - client.left)
        source_height = int(client.bottom - client.top)
        if source_width <= 0 or source_height <= 0:
            raise CaptureError("capture_blank")
        dest_width, dest_height = _fit_width(source_width, source_height, width_cap)
        rgb, method = _grab_rgb(api, window.hwnd, source_width, source_height, dest_width, dest_height)
        png, dest_width, dest_height = _encode_with_retry(rgb, dest_width, dest_height)
        return CaptureResult(
            image=png,
            mime_type="image/png",
            width=dest_width,
            height=dest_height,
            source_width=source_width,
            source_height=source_height,
            method=method,
            captured_at=datetime.now(timezone.utc),
            age_seconds=0.0,
        )


@dataclass(frozen=True)
class _WowWindow:
    hwnd: int
    area: int


def _fit_width(source_width: int, source_height: int, max_width: int) -> tuple[int, int]:
    if source_width <= max_width:
        return source_width, source_height
    dest_width = max_width
    dest_height = max(1, int(round(source_height * (dest_width / source_width))))
    return dest_width, dest_height


def _try_dpi(api: Any) -> None:
    setter = getattr(api, "SetProcessDpiAwarenessContext", None)
    if setter is None:
        return
    try:
        setter(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)
    except Exception:
        return


def _select_wow_window(api: Any) -> _WowWindow:
    found: list[_WowWindow] = []
    minimised = False

    def callback(hwnd: int, _lparam: int) -> bool:
        nonlocal minimised
        if not api.IsWindowVisible(hwnd):
            return True
        pid = ctypes.c_uint32()
        api.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if not _is_wow_pid(api, int(pid.value)):
            return True
        if api.IsIconic(hwnd):
            minimised = True
            return True
        rect = _RECT()
        if not api.GetClientRect(hwnd, ctypes.byref(rect)):
            return True
        area = int(rect.right - rect.left) * int(rect.bottom - rect.top)
        found.append(_WowWindow(int(hwnd), area))
        return True

    enum_proc = getattr(api, "WNDENUMPROC", None)
    if enum_proc is None:
        api.EnumWindows(callback, 0)
    else:
        api.EnumWindows(enum_proc(callback), 0)
    if not found:
        if minimised:
            raise CaptureError("wow_minimised")
        raise CaptureError("wow_not_running")
    found.sort(key=lambda item: item.area, reverse=True)
    return found[0]


def _is_wow_pid(api: Any, pid: int) -> bool:
    handle = api.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not handle:
        return False
    try:
        size = ctypes.c_uint32(32768)
        buf = ctypes.create_unicode_buffer(size.value)
        if not api.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
            return False
        name = buf.value.replace("\\", "/").rsplit("/", 1)[-1].lower()
        return name in WOW_PROCESS_NAMES
    finally:
        api.CloseHandle(handle)


def _grab_rgb(
    api: Any,
    hwnd: int,
    source_width: int,
    source_height: int,
    dest_width: int,
    dest_height: int,
) -> tuple[bytes, str]:
    rgb = _print_window(api, hwnd, source_width, source_height, dest_width, dest_height)
    if rgb is not None and not is_blank_rgb(dest_width, dest_height, rgb):
        return rgb, "print_window"
    rgb = _bitblt_window(api, hwnd, source_width, source_height, dest_width, dest_height)
    if rgb is None or is_blank_rgb(dest_width, dest_height, rgb):
        raise CaptureError("capture_blank")
    return rgb, "bitblt"


def _print_window(
    api: Any,
    hwnd: int,
    source_width: int,
    source_height: int,
    dest_width: int,
    dest_height: int,
) -> bytes | None:
    return _gdi_capture(
        api,
        hwnd,
        source_width,
        source_height,
        dest_width,
        dest_height,
        use_print=True,
    )


def _bitblt_window(
    api: Any,
    hwnd: int,
    source_width: int,
    source_height: int,
    dest_width: int,
    dest_height: int,
) -> bytes | None:
    return _gdi_capture(
        api,
        hwnd,
        source_width,
        source_height,
        dest_width,
        dest_height,
        use_print=False,
    )


def _gdi_capture(
    api: Any,
    hwnd: int,
    source_width: int,
    source_height: int,
    dest_width: int,
    dest_height: int,
    *,
    use_print: bool,
) -> bytes | None:
    screen_dc = api.GetDC(None)
    mem_dc = None
    src_dc = None
    dest_bitmap = None
    src_bitmap = None
    old_dest = None
    old_src = None
    try:
        if not screen_dc:
            return None
        mem_dc = api.CreateCompatibleDC(screen_dc)
        if not mem_dc:
            return None
        dest_bitmap = api.CreateCompatibleBitmap(screen_dc, dest_width, dest_height)
        if not dest_bitmap:
            return None
        old_dest = api.SelectObject(mem_dc, dest_bitmap)
        src_width = source_width
        src_height = source_height
        draw_dc = mem_dc
        if dest_width != source_width or dest_height != source_height:
            src_dc = api.CreateCompatibleDC(screen_dc)
            src_bitmap = api.CreateCompatibleBitmap(screen_dc, source_width, source_height)
            if not src_dc or not src_bitmap:
                return None
            old_src = api.SelectObject(src_dc, src_bitmap)
            draw_dc = src_dc
        ok = False
        if use_print:
            ok = bool(api.PrintWindow(hwnd, draw_dc, PW_CLIENT_FULL))
        else:
            point = _POINT(0, 0)
            if not api.ClientToScreen(hwnd, ctypes.byref(point)):
                return None
            vx = api.GetSystemMetrics(SM_XVIRTUALSCREEN)
            vy = api.GetSystemMetrics(SM_YVIRTUALSCREEN)
            vw = api.GetSystemMetrics(SM_CXVIRTUALSCREEN)
            vh = api.GetSystemMetrics(SM_CYVIRTUALSCREEN)
            src_x = int(point.x)
            src_y = int(point.y)
            copy_w = src_width
            copy_h = src_height
            if src_x < vx:
                copy_w -= vx - src_x
                src_x = vx
            if src_y < vy:
                copy_h -= vy - src_y
                src_y = vy
            if src_x + copy_w > vx + vw:
                copy_w = vx + vw - src_x
            if src_y + copy_h > vy + vh:
                copy_h = vy + vh - src_y
            if copy_w <= 0 or copy_h <= 0:
                return None
            ok = bool(
                api.BitBlt(draw_dc, 0, 0, copy_w, copy_h, screen_dc, src_x, src_y, SRCCOPY)
            )
        if not ok:
            return None
        if draw_dc is src_dc:
            api.SetStretchBltMode(mem_dc, HALFTONE)
            if not api.StretchBlt(
                mem_dc,
                0,
                0,
                dest_width,
                dest_height,
                src_dc,
                0,
                0,
                source_width,
                source_height,
                SRCCOPY,
            ):
                return None
        return _read_dib(api, mem_dc, dest_bitmap, dest_width, dest_height)
    finally:
        if old_src is not None and src_dc:
            api.SelectObject(src_dc, old_src)
        if old_dest is not None and mem_dc:
            api.SelectObject(mem_dc, old_dest)
        if src_bitmap:
            api.DeleteObject(src_bitmap)
        if dest_bitmap:
            api.DeleteObject(dest_bitmap)
        if src_dc:
            api.DeleteDC(src_dc)
        if mem_dc:
            api.DeleteDC(mem_dc)
        if screen_dc:
            api.ReleaseDC(None, screen_dc)


def _read_dib(api: Any, mem_dc: Any, bitmap: Any, width: int, height: int) -> bytes | None:
    info = _BITMAPINFO()
    info.bmiHeader.biSize = ctypes.sizeof(_BITMAPINFOHEADER)
    info.bmiHeader.biWidth = width
    info.bmiHeader.biHeight = -height
    info.bmiHeader.biPlanes = 1
    info.bmiHeader.biBitCount = 32
    info.bmiHeader.biCompression = BI_RGB
    buf = ctypes.create_string_buffer(width * height * 4)
    got = api.GetDIBits(mem_dc, bitmap, 0, height, buf, ctypes.byref(info), DIB_RGB_COLORS)
    if not got:
        return None
    return bgra_to_rgb(width, height, buf.raw)


def _encode_with_retry(rgb: bytes, width: int, height: int) -> tuple[bytes, int, int]:
    current_w = width
    current_h = height
    current = rgb
    for _ in range(3):
        png = encode_png_rgb(current_w, current_h, current)
        if len(png) <= MAX_CAPTURE_BYTES:
            return png, current_w, current_h
        next_w = max(MIN_MAX_WIDTH, int(current_w * 0.75))
        if next_w >= current_w:
            break
        next_h = max(1, int(round(current_h * (next_w / current_w))))
        current = _downscale_rgb(current, current_w, current_h, next_w, next_h)
        current_w, current_h = next_w, next_h
    raise CaptureError("image_too_large")


def _downscale_rgb(rgb: bytes, src_w: int, src_h: int, dest_w: int, dest_h: int) -> bytes:
    src = memoryview(rgb)
    out = bytearray(dest_w * dest_h * 3)
    for y in range(dest_h):
        sy = min(src_h - 1, int(y * src_h / dest_h))
        for x in range(dest_w):
            sx = min(src_w - 1, int(x * src_w / dest_w))
            si = (sy * src_w + sx) * 3
            di = (y * dest_w + x) * 3
            out[di] = src[si]
            out[di + 1] = src[si + 1]
            out[di + 2] = src[si + 2]
    return bytes(out)


def _bind_win32(user32: Any, gdi32: Any, kernel32: Any) -> Any:
    from ctypes import wintypes

    HWND = _win_handle("HWND")
    HDC = _win_handle("HDC")
    HBITMAP = getattr(wintypes, "HBITMAP", wintypes.HANDLE)
    HGDIOBJ = getattr(wintypes, "HGDIOBJ", wintypes.HANDLE)
    BOOL = wintypes.BOOL
    UINT = wintypes.UINT
    DWORD = wintypes.DWORD
    functype = getattr(ctypes, "WINFUNCTYPE", ctypes.CFUNCTYPE)
    wnd_enum_proc = functype(BOOL, HWND, wintypes.LPARAM)
    user32.EnumWindows.argtypes = [wnd_enum_proc, wintypes.LPARAM]
    user32.EnumWindows.restype = BOOL
    user32.IsWindowVisible.argtypes = [HWND]
    user32.IsWindowVisible.restype = BOOL
    user32.IsIconic.argtypes = [HWND]
    user32.IsIconic.restype = BOOL
    user32.GetWindowThreadProcessId.argtypes = [HWND, ctypes.POINTER(DWORD)]
    user32.GetWindowThreadProcessId.restype = DWORD
    user32.GetClientRect.argtypes = [HWND, ctypes.POINTER(_RECT)]
    user32.GetClientRect.restype = BOOL
    user32.ClientToScreen.argtypes = [HWND, ctypes.POINTER(_POINT)]
    user32.ClientToScreen.restype = BOOL
    user32.GetDC.argtypes = [HWND]
    user32.GetDC.restype = HDC
    user32.ReleaseDC.argtypes = [HWND, HDC]
    user32.ReleaseDC.restype = ctypes.c_int
    user32.PrintWindow.argtypes = [HWND, HDC, UINT]
    user32.PrintWindow.restype = BOOL
    user32.GetSystemMetrics.argtypes = [ctypes.c_int]
    user32.GetSystemMetrics.restype = ctypes.c_int
    dpi_setter = getattr(user32, "SetProcessDpiAwarenessContext", None)
    if dpi_setter is not None:
        dpi_setter.argtypes = [ctypes.c_void_p]
        dpi_setter.restype = BOOL
    gdi32.CreateCompatibleDC.argtypes = [HDC]
    gdi32.CreateCompatibleDC.restype = HDC
    gdi32.CreateCompatibleBitmap.argtypes = [HDC, ctypes.c_int, ctypes.c_int]
    gdi32.CreateCompatibleBitmap.restype = HBITMAP
    gdi32.SelectObject.argtypes = [HDC, HGDIOBJ]
    gdi32.SelectObject.restype = HGDIOBJ
    gdi32.DeleteObject.argtypes = [HGDIOBJ]
    gdi32.DeleteObject.restype = BOOL
    gdi32.DeleteDC.argtypes = [HDC]
    gdi32.DeleteDC.restype = BOOL
    gdi32.BitBlt.argtypes = [HDC, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, HDC, ctypes.c_int, ctypes.c_int, DWORD]
    gdi32.BitBlt.restype = BOOL
    gdi32.StretchBlt.argtypes = [
        HDC,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        HDC,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        ctypes.c_int,
        DWORD,
    ]
    gdi32.StretchBlt.restype = BOOL
    gdi32.SetStretchBltMode.argtypes = [HDC, ctypes.c_int]
    gdi32.SetStretchBltMode.restype = ctypes.c_int
    gdi32.GetDIBits.argtypes = [HDC, HBITMAP, UINT, UINT, ctypes.c_void_p, ctypes.c_void_p, UINT]
    gdi32.GetDIBits.restype = ctypes.c_int
    kernel32.OpenProcess.argtypes = [DWORD, BOOL, DWORD]
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.CloseHandle.restype = BOOL
    kernel32.QueryFullProcessImageNameW.argtypes = [wintypes.HANDLE, DWORD, wintypes.LPWSTR, ctypes.POINTER(DWORD)]
    kernel32.QueryFullProcessImageNameW.restype = BOOL

    class Bound:
        WNDENUMPROC = wnd_enum_proc
        EnumWindows = user32.EnumWindows
        IsWindowVisible = user32.IsWindowVisible
        IsIconic = user32.IsIconic
        GetWindowThreadProcessId = user32.GetWindowThreadProcessId
        GetClientRect = user32.GetClientRect
        ClientToScreen = user32.ClientToScreen
        GetDC = user32.GetDC
        ReleaseDC = user32.ReleaseDC
        PrintWindow = user32.PrintWindow
        GetSystemMetrics = user32.GetSystemMetrics
        CreateCompatibleDC = gdi32.CreateCompatibleDC
        CreateCompatibleBitmap = gdi32.CreateCompatibleBitmap
        SelectObject = gdi32.SelectObject
        DeleteObject = gdi32.DeleteObject
        DeleteDC = gdi32.DeleteDC
        BitBlt = gdi32.BitBlt
        StretchBlt = gdi32.StretchBlt
        SetStretchBltMode = gdi32.SetStretchBltMode
        GetDIBits = gdi32.GetDIBits
        OpenProcess = kernel32.OpenProcess
        CloseHandle = kernel32.CloseHandle
        QueryFullProcessImageNameW = kernel32.QueryFullProcessImageNameW
        SetProcessDpiAwarenessContext = dpi_setter

    return Bound()


def _real_win32() -> Any | None:
    if sys.platform != "win32":
        return None
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    gdi32 = ctypes.WinDLL("gdi32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    return _bind_win32(user32, gdi32, kernel32)
