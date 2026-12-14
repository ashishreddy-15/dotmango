#!/usr/bin/env python3
"""Minimal OKLCH accent extractor, live Foot updater, and wallpaper fetcher."""

import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf  # noqa: E402

DEFAULT_PALETTE = {
    "ACCENT": "#6c7f91",
    "ACCENT_LIFT": "#8fa3b5",
    "ACCENT_TERM": "#728aa6",
    "ACCENT_LIGHT": "#4d6379",
}

USER_AGENT = (
    "dotmango-wallpaper-fetcher/1.0 "
    "(https://github.com/ashishreddy-15/dotmango; desktop wallpaper setup)"
)

CURATED_WALLPAPERS = [
    ("01-hovhannes-ridge.jpg", "File:Holy SURP Hovhannes Church.jpg"),
    (
        "02-taudha-mist.jpg",
        "File:Phalacrocorax carbo, Egretta garzetta and Mareca strepera in Taudha Lake.jpg",
    ),
    ("03-paranal-night.jpg", "File:Laser Towards Milky Ways Centre.jpg"),
    (
        "04-fanal-laurel.jpg",
        "File:Foggy Fanal forest in Seixal, Porto Moniz, Madeira, 2023 May.jpg",
    ),
    (
        "05-sossusvlei-dune.jpg",
        "File:006 Dune 45 in Sossusvlei at sunrise Photo by Giles Laurent.jpg",
    ),
    ("06-matterhorn-dusk.jpg", "File:Matterhorn sunset 2016 (Unsplash).jpg"),
]

FALLBACK_WALLPAPERS = [
    ("07-lake-bondhus.jpg", "File:Lake Bondhus Norway 2862.jpg"),
    ("08-eielson-aurora.jpg", "File:Aurora borealis over Eielson Air Force Base, Alaska.jpg"),
]


def srgb_to_lin(u: int) -> float:
    c = u / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lin_to_srgb(c: float) -> int:
    c = max(0.0, min(1.0, c))
    v = 12.92 * c if c <= 0.0031308 else 1.055 * (c ** (1.0 / 2.4)) - 0.055
    return max(0, min(255, round(v * 255.0)))


def rgb_to_oklab(r_u8: int, g_u8: int, b_u8: int):
    r = srgb_to_lin(r_u8)
    g = srgb_to_lin(g_u8)
    b = srgb_to_lin(b_u8)
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l_ = math.copysign(abs(l) ** (1.0 / 3.0), l)
    m_ = math.copysign(abs(m) ** (1.0 / 3.0), m)
    s_ = math.copysign(abs(s) ** (1.0 / 3.0), s)
    L = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
    a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
    b_ = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    return L, a, b_


def oklab_to_lin_srgb(L: float, a: float, b: float):
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l = l_ * l_ * l_
    m = m_ * m_ * m_
    s = s_ * s_ * s_
    r = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
    g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
    b_out = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    return r, g, b_out


def oklch_to_hex(L: float, C: float, H_deg: float) -> str:
    h_rad = math.radians(H_deg)
    cos_h = math.cos(h_rad)
    sin_h = math.sin(h_rad)

    def in_gamut(c_val: float) -> bool:
        r, g, b = oklab_to_lin_srgb(L, c_val * cos_h, c_val * sin_h)
        return -1e-6 <= r <= 1.0 + 1e-6 and -1e-6 <= g <= 1.0 + 1e-6 and -1e-6 <= b <= 1.0 + 1e-6

    c_use = C
    if not in_gamut(c_use):
        lo, hi = 0.0, c_use
        for _ in range(24):
            mid = 0.5 * (lo + hi)
            if in_gamut(mid):
                lo = mid
            else:
                hi = mid
        c_use = lo

    r, g, b = oklab_to_lin_srgb(L, c_use * cos_h, c_use * sin_h)
    return f"#{lin_to_srgb(r):02x}{lin_to_srgb(g):02x}{lin_to_srgb(b):02x}"


def extract_palette(image_path: str) -> dict:
    realpath = os.path.realpath(image_path)
    st = os.stat(realpath)
    cache_key = f"v4:{realpath}:{st.st_mtime_ns}:{st.st_size}"
    cache_dir = os.path.join(
        os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")),
        "dotmango",
        "theme",
    )
    cache_file = os.path.join(cache_dir, "palettes.json")

    try:
        with open(cache_file, "r", encoding="utf-8") as f:
            cache = json.load(f)
        if isinstance(cache, dict) and cache_key in cache:
            entry = cache[cache_key]
            if all(k in entry for k in DEFAULT_PALETTE):
                return entry
    except (OSError, json.JSONDecodeError):
        cache = {}

    if not isinstance(cache, dict):
        cache = {}

    pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(realpath, 64, 64, False)
    width = pb.get_width()
    height = pb.get_height()
    n_ch = pb.get_n_channels()
    rowstride = pb.get_rowstride()
    pixels = pb.get_pixels()

    bins = [0.0] * 36
    chromatic = []  # (H_deg, C, weight)
    total_pixels = width * height

    for y in range(height):
        row_off = y * rowstride
        for x in range(width):
            off = row_off + x * n_ch
            L, a, b = rgb_to_oklab(pixels[off], pixels[off + 1], pixels[off + 2])
            if 0.16 <= L <= 0.92:
                C = math.hypot(a, b)
                if C >= 0.016:
                    H = (math.degrees(math.atan2(b, a)) + 360.0) % 360.0
                    weight = (C ** 1.15) * (1.0 - 0.65 * abs(L - 0.56))
                    if weight > 0.0:
                        b_idx = int(H // 10.0) % 36
                        bins[b_idx] += weight
                        chromatic.append((H, C, weight))

    if total_pixels == 0 or (len(chromatic) / total_pixels) < 0.02:
        H_dom = 247.0
        c_base = 0.018
    else:
        smoothed = [
            0.25 * bins[(i - 1) % 36] + 0.5 * bins[i] + 0.25 * bins[(i + 1) % 36]
            for i in range(36)
        ]
        best_bin = max(range(36), key=lambda i: smoothed[i])
        bin_center = best_bin * 10.0 + 5.0

        sin_sum = 0.0
        cos_sum = 0.0
        c_wsum = 0.0
        w_sum = 0.0
        for H, C, w in chromatic:
            diff = abs((H - bin_center + 180.0) % 360.0 - 180.0)
            if diff <= 25.0:
                rad = math.radians(H)
                sin_sum += w * math.sin(rad)
                cos_sum += w * math.cos(rad)
                c_wsum += w * C
                w_sum += w

        if w_sum > 0.0:
            H_dom = (math.degrees(math.atan2(sin_sum, cos_sum)) + 360.0) % 360.0
            mean_C = c_wsum / w_sum
        else:
            H_dom = bin_center
            mean_C = 0.05

        c_base = min(max(mean_C * 0.72, 0.036), 0.068)

    palette = {
        "ACCENT": oklch_to_hex(0.60, c_base, H_dom),
        "ACCENT_LIFT": oklch_to_hex(0.71, min(max(c_base * 1.05, 0.038), 0.072), H_dom),
        "ACCENT_TERM": oklch_to_hex(0.64, min(max(c_base * 1.15, 0.042), 0.078), H_dom),
        "ACCENT_LIGHT": oklch_to_hex(0.48, min(max(c_base * 1.10, 0.040), 0.072), H_dom),
    }

    try:
        os.makedirs(cache_dir, mode=0o755, exist_ok=True)
        cache[cache_key] = palette
        if len(cache) > 128:
            # Keep cache compact by trimming oldest entries
            for old_k in list(cache.keys())[:-128]:
                del cache[old_k]
        tmp_file = f"{cache_file}.new.{os.getpid()}"
        with open(tmp_file, "w", encoding="utf-8") as f:
            json.dump(cache, f, indent=2)
        os.replace(tmp_file, cache_file)
    except OSError:
        pass

    return palette


def update_foot_ptys(accent: str, accent_term: str, accent_lift: str) -> None:
    uid = os.getuid()
    seq = (
        f"\033]12;{accent}\007"
        f"\033]4;4;{accent_term}\007"
        f"\033]4;12;{accent_lift}\007"
    ).encode("ascii")

    seen_ptys = set()
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        proc_dir = f"/proc/{entry}"
        try:
            if os.stat(proc_dir).st_uid != uid:
                continue
            with open(f"{proc_dir}/comm", "r", encoding="utf-8", errors="ignore") as f:
                comm = f.read().strip()
            if comm not in ("foot", "footserver"):
                continue
            fd_dir = f"{proc_dir}/fd"
            for fd in os.listdir(fd_dir):
                try:
                    target = os.readlink(f"{fd_dir}/{fd}")
                    if "ptmx" not in target:
                        continue
                    with open(f"{proc_dir}/fdinfo/{fd}", "r", encoding="utf-8", errors="ignore") as fi:
                        for line in fi:
                            if line.startswith("tty-index:"):
                                idx = line.split(":", 1)[1].strip()
                                if idx.isdigit():
                                    seen_ptys.add(f"/dev/pts/{idx}")
                                break
                except OSError:
                    continue
        except OSError:
            continue

    for pts in sorted(seen_ptys):
        try:
            fd = os.open(pts, os.O_WRONLY | os.O_NONBLOCK | os.O_NOCTTY)
            try:
                os.write(fd, seq)
            finally:
                os.close(fd)
        except OSError:
            continue


def http_get_bytes(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    delay = 1.5
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return resp.read()
        except urllib.error.HTTPError as exc:
            if exc.code in (429, 503) and attempt < 3:
                retry_after = exc.headers.get("Retry-After")
                wait_s = float(retry_after) if (retry_after and retry_after.isdigit()) else delay
                time.sleep(min(wait_s, 15.0))
                delay *= 2.0
                continue
            raise


def valid_landscape_image(path: str) -> bool:
    try:
        fmt, w, h = GdkPixbuf.Pixbuf.get_file_info(path)
        return fmt is not None and w >= 1920 and w > h
    except Exception:
        return False


def download_commons_file(file_title: str, dest_path: str) -> None:
    params = urllib.parse.urlencode(
        {
            "action": "query",
            "redirects": "1",
            "titles": file_title,
            "prop": "imageinfo",
            "iiprop": "url|size",
            "iiurlwidth": "2560",
            "format": "json",
        }
    )
    api_url = f"https://commons.wikimedia.org/w/api.php?{params}"
    data = json.loads(http_get_bytes(api_url).decode("utf-8"))
    pages = data.get("query", {}).get("pages", {})
    img_url = None
    for page in pages.values():
        infos = page.get("imageinfo") or []
        if infos:
            info = infos[0]
            img_url = info.get("thumburl") or info.get("url")
            break
    if not img_url:
        raise RuntimeError(f"No image URL returned for {file_title}")

    raw = http_get_bytes(img_url)
    tmp_path = f"{dest_path}.new.{os.getpid()}"
    with open(tmp_path, "wb") as f:
        f.write(raw)
    if not valid_landscape_image(tmp_path):
        os.unlink(tmp_path)
        raise RuntimeError(f"Downloaded image invalid or not >=1920px landscape: {file_title}")
    os.replace(tmp_path, dest_path)


def fetch_curated(dest_dir: str) -> int:
    os.makedirs(dest_dir, exist_ok=True)
    downloaded = 0
    failed = []
    for idx, (filename, title) in enumerate(CURATED_WALLPAPERS):
        dest_path = os.path.join(dest_dir, filename)
        if os.path.isfile(dest_path) and valid_landscape_image(dest_path):
            print(f"SKIP {filename} (already valid)")
            downloaded += 1
            continue
        if idx > 0:
            time.sleep(0.5)
        try:
            download_commons_file(title, dest_path)
            print(f"OK   {filename} <- {title}")
            downloaded += 1
        except Exception as exc:
            print(f"WARN {filename} failed ({exc})", file=sys.stderr)
            failed.append((filename, title))

    if failed:
        for filename, title in FALLBACK_WALLPAPERS:
            if downloaded >= len(CURATED_WALLPAPERS):
                break
            dest_path = os.path.join(dest_dir, filename)
            if os.path.isfile(dest_path) and valid_landscape_image(dest_path):
                downloaded += 1
                continue
            time.sleep(0.5)
            try:
                download_commons_file(title, dest_path)
                print(f"OK   {filename} (fallback) <- {title}")
                downloaded += 1
            except Exception as exc:
                print(f"WARN fallback {filename} failed ({exc})", file=sys.stderr)

    return 0 if downloaded > 0 else 1


def print_palette(palette: dict) -> None:
    for key in DEFAULT_PALETTE:
        print(f"{key}={palette[key]}")


def main() -> int:
    if len(sys.argv) < 2:
        print(
            "Usage: theme-accent.py [--default | extract <path> | update-foot <accent> <term> <lift> | fetch <dir>]",
            file=sys.stderr,
        )
        return 2

    cmd = sys.argv[1]
    if cmd == "--default":
        print_palette(DEFAULT_PALETTE)
        return 0
    if cmd == "extract":
        if len(sys.argv) < 3:
            return 2
        print_palette(extract_palette(sys.argv[2]))
        return 0
    if cmd == "update-foot":
        if len(sys.argv) < 5:
            return 2
        update_foot_ptys(sys.argv[2], sys.argv[3], sys.argv[4])
        return 0
    if cmd == "fetch":
        if len(sys.argv) < 3:
            return 2
        return fetch_curated(sys.argv[2])

    return 2


if __name__ == "__main__":
    raise SystemExit(main())
