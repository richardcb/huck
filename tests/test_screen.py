from __future__ import annotations

import struct
import unittest
import zlib
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from companion.screen import (
    DEFAULT_MAX_WIDTH,
    MAX_CAPTURE_BYTES,
    PNG_SIG,
    CaptureError,
    Win32WindowCapturer,
    bgra_to_rgb,
    encode_png_bgra,
    encode_png_rgb,
    is_blank_rgb,
    jpeg_dimensions,
    png_dimensions,
    read_latest_client_screenshot,
)

WHEN = datetime(2026, 11, 29, 12, 0, tzinfo=timezone.utc)
FORBIDDEN = (
    "SetForegroundWindow",
    "ShowWindow",
    "SendInput",
    "PostMessage",
    "PostMessageW",
    "SendMessage",
    "SendMessageW",
)


def _solid_rgb(width: int, height: int, colour: tuple[int, int, int]) -> bytes:
    pixel = bytes(colour)
    return pixel * (width * height)


def _solid_bgra(width: int, height: int, colour: tuple[int, int, int], *, mark: tuple[int, int] | None = None) -> bytes:
    r, g, b = colour
    pixel = bytes((b, g, r, 255))
    buf = bytearray(pixel * (width * height))
    if mark is not None:
        x, y = mark
        i = (y * width + x) * 4
        buf[i : i + 4] = bytes((0, 0, 255, 255))
    return bytes(buf)


def _chunk_crc_ok(data: bytes) -> None:
    offset = 8
    while offset + 12 <= len(data):
        length = struct.unpack(">I", data[offset : offset + 4])[0]
        tag = data[offset + 4 : offset + 8]
        payload = data[offset + 8 : offset + 8 + length]
        crc_got = struct.unpack(">I", data[offset + 8 + length : offset + 12 + length])[0]
        crc = zlib.crc32(tag)
        crc = zlib.crc32(payload, crc) & 0xFFFFFFFF
        assert crc_got == crc, tag
        offset += 12 + length
        if tag == b"IEND":
            return
    raise AssertionError("missing IEND")


class FakeWindow:
    def __init__(
        self,
        hwnd: int,
        pid: int,
        exe: str,
        width: int,
        height: int,
        *,
        visible: bool = True,
        iconic: bool = False,
        pixels: bytes | None = None,
        screen: tuple[int, int] = (10, 20),
    ) -> None:
        self.hwnd = hwnd
        self.pid = pid
        self.exe = exe
        self.width = width
        self.height = height
        self.visible = visible
        self.iconic = iconic
        self.pixels = pixels if pixels is not None else _solid_bgra(width, height, (12, 24, 36), mark=(1, 1))
        self.screen = screen


class FakeWin32:
    def __init__(self, windows: list[FakeWindow]) -> None:
        self.windows = {item.hwnd: item for item in windows}
        self.calls: list[str] = []
        self._next = 100
        self._dcs: dict[int, int | None] = {}
        self._bitmaps: dict[int, bytearray] = {}
        self._bitmap_size: dict[int, tuple[int, int]] = {}
        self.print_ok = True
        self.print_blank = False
        self.bitblt_ok = True
        self.virtual = (0, 0, 4000, 3000)
        self._closed: list[int] = []

    def _note(self, name: str) -> None:
        self.calls.append(name)

    def EnumWindows(self, callback, _lparam) -> bool:
        self._note("EnumWindows")
        for hwnd in self.windows:
            if callback(hwnd, 0) is False:
                break
        return True

    def IsWindowVisible(self, hwnd: int) -> bool:
        self._note("IsWindowVisible")
        return self.windows[hwnd].visible

    def IsIconic(self, hwnd: int) -> bool:
        self._note("IsIconic")
        return self.windows[hwnd].iconic

    def GetWindowThreadProcessId(self, hwnd: int, pid_ref) -> int:
        self._note("GetWindowThreadProcessId")
        pid_ref._obj.value = self.windows[hwnd].pid
        return 1

    def OpenProcess(self, _access: int, _inherit: bool, pid: int) -> int:
        self._note("OpenProcess")
        for window in self.windows.values():
            if window.pid == pid:
                return pid + 70000
        return 0

    def QueryFullProcessImageNameW(self, handle: int, _flags: int, buf, size_ref) -> bool:
        self._note("QueryFullProcessImageNameW")
        pid = handle - 70000
        for window in self.windows.values():
            if window.pid == pid:
                buf.value = window.exe
                size_ref._obj.value = len(window.exe)
                return True
        return False

    def CloseHandle(self, handle: int) -> bool:
        self._note("CloseHandle")
        self._closed.append(handle)
        return True

    def GetClientRect(self, hwnd: int, rect_ref) -> bool:
        self._note("GetClientRect")
        window = self.windows[hwnd]
        rect = rect_ref._obj
        rect.left = 0
        rect.top = 0
        rect.right = window.width
        rect.bottom = window.height
        return True

    def ClientToScreen(self, hwnd: int, point_ref) -> bool:
        self._note("ClientToScreen")
        window = self.windows[hwnd]
        point = point_ref._obj
        point.x = window.screen[0]
        point.y = window.screen[1]
        return True

    def GetSystemMetrics(self, index: int) -> int:
        self._note("GetSystemMetrics")
        vx, vy, vw, vh = self.virtual
        return {76: vx, 77: vy, 78: vw, 79: vh}[index]

    def GetDC(self, _hwnd) -> int:
        self._note("GetDC")
        return self._alloc_dc()

    def ReleaseDC(self, _hwnd, hdc: int) -> int:
        self._note("ReleaseDC")
        self._dcs.pop(hdc, None)
        return 1

    def CreateCompatibleDC(self, _hdc: int) -> int:
        self._note("CreateCompatibleDC")
        return self._alloc_dc()

    def CreateCompatibleBitmap(self, _hdc: int, width: int, height: int) -> int:
        self._note("CreateCompatibleBitmap")
        handle = self._next
        self._next += 1
        self._bitmaps[handle] = bytearray(width * height * 4)
        self._bitmap_size[handle] = (width, height)
        return handle

    def SelectObject(self, hdc: int, obj: int) -> int:
        self._note("SelectObject")
        prev = self._dcs.get(hdc)
        self._dcs[hdc] = obj
        return prev or 0

    def DeleteObject(self, obj: int) -> bool:
        self._note("DeleteObject")
        self._bitmaps.pop(obj, None)
        self._bitmap_size.pop(obj, None)
        return True

    def DeleteDC(self, hdc: int) -> bool:
        self._note("DeleteDC")
        self._dcs.pop(hdc, None)
        return True

    def PrintWindow(self, hwnd: int, hdc: int, _flags: int) -> bool:
        self._note("PrintWindow")
        if not self.print_ok:
            return False
        bitmap = self._dcs.get(hdc)
        if bitmap is None:
            return False
        window = self.windows[hwnd]
        size = self._bitmap_size[bitmap]
        if self.print_blank:
            self._bitmaps[bitmap][:] = b"\x00" * (size[0] * size[1] * 4)
            return True
        pixels = window.pixels
        if size != (window.width, window.height):
            pixels = self._scale_bgra(window.pixels, window.width, window.height, size[0], size[1])
        self._bitmaps[bitmap][:] = pixels
        return True

    def BitBlt(self, dest_dc: int, _x: int, _y: int, w: int, h: int, _src, _sx: int, _sy: int, _rop: int) -> bool:
        self._note("BitBlt")
        if not self.bitblt_ok:
            return False
        bitmap = self._dcs.get(dest_dc)
        if bitmap is None:
            return False
        window = next(iter(self.windows.values()))
        pixels = window.pixels
        if self._bitmap_size[bitmap] != (window.width, window.height):
            pixels = self._scale_bgra(window.pixels, window.width, window.height, w, h)
        self._bitmaps[bitmap][:] = pixels
        return True

    def StretchBlt(
        self,
        dest_dc: int,
        _x: int,
        _y: int,
        dw: int,
        dh: int,
        src_dc: int,
        _sx: int,
        _sy: int,
        sw: int,
        sh: int,
        _rop: int,
    ) -> bool:
        self._note("StretchBlt")
        src_bitmap = self._dcs.get(src_dc)
        dest_bitmap = self._dcs.get(dest_dc)
        if src_bitmap is None or dest_bitmap is None:
            return False
        src = bytes(self._bitmaps[src_bitmap])
        self._bitmaps[dest_bitmap][:] = self._scale_bgra(src, sw, sh, dw, dh)
        return True

    def SetStretchBltMode(self, _hdc: int, _mode: int) -> int:
        self._note("SetStretchBltMode")
        return 1

    def GetDIBits(self, _hdc: int, bitmap: int, _start: int, _count: int, buf, _info, _usage: int) -> int:
        self._note("GetDIBits")
        data = self._bitmaps.get(bitmap)
        if data is None:
            return 0
        raw = bytes(data)
        buf[: len(raw)] = raw
        return 1

    def SetProcessDpiAwarenessContext(self, _ctx: int) -> bool:
        self._note("SetProcessDpiAwarenessContext")
        return True

    def _alloc_dc(self) -> int:
        handle = self._next
        self._next += 1
        self._dcs[handle] = None
        return handle

    def _scale_bgra(self, src: bytes, sw: int, sh: int, dw: int, dh: int) -> bytes:
        out = bytearray(dw * dh * 4)
        for y in range(dh):
            sy = min(sh - 1, int(y * sh / dh))
            for x in range(dw):
                sx = min(sw - 1, int(x * sw / dw))
                si = (sy * sw + sx) * 4
                di = (y * dw + x) * 4
                out[di : di + 4] = src[si : si + 4]
        return bytes(out)


class PngTests(unittest.TestCase):
    def test_encode_png_rgb_round_trip(self) -> None:
        buf = bytearray(_solid_rgb(3, 2, (10, 20, 30)))
        buf[0:3] = b"\xff\x00\x00"
        png = encode_png_rgb(3, 2, bytes(buf))
        self.assertTrue(png.startswith(PNG_SIG))
        _chunk_crc_ok(png)
        width, height = png_dimensions(png)
        self.assertEqual((width, height), (3, 2))
        offset = 8
        idat = b""
        while offset + 12 <= len(png):
            length = struct.unpack(">I", png[offset : offset + 4])[0]
            tag = png[offset + 4 : offset + 8]
            payload = png[offset + 8 : offset + 8 + length]
            if tag == b"IHDR":
                self.assertEqual(payload[8], 8)
                self.assertEqual(payload[9], 2)
            if tag == b"IDAT":
                idat += payload
            offset += 12 + length
            if tag == b"IEND":
                break
        scan = zlib.decompress(idat)
        self.assertEqual(scan[0], 0)
        self.assertEqual(bytes(scan[1:4]), b"\xff\x00\x00")

    def test_encode_png_bgra_swaps_channels(self) -> None:
        bgra = _solid_bgra(1, 1, (1, 2, 3))
        png = encode_png_bgra(1, 1, bgra)
        offset = 8
        idat = b""
        while offset + 12 <= len(png):
            length = struct.unpack(">I", png[offset : offset + 4])[0]
            tag = png[offset + 4 : offset + 8]
            payload = png[offset + 8 : offset + 8 + length]
            if tag == b"IDAT":
                idat += payload
            offset += 12 + length
            if tag == b"IEND":
                break
        scan = zlib.decompress(idat)
        self.assertEqual(bytes(scan[1:4]), b"\x01\x02\x03")

    def test_is_blank_rgb(self) -> None:
        black = _solid_rgb(4, 4, (0, 0, 0))
        self.assertTrue(is_blank_rgb(4, 4, black))
        marked = bytearray(black)
        marked[3 * 5 + 1] = 8
        self.assertFalse(is_blank_rgb(4, 4, bytes(marked)))


class CaptureTests(unittest.TestCase):
    def test_selects_largest_visible_wow_window(self) -> None:
        api = FakeWin32(
            [
                FakeWindow(1, 11, r"C:\Games\Wow.exe", 100, 80),
                FakeWindow(2, 12, r"C:\Games\Wow.exe", 400, 300),
                FakeWindow(3, 13, r"C:\Windows\explorer.exe", 800, 600),
            ]
        )
        result = Win32WindowCapturer(api).capture(max_width=DEFAULT_MAX_WIDTH)
        self.assertEqual(result.method, "print_window")
        self.assertEqual((result.source_width, result.source_height), (400, 300))
        self.assertEqual((result.width, result.height), (400, 300))
        self.assertTrue(result.image.startswith(PNG_SIG))
        self.assertTrue(api._closed)
        for name in FORBIDDEN:
            self.assertNotIn(name, api.calls)

    def test_wow_not_running(self) -> None:
        api = FakeWin32([FakeWindow(1, 11, r"C:\Windows\explorer.exe", 100, 80)])
        with self.assertRaises(CaptureError) as err:
            Win32WindowCapturer(api).capture(max_width=800)
        self.assertEqual(err.exception.code, "wow_not_running")

    def test_wow_minimised_does_not_restore(self) -> None:
        api = FakeWin32([FakeWindow(1, 11, r"D:\Wow.exe", 100, 80, iconic=True)])
        with self.assertRaises(CaptureError) as err:
            Win32WindowCapturer(api).capture(max_width=800)
        self.assertEqual(err.exception.code, "wow_minimised")
        for name in FORBIDDEN:
            self.assertNotIn(name, api.calls)

    def test_print_window_blank_falls_back_to_bitblt(self) -> None:
        window = FakeWindow(1, 11, r"C:\Wow.exe", 8, 8, pixels=_solid_bgra(8, 8, (9, 8, 7), mark=(2, 2)))
        api = FakeWin32([window])
        api.print_blank = True
        result = Win32WindowCapturer(api).capture(max_width=8)
        self.assertEqual(result.method, "bitblt")
        self.assertIn("BitBlt", api.calls)

    def test_double_blank_is_capture_blank(self) -> None:
        api = FakeWin32([FakeWindow(1, 11, r"C:\Wow.exe", 4, 4, pixels=_solid_bgra(4, 4, (0, 0, 0)))])
        api.print_ok = False
        with self.assertRaises(CaptureError) as err:
            Win32WindowCapturer(api).capture(max_width=4)
        self.assertEqual(err.exception.code, "capture_blank")

    def test_downscale_never_upsizes(self) -> None:
        wide = FakeWin32([FakeWindow(1, 11, r"C:\Wow.exe", 1000, 500)])
        result = Win32WindowCapturer(wide).capture(max_width=640)
        self.assertEqual(result.width, 640)
        self.assertEqual(result.height, 320)
        self.assertEqual(result.source_width, 1000)
        small = FakeWin32([FakeWindow(1, 11, r"C:\Wow.exe", 100, 50)])
        unscaled = Win32WindowCapturer(small).capture(max_width=640)
        self.assertEqual(unscaled.width, 100)
        self.assertEqual(unscaled.height, 50)

    def test_capture_writes_nothing(self) -> None:
        with TemporaryDirectory() as tmp:
            before = list(Path(tmp).rglob("*"))
            api = FakeWin32([FakeWindow(1, 11, r"C:\Wow.exe", 6, 6)])
            Win32WindowCapturer(api).capture(max_width=6)
            self.assertEqual(list(Path(tmp).rglob("*")), before)

    def test_image_too_large_after_retries(self) -> None:
        api = FakeWin32([FakeWindow(1, 11, r"C:\Wow.exe", 900, 300)])
        with patch("companion.screen.MAX_CAPTURE_BYTES", 40):
            with self.assertRaises(CaptureError) as err:
                Win32WindowCapturer(api).capture(max_width=900)
        self.assertEqual(err.exception.code, "image_too_large")

    def test_downscale_retry_recovers_when_png_shrinks_under_cap(self) -> None:
        import random

        from companion.screen import _downscale_rgb, _encode_with_retry

        raw = random.Random(42).randbytes(900 * 20 * 3)
        full = encode_png_rgb(900, 20, raw)
        smaller = encode_png_rgb(675, 15, _downscale_rgb(raw, 900, 20, 675, 15))
        self.assertLess(len(smaller), len(full))
        limit = (len(full) + len(smaller)) // 2
        with patch("companion.screen.MAX_CAPTURE_BYTES", limit):
            png, width, height = _encode_with_retry(raw, 900, 20)
        self.assertLessEqual(len(png), limit)
        self.assertEqual((width, height), (675, 15))
        self.assertEqual(png_dimensions(png), (675, 15))


class ClientScreenshotTests(unittest.TestCase):
    def test_reads_newest_png(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            shots = root / "_forever_" / "Screenshots"
            shots.mkdir(parents=True)
            older = encode_png_rgb(2, 2, _solid_rgb(2, 2, (1, 1, 1)))
            newer = encode_png_rgb(3, 1, _solid_rgb(3, 1, (2, 3, 4)))
            old_path = shots / "old.png"
            new_path = shots / "new.png"
            old_path.write_bytes(older)
            new_path.write_bytes(newer)
            import os

            os.utime(old_path, (WHEN.timestamp() - 10, WHEN.timestamp() - 10))
            os.utime(new_path, (WHEN.timestamp() - 1, WHEN.timestamp() - 1))
            result = read_latest_client_screenshot(root, max_age_seconds=30, now=lambda: WHEN)
            self.assertEqual(result.method, "client_screenshot")
            self.assertEqual(result.width, 3)
            self.assertEqual(result.mime_type, "image/png")

    def test_rejects_tga_only(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            shots = root / "_forever_" / "Screenshots"
            shots.mkdir(parents=True)
            (shots / "only.tga").write_bytes(b"tga")
            with self.assertRaises(CaptureError) as err:
                read_latest_client_screenshot(root, max_age_seconds=30, now=lambda: WHEN)
            self.assertEqual(err.exception.code, "screenshot_unsupported_format")

    def test_rejects_stale_png(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            shots = root / "_forever_" / "Screenshots"
            shots.mkdir(parents=True)
            png = encode_png_rgb(2, 2, _solid_rgb(2, 2, (4, 5, 6)))
            stale = shots / "old.png"
            stale.write_bytes(png)
            import os

            os.utime(stale, (WHEN.timestamp() - 80, WHEN.timestamp() - 80))
            with self.assertRaises(CaptureError) as err:
                read_latest_client_screenshot(root, max_age_seconds=30, now=lambda: WHEN)
            self.assertEqual(err.exception.code, "screenshot_stale")

    def test_rejects_symlink(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            shots = root / "_forever_" / "Screenshots"
            shots.mkdir(parents=True)
            png = encode_png_rgb(2, 2, _solid_rgb(2, 2, (4, 5, 6)))
            target = Path(tmp) / "outside.png"
            target.write_bytes(png)
            try:
                (shots / "alias.png").symlink_to(target)
            except OSError:
                self.skipTest("symlinks unavailable")
            with self.assertRaises(CaptureError) as err:
                read_latest_client_screenshot(root, max_age_seconds=30, now=lambda: WHEN)
            self.assertEqual(err.exception.code, "screenshot_stale")

    def test_jpeg_header_dimensions(self) -> None:
        jpeg = (
            b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00"
            b"\xff\xc0\x00\x0b\x08\x00\x04\x00\x06\x01\x01\x11\x00\xff\xd9"
        )
        self.assertEqual(jpeg_dimensions(jpeg), (6, 4))

    def test_rejects_symlink_screenshots_folder(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            real_dir = root / "_forever_" / "RealShots"
            real_dir.mkdir(parents=True)
            png = encode_png_rgb(2, 2, _solid_rgb(2, 2, (4, 5, 6)))
            shot = real_dir / "ok.png"
            shot.write_bytes(png)
            import os

            os.utime(shot, (WHEN.timestamp() - 1, WHEN.timestamp() - 1))
            try:
                (root / "_forever_" / "Screenshots").symlink_to(real_dir, target_is_directory=True)
            except OSError:
                self.skipTest("symlinks unavailable")
            with self.assertRaises(CaptureError) as err:
                read_latest_client_screenshot(root, max_age_seconds=30, now=lambda: WHEN)
            self.assertEqual(err.exception.code, "screenshot_stale")

    def test_rejects_oversized_file(self) -> None:
        with TemporaryDirectory() as tmp:
            root = Path(tmp) / "wow"
            shots = root / "_forever_" / "Screenshots"
            shots.mkdir(parents=True)
            huge = shots / "big.png"
            huge.write_bytes(b"\x89PNG\r\n\x1a\n" + b"x" * (MAX_CAPTURE_BYTES + 8))
            import os

            os.utime(huge, (WHEN.timestamp() - 1, WHEN.timestamp() - 1))
            with self.assertRaises(CaptureError) as err:
                read_latest_client_screenshot(root, max_age_seconds=30, now=lambda: WHEN)
            self.assertEqual(err.exception.code, "image_too_large")


class BgraHelperTests(unittest.TestCase):
    def test_bgra_to_rgb(self) -> None:
        self.assertEqual(
            bgra_to_rgb(2, 1, bytes((9, 8, 7, 255, 3, 2, 1, 128))),
            bytes((7, 8, 9, 1, 2, 3)),
        )

    def test_bind_win32_sets_dpi_awareness_prototype(self) -> None:
        import ctypes
        from ctypes import wintypes

        from companion.screen import _bind_win32

        class _FakeFunc:
            def __init__(self) -> None:
                self.argtypes = None
                self.restype = ctypes.c_int

        class _FakeDll:
            def __getattr__(self, name: str) -> _FakeFunc:
                fn = _FakeFunc()
                setattr(self, name, fn)
                return fn

        user32 = _FakeDll()
        gdi32 = _FakeDll()
        kernel32 = _FakeDll()
        bound = _bind_win32(user32, gdi32, kernel32)
        self.assertEqual(bound.SetProcessDpiAwarenessContext.argtypes, [ctypes.c_void_p])
        self.assertIs(bound.SetProcessDpiAwarenessContext.restype, wintypes.BOOL)


if __name__ == "__main__":
    unittest.main()
