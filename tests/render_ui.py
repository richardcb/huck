"""Offline visual UI renderer for Huck.

Executes the real Lua add-on through tests/dump_ui_scene.lua (using tests/wow_api.lua)
and composites every visible Texture, Line, and FontString into PNGs with Pillow.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import subprocess
import tempfile
from pathlib import Path
from typing import Any

from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_OUT = ROOT / ".audit" / "ui-renders"

_COLOR_TAG_RE = re.compile(r"\|c([0-9a-fA-F]{8})|\|r")
_TEXTURE_TAG_RE = re.compile(r"\|T([^:|]+)(?::[^|]*)?\|t")

_FONT_CANDIDATES = {
    "narrow": [
        "/System/Library/Fonts/Supplemental/Arial Narrow.ttf",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ],
    "narrow_bold": [
        "/System/Library/Fonts/Supplemental/Arial Narrow Bold.ttf",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    ],
    "serif": [
        "/System/Library/Fonts/Supplemental/Georgia.ttf",
        "/System/Library/Fonts/Supplemental/Times New Roman.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ],
    "serif_bold": [
        "/System/Library/Fonts/Supplemental/Georgia Bold.ttf",
        "/System/Library/Fonts/Supplemental/Times New Roman Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf",
    ],
}


def _find_font_path(family: str) -> str | None:
    for candidate in _FONT_CANDIDATES.get(family, ()):
        if os.path.isfile(candidate):
            return candidate
    return None


class AssetResolver:
    """Case-insensitive resolver for Interface\\AddOns\\Huck\\... textures."""

    def __init__(self, repo_root: Path) -> None:
        self.repo_root = repo_root
        self._index: dict[str, Path] = {}
        self._cache: dict[str, Image.Image | None] = {}
        self.missing_addon_textures: set[str] = set()
        huck_dir = repo_root / "Huck"
        if huck_dir.is_dir():
            for path in huck_dir.rglob("*"):
                if path.is_file():
                    rel = path.relative_to(huck_dir).as_posix().lower()
                    self._index[rel] = path
                    stem_rel = path.relative_to(huck_dir).with_suffix("").as_posix().lower()
                    self._index.setdefault(stem_rel, path)

    def resolve(self, wow_path: str) -> Path | None:
        norm = wow_path.replace("\\", "/").strip("/")
        lower = norm.lower()
        prefix = "interface/addons/huck/"
        if lower.startswith(prefix):
            rel = lower[len(prefix) :]
            if rel in self._index:
                return self._index[rel]
            for ext in (".tga", ".png", ".blp"):
                if rel + ext in self._index:
                    return self._index[rel + ext]
            self.missing_addon_textures.add(wow_path)
            return None
        return None

    def load(self, wow_path: str) -> Image.Image | None:
        if wow_path in self._cache:
            return self._cache[wow_path]
        resolved = self.resolve(wow_path)
        if resolved is None:
            self._cache[wow_path] = None
            return None
        try:
            img = Image.open(resolved).convert("RGBA")
        except Exception:
            self.missing_addon_textures.add(wow_path)
            img = None
        self._cache[wow_path] = img
        return img


class FontCache:
    def __init__(self) -> None:
        self._paths = {k: _find_font_path(k) for k in _FONT_CANDIDATES}
        self._fonts: dict[tuple[str, int], ImageFont.FreeTypeFont | ImageFont.ImageFont] = {}

    def get(self, font_path: str | None, size: float, flags: str | None = None) -> Any:
        is_serif = isinstance(font_path, str) and "friz" in font_path.lower()
        is_bold = isinstance(flags, str) and "THICK" in flags.upper()
        family = ("serif_bold" if is_bold else "serif") if is_serif else ("narrow_bold" if is_bold else "narrow")
        px = max(7, int(round(size)))
        key = (family, px)
        if key not in self._fonts:
            path = self._paths.get(family)
            if path:
                self._fonts[key] = ImageFont.truetype(path, px)
            else:
                self._fonts[key] = ImageFont.load_default()
        return self._fonts[key]


def _clamp01(v: float) -> float:
    if v < 0.0:
        return 0.0
    if v > 1.0:
        return 1.0
    return v


def _rgba_tuple(color: list[float] | None, alpha_mul: float = 1.0) -> tuple[int, int, int, int]:
    if not color:
        return (255, 255, 255, int(round(_clamp01(alpha_mul) * 255)))
    r = int(round(_clamp01(color[0]) * 255))
    g = int(round(_clamp01(color[1]) * 255))
    b = int(round(_clamp01(color[2]) * 255))
    a = int(round(_clamp01((color[3] if len(color) > 3 else 1.0) * alpha_mul) * 255))
    return (r, g, b, a)


def _normalize_texcoord(tc: list[float] | None) -> tuple[float, float, float, float]:
    if not tc:
        return (0.0, 1.0, 0.0, 1.0)
    if len(tc) == 4:
        return (float(tc[0]), float(tc[1]), float(tc[2]), float(tc[3]))
    if len(tc) == 8:
        # ULx, ULy, LLx, LLy, URx, URy, LRx, LRy -> axis-aligned bounds
        xs = (float(tc[0]), float(tc[2]), float(tc[4]), float(tc[6]))
        ys = (float(tc[1]), float(tc[3]), float(tc[5]), float(tc[7]))
        return (min(xs), max(xs), min(ys), max(ys))
    return (0.0, 1.0, 0.0, 1.0)


def _sample_uv_texture(
    src: Image.Image,
    dest_w: int,
    dest_h: int,
    tex_coord: list[float] | None,
    wrap_h: bool,
    wrap_v: bool,
) -> Image.Image:
    u0, u1, v0, v1 = _normalize_texcoord(tex_coord)
    flip_x = u1 < u0
    flip_y = v1 < v0
    if flip_x:
        u0, u1 = u1, u0
    if flip_y:
        v0, v1 = v1, v0
    du = max(1e-6, u1 - u0)
    dv = max(1e-6, v1 - v0)

    sw, sh = src.size
    outside_u = u0 < -1e-4 or u1 > 1.0001
    outside_v = v0 < -1e-4 or v1 > 1.0001

    if not outside_u and not outside_v:
        x0 = max(0, min(sw - 1, int(round(u0 * sw))))
        y0 = max(0, min(sh - 1, int(round(v0 * sh))))
        x1 = max(x0 + 1, min(sw, int(round(u1 * sw))))
        y1 = max(y0 + 1, min(sh, int(round(v1 * sh))))
        cropped = src.crop((x0, y0, x1, y1))
        out = cropped.resize((dest_w, dest_h), Image.Resampling.BILINEAR)
    elif (outside_u and wrap_h) or (outside_v and wrap_v):
        # True tiling matching WoW REPEAT wrap mode.
        tile_w = max(1, int(round(dest_w / du))) if wrap_h else dest_w
        tile_h = max(1, int(round(dest_h / dv))) if wrap_v else dest_h
        # Crop non-wrapping axis first if it stays inside [0, 1].
        tile_src = src
        if not wrap_h:
            cx0 = max(0, min(sw - 1, int(round(_clamp01(u0) * sw))))
            cx1 = max(cx0 + 1, min(sw, int(round(_clamp01(u1) * sw))))
            tile_src = tile_src.crop((cx0, 0, cx1, tile_src.size[1]))
        if not wrap_v:
            cy0 = max(0, min(sh - 1, int(round(_clamp01(v0) * sh))))
            cy1 = max(cy0 + 1, min(sh, int(round(_clamp01(v1) * sh))))
            tile_src = tile_src.crop((0, cy0, tile_src.size[0], cy1))
        cell = tile_src.resize((tile_w, tile_h), Image.Resampling.BILINEAR)
        out = Image.new("RGBA", (dest_w, dest_h), (0, 0, 0, 0))
        ox = -int(round((u0 % 1.0) * tile_w)) if wrap_h else 0
        oy = -int(round((v0 % 1.0) * tile_h)) if wrap_v else 0
        y = oy
        while y < dest_h:
            x = ox
            while x < dest_w:
                out.paste(cell, (x, y))
                x += tile_w
            y += tile_h
    else:
        # CLAMP behaviour: clamp UVs into [0, 1] by stretching edge pixels.
        clamped_u0, clamped_u1 = _clamp01(u0), _clamp01(u1)
        clamped_v0, clamped_v1 = _clamp01(v0), _clamp01(v1)
        x0 = max(0, min(sw - 1, int(round(clamped_u0 * sw))))
        y0 = max(0, min(sh - 1, int(round(clamped_v0 * sh))))
        x1 = max(x0 + 1, min(sw, int(round(clamped_u1 * sw))))
        y1 = max(y0 + 1, min(sh, int(round(clamped_v1 * sh))))
        cropped = src.crop((x0, y0, x1, y1))
        out = cropped.resize((dest_w, dest_h), Image.Resampling.BILINEAR)

    if flip_x:
        out = out.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    if flip_y:
        out = out.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
    return out


def _tint_image(img: Image.Image, vertex_color: list[float] | None, alpha: float) -> Image.Image:
    r_mul = _clamp01(vertex_color[0]) if vertex_color else 1.0
    g_mul = _clamp01(vertex_color[1]) if vertex_color else 1.0
    b_mul = _clamp01(vertex_color[2]) if vertex_color else 1.0
    a_mul = _clamp01((vertex_color[3] if vertex_color and len(vertex_color) > 3 else 1.0) * alpha)
    if r_mul > 0.999 and g_mul > 0.999 and b_mul > 0.999 and a_mul > 0.999:
        return img
    r, g, b, a = img.split()
    if r_mul < 0.999:
        r = r.point(lambda v: int(v * r_mul))
    if g_mul < 0.999:
        g = g.point(lambda v: int(v * g_mul))
    if b_mul < 0.999:
        b = b.point(lambda v: int(v * b_mul))
    if a_mul < 0.999:
        a = a.point(lambda v: int(v * a_mul))
    return Image.merge("RGBA", (r, g, b, a))


def _make_gradient(w: int, h: int, gradient: dict[str, Any], alpha: float) -> Image.Image:
    orient = str(gradient.get("orient", "VERTICAL")).upper()
    min_c = _rgba_tuple(gradient.get("min"), alpha)
    max_c = _rgba_tuple(gradient.get("max"), alpha)
    img = Image.new("RGBA", (w, h))
    draw = ImageDraw.Draw(img)
    if orient == "HORIZONTAL":
        denom = max(1, w - 1)
        for x in range(w):
            t = x / denom
            col = tuple(int(round(min_c[i] + (max_c[i] - min_c[i]) * t)) for i in range(4))
            draw.line([(x, 0), (x, h - 1)], fill=col)
    else:
        # In WoW VERTICAL gradient, minColor is bottom and maxColor is top.
        denom = max(1, h - 1)
        for y in range(h):
            t = y / denom
            col = tuple(int(round(max_c[i] + (min_c[i] - max_c[i]) * t)) for i in range(4))
            draw.line([(0, y), (w - 1, y)], fill=col)
    return img


def _apply_circle_mask(img: Image.Image) -> Image.Image:
    w, h = img.size
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, w - 1, h - 1), fill=255)
    r, g, b, a = img.split()
    a = ImageChops.multiply(a, mask)
    return Image.merge("RGBA", (r, g, b, a))


def _render_builtin_texture(wow_path: str, w: int, h: int, vertex_color: list[float] | None, alpha: float) -> Image.Image | None:
    lower = wow_path.replace("\\", "/").lower()
    if "white8x8" in lower:
        col = _rgba_tuple(vertex_color or [1, 1, 1, 1], alpha)
        return Image.new("RGBA", (w, h), col)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    if "ui-goldicon" in lower:
        draw.ellipse((1, 1, max(1, w - 2), max(1, h - 2)), fill=(235, 195, 65, int(255 * alpha)), outline=(140, 102, 24, int(255 * alpha)))
        return img
    if "ui-silvericon" in lower:
        draw.ellipse((1, 1, max(1, w - 2), max(1, h - 2)), fill=(200, 206, 214, int(255 * alpha)), outline=(110, 118, 128, int(255 * alpha)))
        return img
    if "ui-coppericon" in lower:
        draw.ellipse((1, 1, max(1, w - 2), max(1, h - 2)), fill=(204, 124, 74, int(255 * alpha)), outline=(120, 66, 34, int(255 * alpha)))
        return img
    if "readycheck-ready" in lower:
        col = _rgba_tuple(vertex_color or [0.45, 0.85, 0.45, 1.0], alpha)
        draw.line([(w * 0.18, h * 0.55), (w * 0.42, h * 0.78), (w * 0.84, h * 0.24)], fill=col, width=max(2, w // 7))
        return img
    if "alertnew" in lower or "warning" in lower:
        col = _rgba_tuple(vertex_color or [0.95, 0.76, 0.28, 1.0], alpha)
        draw.polygon([(w / 2, 1), (w - 2, h - 2), (1, h - 2)], fill=col)
        return img
    if "interface/icons/" in lower:
        fill = _rgba_tuple(vertex_color or [0.32, 0.36, 0.42, 0.92], alpha)
        draw.rectangle((0, 0, w - 1, h - 1), fill=fill, outline=(90, 96, 108, int(255 * alpha)))
        return img
    if "minimap" in lower:
        return None
    # Subtle fallback for other Blizzard textures
    col = _rgba_tuple(vertex_color or [0.35, 0.35, 0.38, 0.5], alpha)
    draw.rectangle((0, 0, w - 1, h - 1), fill=col)
    return img


def _clean_wow_text(raw: str, default_rgba: tuple[int, int, int, int]) -> tuple[str, tuple[int, int, int, int]]:
    def _replace_tex(match: re.Match[str]) -> str:
        path = match.group(1).lower()
        if "gold" in path:
            return "g"
        if "silver" in path:
            return "s"
        if "copper" in path:
            return "c"
        return ""

    text = _TEXTURE_TAG_RE.sub(_replace_tex, raw)
    # If the whole string begins with a |cAARRGGBB tag, use that tint as primary colour.
    chosen = default_rgba
    m = re.match(r"^\|c([0-9a-fA-F]{8})", text)
    if m:
        hex_val = m.group(1)
        a = int(hex_val[0:2], 16)
        r = int(hex_val[2:4], 16)
        g = int(hex_val[4:6], 16)
        b = int(hex_val[6:8], 16)
        chosen = (r, g, b, int(round(a * (default_rgba[3] / 255.0))))
    plain = _COLOR_TAG_RE.sub("", text)
    return plain, chosen


def _wrap_text(text: str, font: Any, max_width: float, word_wrap: bool, max_lines: int | None) -> list[str]:
    if not text:
        return []
    paragraphs = text.split("\n")
    lines: list[str] = []
    for para in paragraphs:
        if not word_wrap or max_width <= 4:
            lines.append(para)
            continue
        words = para.split(" ")
        cur = ""
        for w in words:
            cand = w if not cur else f"{cur} {w}"
            if font.getlength(cand) <= max_width or not cur:
                cur = cand
            else:
                lines.append(cur)
                cur = w
        if cur or not words:
            lines.append(cur)
    if max_lines and max_lines > 0 and len(lines) > max_lines:
        lines = lines[:max_lines]
    return lines


def _composite_patch(
    canvas: Image.Image,
    patch: Image.Image,
    x: int,
    y: int,
    blend_mode: str,
    clip_box: tuple[int, int, int, int] | None,
) -> None:
    cw, ch = canvas.size
    pw, ph = patch.size
    left, top, right, bottom = x, y, x + pw, y + ph
    if clip_box is not None:
        cl, ct, cr, cb = clip_box
        left = max(left, cl)
        top = max(top, ct)
        right = min(right, cr)
        bottom = min(bottom, cb)
    left = max(0, left)
    top = max(0, top)
    right = min(cw, right)
    bottom = min(ch, bottom)
    if right <= left or bottom <= top:
        return
    sub = patch.crop((left - x, top - y, right - x, bottom - y))
    if blend_mode == "ADD":
        base = canvas.crop((left, top, right, bottom))
        # Pre-multiply sub RGB by its alpha before additive blend.
        sr, sg, sb, sa = sub.split()
        sr = ImageChops.multiply(sr, sa)
        sg = ImageChops.multiply(sg, sa)
        sb = ImageChops.multiply(sb, sa)
        add_rgb = Image.merge("RGBA", (sr, sg, sb, Image.new("L", sub.size, 0)))
        merged = ImageChops.add(base, add_rgb)
        br, bg, bb, ba = base.split()
        mr, mg, mb, _ = merged.split()
        canvas.paste(Image.merge("RGBA", (mr, mg, mb, ba)), (left, top))
    else:
        canvas.alpha_composite(sub, (left, top))


def render_scene(scene: dict[str, Any], assets: AssetResolver, fonts: FontCache, pad: int = 36) -> Image.Image:
    bounds = scene.get("bounds") or {"l": 0, "b": 0, "r": 960, "t": 620}
    bl, bb, br, bt = float(bounds["l"]), float(bounds["b"]), float(bounds["r"]), float(bounds["t"])
    width = max(64, int(math.ceil(br - bl)) + pad * 2)
    height = max(64, int(math.ceil(bt - bb)) + pad * 2)

    def to_xy(wx: float, wy: float) -> tuple[float, float]:
        return (wx - bl + pad, bt - wy + pad)

    def to_box(rect: dict[str, Any] | None) -> tuple[int, int, int, int] | None:
        if not rect:
            return None
        x0, y0 = to_xy(float(rect["l"]), float(rect["t"]))
        x1, y1 = to_xy(float(rect["r"]), float(rect["b"]))
        return (int(round(x0)), int(round(y0)), int(round(x1)), int(round(y1)))

    # Dark neutral in-game backdrop so translucent wells and overhanging flourishes read clearly.
    canvas = Image.new("RGBA", (width, height), (14, 17, 22, 255))

    for item in scene.get("items", []):
        kind = item.get("kind")
        clip_box = to_box(item.get("clip"))
        alpha = float(item.get("alpha", 1.0))

        if kind == "Texture":
            box = to_box(item.get("rect"))
            if not box:
                continue
            x0, y0, x1, y1 = box
            tw, th = x1 - x0, y1 - y0
            if tw <= 0 or th <= 0:
                continue

            patch: Image.Image | None = None
            gradient = item.get("gradient")
            tex_path = item.get("texture")
            color = item.get("color")
            vcol = item.get("vertexColor")

            if gradient:
                patch = _make_gradient(tw, th, gradient, alpha)
            elif tex_path:
                src = assets.load(str(tex_path))
                if src is not None:
                    wrap_h = str(item.get("wrapH", "")).upper() == "REPEAT" or bool(item.get("horizTile"))
                    wrap_v = str(item.get("wrapV", "")).upper() == "REPEAT" or bool(item.get("vertTile"))
                    patch = _sample_uv_texture(src, tw, th, item.get("texCoord"), wrap_h, wrap_v)
                    patch = _tint_image(patch, vcol, alpha)
                else:
                    patch = _render_builtin_texture(str(tex_path), tw, th, vcol, alpha)
            elif color:
                rgba = _rgba_tuple(color, alpha)
                if vcol:
                    rgba = (
                        int(round(rgba[0] * _clamp01(vcol[0]))),
                        int(round(rgba[1] * _clamp01(vcol[1]))),
                        int(round(rgba[2] * _clamp01(vcol[2]))),
                        int(round(rgba[3] * _clamp01(vcol[3] if len(vcol) > 3 else 1.0))),
                    )
                patch = Image.new("RGBA", (tw, th), rgba)

            if patch is None:
                continue

            mask = item.get("mask")
            if isinstance(mask, str) and "circle" in mask.lower():
                patch = _apply_circle_mask(patch)

            rot = float(item.get("rotation", 0.0))
            if abs(rot) > 1e-4:
                patch = patch.rotate(math.degrees(rot), resample=Image.Resampling.BILINEAR, expand=False)

            _composite_patch(canvas, patch, x0, y0, str(item.get("blendMode", "BLEND")).upper(), clip_box)

        elif kind == "Line":
            lx1, ly1 = to_xy(float(item["x1"]), float(item["y1"]))
            lx2, ly2 = to_xy(float(item["x2"]), float(item["y2"]))
            col = _rgba_tuple(item.get("color"), alpha)
            thick = max(1, int(round(float(item.get("thickness", 1.0)))))
            overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
            ImageDraw.Draw(overlay).line([(lx1, ly1), (lx2, ly2)], fill=col, width=thick)
            if clip_box is not None:
                _composite_patch(canvas, overlay, 0, 0, "BLEND", clip_box)
            else:
                canvas.alpha_composite(overlay)

        elif kind == "FontString":
            box = to_box(item.get("rect"))
            if not box:
                continue
            x0, y0, x1, y1 = box
            bw, bh = x1 - x0, y1 - y0
            if bw <= 0 or bh <= 0:
                continue
            raw_text = str(item.get("text", ""))
            default_col = _rgba_tuple(item.get("textColor"), alpha)
            plain, fg = _clean_wow_text(raw_text, default_col)
            if not plain:
                continue
            font_size = float(item.get("fontSize", 12.0))
            font = fonts.get(item.get("fontPath"), font_size, item.get("fontFlags"))
            lines = _wrap_text(plain, font, float(bw), bool(item.get("wordWrap")), item.get("maxLines"))
            if not lines:
                continue
            line_h = max(int(round(font_size * 1.18)), 10)
            total_h = line_h * len(lines)
            jv = str(item.get("justifyV", "MIDDLE")).upper()
            if jv == "TOP":
                start_y = 0
            elif jv == "BOTTOM":
                start_y = max(0, bh - total_h)
            else:
                start_y = int(round((bh - total_h) / 2.0))

            jh = str(item.get("justifyH", "CENTER")).upper()
            shadow_off = item.get("shadowOffset")
            shadow_col = _rgba_tuple(item.get("shadowColor") or [0, 0, 0, 0.85], alpha) if shadow_off else None

            # Draw into a small local buffer (with small bleed room) then clip cleanly.
            pad_t = 4
            buf = Image.new("RGBA", (bw + pad_t * 2, max(bh, total_h) + pad_t * 2), (0, 0, 0, 0))
            draw = ImageDraw.Draw(buf)
            for idx, line in enumerate(lines):
                lw = font.getlength(line)
                if jh == "LEFT":
                    lx = 0.0
                elif jh == "RIGHT":
                    lx = bw - lw
                else:
                    lx = (bw - lw) / 2.0
                ly = start_y + idx * line_h
                if shadow_off and shadow_col:
                    sx = float(shadow_off[0])
                    sy = -float(shadow_off[1])
                    draw.text((lx + pad_t + sx, ly + pad_t + sy), line, font=font, fill=shadow_col)
                draw.text((lx + pad_t, ly + pad_t), line, font=font, fill=fg)

            # Restrict text to box intersection with ancestor clip if clipped.
            eff_clip = clip_box
            _composite_patch(canvas, buf, x0 - pad_t, y0 - pad_t, "BLEND", eff_clip)

    return canvas


def build_contact_sheet(
    rendered: list[tuple[str, Image.Image, dict[str, Any] | None]],
    fonts: FontCache,
    cols: int = 3,
    thumb_w: int = 440,
) -> Image.Image:
    if not rendered:
        return Image.new("RGBA", (320, 120), (18, 20, 26, 255))
    label_h = 26
    pad = 12
    cells: list[tuple[str, Image.Image, dict[str, Any] | None]] = []
    max_h = 0
    for sid, img, sc in rendered:
        ratio = thumb_w / float(max(1, img.width))
        th = max(32, int(round(img.height * ratio)))
        thumb = img.resize((thumb_w, th), Image.Resampling.LANCZOS)
        max_h = max(max_h, th)
        cells.append((sid, thumb, sc))

    cols = max(1, min(cols, len(cells)))
    rows = int(math.ceil(len(cells) / float(cols)))
    cell_w = thumb_w + pad * 2
    cell_h = max_h + label_h + pad * 2
    sheet = Image.new("RGBA", (cols * cell_w + pad, rows * cell_h + pad), (12, 14, 18, 255))
    draw = ImageDraw.Draw(sheet)
    font = fonts.get("ARIALN", 13)

    for idx, (sid, thumb, sc) in enumerate(cells):
        c = idx % cols
        r = idx // cols
        x = pad + c * cell_w
        y = pad + r * cell_h
        draw.rectangle((x, y, x + cell_w - pad, y + cell_h - pad), fill=(20, 24, 30, 255), outline=(56, 62, 74, 255))
        faults = 0
        if isinstance(sc, dict):
            faults = sum(int(sc.get(k, 0)) for k in ("overlap", "outside", "truncated", "straddle", "occluded"))
        badge = f"  [faults: {faults}]" if sc is not None else ""
        label_col = (240, 130, 110, 255) if faults > 0 else (218, 224, 232, 255)
        draw.text((x + 8, y + 6), f"{sid}{badge}", font=font, fill=label_col)
        sheet.alpha_composite(thumb, (x + pad // 2, y + label_h + (max_h - thumb.height) // 2))

    return sheet


def dump_scenes(
    repo_root: Path,
    mode: str,
    theme: str | None = None,
    scale: float | None = None,
    lua_bin: str = "lua5.1",
) -> dict[str, Any]:
    dumper = Path(__file__).resolve().parent / "dump_ui_scene.lua"
    with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as tmp:
        tmp_path = Path(tmp.name)
    try:
        cmd = [lua_bin, str(dumper), "--mode", mode, "--root", str(repo_root), "--out", str(tmp_path)]
        if theme:
            cmd.extend(["--theme", theme])
        if scale is not None:
            cmd.extend(["--scale", str(scale)])
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if proc.returncode != 0:
            raise RuntimeError(f"dump_ui_scene.lua failed ({proc.returncode}): {proc.stderr or proc.stdout}")
        return json.loads(tmp_path.read_text(encoding="utf-8"))
    finally:
        if tmp_path.exists():
            tmp_path.unlink()


def render_all(
    *,
    repo_root: Path = ROOT,
    out_dir: Path = DEFAULT_OUT,
    mode: str = "themes",
    theme: str | None = None,
    scale: float | None = None,
    lua_bin: str = "lua5.1",
    write_contact_sheet: bool = True,
) -> dict[str, Any]:
    data = dump_scenes(repo_root=repo_root, mode=mode, theme=theme, scale=scale, lua_bin=lua_bin)
    out_dir.mkdir(parents=True, exist_ok=True)
    assets = AssetResolver(repo_root)
    fonts = FontCache()

    rendered: list[tuple[str, Image.Image, dict[str, Any] | None]] = []
    manifest_scenes: list[dict[str, Any]] = []

    for scene in data.get("scenes", []):
        sid = str(scene["id"])
        img = render_scene(scene, assets, fonts)
        out_path = out_dir / f"{sid}.png"
        img.save(out_path, optimize=True)
        rendered.append((sid, img, scene.get("selfCheck")))
        manifest_scenes.append(
            {
                "id": sid,
                "file": out_path.name,
                "themeId": scene.get("themeId"),
                "mode": scene.get("mode"),
                "scale": scene.get("scale"),
                "width": img.width,
                "height": img.height,
                "itemCount": len(scene.get("items", [])),
                "selfCheck": scene.get("selfCheck"),
                "drawerSelfCheck": scene.get("drawerSelfCheck"),
                "livePanelSelfCheck": scene.get("livePanelSelfCheck"),
            }
        )

    contact_path = None
    if write_contact_sheet and rendered:
        sheet = build_contact_sheet(rendered, fonts)
        contact_path = out_dir / "contact-sheet.png"
        sheet.save(contact_path, optimize=True)

    manifest = {
        "repoRoot": str(repo_root),
        "mode": mode,
        "theme": theme,
        "scale": scale,
        "sceneCount": len(manifest_scenes),
        "missingAddonTextures": sorted(assets.missing_addon_textures),
        "contactSheet": contact_path.name if contact_path else None,
        "scenes": manifest_scenes,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Render Huck UI scenes offline from tests/wow_api.lua.")
    parser.add_argument("--mode", choices=("themes", "tabs", "livepanel", "scales", "all"), default="themes")
    parser.add_argument("--theme", default=None, help="Filter to a single theme id (e.g. elwynn, ungoro).")
    parser.add_argument("--scale", type=float, default=None, help="Window scale (e.g. 0.8, 1.0, 1.2).")
    parser.add_argument("--root", type=Path, default=ROOT, help="Repo root containing Huck/.")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Output directory for PNGs.")
    parser.add_argument("--lua", default="lua5.1", help="Lua 5.1 executable.")
    parser.add_argument("--no-contact-sheet", action="store_true")
    args = parser.parse_args(argv)

    manifest = render_all(
        repo_root=args.root.resolve(),
        out_dir=args.out.resolve(),
        mode=args.mode,
        theme=args.theme,
        scale=args.scale,
        lua_bin=args.lua,
        write_contact_sheet=not args.no_contact_sheet,
    )
    print(f"Rendered {manifest['sceneCount']} scene(s) to {args.out.resolve()}")
    if manifest["missingAddonTextures"]:
        print("Missing Huck textures:", ", ".join(manifest["missingAddonTextures"]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
