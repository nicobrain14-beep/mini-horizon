"""Real-world proportions for the building library: scales (and turns) each model's own vertices, so a storey is
about 3-3.3 m and a door about 2.1-2.5 m next to a 1.75 m person and a 4.5 m car (the parked cars in
assets/models/props are already real size). Each model was measured against a 1 m ruler (front view, with the
person and the car beside it); the factors are in FIX below.

- scale: multiplies the vertex positions (the model stays on the ground, centred where it was).
- turn: degrees about the vertical axis, for models whose street front was not +Z (positions, normals, tangents).
- drop: models that are only plain blocks (no doors, no windows): removed from the library and the disk.

Each change is written into library.json ("fixed": {"scale", "turn"}) so running this twice does nothing more.
usage: python3 tools/buildings/apply_scale.py            (then re-import in Godot and re-export the world)"""
import json, math, os, shutil, struct, sys
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LIB = os.path.join(ROOT, 'assets', 'models', 'buildings', 'library.json')

# file name (without the .gltf) -> scale, turn in degrees; measured against the ruler sheets
FIX = {
    'apartment_4932f0': (2.0, 0),                     # 8 storeys were 1.5 m each
    'bordeaux_flat_1_corner_france_cde0ef': (1.1, 0),
    'bordeaux_flat_2_corner_france_d390f8': (1.1, 0),
    'bourges_house_1_france_372046': (0.88, 0),
    'bourges_house_2_france_cc90d3': (0.95, 0),
    'building_apartment_13_c6ccc9': (0.7, 0),         # 5 m storeys, 3.4 m door
    'cork_shop_1_ireland_813d5d': (1.08, 0),
    'game_ready_mid_poly_building_dc4f6a': (3.0, 0),  # 12 storeys were 1 m each: a downtown high-rise
    'le_mans_corner_57c557': (1.08, 0),
    'mons_house_2_belgium_b78146': (1.0, -90),        # its windows looked sideways (+X): turn them to the street
    'nivelles_corner_house_1_belgium_bc5095': (1.12, 0),
    'nivelles_house_10_belgium_bfc661': (0.92, 0),
    'nivelles_house_10b_belgium_e837c4': (0.92, 0),
    'nivelles_house_1_belgium_592cc5': (0.95, 0),
    'nivelles_house_2_belgium_65523e': (0.88, 0),
    'nivelles_house_4_belgium_8d8c53': (0.88, 0),
    'nivelles_house_5_belgium_845635': (0.9, 0),
    'nivelles_house_8_belgium_c83329': (0.95, 0),
    'nivelles_house_9_belgium_9a6bbc': (0.95, 0),
    'old_apartment_building_a2a27b': (1.05, 0),
    'realistic_chicago_buildings_c4a399': (1.25, 0),
    'realistic_tiling_apartment_building_low_12dc03': (1.55, 0),
    'romedenne_house_1_belgium_f4d633': (0.95, 0),
    'tramain_house_1_france_ba987b': (1.1, 0),
    'troyes_shop_7_france_8fb848': (1.05, 0),
    'baroque_church_facade_8ad6d3': (0.85, 0),        # 7 m portal
    'couvent_des_recollets_nivelles_belgium_3ae372': (1.1, 0),
    'low_poly_portuguese_chapel_657c8a': (0.9, 0),
    'osijek_saint_michael_church_2c62fa': (1.15, 0),
    'low_poly_portuguese_village_house_1_282626': (1.25, 0),   # 1.6 m doors
    'low_poly_portuguese_village_house_2_4e2355': (1.75, 0),   # two storeys in 3.8 m
    'low_poly_portuguese_village_house_3_994e1e': (1.25, 0),
    'low_poly_portuguese_warehouse_d2dc18': (1.2, 0),
    'mexican_house_4_39e4bd': (1.1, 0),
    'a_rest_house_for_family_while_traveling_b4c3e5': (1.1, 0),
    'brick_red_can_to_come_in_the_house_ef24b2': (0.8, 0),     # 3 m door
    'family_house_5b01e3': (1.05, 0),
    'low_poly_brick_house_ea82ea': (0.95, 0),
    'traditional_house_designing_a63187': (0.88, 0),
    'troyes_market_hall_france_704dee': (1.3, 0),
    'a_small_commercial_residential_building_01b333': (0.6, 0),  # 6 m shop windows
    'business_city_building_3d_house_f83f5c': (0.5, 0),          # 6 m windows
    'construction_building_model_3313ce': (2.4, 0),              # 1.25 m storeys
    'contemporary_apartments_2_b_0d928b': (1.1, 0),
    'high_rise_office_building_3db165': (2.5, 0),                # 1.1 m storeys
    'low_poly_building_v_2_b6584e': (0.5, 0),                    # 7 m storeys
    'crown_court_old_city_hall_in_lublin_old_276d96': (1.3, 0),
    'low_poly_portuguese_palace_135116': (1.1, 0),
}
KIND = {'game_ready_mid_poly_building_dc4f6a': 'modern'}          # a 36 m high-rise, not an old-town house
DROP = ['mother_church_of_itatiaia_brazil_low_pol_943df1', 'santa_rita_church_paraty_brazil_low_poly_c6cb2b',
        'casario_colonial_centro_historico_de_par_a0aaba']         # plain blocks: no doors or windows modelled

DTYPE = {5126: np.float32}


def accessor_array(j, base, i):
    a = j['accessors'][i]
    bv = j['bufferViews'][a['bufferView']]
    n = {'VEC3': 3, 'VEC4': 4}[a['type']]
    if bv.get('byteStride', 4 * n) != 4 * n or a['componentType'] != 5126:
        raise ValueError('interleaved or non-float accessor %d' % i)
    buf = base[bv.get('buffer', 0)]
    off = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    return a, buf, off, n


def fix_file(path, scale, turn):
    j = json.load(open(path))
    d = os.path.dirname(path)
    bufs = [bytearray(open(os.path.join(d, b['uri']), 'rb').read()) for b in j['buffers']]
    t = math.radians(turn)
    c, s = math.cos(t), math.sin(t)
    rot = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]], np.float32)       # about +Y (glTF is Y-up)
    for n in j.get('nodes', []):
        if any(k in n for k in ('matrix', 'rotation', 'scale', 'translation')):
            raise ValueError('%s: node transforms are not handled' % path)
    done = set()
    for m in j['meshes']:
        for p in m['primitives']:
            for name in ('POSITION', 'NORMAL', 'TANGENT'):
                i = p['attributes'].get(name)
                if i is None or i in done:
                    continue
                done.add(i)
                a, buf, off, n = accessor_array(j, bufs, i)
                v = np.frombuffer(bytes(buf[off:off + a['count'] * n * 4]), np.float32).reshape(-1, n).copy()
                v[:, :3] = v[:, :3] @ rot.T
                if name == 'POSITION':
                    v *= scale
                    a['min'] = [float(x) for x in v.min(0)]
                    a['max'] = [float(x) for x in v.max(0)]
                buf[off:off + v.nbytes] = v.astype('<f4').tobytes()
    for b, data in zip(j['buffers'], bufs):
        open(os.path.join(d, b['uri']), 'wb').write(bytes(data))
    json.dump(j, open(path, 'w'), separators=(',', ':'))
    lo = np.min([j['accessors'][p['attributes']['POSITION']]['min'] for m in j['meshes'] for p in m['primitives']], 0)
    hi = np.max([j['accessors'][p['attributes']['POSITION']]['max'] for m in j['meshes'] for p in m['primitives']], 0)
    return [round(float(x), 2) for x in hi - lo]


def main():
    lib = json.load(open(LIB))
    keep = []
    for e in lib['models']:
        stem = os.path.splitext(os.path.basename(e['path']))[0]
        path = os.path.join(ROOT, e['path'][len('res://'):])
        if stem in DROP:
            d = os.path.dirname(path)
            for f in os.listdir(d):
                if f.startswith(stem):
                    os.remove(os.path.join(d, f))
            print('dropped', stem)
            continue
        if stem in KIND:
            e['kind'] = KIND[stem]
        want = FIX.get(stem)
        done = e.get('fixed', {'scale': 1.0, 'turn': 0})
        if want and (abs(want[0] - done['scale']) > 1e-6 or want[1] != done['turn']):
            # apply only what is still missing
            e['size'] = fix_file(path, want[0] / done['scale'], want[1] - done['turn'])
            e['fixed'] = {'scale': want[0], 'turn': want[1]}
            print('%-48s x%.2f %+d -> %s' % (stem, want[0], want[1], e['size']))
        keep.append(e)
    lib['models'] = keep
    json.dump(lib, open(LIB, 'w'), indent=1)
    print(len(keep), 'models in the library')


if __name__ == '__main__':
    main()
