"""Draw the addon icon: a list of auctions with yours in front.

Run: uv run --with pillow python3 assets/make_icon.py
Writes assets/avatar-1024.png, assets/avatar.png (400) and media/icon.tga (64).
"""
import pathlib

from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
N = 2048  # drawn large, scaled down for smooth edges
U = N / 400
BORDER, BG = (196, 151, 70), (29, 33, 41)
GOLD, DARK, TEAL, LIGHT = (226, 177, 88), (29, 33, 41), (88, 190, 182), (229, 231, 224)

img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
d = ImageDraw.Draw(img)


def box(x0, y0, x1, y1, r, fill):
    d.rounded_rectangle([x0 * U, y0 * U, x1 * U, y1 * U], r * U, fill=fill)


box(0, 0, 399.8, 399.8, 48, BORDER)
box(11, 11, 389, 389, 38, BG)
# the front listing, wider than the rest, with an up arrow
box(44, 64, 356, 164, 22, GOLD)
d.polygon([(x * U, y * U) for x, y in [(100, 84), (136, 122), (112, 122), (112, 146), (88, 146), (88, 122), (64, 122)]], fill=DARK)
box(166, 103, 326, 125, 11, DARK)
# the ones behind it
box(74, 190, 326, 254, 18, TEAL)
box(74, 278, 326, 342, 18, LIGHT)

for size, path in [(1024, "assets/avatar-1024.png"), (400, "assets/avatar.png"), (64, "media/icon.tga")]:
    img.resize((size, size), Image.LANCZOS).save(ROOT / path)
