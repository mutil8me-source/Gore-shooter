"""Body-relative mocap clips (round 3): tuck somersault, ground roll, ledge climb,
hanging swing. Angles are stored relative to the Hips segment (slot 0 keeps the
mocap's own body pitch for reference); the game supplies the whole-body rotation
procedurally (flip spin, roll physics, pendulum), so these clips carry only the
body SHAPE. Slot 10 = normalised root progress (0..1) for clips that move the
root (climb: hip rise), else hip height in H."""
import numpy as np
from retarget import load, angles, rest_foot_angles, ORDER, p2
from bake import KEYS, KI, resample, game_fk
from explore import facing
from PIL import Image, ImageDraw

def bake_rel(name, a, z, n, loop=False):
    b, F, rest = load(name)
    fwd = facing(F, a, z)
    rf = rest_foot_angles(rest)
    leg_m = np.linalg.norm(rest['RightUpLeg'] - rest['RightLeg']) + np.linalg.norm(rest['RightLeg'] - rest['RightFoot'])
    s = 0.491 / leg_m
    out, prev, unwrap = [], None, 0.0
    y0 = F[a]['Hips'][1]
    for f in range(a, z + 1):
        A = np.degrees(angles(F[f], fwd, rf))[KI]
        if prev is not None:
            unwrap += (A[0] - prev + 180) % 360 - 180
        else:
            unwrap = A[0]
        prev = A[0]
        rel = [(x - A[0] + 180) % 360 - 180 for x in A]
        rel[0] = unwrap
        out.append(rel + [(F[f]['Hips'][1] - y0) * s])
    return resample(np.array(out), n, loop)

def preview_rel(K, path, cols=12):
    W, Hh, S = 90, 130, 100
    rows = (len(K) + cols - 1) // cols
    img = Image.new('RGB', (cols * W, rows * Hh), 'white'); dr = ImageDraw.Draw(img)
    for k, r in enumerate(K):
        d = {KEYS[i]: np.radians(r[i] + (r[0] if i else r[0])) for i in range(10)}
        P, _ = game_fk(d); ox, oy = (k % cols) * W + 45, (k // cols) * Hh + 65
        L = lambda p: (ox + p[0] * S * 0.8, oy + p[1] * S * 0.8)
        dr.line([L(P['Hips']), L(P['Spine']), L(P['Spine1']), L(P['Neck']), L(P['HeadTop'])], fill=(0, 0, 0), width=3)
        for sd, c in (('Left', (0, 0, 200)), ('Right', (200, 0, 0))):
            dr.line([L(P['Hips']), L(P[sd+'Knee']), L(P[sd+'Ankle']), L(P[sd+'Toe'])], fill=c, width=2)
        dr.text((ox - 40, oy - 60), '%d %.0f' % (k, r[0]), fill=(0, 0, 0))
    img.save(path)

CLIPS = {
    'TUCK': ('88_01', 48, 84, 12, False, '88_01 frames 48-84: tucked airborne phase of a standing back tuck (shape only)'),
    'ROLL': ('127_23', 96, 232, 18, False, '127_23 frames 96-232: forward shoulder roll and stand-up (Run Dive Over Roll Run)'),
    'CLIMB': ('01_12', 1940, 2120, 14, False, '01_12 frames 1940-2120: playground climb, knee up and step onto the top'),
    'HANG': ('43_02', 330, 615, 16, True, '43_02 frames 330-615: hanging from a bar, one full body swing'),
}
if __name__ == '__main__':
    res = {}
    for k, (c, a, z, n, loop, _) in CLIPS.items():
        res[k] = bake_rel(c, a, z, n, loop)
        preview_rel(res[k], 'sheets/rel_%s.png' % k)
        print(k, len(res[k]), 'pitch %.0f..%.0f' % (res[k][0][0], res[k][-1][0]), 'rise %.2f' % (res[k][-1][10]))
    import pickle; pickle.dump(res, open('rel.pkl', 'wb'))
    # append to the generated GDScript (run after make.py)
    path = '../project/scripts/mocap_data.gd'
    src = open(path).read().split('\n## ---- body-relative clips')[0].rstrip('\n')
    with open(path, 'w') as f:
        f.write(src + '\n\n## ---- body-relative clips (make_rel.py): slot 0 = mocap body pitch (deg, unwrapped),\n')
        f.write('## slots 1-9 = segment angle minus the hips angle, slot 10 = hip rise (H).\n')
        for k, (c, a, z, n, loop, desc) in CLIPS.items():
            vals = []
            for r in res[k]:
                vals += ['%.1f' % v for v in r[:10]] + ['%.3f' % r[10]]
            f.write('\n## %s\nconst %s := [%s]\n' % (desc, k, ', '.join(vals)))
    print('appended')
