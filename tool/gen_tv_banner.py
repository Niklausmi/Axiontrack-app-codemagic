#!/usr/bin/env python3
"""Generate Android TV banner artwork for Axion Track.

The TV launcher requires an `android:banner` drawable. Google Play TV expects
320x180 at xhdpi; we render that plus the other densities from the same
description so the banner stays crisp on larger panels.

Run from anywhere:

    python tool/gen_tv_banner.py

Re-run after changing the palette below. Output lands in
android/app/src/main/res/drawable*/tv_banner.png.
"""

import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

# ── Brand palette (mirrors AppColors in lib/utils/theme.dart) ─────────────────
NAVY_TOP = (9, 17, 34)
NAVY_BOTTOM = (4, 9, 19)
ELECTRIC_BLUE = (23, 105, 255)
CYAN = (38, 198, 255)
WHITE = (255, 255, 255)
MUTED = (124, 140, 173)
TAGLINE = (163, 177, 204)
RULE = (31, 45, 72)

# density bucket -> (width, height). xhdpi is the leanback/Play TV standard.
DENSITIES = {
    "mdpi": (160, 90),
    "hdpi": (240, 135),
    "xhdpi": (320, 180),
    "xxhdpi": (480, 270),
    "xxxhdpi": (640, 360),
}

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(REPO, "android", "app", "src", "main", "res")

FONT_CANDIDATES = {
    "bold": [
        r"C:\Windows\Fonts\arialbd.ttf",
        r"C:\Windows\Fonts\segoeuib.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    ],
    "regular": [
        r"C:\Windows\Fonts\arial.ttf",
        r"C:\Windows\Fonts\segoeui.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ],
}


def load_font(kind, size):
    size = max(6, int(round(size)))
    for path in FONT_CANDIDATES[kind]:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    raise SystemExit(f"No {kind} font found; tried {FONT_CANDIDATES[kind]}")


def lerp(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def vertical_gradient(size, c0, c1):
    """RGB image of `size` filled with a vertical c0 → c1 gradient."""
    w, h = size
    strip = Image.new("RGB", (1, h))
    px = strip.load()
    for y in range(h):
        px[0, y] = lerp(c0, c1, y / max(1, h - 1))
    return strip.resize((w, h))


def draw_mark(img, cx, cy, size):
    """The two-tone 'A' pin-mark from the splash screen.

    Geometry mirrors _TrianglePainter in lib/main.dart: two mirrored wedges
    that read as an 'A' with the crossbar left open. Each wedge is filled
    with a vertical electricBlue → cyan gradient by compositing a gradient
    through the polygon's own alpha mask.
    """
    w = float(size)
    h = size * 0.86
    top, bot = cy - h / 2.0, cy + h / 2.0
    inset = h * 0.24

    wedges = [
        # left wedge: apex at top centre, kicking out to the lower left
        [(cx, top), (cx - w * 0.21, top + inset), (cx - w / 2, bot),
         (cx - w * 0.19, bot), (cx - w * 0.04, top + h * 0.32)],
        # right wedge: mirror of the left
        [(cx, top), (cx + w * 0.21, top + inset), (cx + w / 2, bot),
         (cx + w * 0.19, bot), (cx + w * 0.04, top + h * 0.32)],
    ]

    iw, ih = img.size
    grad = vertical_gradient((iw, ih), ELECTRIC_BLUE, CYAN)

    for wedge in wedges:
        mask = Image.new("L", (iw, ih), 0)
        ImageDraw.Draw(mask).polygon(wedge, fill=255)
        img.paste(grad, (0, 0), mask)


def draw_spaced(draw, xy, text, font, fill, spacing):
    """Draw `text` with manual letter spacing. Returns the total width."""
    x, y = xy
    for ch in text:
        draw.text((x, y), ch, font=font, fill=fill)
        x += draw.textlength(ch, font=font) + spacing
    return x - xy[0] - spacing


def render(w, h):
    img = vertical_gradient((w, h), NAVY_TOP, NAVY_BOTTOM).convert("RGBA")

    # Soft blue glow behind the mark.
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    r = h * 0.42
    gcx, gcy = w * 0.155, h * 0.5
    ImageDraw.Draw(glow).ellipse((gcx - r, gcy - r, gcx + r, gcy + r),
                                 fill=(*ELECTRIC_BLUE, 90))
    glow = glow.filter(ImageFilter.GaussianBlur(r * 0.42))
    img = Image.alpha_composite(img, glow)

    draw_mark(img, w * 0.155, h * 0.5, h * 0.60)

    # ── Type ──
    draw = ImageDraw.Draw(img)
    pad = w * 0.055
    text_left = w * 0.155 + h * 0.30 + w * 0.035

    font_axion = load_font("bold", h * 0.30)
    font_track = load_font("bold", h * 0.150)
    font_tech = load_font("regular", h * 0.068)
    font_tag = load_font("regular", h * 0.080)

    axion_y = h * 0.20
    draw.text((text_left, axion_y), "AXION", font=font_axion, fill=WHITE)

    # "TRACK" tucked beside AXION in electric blue, letter-spaced.
    track_x = text_left + draw.textlength("AXION", font=font_axion) + h * 0.085
    draw_spaced(draw, (track_x, h * 0.285), "TRACK", font_track, ELECTRIC_BLUE, h * 0.032)

    draw_spaced(draw, (text_left, h * 0.545), "TECHNOLOGY", font_tech, MUTED, h * 0.036)

    rule_y = h * 0.685
    draw.line((text_left, rule_y, w - pad, rule_y), fill=RULE, width=max(1, int(h * 0.009)))
    draw_spaced(draw, (text_left, rule_y + h * 0.065), "Track Smarter.  Move Safer.",
                font_tag, TAGLINE, h * 0.010)

    return img.convert("RGB")


def main():
    for density, (w, h) in DENSITIES.items():
        folder = "drawable" if density == "mdpi" else f"drawable-{density}"
        out_dir = os.path.join(RES, folder)
        os.makedirs(out_dir, exist_ok=True)
        path = os.path.join(out_dir, "tv_banner.png")
        render(w, h).save(path, "PNG", optimize=True)
        print(f"wrote {os.path.relpath(path, REPO)}  ({w}x{h})")


if __name__ == "__main__":
    main()