#!/usr/bin/env python3
"""Captioned App Store screens: a headline over each screenshot from make.sh.

    tools/screenshots/compose.py iphone|ipad|mac <Outfit.ttf>

Reads AppStore/screenshots/<device>/ and writes the finished screens, in
upload order, to AppStore/screenshots/store/<device>/. Needs Pillow, and the
Outfit font (github.com/google/fonts, ofl/outfit), drawn at semibold.
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2] / "AppStore/screenshots"
SCALE = 2
BACKGROUND, TEXT, BEZEL = (20, 20, 20), (238, 236, 232), (62, 62, 66)

CAPTIONS = {
    "day": "Your whole day\non one page.",
    "week": "Zoom out\nto your week.",
    "month": "Then see\nthe whole month.",
    "session": "Focus in\ntimed sessions.",
    "planner": "A plan built around\nyour calendar.",
}

# Canvas, text size, top margin, gap under the text, bottom margin, bezel,
# corner radius, and the status bar and home indicator to trim off.
DEVICES = {
    "iphone": ((1320, 2868), 112, 150, 150, 120, 18, 132, (150, 78)),
    "ipad": ((2064, 2752), 150, 190, 190, 150, 22, 60, (70, 0)),
    "mac": ((2880, 1800), 104, 110, 110, 110, 3, 24, (0, 0)),
}


def compose(shot, caption, device, font_path):
    (W, H), size, margin, gap, bottom, bezel, radius, (trim_top, trim_bottom) = DEVICES[device]
    s = SCALE
    image = Image.open(shot).convert("RGB")
    if device == "ipad":
        # The window's resize mark, in the bottom right corner.
        w, h = image.size
        ImageDraw.Draw(image).polygon([(w, h - 90), (w, h), (w - 90, h)], fill=image.getpixel((10, 5)))
    if trim_top or trim_bottom:
        # Trim the system's furniture, then give the corners room again.
        pad = 65
        image = image.crop((0, trim_top, image.width, image.height - trim_bottom))
        padded = Image.new("RGB", (image.width, image.height + 2 * pad), image.getpixel((10, 5)))
        padded.paste(image, (0, pad))
        image = padded

    canvas = Image.new("RGB", (W * s, H * s), BACKGROUND)
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype(font_path, size * s)
    try:
        font.set_variation_by_axes([600])
    except OSError:
        pass  # A fixed-weight Outfit file: use it as it is.
    lines = [caption.replace("\n", " ")] if device == "mac" else caption.split("\n")
    y, line_height = margin * s, int(size * 1.087 * s)
    for line in lines:
        draw.text(((W * s - draw.textlength(line, font=font)) / 2, y), line, font=font, fill=TEXT)
        y += line_height
    top = margin * s + line_height * (len(lines) - 1) + sum(font.getmetrics()) + gap * s

    b, r = bezel * s, radius * s
    room = H * s - bottom * s - top - 2 * b
    w = min((W - 240) * s, int(room * image.width / image.height))
    h = int(w * image.height / image.width)
    x = (W * s - w) // 2
    draw.rounded_rectangle([x - b, top - b, x + w + b, top + h + b], radius=r + b, fill=BEZEL)
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], radius=r, fill=255)
    canvas.paste(image.resize((w, h), Image.LANCZOS), (x, top), mask)
    return canvas.resize((W, H), Image.LANCZOS)


def main():
    device, font_path = sys.argv[1], sys.argv[2]
    out = ROOT / "store" / device
    out.mkdir(parents=True, exist_ok=True)
    for shot in sorted((ROOT / device).glob("[0-9]-*.png")):
        number, page = shot.stem.split("-", 1)
        if page in CAPTIONS:
            compose(shot, CAPTIONS[page], device, font_path).save(out / f"0{number}-{page}.png")
            print(out / f"0{number}-{page}.png")


if __name__ == "__main__":
    main()
