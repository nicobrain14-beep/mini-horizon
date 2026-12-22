"""Textures of the game's own Mexican houses (assets/shaders/casa.gdshader), all of them shared by every house:
- casas_albedo.jpg / casas_normal.webp: seven real materials (Poly Haven, CC0) one above the other, imported as arrays
  (0 plaster, 1 clay roof tiles, 2 brick, 3 dressed stone, 4 planks, 5 concrete, 6 old plaster); normal: rgb, a = roughness;
- rotulos.png: 32 hand-painted shop signs (4 across, 8 down), drawn here with fonts under the SIL Open Font License;
- murales.jpg: 4 murals (2 across, 2 down) for blank side walls, drawn here.

    python3 tools/buildings/build_casas_textures.py <folder with name_diff/nor_gl/rough .jpg> <folder with fonts>
"""
import math, os, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'textures', 'casas')
SRC, FONTS = sys.argv[1], sys.argv[2]
LAYERS = ['painted_plaster_wall', 'clay_roof_tiles_02', 'red_brick_03', 'white_sandstone_blocks_02', 'brown_planks_03', 'concrete_wall_008', 'rough_plaster_03']
MEAN = {0: (224, 224, 224), 1: (176, 98, 62), 2: (158, 92, 70), 3: (196, 184, 168), 4: (150, 140, 128), 5: (150, 149, 145)}   # average colour of each layer (paint goes over white plaster)
N = 1024


def arrays():
    alb, nrm = Image.new('RGB', (N, N * len(LAYERS))), Image.new('RGBA', (N, N * len(LAYERS)))
    for i, n in enumerate(LAYERS):
        im = np.asarray(Image.open(f'{SRC}/{n}_diff.jpg').convert('RGB').resize((N, N), Image.LANCZOS)).astype(float)
        if i in MEAN:
            im = im / im.reshape(-1, 3).mean(0) * np.array(MEAN[i])
        alb.paste(Image.fromarray(np.clip(im, 0, 255).astype('uint8')), (0, i * N))
        nor = Image.open(f'{SRC}/{n}_nor_gl.jpg').convert('RGB').resize((N, N), Image.LANCZOS)
        nor.putalpha(Image.open(f'{SRC}/{n}_rough.jpg').convert('L').resize((N, N), Image.LANCZOS))
        nrm.paste(nor, (0, i * N))
    alb.save(f'{OUT}/casas_albedo.jpg', quality=90)
    nrm.save(f'{OUT}/casas_normal.webp', quality=88, exact=True)


# (name, line under it, font, background, letters, shade of the letters)
SIGNS = [
    ('ABARROTES', 'La Esperanza', 'AlfaSlabOne', '#f3e6c4', '#c4252b', '#1c3f7a'), ('TORTILLERÍA', 'El Comal de Oro', 'Lobster', '#f7d34a', '#a51f24', '#ffffff'),
    ('FARMACIA', 'San Lucero', 'Anton', '#ffffff', '#1c7a4b', '#0e3f2a'), ('PANADERÍA', 'El Trigal', 'Pacifico', '#5b3216', '#f6d9a0', '#2a1407'),
    ('TAQUERÍA', 'Los Compadres', 'Bangers', '#d8222a', '#ffe14a', '#5a0a0d'), ('CARNICERÍA', 'La Sierra', 'AlfaSlabOne', '#ffffff', '#c01f28', '#e9b7b7'),
    ('Papelería', 'Copias · Regalos · Útiles', 'Shrikhand', '#2a5fb0', '#ffe25c', '#122d5c'), ('FERRETERÍA', 'El Tornillo', 'Anton', '#f0a51e', '#1b1b1b', '#ffffff'),
    ('MISCELÁNEA', 'Doña Toña', 'BowlbyOneSC', '#1f8f8a', '#fff4d8', '#0c4744'), ('FONDA LUPITA', 'Comida corrida', 'Lobster', '#e8447a', '#ffffff', '#7c123a'),
    ('Estética', 'Uñas · Cortes · Tintes', 'Pacifico', '#f6d5e4', '#a02a7a', '#ffffff'), ('TALLER', 'Mecánico · Frenos · Afinación', 'BowlbyOneSC', '#ece7da', '#1f3c88', '#c9332c'),
    ('VULCANIZADORA', '24 horas', 'Anton', '#ffffff', '#111111', '#d92525'), ('JUGOS', 'Licuados y tortas', 'Chango', '#ff8a1f', '#ffffff', '#7a3300'),
    ('Paletería', 'La Flor del Valle', 'Pacifico', '#ffffff', '#e5357e', '#7fd0e8'), ('MARISCOS', 'El Faro', 'Bangers', '#1583b8', '#ffffff', '#0a3d5c'),
    ('ZAPATERÍA', 'El Paso Firme', 'AlfaSlabOne', '#3a2a22', '#e8c27a', '#120b07'), ('RECAUDERÍA', 'Frutas y verduras', 'Lobster', '#3f9b3a', '#fff6cf', '#174815'),
    ('LAVANDERÍA', 'La Espuma', 'Chango', '#bfe6f5', '#1b5fa5', '#ffffff'), ('CERRAJERÍA', 'Llaves al instante', 'Anton', '#f7d530', '#1a1a1a', '#ffffff'),
    ('BARBERÍA', 'Don Chema', 'Rye', '#1a1f2b', '#f0e3c8', '#b3262b'), ('PULQUERÍA', 'La Última y Nos Vamos', 'Sancreek', '#2e7d57', '#ffe9a8', '#0e3a26'),
    ('POLLOS', 'Asados al carbón', 'Bangers', '#ffd21f', '#d42020', '#ffffff'), ('Nevería', 'El Volcán', 'Shrikhand', '#fbe9f0', '#2f9bb8', '#f08cb0'),
    ('FLORERÍA', 'Azucena', 'Lobster', '#f4efe2', '#3f7d3a', '#e58fb0'), ('VETERINARIA', 'Patitas', 'BowlbyOneSC', '#ffffff', '#2f8f6b', '#f0a530'),
    ('CAFÉ', 'La Barranca', 'Rye', '#4a2b1a', '#f3dfb8', '#1f0f07'), ('HOTEL PLAZA', 'Cuartos con vista', 'Sancreek', '#6b1f2a', '#f5dc9c', '#2c090e'),
    ('LIBRERÍA', 'El Farol', 'Rye', '#1d4b3e', '#f6e7bf', '#0a221c'), ('LLANTERA', 'El Rodado', 'Bangers', '#111418', '#ff9d1c', '#c22222'),
    ('REFACCIONES', 'Horizonte', 'Anton', '#d9222a', '#ffffff', '#5e0a0f'), ('DULCERÍA', 'La Piñata', 'Chango', '#f04f9c', '#fff27a', '#8a1650'),
]


def font(name, size):
    return ImageFont.truetype(f'{FONTS}/{name}-Regular.ttf', size)


def fit(name, text, w, h):
    s = h
    while s > 8:
        f = font(name, s)
        b = f.getbbox(text)
        if b[2] - b[0] <= w and b[3] - b[1] <= h:
            return f, b
        s -= 2
    return f, b


def rotulos():
    W, H, K = 512, 128, 2                      # one sign, and how much bigger it is drawn
    sheet = Image.new('RGB', (W * 4, H * 8))
    rnd = random.Random(7)
    for i, (name, sub, fnt, bg, ink, shade) in enumerate(SIGNS):
        w, h = W * K, H * K
        im = Image.new('RGB', (w, h), bg)
        d = ImageDraw.Draw(im)
        style = i % 4
        if style == 0:
            d.rectangle([10, 10, w - 11, h - 11], outline=ink, width=8)
            d.rectangle([24, 24, w - 25, h - 25], outline=shade, width=3)
        elif style == 1:
            d.rectangle([0, h - 26, w, h], fill=ink)
            d.rectangle([0, h - 36, w, h - 30], fill=shade)
        elif style == 2:
            for x in range(-h, w, 64):          # rays behind the name
                d.polygon([(w // 2, h * 1.6), (x * 1.6 - w * .3, -10), (x * 1.6 - w * .3 + 46, -10)], fill=tuple(int(a * .88 + b * .12) for a, b in zip(im.getpixel((0, 0)), Image.new('RGB', (1, 1), ink).getpixel((0, 0)))))
        else:
            d.rectangle([0, 0, w, 16], fill=ink)
            d.rectangle([0, h - 16, w, h], fill=ink)
        f, b = fit(fnt, name, w * .86, h * .5)
        x, y = (w - (b[2] - b[0])) // 2 - b[0], int(h * .10 + (h * .54 - (b[3] - b[1])) / 2) - b[1]
        for o in range(9, 0, -1):
            d.text((x + o, y + o), name, font=f, fill=shade)
        d.text((x, y), name, font=f, fill=ink)
        f2, b2 = fit('Lobster' if fnt in ('Anton', 'AlfaSlabOne', 'Rye', 'Bangers') else 'Anton', sub, w * .7, h * .17)
        d.text(((w - (b2[2] - b2[0])) // 2 - b2[0], int(h * .7) - b2[1]), sub, font=f2, fill=shade if style != 1 else ink)
        a = np.asarray(im.resize((W, H), Image.LANCZOS)).astype(float)
        g = np.random.default_rng(i)            # sun-bleached, brush marks, a little dirt
        low = np.asarray(Image.fromarray((g.random((9, 33)) * 255).astype('uint8')).resize((W, H), Image.BICUBIC)).astype(float) / 255
        brush = np.asarray(Image.fromarray((g.random((H, 24)) * 255).astype('uint8')).resize((W, H), Image.BICUBIC)).astype(float) / 255
        a = a * (0.86 + 0.14 * low[..., None]) * (0.95 + 0.05 * brush[..., None]) + 10
        sheet.paste(Image.fromarray(np.clip(a, 0, 255).astype('uint8')), ((i % 4) * W, (i // 4) * H))
    sheet.save(f'{OUT}/rotulos.jpg', quality=92)


def murales():
    W, H, K = 1024, 512, 2
    w, h = W * K, H * K
    sheet = Image.new('RGB', (W * 2, H * 2))

    def canvas(c):
        im = Image.new('RGB', (w, h), c)
        return im, ImageDraw.Draw(im)

    def rays(d, cx, cy, n, a, b, r=4000):
        for k in range(n):
            t = math.tau * k / n
            d.polygon([(cx, cy), (cx + r * math.cos(t), cy + r * math.sin(t)), (cx + r * math.cos(t + math.pi / n), cy + r * math.sin(t + math.pi / n))], fill=b if k % 2 else a)

    def flower(d, x, y, r, col, mid, n=8, rot=0.0):
        for k in range(n):
            t = math.tau * k / n + rot
            px, py = x + math.cos(t) * r * .62, y + math.sin(t) * r * .62
            d.ellipse([px - r * .36, py - r * .36, px + r * .36, py + r * .36], fill=col)
        d.ellipse([x - r * .34, y - r * .34, x + r * .34, y + r * .34], fill=mid)

    # 1: the volcano, the sun and the agave fields
    im, d = canvas('#f6b13c')
    rays(d, w * .5, h * .52, 26, '#f6b13c', '#f08a2c')
    d.ellipse([w * .5 - 300, h * .52 - 300, w * .5 + 300, h * .52 + 300], fill='#fbe7a1')
    d.polygon([(w * .12, h * .8), (w * .42, h * .24), (w * .47, h * .27), (w * .53, h * .24), (w * .58, h * .27), (w * .9, h * .8)], fill='#5b2a6e')
    d.polygon([(w * .345, h * .38), (w * .42, h * .24), (w * .47, h * .27), (w * .53, h * .24), (w * .58, h * .27), (w * .655, h * .38), (w * .6, h * .36), (w * .55, h * .45), (w * .5, h * .37), (w * .44, h * .46), (w * .4, h * .36)], fill='#ffffff')
    d.rectangle([0, h * .78, w, h], fill='#1f6f6b')
    for row in range(3):
        for k in range(9 - row):
            x, y = w * (k + .5 * (row % 2) + .3) / (8 - row * .8), h * (.84 + row * .085)
            s = 70 + row * 46
            for a in range(-4, 5):
                t = math.radians(-90 + a * 19)
                d.polygon([(x - 13, y), (x + 13, y), (x + s * math.cos(t), y + s * math.sin(t))], fill=['#6fc3a4', '#3f9c86'][(a + 4) % 2])
    sheet.paste(im.resize((W, H), Image.LANCZOS), (0, 0))
    # 2: a hummingbird among flowers
    im, d = canvas('#123c66')
    rays(d, w * .3, h * .5, 40, '#123c66', '#154775')
    rnd = random.Random(3)
    for k in range(46):
        x, y = rnd.uniform(0, w), rnd.choice([rnd.uniform(0, h * .2), rnd.uniform(h * .74, h)])
        flower(d, x, y, rnd.uniform(60, 130), rnd.choice(['#e8357c', '#ff8a2b', '#ffd23f', '#ffffff', '#c4309e']), rnd.choice(['#7a1140', '#ffdf6b', '#c4362b']), rnd.choice([6, 8, 9]), rnd.random())
    bx, by = w * .5, h * .5
    d.polygon([(bx - 40, by - 30), (bx - 420, by - 300), (bx - 340, by - 120), (bx - 380, by - 40), (bx - 60, by + 60)], fill='#1fb89a')
    d.polygon([(bx - 20, by - 40), (bx - 220, by - 400), (bx - 60, by - 330), (bx + 60, by - 60)], fill='#37d6b0')
    d.polygon([(bx + 180, by - 90), (bx - 60, by - 90), (bx - 420, by + 280), (bx - 250, by + 250), (bx - 210, by + 330), (bx + 40, by + 130), (bx + 200, by + 20)], fill='#0f8f7e')
    d.ellipse([bx + 80, by - 170, bx + 290, by + 40], fill='#12a48f')
    d.polygon([(bx + 60, by + 90), (bx + 120, by - 60), (bx + 270, by - 10), (bx + 190, by + 60)], fill='#e8357c')
    d.polygon([(bx + 270, by - 92), (bx + 640, by - 150), (bx + 274, by - 62)], fill='#101418')
    d.ellipse([bx + 196, by - 112, bx + 232, by - 76], fill='#ffffff')
    d.ellipse([bx + 206, by - 104, bx + 228, by - 82], fill='#101418')
    sheet.paste(im.resize((W, H), Image.LANCZOS), (W, 0))
    # 3: VALLE ALTO, big letters over hills
    im, d = canvas('#f2e8cf')
    for k, c in enumerate(['#f08a2c', '#e4572e', '#b5305c', '#6a2c70', '#2b2d6e']):
        pts = [(0, h)] + [(x, h * (.34 + k * .13) + 60 * math.sin(x / (170 + 40 * k) + k * 1.7) + 26 * math.sin(x / 71 + k)) for x in range(0, w + 20, 20)] + [(w, h)]
        d.polygon(pts, fill=c)
    d.ellipse([w * .72, h * .07, w * .72 + 260, h * .07 + 260], fill='#e4572e')
    for txt, y, sz in (('VALLE', .30, .36), ('ALTO', .62, .32)):
        f, b = fit('Shrikhand', txt.title(), w * .7, h * sz)
        x = (w - b[2] + b[0]) // 2 - b[0]
        for o in range(16, 0, -1):
            d.text((x + o, h * y + o - b[1] - 60), txt.title(), font=f, fill='#2b2d6e')
        d.text((x, h * y - b[1] - 60), txt.title(), font=f, fill='#fff6e0')
    sheet.paste(im.resize((W, H), Image.LANCZOS), (0, H))
    # 4: a woven pattern (grecas) with a big flower
    im, d = canvas('#c0262d')
    cols = ['#f6b13c', '#1f8f8a', '#ffffff', '#e8357c', '#123c66']
    for r in range(8):
        y0 = h * r / 8
        c = cols[r % len(cols)]
        for x in range(0, w, 128):
            if r % 2:
                d.polygon([(x, y0 + h / 8), (x + 64, y0), (x + 128, y0 + h / 8)], fill=c)
                d.polygon([(x + 32, y0 + h / 8), (x + 64, y0 + h / 16), (x + 96, y0 + h / 8)], fill='#c0262d')
            else:
                d.rectangle([x, y0 + 18, x + 88, y0 + 40], fill=c)
                d.rectangle([x + 66, y0 + 18, x + 88, y0 + 100], fill=c)
                d.rectangle([x + 28, y0 + 78, x + 88, y0 + 100], fill=c)
                d.rectangle([x + 28, y0 + 58, x + 48, y0 + 100], fill=c)
    d.ellipse([w * .5 - 420, h * .5 - 420, w * .5 + 420, h * .5 + 420], fill='#123c66')
    for r, c, m, n in ((400, '#e8357c', '#f6b13c', 14), (270, '#ff8a2b', '#ffd23f', 12), (170, '#ffd23f', '#7a1140', 10)):
        flower(d, w * .5, h * .5, r, c, m, n)
    sheet.paste(im.resize((W, H), Image.LANCZOS), (W, H))
    a = np.asarray(sheet).astype(float)
    g = np.random.default_rng(1)
    low = np.asarray(Image.fromarray((g.random((40, 80)) * 255).astype('uint8')).resize(sheet.size, Image.BICUBIC)).astype(float)[..., None] / 255
    Image.fromarray(np.clip(a * (0.91 + 0.09 * low) + 8, 0, 255).astype('uint8')).save(f'{OUT}/murales.jpg', quality=90)


arrays()
rotulos()
murales()
