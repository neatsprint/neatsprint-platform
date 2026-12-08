#!/usr/bin/env python3
"""Derive the web brand assets from the master icon and logo.

    uv run --with pillow python scripts/brand_assets.py

Inputs (masters, kept in `reference/`):
    reference/neatsprint-logo-new.jpg       square NS tile used for the app icon and the sign-in panel
    reference/neatsprint-app-icon-1024.png  flat NS tile, kept as the high-legibility alternative

Outputs (committed, served by the web app):
    services/neatsprint-web/public/brand/neatsprint-icon.png     512px, rounded corners
    services/neatsprint-web/public/brand/neatsprint-icon-192.png 192px
    services/neatsprint-web/public/brand/neatsprint-logo.png     640px, rounded corners
    services/neatsprint-web/src/app/icon.png                     favicon source (512px)
    services/neatsprint-web/src/app/apple-icon.png               180px

Desktop icons are generated separately with `npx tauri icon <master>`; this script only rebuilds
the tray "paused" badge from the same master so the two never drift:

    services/neatsprint-desktop/src-tauri/icons/paused-32.png
    services/neatsprint-desktop/src-tauri/icons/paused.ico

The composites are not pixel-identical to the masters: the tile is drawn on a white canvas, so the
corners are re-masked to transparency at the same 22.5% radius the artwork uses, and the white
margin around the tile is trimmed first. Re-run this after replacing the master.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
REFERENCE = ROOT / "reference"
WEB = ROOT / "services" / "neatsprint-web"
BRAND = WEB / "public" / "brand"
APP = WEB / "src" / "app"
DESKTOP_ICONS = ROOT / "services" / "neatsprint-desktop" / "src-tauri" / "icons"
RADIUS = 0.225
PAUSE_COLOUR = "#F59E0B"
INK = "#0F172A"


def rounded(image: Image.Image, size: int) -> Image.Image:
    """Resize to a square and mask the corners so the canvas is transparent."""
    canvas = image.convert("RGBA").resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size - 1, size - 1), radius=round(size * RADIUS), fill=255
    )
    canvas.putalpha(mask)
    return canvas


def crop_tile(image: Image.Image) -> Image.Image:
    """Trim the white margin around the logo tile (JPEG masters are not transparent)."""
    grey = image.convert("L").point(lambda value: 255 if value < 240 else 0)
    box = grey.getbbox()
    if box is None:
        return image
    return image.crop(box)


def paused(master: Image.Image, size: int) -> Image.Image:
    """Tray icon while the timer is paused: the mark plus an amber pause badge."""
    canvas = rounded(master, size)
    draw = ImageDraw.Draw(canvas)
    radius = round(size * 0.30)
    centre = size - radius - max(1, round(size * 0.02))
    draw.ellipse(
        (centre - radius, centre - radius, centre + radius, centre + radius),
        fill=PAUSE_COLOUR,
        outline=INK,
        width=max(1, round(size * 0.02)),
    )
    bar_width = max(2, round(size * 0.09))
    bar_height = round(size * 0.30)
    gap = max(1, round(size * 0.07))
    top = centre - bar_height / 2
    left = centre - gap / 2 - bar_width
    for x in (left, centre + gap / 2):
        draw.rounded_rectangle(
            (x, top, x + bar_width, top + bar_height),
            radius=max(1, bar_width // 3),
            fill=INK,
        )
    return canvas


def main() -> None:
    icon_master = crop_tile(Image.open(REFERENCE / "neatsprint-logo-new.jpg"))
    logo_master = Image.open(REFERENCE / "neatsprint-logo-new.jpg")

    BRAND.mkdir(parents=True, exist_ok=True)

    # Tauri keeps whatever alpha the master has, so feed it a masked copy.
    alpha_master = REFERENCE / "neatsprint-app-icon-alpha.png"
    rounded(icon_master, 1024).save(alpha_master, optimize=True)

    for name, size in (
        ("neatsprint-icon.png", 512),
        ("neatsprint-icon-192.png", 192),
        ("neatsprint-logo.png", 640),
    ):
        source = icon_master if name.startswith("neatsprint-icon") else crop_tile(logo_master)
        rounded(source, size).save(BRAND / name, optimize=True)

    rounded(icon_master, 512).save(APP / "icon.png", optimize=True)
    rounded(icon_master, 180).save(APP / "apple-icon.png", optimize=True)

    paused(icon_master, 32).save(DESKTOP_ICONS / "paused-32.png", optimize=True)
    paused(icon_master, 64).save(
        DESKTOP_ICONS / "paused.ico",
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64)],
    )

    for path in (
        [alpha_master]
        + sorted(BRAND.glob("neatsprint-*.png"))
        + [APP / "icon.png", APP / "apple-icon.png"]
        + [DESKTOP_ICONS / "paused-32.png", DESKTOP_ICONS / "paused.ico"]
    ):
        print(f"{path.relative_to(ROOT)}  {path.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
