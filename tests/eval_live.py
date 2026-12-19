"""Safe SSH helper for live WoW Forever UI evaluation on a remote Windows PC.

Strictly scoped to:
- reading WoW process status and _forever_/Screenshots/ (read-only), and
- syncing local Huck/ into _forever_/Interface/AddOns/Huck/ (never touching WTF or other add-ons).

Pulled screenshots land in .audit/live-shots/ (gitignored) and are never committed.
"""

from __future__ import annotations

import argparse
import base64
import io
import json
import math
import os
import re
import subprocess
import sys
import tarfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
HOST_ENV = "HUCK_EVAL_HOST"
DEFAULT_WOW_DIR = r"C:\Program Files (x86)\World of Warcraft\_forever_"
DEFAULT_OUT = ROOT / ".audit" / "live-shots"
ALLOWED_SHOT_EXTS = {".png", ".jpg", ".jpeg", ".tga"}
_FRAC_SEC_RE = re.compile(r"\.(\d+)")


def parse_iso_utc(value: str) -> datetime:
    """Parse ISO-8601 timestamps including Windows 7-digit fractional seconds on Python 3.9+."""
    text = value.strip()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    text = _FRAC_SEC_RE.sub(lambda m: "." + m.group(1)[:6].ljust(6, "0"), text, count=1)
    dt = datetime.fromisoformat(text)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def validate_relative_addon_path(rel_path: str) -> str:
    norm = rel_path.replace("\\", "/").strip()
    if not norm or norm.startswith("/") or ":" in norm:
        raise ValueError(f"unsafe relative path: {rel_path!r}")
    parts = [p for p in norm.split("/") if p]
    if not parts or any(p in (".", "..") for p in parts):
        raise ValueError(f"unsafe relative path: {rel_path!r}")
    if any(p.lower() in ("wtf", "savedvariables") for p in parts):
        raise ValueError(f"unsafe relative path: {rel_path!r}")
    return "/".join(parts)


def _ps_quote(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def validate_wow_dir(wow_dir: str) -> str:
    cleaned = wow_dir.strip().rstrip("\\/")
    if not cleaned:
        raise ValueError("wow_dir must not be empty")
    lower_parts = [p.lower() for p in cleaned.replace("/", "\\").split("\\") if p]
    if "wtf" in lower_parts or "savedvariables" in lower_parts:
        raise ValueError("wow_dir must point to the _forever_ root, never WTF")
    if not lower_parts or lower_parts[-1] != "_forever_":
        raise ValueError("wow_dir must end with _forever_")
    return cleaned


def addon_dest_dir(wow_dir: str) -> str:
    base = validate_wow_dir(wow_dir)
    return f"{base}\\Interface\\AddOns\\Huck"


def screenshots_dir(wow_dir: str) -> str:
    base = validate_wow_dir(wow_dir)
    return f"{base}\\Screenshots"


def _ssh_ps(host: str, script: str) -> str:
    encoded = base64.b64encode(script.encode("utf-16-le")).decode("ascii")
    cmd = [
        "ssh",
        "-o",
        "BatchMode=yes",
        "-o",
        "ConnectTimeout=8",
        host,
        "powershell",
        "-NoProfile",
        "-NonInteractive",
        "-InputFormat",
        "None",
        "-EncodedCommand",
        encoded,
    ]
    proc = subprocess.run(cmd, capture_output=True, check=False)
    if proc.returncode != 0:
        err = proc.stderr.decode("utf-8", errors="replace").strip()
        out = proc.stdout.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"ssh command failed ({proc.returncode}): {err or out}")
    return proc.stdout.decode("utf-8", errors="replace")


def build_huck_tarball(repo_root: Path) -> tuple[bytes, list[str]]:
    huck_dir = (repo_root / "Huck").resolve()
    if not huck_dir.is_dir():
        raise FileNotFoundError(f"Huck directory not found: {huck_dir}")
    buf = io.BytesIO()
    rel_files: list[str] = []
    with tarfile.open(fileobj=buf, mode="w") as tf:
        for path in sorted(huck_dir.rglob("*")):
            if path.is_file():
                rel = path.relative_to(huck_dir).as_posix()
                if rel.startswith(".") or "/." in rel:
                    continue
                rel_files.append(rel)
                tf.add(path, arcname=rel)
    return buf.getvalue(), rel_files


def remote_status(host: str, wow_dir: str, *, count: int = 10) -> dict[str, Any]:
    addon_dir = addon_dest_dir(wow_dir)
    shots_dir = screenshots_dir(wow_dir)
    ps = (
        f"$addon = {_ps_quote(addon_dir)}; "
        f"$shots = {_ps_quote(shots_dir)}; "
        "$procs = @(Get-Process -Name Wow,WowClassic,WowForever -ErrorAction SilentlyContinue | "
        "ForEach-Object { @{ name = $_.ProcessName; id = $_.Id } }); "
        "$shotRows = @(); "
        "if (Test-Path $shots) { "
        f"$shotRows = @(Get-ChildItem -File $shots | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First {int(count)} | "
        "ForEach-Object { @{ name = $_.Name; size = $_.Length; mtimeUtc = $_.LastWriteTimeUtc.ToString('o') } }); "
        "} "
        "@{ wowRunning = ($procs.Count -gt 0); processes = $procs; addonExists = (Test-Path $addon); "
        "screenshotsExists = (Test-Path $shots); recentScreenshots = $shotRows } | ConvertTo-Json -Depth 4"
    )
    raw = _ssh_ps(host, ps).strip()
    return json.loads(raw) if raw else {}


def remote_list_huck_files(host: str, wow_dir: str) -> list[str]:
    addon_dir = addon_dest_dir(wow_dir)
    ps = (
        f"$root = {_ps_quote(addon_dir)}; "
        "if (Test-Path -LiteralPath $root) { "
        "$rp = [System.IO.FileAttributes]::ReparsePoint; "
        "$rootItem = Get-Item -LiteralPath $root -Force -ErrorAction SilentlyContinue; "
        "if ($null -ne $rootItem -and -not ($rootItem.Attributes -band $rp)) { "
        "$base = $rootItem.FullName.TrimEnd('\\'); "
        "$stack = New-Object System.Collections.Generic.Stack[string]; "
        "$stack.Push($base); "
        "while ($stack.Count -gt 0) { "
        "$dir = $stack.Pop(); "
        "Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | ForEach-Object { "
        "if ($_.Attributes -band $rp) { return }; "
        "if ($_.PSIsContainer) { $stack.Push($_.FullName) } "
        "else { $_.FullName.Substring($base.Length + 1).Replace('\\','/') } "
        "} } } }"
    )
    raw = _ssh_ps(host, ps)
    return sorted(line.strip() for line in raw.splitlines() if line.strip())


MAX_PS_CLEAN_BATCH_CHARS = 1200


def _chunk_clean_paths(paths: list[str], *, max_chars: int = MAX_PS_CLEAN_BATCH_CHARS) -> list[list[str]]:
    batches: list[list[str]] = []
    cur: list[str] = []
    cur_len = 0
    for p in paths:
        item_len = len(_ps_quote(p.replace("/", "\\"))) + 2
        if cur and cur_len + item_len > max_chars:
            batches.append(cur)
            cur = [p]
            cur_len = item_len
        else:
            cur.append(p)
            cur_len += item_len
    if cur:
        batches.append(cur)
    return batches


def sync_huck(host: str, wow_dir: str, repo_root: Path, *, clean: bool = False) -> dict[str, Any]:
    addon_dir = addon_dest_dir(wow_dir)
    before_files = remote_list_huck_files(host, wow_dir)
    before = {p.lower() for p in before_files}
    tar_bytes, local_files = build_huck_tarball(repo_root)
    local_lower = {f.lower() for f in local_files}
    new_files = [f for f in local_files if f.lower() not in before]
    stale_files = [f for f in before_files if f.lower() not in local_lower]

    # Ensure destination exists and extract tarball strictly into _forever_\Interface\AddOns\Huck.
    ps_mkdir = f"New-Item -ItemType Directory -Force -Path {_ps_quote(addon_dir)} | Out-Null"
    _ssh_ps(host, ps_mkdir)

    cmd = [
        "ssh",
        "-o",
        "BatchMode=yes",
        "-o",
        "ConnectTimeout=8",
        host,
        f'tar -xf - -C "{addon_dir}"',
    ]
    proc = subprocess.run(cmd, input=tar_bytes, capture_output=True, check=False)
    if proc.returncode != 0:
        err = proc.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"remote tar extract failed ({proc.returncode}): {err}")

    removed_set: set[str] = set()
    if clean and stale_files:
        safe_stale = [validate_relative_addon_path(p) for p in stale_files]
        for batch in _chunk_clean_paths(safe_stale):
            ps_list = ", ".join(_ps_quote(p.replace("/", "\\")) for p in batch)
            ps_clean = (
                f"$base = (Resolve-Path {_ps_quote(addon_dir)}).Path.TrimEnd('\\'); "
                f"$prefix = $base + '\\'; "
                f"$rp = [System.IO.FileAttributes]::ReparsePoint; "
                f"foreach ($rel in @({ps_list})) {{ "
                f"$target = [System.IO.Path]::GetFullPath((Join-Path $base $rel)); "
                f"if (-not $target.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {{ continue }}; "
                f"$leaf = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue; "
                f"if ($null -eq $leaf -or $leaf.PSIsContainer -or ($leaf.Attributes -band $rp)) {{ continue }}; "
                f"$cur = Split-Path -Parent $target; $linked = $false; "
                f"while ($cur -and $cur.Length -ge $base.Length) {{ "
                f"$di = Get-Item -LiteralPath $cur -Force -ErrorAction SilentlyContinue; "
                f"if ($null -eq $di -or ($di.Attributes -band $rp)) {{ $linked = $true; break }}; "
                f"if ($cur.Equals($base, [System.StringComparison]::OrdinalIgnoreCase)) {{ break }}; "
                f"$cur = Split-Path -Parent $cur }}; "
                f"if ($linked) {{ continue }}; "
                f"try {{ Remove-Item -LiteralPath $target -Force -ErrorAction Stop; "
                f"if (-not (Test-Path -LiteralPath $target)) {{ Write-Output $rel.Replace('\\','/') }} }} catch {{ }} }}"
            )
            out = _ssh_ps(host, ps_clean)
            for line in out.splitlines():
                cleaned = line.strip()
                if cleaned:
                    removed_set.add(cleaned)

    removed_files = sorted(removed_set)

    removed_lower = {f.lower() for f in removed_files}
    remaining_stale = [f for f in stale_files if f.lower() not in removed_lower]

    return {
        "host": host,
        "dest": addon_dir,
        "syncedCount": len(local_files),
        "newFiles": new_files,
        "staleFiles": remaining_stale,
        "removedFiles": removed_files,
        "needsClientRestart": len(new_files) > 0,
    }


def build_live_contact_sheet(
    batch_dir: Path,
    image_paths: list[Path],
    *,
    labels: list[str] | None = None,
    cols: int = 3,
    thumb_width: int = 460,
    crop_window: bool = True,
) -> dict[str, Any] | None:
    """Create optional cropped window previews and a grid contact sheet (requires Pillow)."""
    if not image_paths:
        return None
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        return None

    crops_dir = batch_dir / "crops"
    crops_dir.mkdir(parents=True, exist_ok=True)
    thumbs: list[tuple[str, Any]] = []
    crop_files: list[str] = []

    for idx, path in enumerate(image_paths):
        label = labels[idx] if labels and idx < len(labels) else path.stem
        with Image.open(path) as raw_im:
            im = raw_im.convert("RGB")
            w, h = im.size
            if crop_window:
                cx, cy = w // 2, h // 2
                crop_w = min(w, int(w * 0.62))
                crop_h = min(h, int(h * 0.72))
                x0 = max(0, cx - int(crop_w * 0.58))
                y0 = max(0, cy - crop_h // 2)
                im = im.crop((x0, y0, min(w, x0 + crop_w), min(h, y0 + crop_h)))
            scale = min(1.0, 1400.0 / float(max(1, im.width)))
            if scale < 1.0:
                im = im.resize(
                    (max(1, int(round(im.width * scale))), max(1, int(round(im.height * scale)))),
                    Image.Resampling.LANCZOS,
                )
            safe_label = re.sub(r"[^A-Za-z0-9._-]+", "_", label).strip("_") or f"shot-{idx + 1:02d}"
            out_path = crops_dir / f"{safe_label}.png"
            im.save(out_path, optimize=True)
            crop_files.append(str(out_path))
            th = max(1, int(round(im.height * thumb_width / float(max(1, im.width)))))
            thumbs.append((label, im.resize((thumb_width, th), Image.Resampling.LANCZOS)))

    grid_cols = max(1, min(cols, len(thumbs)))
    grid_rows = int(math.ceil(len(thumbs) / float(grid_cols)))
    pad = 10
    label_h = 24
    max_th = max(t.height for _, t in thumbs)
    sheet_w = grid_cols * (thumb_width + pad) + pad
    sheet_h = grid_rows * (max_th + label_h + pad) + pad
    sheet = Image.new("RGB", (sheet_w, sheet_h), (14, 16, 20))
    draw = ImageDraw.Draw(sheet)

    for idx, (label, thumb) in enumerate(thumbs):
        c = idx % grid_cols
        r = idx // grid_cols
        x = pad + c * (thumb_width + pad)
        y = pad + r * (max_th + label_h + pad)
        draw.text((x + 4, y + 4), label, fill=(230, 235, 242))
        sheet.paste(thumb, (x, y + label_h))

    sheet_path = crops_dir / "contact-sheet.png"
    sheet.save(sheet_path, optimize=True)
    return {
        "cropsDir": str(crops_dir),
        "contactSheet": str(sheet_path),
        "cropCount": len(crop_files),
    }


def pull_screenshots(
    host: str,
    wow_dir: str,
    out_dir: Path,
    *,
    count: int = 12,
    since_minutes: float | None = None,
    contact_sheet: bool = False,
    crop_window: bool = True,
) -> dict[str, Any]:
    shots_dir = screenshots_dir(wow_dir)
    status = remote_status(host, wow_dir, count=max(count, 50))
    rows: list[dict[str, Any]] = status.get("recentScreenshots") or []
    if isinstance(rows, dict):
        rows = [rows]

    cutoff = None
    if since_minutes is not None:
        cutoff = datetime.now(timezone.utc).timestamp() - since_minutes * 60.0

    selected: list[dict[str, Any]] = []
    for row in rows:
        name = str(row.get("name", ""))
        if Path(name).suffix.lower() not in ALLOWED_SHOT_EXTS:
            continue
        if cutoff is not None:
            try:
                ts = parse_iso_utc(str(row.get("mtimeUtc", ""))).timestamp()
            except ValueError:
                continue
            if ts < cutoff:
                continue
        selected.append(row)
        if len(selected) >= count:
            break

    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    batch_dir = out_dir / stamp
    batch_dir.mkdir(parents=True, exist_ok=True)

    pulled: list[dict[str, Any]] = []
    ordered = list(reversed(selected))
    names = [str(row["name"]) for row in ordered]
    if names:
        for name in names:
            if "/" in name or "\\" in name or name in ("", ".", ".."):
                raise ValueError(f"unsafe screenshot filename: {name!r}")
        ps_list = ", ".join(_ps_quote(n) for n in names)
        ps_tar = f"& tar -cf - -C {_ps_quote(shots_dir)} @({ps_list})"
        encoded = base64.b64encode(ps_tar.encode("utf-16-le")).decode("ascii")
        proc = subprocess.run(
            [
                "ssh",
                "-o",
                "BatchMode=yes",
                "-o",
                "ConnectTimeout=15",
                host,
                "powershell",
                "-NoProfile",
                "-NonInteractive",
                "-EncodedCommand",
                encoded,
            ],
            capture_output=True,
            check=False,
        )
        if proc.returncode != 0:
            err = proc.stderr.decode("utf-8", errors="replace").strip()
            raise RuntimeError(f"remote tar pull failed ({proc.returncode}): {err}")
        with tarfile.open(fileobj=io.BytesIO(proc.stdout), mode="r:*") as tf:
            for member in tf.getmembers():
                if not member.isfile():
                    continue
                base_name = Path(member.name).name
                if base_name != member.name or base_name not in names:
                    continue
                extracted = tf.extractfile(member)
                if extracted is None:
                    continue
                (batch_dir / base_name).write_bytes(extracted.read())
        for row in ordered:
            name = str(row["name"])
            local_path = batch_dir / name
            if local_path.is_file():
                pulled.append(
                    {
                        "name": name,
                        "localPath": str(local_path),
                        "size": row.get("size"),
                        "mtimeUtc": row.get("mtimeUtc"),
                    }
                )

    sheet_info = None
    sheet_error: str | None = None
    if contact_sheet and pulled:
        try:
            sheet_info = build_live_contact_sheet(
                batch_dir,
                [Path(row["localPath"]) for row in pulled],
                crop_window=crop_window,
            )
        except Exception as exc:
            sheet_error = str(exc) or exc.__class__.__name__

    index: dict[str, Any] = {
        "host": host,
        "pulledAtUtc": stamp,
        "batchDir": str(batch_dir),
        "count": len(pulled),
        "files": pulled,
    }
    if sheet_info is not None:
        index.update(sheet_info)
    if sheet_error is not None:
        index["contactSheetError"] = sheet_error
    (batch_dir / "index.json").write_text(json.dumps(index, indent=2) + "\n", encoding="utf-8")
    return index


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Safe SSH helper for live Huck eval on a Windows PC.")
    parser.add_argument(
        "--host",
        default=os.environ.get(HOST_ENV),
        help=f"SSH host alias for the Windows PC (or set {HOST_ENV}).",
    )
    parser.add_argument("--wow-dir", default=DEFAULT_WOW_DIR)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_status = sub.add_parser("status", help="Check WoW process, Huck folder, and recent screenshots.")
    p_status.add_argument("--count", type=int, default=10)

    p_sync = sub.add_parser("sync", help="Copy local Huck/ into _forever_/Interface/AddOns/Huck.")
    p_sync.add_argument("--root", type=Path, default=ROOT)
    p_sync.add_argument("--clean", action="store_true", help="Remove stale files under Huck/ not present locally.")

    p_pull = sub.add_parser("pull", help="Pull recent screenshots into .audit/live-shots/.")
    p_pull.add_argument("--count", type=int, default=12)
    p_pull.add_argument("--since-minutes", type=float, default=None)
    p_pull.add_argument("--out", type=Path, default=DEFAULT_OUT)
    p_pull.add_argument("--contact-sheet", action="store_true", help="Generate cropped previews and contact-sheet.png (requires Pillow).")
    p_pull.add_argument("--no-crop", action="store_true", help="Use full frames instead of centred window crops for contact sheet.")

    args = parser.parse_args(argv)
    if not args.host or not str(args.host).strip():
        print(f"error: --host is required (or set {HOST_ENV})", file=sys.stderr)
        return 2
    if args.cmd == "status":
        print(json.dumps(remote_status(args.host, args.wow_dir, count=args.count), indent=2))
        return 0
    if args.cmd == "sync":
        res = sync_huck(args.host, args.wow_dir, args.root.resolve(), clean=args.clean)
        print(json.dumps(res, indent=2))
        return 0
    if args.cmd == "pull":
        res = pull_screenshots(
            args.host,
            args.wow_dir,
            args.out.resolve(),
            count=args.count,
            since_minutes=args.since_minutes,
            contact_sheet=args.contact_sheet,
            crop_window=not args.no_crop,
        )
        print(json.dumps(res, indent=2))
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
