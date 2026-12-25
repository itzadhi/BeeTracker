#!/usr/bin/env python3
"""Generate all BeeTracker icons, adaptive layers, splash mark, and WebP background.

Sources (kept untouched, excluded from APK via pubspec.yaml):
  assets/brand/source_logo.png
  assets/brand/source_bg.jpg
"""

from __future__ import annotations

from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent.parent
BRAND = ROOT / "assets" / "brand"
RES = ROOT / "android" / "app" / "src" / "main" / "res"

SRC_LOGO = BRAND / "source_logo.png"
SRC_BG = BRAND / "source_bg.jpg"

MIPMAP_SIZES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}


def center_crop_square(img: Image.Image) -> Image.Image:
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    return img.crop((left, top, left + side, top + side))


def extract_white_mark(logo_rgba: Image.Image) -> Image.Image:
    """Extract the bright white script mark from the center circle onto transparent."""
    w, h = logo_rgba.size
    cx, cy = w / 2.0, h / 2.0
    max_r_sq = (min(w, h) * 0.35) ** 2
    pixels = logo_rgba.load()
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out_px = out.load()
    for y in range(h):
        dy = y - cy
        for x in range(w):
            dx = x - cx
            if dx * dx + dy * dy > max_r_sq:
                continue
            r, g, b, a = pixels[x, y]
            if a < 100:
                continue
            lum = int(0.2126 * r + 0.7152 * g + 0.0722 * b)
            # Crisp white script mark (exclude warm orange bokeh glow where R >> B).
            if lum >= 200 and b >= 165:
                out_px[x, y] = (255, 255, 255, 255)
            elif lum >= 165 and b >= 135:
                alpha = int((lum - 165) * 255 / 35)
                out_px[x, y] = (255, 255, 255, min(255, alpha))
    bbox = out.getbbox()
    return out.crop(bbox) if bbox else out


def make_round(img: Image.Image) -> Image.Image:
    size = img.size[0]
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.ellipse((0, 0, size - 1, size - 1), fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(img.convert("RGBA"), (0, 0), mask)
    return out


def place_in_safe_zone(mark: Image.Image, canvas_size: int = 432, safe_ratio: float = 0.42) -> Image.Image:
    """Place the mark centered inside the Android adaptive icon 66% safe zone."""
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    target = int(canvas_size * safe_ratio)
    mw, mh = mark.size
    scale = target / max(mw, mh)
    resized = mark.resize((max(1, int(mw * scale)), max(1, int(mh * scale))), Image.Resampling.LANCZOS)
    ox = (canvas_size - resized.size[0]) // 2
    oy = (canvas_size - resized.size[1]) // 2
    canvas.paste(resized, (ox, oy), resized)
    return canvas


def main() -> None:
    logo = Image.open(SRC_LOGO).convert("RGBA")
    bg = Image.open(SRC_BG).convert("RGB")

    # 1. Tiny optimized WebP dark background (480px long side, quality 80)
    bw, bh = bg.size
    scale = 480 / max(bw, bh)
    bg_small = bg.resize((int(bw * scale), int(bh * scale)), Image.Resampling.LANCZOS)
    bg_webp = BRAND / "app_bg_dark.webp"
    bg_small.save(bg_webp, format="WEBP", quality=80, method=6)
    print(f"Generated {bg_webp.name}: {bg_small.size}, {bg_webp.stat().st_size} bytes")

    # 2. Extract white script mark (clean monochrome silhouette)
    white_mark = extract_white_mark(logo)
    logo_mono_256 = place_in_safe_zone(white_mark, canvas_size=256, safe_ratio=0.68)
    logo_mono_256.save(BRAND / "logo_mono.png", format="PNG", optimize=True)

    # 3. Circular logo mark (256x256)
    logo_sq = center_crop_square(logo)
    logo_256 = logo_sq.resize((256, 256), Image.Resampling.LANCZOS)
    logo_256.save(BRAND / "logo_mark.png", format="PNG", optimize=True)

    # 4. Play Store 512x512 square icon (dark bokeh background + centered logo mark)
    bg_sq = center_crop_square(bg).resize((512, 512), Image.Resampling.RGBA if False else Image.Resampling.LANCZOS).convert("RGBA")
    fg_512 = place_in_safe_zone(white_mark, canvas_size=512, safe_ratio=0.44)
    play_512 = Image.alpha_composite(bg_sq, fg_512)
    play_512.convert("RGB").save(BRAND / "play_store_512.png", format="PNG", optimize=True)

    # 5. Adaptive icon layers (generic drawable + ALL density-specific folders so
    # Android never falls back to a stale density-qualified bee icon!)
    drawable_dir = RES / "drawable"
    drawable_dir.mkdir(parents=True, exist_ok=True)
    adaptive_bg = center_crop_square(bg).resize((432, 432), Image.Resampling.LANCZOS)
    adaptive_bg.save(drawable_dir / "ic_launcher_background.png", format="PNG", optimize=True)
    adaptive_fg = place_in_safe_zone(white_mark, canvas_size=432, safe_ratio=0.38)
    adaptive_fg.save(drawable_dir / "ic_launcher_foreground.png", format="PNG", optimize=True)
    adaptive_fg.save(drawable_dir / "ic_launcher_monochrome.png", format="PNG", optimize=True)

    density_fg_sizes = {
        "mdpi": 108,
        "hdpi": 162,
        "xhdpi": 216,
        "xxhdpi": 324,
        "xxxhdpi": 432,
    }
    for density, fg_px in density_fg_sizes.items():
        ddir = RES / f"drawable-{density}"
        ddir.mkdir(parents=True, exist_ok=True)
        fg_scaled = adaptive_fg.resize((fg_px, fg_px), Image.Resampling.LANCZOS)
        fg_scaled.save(ddir / "ic_launcher_foreground.png", format="PNG", optimize=True)
        fg_scaled.save(ddir / "ic_launcher_monochrome.png", format="PNG", optimize=True)

    # 6. Notification small icon (96x96 white-only silhouette)
    notif_icon = place_in_safe_zone(white_mark, canvas_size=96, safe_ratio=0.72)
    notif_icon.save(drawable_dir / "ic_stat_beetracker.png", format="PNG", optimize=True)

    # 7. Legacy square and round mipmap icons
    for density, px in MIPMAP_SIZES.items():
        mdir = RES / f"mipmap-{density}"
        mdir.mkdir(parents=True, exist_ok=True)
        sq = play_512.resize((px, px), Image.Resampling.LANCZOS)
        sq.convert("RGB").save(mdir / "ic_launcher.png", format="PNG", optimize=True)
        rd = make_round(logo_sq.resize((px, px), Image.Resampling.LANCZOS))
        rd.save(mdir / "ic_launcher_round.png", format="PNG", optimize=True)

    # 8. Adaptive icon XMLs (with monochrome themed-icon layer for Android 13+)
    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
"""
    (anydpi / "ic_launcher.xml").write_text(xml, encoding="utf-8")
    (anydpi / "ic_launcher_round.xml").write_text(xml, encoding="utf-8")

    # 9. Native splash icon (centered white mark on transparent for Android 12+ splash)
    splash_mark = place_in_safe_zone(white_mark, canvas_size=288, safe_ratio=0.52)
    splash_mark.save(drawable_dir / "ic_splash_mark.png", format="PNG", optimize=True)

    print("All brand assets generated successfully.")


if __name__ == "__main__":
    main()
