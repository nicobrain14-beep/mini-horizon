"""Resizes every model texture under assets/models to power-of-two sides (64-1024): VRAM compression and mipmaps
work best that way (and memory is not wasted on padding). UVs are 0-1, so the models need no change.
usage: python3 tools/buildings/pot_textures.py [folder]"""
import glob, math, os, sys
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MAX_SIDE = 1024


def pot(n: int) -> int:
    return int(min(MAX_SIDE, max(64, 2 ** round(math.log2(max(n, 1))))))


def main():
    base = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'assets', 'models')
    done = 0
    for f in glob.glob(os.path.join(base, '**', '*.*'), recursive=True):
        if os.path.splitext(f)[1].lower() not in ('.jpg', '.jpeg', '.png', '.webp'):
            continue
        im = Image.open(f)
        w, h = im.size
        size = (pot(w), pot(h))
        if size == (w, h):
            continue
        im = im.convert('RGBA' if im.mode in ('RGBA', 'LA', 'P') and f.lower().endswith(('.png', '.webp')) else 'RGB')
        im = im.resize(size, Image.LANCZOS)
        kw = {'quality': 90} if f.lower().endswith(('.jpg', '.jpeg')) else {}
        im.save(f, **kw)
        done += 1
    print(done, 'textures resized to power-of-two sides')


if __name__ == '__main__':
    main()
