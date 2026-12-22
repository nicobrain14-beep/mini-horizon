"""Number plates of the game's own state: the car series came with Michigan, Texas and California plates. Repaints the
names and stickers in the shared plate texture (drawn upside down there, as the models read it), once.

    python3 tools/cars/build_plates.py
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
PATH = os.path.join(ROOT, 'assets', 'models', 'cars', 'shared', 'Numberplates_Misk_U_baseColor.png')
FONT = os.path.join(ROOT, 'assets', 'fonts', 'BarlowCondensed-%s.ttf')
K = 4
ROWS = [(8, 32), (36, 60), (67, 91), (100, 124)]                       # in the file, top to bottom (each one upside down)
NAMES = [('VALLE ALTO', '#7a1140', '#e8357c'), ('SAN LUCERO', '#1b4f9c', '#f0a51e'), ('HORIZONTE', '#c4252b', '#1f8f8a'), ('TLACOTAL', '#1c7a4b', '#7a1140')]


def text(size, s, color, weight='ExtraBoldItalic', outline=None):
    w, h = size[0] * K, size[1] * K
    im = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    n = h
    while True:
        f = ImageFont.truetype(FONT % weight, n)
        b = f.getbbox(s)
        if b[2] - b[0] <= w * .96 and b[3] - b[1] <= h * .8: break
        n -= 2
    d.text(((w - b[2] + b[0]) / 2 - b[0], (h - b[3] + b[1]) / 2 - b[1]), s, font=f, fill=color, stroke_width=0 if outline is None else 3, stroke_fill=outline)
    return im.resize(size, Image.LANCZOS)


im = Image.open(PATH).convert('RGBA')
im.paste((255, 255, 255, 0), (0, 4, 512, 128))
for (y0, y1), (name, ink, badge) in zip(ROWS, NAMES):
    h = y1 - y0
    for x, w, s, c, bg, out in ((8, 46, 'MX', '#ffffff', badge, None), (60, 142, name, ink, None, None), (203, 46, '%02d' % (26 + ROWS.index((y0, y1))), '#111111', '#f6d23a', None),
                                (264, 46, 'MX', '#111111', '#ffffff', None), (316, 142, name, '#ffffff', None, None), (458, 48, '27', '#111111', '#ffffff', None)):
        x1 = min(x + w, 512)
        patch = Image.new('RGBA', (x1 - x, h), (255, 255, 255, 0))
        if bg:
            ImageDraw.Draw(patch).rounded_rectangle([1, 1, x1 - x - 2, h - 2], 3, fill=bg)
        patch.alpha_composite(text((x1 - x, h), s, c, 'ExtraBoldItalic'))
        im.paste(patch.transpose(Image.FLIP_TOP_BOTTOM), (x, y0))
im.save(PATH)
