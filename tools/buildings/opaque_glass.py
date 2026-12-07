"""Makes the see-through glass of the buildings dark and solid. Many models have glass as a plain colour with
little opacity (alpha blend): in the game one sees through it into the empty inside of the model, and the window
looks like a blank hole. Such materials (alpha blend, no colour texture, opacity under `--max-alpha`) become
opaque dark glass that mirrors the sky (a hint of their own colour, smooth). Textured cut-outs (curtains,
grilles, leaves) are left alone. Plain white panes are glass too: an untextured white material whose faces all
stand upright in window-sized pieces (0.15 to 6 m2, 0.4 to 3.2 m tall). Safe to run again (dark glass is never
touched again).

    python3 tools/buildings/opaque_glass.py [--max-alpha 0.75] [--dry]
"""
import argparse, glob, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import find_windows

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
DARK = (0.045, 0.055, 0.068)


def window_pieces(T):
    """True when the triangles T are all upright and make window-sized pieces (joined by shared corners)."""
    n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); area = np.linalg.norm(n, axis=1) / 2
    if len(T) == 0 or (np.abs(n[:, 1]) > 0.15 * np.maximum(2 * area, 1e-12)).any(): return False
    key = {}; parent = list(range(len(T)))
    def find(a):
        while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
        return a
    for t in range(len(T)):
        for v in T[t]:
            k = tuple(np.round(v, 3))
            if k in key: parent[find(t)] = find(key[k])
            else: key[k] = t
    groups = {}
    for t in range(len(T)): groups.setdefault(find(t), []).append(t)
    for g in groups.values():
        a = area[g].sum(); ys = T[g][:, :, 1]
        if not (0.15 <= a <= 6.0 and 0.4 <= ys.max() - ys.min() <= 3.2): return False
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--max-alpha', type=float, default=0.75)
    ap.add_argument('--dry', action='store_true')
    a = ap.parse_args()
    n = 0; prims_of = {}
    for f in sorted(glob.glob(os.path.join(ROOT, 'assets', 'models', 'buildings', '*', '*.gltf'))):
        txt = open(f).read(); j = json.loads(txt); changed = False
        for mi, m in enumerate(j.get('materials', [])):
            pbr = m.setdefault('pbrMetallicRoughness', {})
            bc = pbr.get('baseColorFactor', [1, 1, 1, 1])
            see_through = m.get('alphaMode') == 'BLEND' and not pbr.get('baseColorTexture') and bc[3] < a.max_alpha
            white_pane = (not see_through and not pbr.get('baseColorTexture') and min(bc[:3]) >= 0.85 and bc[3] >= 0.99
                          and m.get('alphaMode', 'OPAQUE') == 'OPAQUE')
            if white_pane:
                prims = prims_of.setdefault(f, find_windows.primitives(f))
                tris = [t for mat, t, vcol in prims if mat == mi and not vcol]
                white_pane = bool(tris) and not any(vcol for mat, _, vcol in prims if mat == mi) and window_pieces(np.concatenate(tris))
            if not (see_through or white_pane):
                continue
            col = [round(DARK[k] * 0.7 + bc[k] * 0.06, 4) for k in range(3)]
            print(f"{os.path.basename(f)[:48]:48s} {m.get('name')!s:28s} alpha {bc[3]:.2f} -> {col}")
            pbr['baseColorFactor'] = col + [1.0]
            pbr['metallicFactor'] = 0.0
            pbr['roughnessFactor'] = 0.28                 # smoother would mirror a white sky at a slant
            pbr.pop('metallicRoughnessTexture', None)
            m.pop('alphaMode', None); m.pop('alphaCutoff', None)
            ext = m.get('extensions', {})
            for k in ('KHR_materials_transmission', 'KHR_materials_volume', 'KHR_materials_ior'):
                ext.pop(k, None)
            if 'extensions' in m and not ext: m.pop('extensions')
            changed = True; n += 1
        if changed and not a.dry:
            open(f, 'w').write(json.dumps(j, indent=2) if '\n' in txt[:200] else json.dumps(j, separators=(',', ':')))
    print('glass materials made solid:', n)


if __name__ == '__main__':
    main()
