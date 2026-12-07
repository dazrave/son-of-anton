#!/usr/bin/env python3
"""Draw the Son of Anton icon: a green network of linked dots on a dark tile.

Writes windows/icon.ico (several sizes) and linux/son-of-anton.png.
Run it again after changing the drawing:  python3 windows/make-icon.py
Needs Pillow (pip install pillow).
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ICO = ROOT / "windows" / "icon.ico"
PNG = ROOT / "linux" / "son-of-anton.png"
ICO_SIZES = (16, 24, 32, 48, 64, 128, 256)
BIG = 1024

TILE = (6, 14, 8, 255)
GREEN = (0, 255, 65, 255)
SOFT = (0, 150, 45, 255)
NODES = ((0.50, 0.30), (0.28, 0.66), (0.72, 0.66))
CENTRE = (0.50, 0.54)


def scaled(point, size):
    return (point[0] * size, point[1] * size)


def draw_links(draw, size):
    width = int(size * 0.035)
    for node in NODES:
        draw.line([scaled(CENTRE, size), scaled(node, size)], fill=SOFT, width=width)
    for a, b in ((0, 1), (1, 2), (2, 0)):
        draw.line([scaled(NODES[a], size), scaled(NODES[b], size)], fill=SOFT, width=width)


def draw_dot(draw, size, point, radius, colour):
    x, y = scaled(point, size)
    r = radius * size
    draw.ellipse([x - r, y - r, x + r, y + r], fill=colour)


def draw_glow(size):
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    for node in NODES + (CENTRE,):
        draw_dot(glow_draw, size, node, 0.11, (0, 255, 65, 130))
    return glow.filter(ImageFilter.GaussianBlur(size * 0.03))


def draw_master():
    image = Image.new("RGBA", (BIG, BIG), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle([0, 0, BIG - 1, BIG - 1], radius=int(BIG * 0.2), fill=TILE)
    draw_links(draw, BIG)
    image = Image.alpha_composite(image, draw_glow(BIG))
    draw = ImageDraw.Draw(image)
    for node in NODES:
        draw_dot(draw, BIG, node, 0.075, GREEN)
    draw_dot(draw, BIG, CENTRE, 0.105, GREEN)
    draw_dot(draw, BIG, CENTRE, 0.045, TILE)
    return image


def main():
    master = draw_master()
    master.resize((256, 256), Image.LANCZOS).save(PNG)
    master.save(ICO, format="ICO", sizes=[(s, s) for s in ICO_SIZES])
    print(f"wrote {ICO} and {PNG}")


if __name__ == "__main__":
    main()
