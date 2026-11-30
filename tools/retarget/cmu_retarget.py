"""Picks everyday motions from the CMU motion capture database and retargets them to the NPC skeleton.

    python3 tools/retarget/cmu_retarget.py <cache dir>

- Reads the CMU index (cmu-mocap-index-text.txt, from the BVH conversion by B. Hahne) and picks clips by
  category with a cap each: walks with character (angry, stealthy, jaunty, heavy, tired, slow, brisk...),
  waiting and idling, talking and gestures, everyday chores (sweeping, washing windows, drinking, eating,
  cooking, gardening, carrying, putting on clothes...), people together (handshakes, high-fives, comforting,
  passing a soda), dances (salsa, lambada, swing...), play (kicking a ball, throwing, catching), sitting.
- Downloads the BVH files it needs (cached), 120 fps, each starting with a T-pose facing +Z.
- Retargets in global space against the reference poses (the BVH T-pose and the rig's A_TPose clip): each
  mapped bone keeps its rotation relative to the reference; fingers take the relaxed hand of the Idle clip.
  The clip is kept in place: the travel and the slow turning of the hips are removed (the sway stays), and
  the hips height is scaled to the rig. 30 fps, at most 8 s (5 s for walks).
- Writes tools/retarget/out/cmu_clips.json (names, categories, frames, walking speed) and cmu_clips.bin
  (float32 quaternions per frame per bone, then the hips positions), for build_cmu_library.gd.

The data used here was obtained from mocap.cs.cmu.edu. The database was created with funding from
NSF EIA-0196217. Free for research and commercial projects.
"""
import json, math, os, re, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
import numpy as np

HERE = os.path.dirname(__file__)
CACHE = sys.argv[1]
OUT = os.path.join(HERE, 'out')
RAW = 'https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/'
FPS_IN, STEP = 120, 4                                         # 120 fps -> 30 fps

CATS = [  # category, cap, include keywords, max seconds
    ('walk_style', 40, ['walk with anger', 'stealth', 'jaunt', 'heavyset', 'hobble', 'tired', 'sad', 'happy', 'proud', 'sexy', 'march',
                        'stroll', 'brisk', 'exaggerated', 'swagger', 'old', 'limp', 'drunk', 'cool', 'confident', 'wander', 'casual'], 5),
    ('walk', 14, ['walk'], 5),
    ('wait', 34, ['wait', 'look around', 'stand', 'idle', 'bored', 'impatient', 'yawn', 'stretch', 'scratch', 'check', 'lean'], 8),
    ('talk', 44, ['conversation', 'gesture', 'explain', 'quarrel', 'argu', 'laugh', 'wave', 'point', 'beckon', 'shrug', 'direct traffic',
                  'signal', 'talk', 'phone', 'cheer', 'clap', 'nod', 'hello', 'bye', 'shout', 'hand signals'], 8),
    ('chore', 56, ['sweep', 'wash', 'wipe', 'drink', 'eat', 'chop', 'dig', 'plant', 'carry', 'lift', 'pick up', 'buying', 'sew',
                   'slicing', 'mixing', 'making dough', 'putting on', 'hanging', 'moving heavy box', 'pushing a swing', 'paint',
                   'clean', 'unscrew', 'reach', 'bend', 'scoop', 'tie'], 8),
    ('together', 18, ['shake hands', 'hand shake', 'high-five', 'low-five', 'comfort', 'passes soda', 'catches', 'link arms', 'hold hands',
                      'friends meet'], 8),
    ('dance', 30, ['salsa', 'lambada', 'charleston', 'swing dance', 'dance', 'whirl', 'twist'], 8),
    ('play', 14, ['kick ball', 'soccer', 'throw', 'catch', 'skip', 'hop', 'dribble', 'jump rope'], 6),
    ('sit', 12, ['sit'], 8),
]
EXCLUDE = ['lost marker', 'calibration', 'range of motion', 'swim', 'box', 'violence', 'pulls', 'pull up', 'climb', 'cartwheel', 'handstand',
           'acrobat', 'martial', 'karate', 'punch', 'fight', 'zombie', 'monkey', 'chicken', 'dinosaur', 'animal', 'robot', 'superhero',
           'motorcycle', 'soldier', 'crawl', 'roll', 'violin', 'drums', 'piano', 'guitar', 'golf', 'basketball', 'suitcase', 'ballet',
           'arabesque', 'pirouette', 'jete', 'roadrunner', 'hippo', 'stares down', 'threaten', 'blindfold', 'mop', 'pole', 'run', 'jog',
           'jump', 'leap', 'stairs', 'step', 'navigate', 'uneven terrain', 'obstacle', 'turn around', 'veer', '90-degree', 'circle']
MAP = {'Hips': 'pelvis', 'LowerBack': 'spine_01', 'Spine': 'spine_02', 'Spine1': 'spine_03', 'Neck': 'neck_01', 'Head': 'Head',
       'LeftShoulder': 'clavicle_l', 'LeftArm': 'upperarm_l', 'LeftForeArm': 'lowerarm_l', 'LeftHand': 'hand_l',
       'RightShoulder': 'clavicle_r', 'RightArm': 'upperarm_r', 'RightForeArm': 'lowerarm_r', 'RightHand': 'hand_r',
       'LeftUpLeg': 'thigh_l', 'LeftLeg': 'calf_l', 'LeftFoot': 'foot_l', 'LeftToeBase': 'ball_l',
       'RightUpLeg': 'thigh_r', 'RightLeg': 'calf_r', 'RightFoot': 'foot_r', 'RightToeBase': 'ball_r'}


# ---------------------------------------------------------------- picking clips
def pick():
    idx = os.path.join(CACHE, 'cmu-mocap-index-text.txt')
    if not os.path.exists(idx): urllib.request.urlretrieve(RAW + 'cmu-mocap-index-text.txt', idx)
    rows = []
    for line in open(idx, encoding='utf-8', errors='replace'):
        m = re.match(r'^(\d+)_(\d+)\s+(.*)$', line.strip())
        if m: rows.append((m.group(1), m.group(2), m.group(3).strip()))
    rows.sort(key=lambda r: -int(r[0]))                            # CMU: later subjects are better captures
    taken, chosen, seen = {c[0]: 0 for c in CATS}, [], set()
    for subj, trial, desc in rows:
        d = desc.lower()
        if any(x in d for x in EXCLUDE) or desc == 'Unknown': continue
        for cat, cap, keys, secs in CATS:
            if taken[cat] < cap and any(k in d for k in keys):
                key = (cat, re.sub(r'\(.*\)', '', d).strip())
                if key in seen and cat not in ('walk_style', 'dance', 'talk'): break     # no near-duplicates
                seen.add(key); taken[cat] += 1
                chosen.append(dict(id=f'{subj}_{trial}', subject=int(subj), desc=desc, cat=cat, secs=secs)); break
    print('picked', len(chosen), taken, flush=True)
    return chosen


def fetch(c):
    path = os.path.join(CACHE, f"{c['id']}.bvh")
    if not os.path.exists(path):
        urllib.request.urlretrieve(RAW + f"data/{c['subject']:03d}/{c['id']}.bvh", path)
    return path


# ---------------------------------------------------------------- BVH
def parse_bvh(path):
    toks = open(path).read().split()
    joints, stack, i, chans = [], [], 0, []
    while toks[i] != 'MOTION':
        t = toks[i]
        if t in ('ROOT', 'JOINT'):
            joints.append(dict(name=toks[i + 1], parent=stack[-1] if stack else -1, channels=[])); i += 2
        elif t == 'End':
            joints.append(dict(name=None, parent=stack[-1], channels=[])); i += 2
        elif t == '{': stack.append(len(joints) - 1); i += 1
        elif t == '}': stack.pop(); i += 1
        elif t == 'OFFSET': i += 4
        elif t == 'CHANNELS':
            n = int(toks[i + 1]); joints[-1]['channels'] = toks[i + 2:i + 2 + n]; i += 2 + n
        else: i += 1
    frames = int(toks[i + 2]); i += 6
    data = np.array(toks[i:], np.float64).reshape(frames, -1)
    return joints, data


def axis_rot(axis, ang):
    c, s = np.cos(ang), np.sin(ang); z, o = np.zeros_like(ang), np.ones_like(ang)
    if axis == 'X': return np.stack([np.stack([o, z, z], -1), np.stack([z, c, -s], -1), np.stack([z, s, c], -1)], -2)
    if axis == 'Y': return np.stack([np.stack([c, z, s], -1), np.stack([z, o, z], -1), np.stack([-s, z, c], -1)], -2)
    return np.stack([np.stack([c, -s, z], -1), np.stack([s, c, z], -1), np.stack([z, z, o], -1)], -2)


def globals_of(joints, data):
    F = len(data); G = {}; col = 0; root_pos = None
    for j, jt in enumerate(joints):
        R = np.broadcast_to(np.eye(3), (F, 3, 3)).copy()
        for ch in jt['channels']:
            v = data[:, col]; col += 1
            if ch.endswith('position'):
                if root_pos is None: root_pos = np.zeros((F, 3))
                root_pos[:, 'XYZ'.index(ch[0])] = v
            else: R = R @ axis_rot(ch[0], np.radians(v))
        G[j] = R if jt['parent'] < 0 else G[jt['parent']] @ R
    return {jt['name']: G[j] for j, jt in enumerate(joints) if jt['name']}, root_pos


def quat_from_mat(m):
    """Rotation matrices [N,3,3] -> quaternions [N,4] (x, y, z, w)."""
    t = np.trace(m, axis1=1, axis2=2); q = np.zeros((len(m), 4))
    for n in range(len(m)):
        a = m[n]
        if t[n] > 0:
            s = math.sqrt(t[n] + 1.0) * 2; q[n] = [(a[2, 1] - a[1, 2]) / s, (a[0, 2] - a[2, 0]) / s, (a[1, 0] - a[0, 1]) / s, 0.25 * s]
        elif a[0, 0] > a[1, 1] and a[0, 0] > a[2, 2]:
            s = math.sqrt(1 + a[0, 0] - a[1, 1] - a[2, 2]) * 2; q[n] = [0.25 * s, (a[0, 1] + a[1, 0]) / s, (a[0, 2] + a[2, 0]) / s, (a[2, 1] - a[1, 2]) / s]
        elif a[1, 1] > a[2, 2]:
            s = math.sqrt(1 + a[1, 1] - a[0, 0] - a[2, 2]) * 2; q[n] = [(a[0, 1] + a[1, 0]) / s, 0.25 * s, (a[1, 2] + a[2, 1]) / s, (a[0, 2] - a[2, 0]) / s]
        else:
            s = math.sqrt(1 + a[2, 2] - a[0, 0] - a[1, 1]) * 2; q[n] = [(a[0, 2] + a[2, 0]) / s, (a[1, 2] + a[2, 1]) / s, 0.25 * s, (a[1, 0] - a[0, 1]) / s]
    q /= np.linalg.norm(q, axis=1, keepdims=True)
    for n in range(1, len(q)):                                      # keep neighbours on the same hemisphere
        if np.dot(q[n], q[n - 1]) < 0: q[n] = -q[n]
    return q


def quat_to_mat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def smooth(a, n):
    k = np.ones(n) / n; pad = np.concatenate([np.repeat(a[:1], n, 0), a, np.repeat(a[-1:], n, 0)])
    return np.stack([np.convolve(pad[:, i], k, 'same') for i in range(a.shape[1])], 1)[n:-n] if a.ndim == 2 else np.convolve(pad, k, 'same')[n:-n]


# ---------------------------------------------------------------- retarget
def retarget(path, rig, secs):
    joints, data = parse_bvh(path)
    G, pos = globals_of(joints, data)
    ref = {k: v[0] for k, v in G.items()}                          # frame 0: the T-pose
    n_max = int(secs * FPS_IN)
    sel = np.arange(1, min(len(data), 1 + n_max), STEP)
    G = {k: v[sel] for k, v in G.items()}; pos = pos[sel]
    F = len(sel)
    # remove the slow turning of the hips (keep the sway): rotate the whole body back to the start heading
    d_h = G['Hips'] @ ref['Hips'].T
    fwd = d_h @ np.array([0, 0, 1.0])
    yaw = np.unwrap(np.arctan2(fwd[:, 0], fwd[:, 2]))
    yaw_s = smooth(yaw, 31)
    C = axis_rot('Y', -yaw_s)
    G = {k: C @ v for k, v in G.items()}
    rel = pos - pos[0]; rel = np.einsum('fij,fj->fi', C, rel)
    travel = rel[-1] - rel[0]
    sway = rel - smooth(rel, 31)                                   # take the travel out, keep the sway
    bones = rig['bones']; B = len(bones)
    ref_t = [np.array(b['ref_global_basis']).reshape(3, 3).T for b in bones]   # Godot basis columns -> matrix rows
    src_of = {MAP_INV[b['name']]: i for i, b in enumerate(bones) if b['name'] in MAP_INV} if False else {}
    src_name = {i: s for s, t in MAP.items() for i, b in enumerate(bones) if b['name'] == t}
    idle_local = [quat_to_mat(b['idle_local_quat']) for b in bones]
    Gt = [None] * B; local = np.zeros((F, B, 4))
    for i, b in enumerate(bones):
        p = b['parent']
        Gp = Gt[p] if p >= 0 else np.broadcast_to(np.eye(3), (F, 3, 3))
        if i in src_name and src_name[i] in G:
            s = src_name[i]
            Gt[i] = (G[s] @ ref[s].T) @ ref_t[i]
            L = np.transpose(Gp, (0, 2, 1)) @ Gt[i]
        else:
            L = np.broadcast_to(idle_local[i], (F, 3, 3))
            Gt[i] = Gp @ L
        local[:, i] = quat_from_mat(np.ascontiguousarray(L))
    scale = rig['bones'][[b['name'] for b in bones].index('pelvis')]['ref_global_origin'][1] / max(pos[0, 1], 1e-3)
    root = [b['name'] for b in bones].index('pelvis'); ref_origin = np.array(bones[root]['ref_global_origin'])
    hips = np.zeros((F, 3))
    hips[:, 0] = ref_origin[0] + sway[:, 0] * scale
    hips[:, 2] = ref_origin[2] + sway[:, 2] * scale
    hips[:, 1] = (pos[:, 1]) * scale
    # the hips track is in the space of the root bone (which may be turned, e.g. Blender's Z-up)
    ri = [b['name'] for b in bones].index('root')
    R_root = np.array(bones[ri]['ref_global_basis']).reshape(3, 3).T; o_root = np.array(bones[ri]['ref_global_origin'])
    hips = (hips - o_root) @ R_root                                 # = R_root^T (p - o) for each row
    speed = float(np.hypot(travel[0], travel[2]) * scale / max((F - 1) / 30.0, 1e-3))
    return local.astype(np.float32), hips.astype(np.float32), speed


MAP_INV = {v: k for k, v in MAP.items()}

if __name__ == '__main__':
    os.makedirs(CACHE, exist_ok=True); os.makedirs(OUT, exist_ok=True)
    rig = json.load(open(os.path.join(HERE, 'ual2_rig.json')))
    clips = pick()
    with ThreadPoolExecutor(8) as ex: paths = list(ex.map(fetch, clips))
    print('downloaded', flush=True)
    meta, blob = [], bytearray()
    for c, path in zip(clips, paths):
        try:
            q, h, spd = retarget(path, rig, c['secs'])
        except Exception as e:
            print('skip', c['id'], e); continue
        name = 'cmu_' + c['id']
        meta.append(dict(name=name, cat=c['cat'], desc=c['desc'], frames=len(q), speed=round(spd, 3), offset=len(blob)))
        blob += q.tobytes() + h.tobytes()
    json.dump(dict(fps=30, bones=[b['name'] for b in rig['bones']], prefix=rig['prefix'], clips=meta), open(os.path.join(OUT, 'cmu_clips.json'), 'w'), indent=0)
    open(os.path.join(OUT, 'cmu_clips.bin'), 'wb').write(blob)
    print('clips', len(meta), 'bytes', len(blob))
