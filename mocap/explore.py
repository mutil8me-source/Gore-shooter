"""Contact sheets with a body-facing sagittal plane (for flips / climbs where the
hips do not travel forward). usage: python explore.py clip step [a z]"""
import sys, numpy as np
from retarget import load, sheet, p2

def facing(F, a, z):
    v = np.zeros(3)
    for f in range(a, z + 1):
        lat = F[f]['LeftUpLeg'] - F[f]['RightUpLeg']
        v += np.cross(lat, [0.0, 1.0, 0.0])   # forward = lateral x up (right-handed, CMU faces +Z)
    v[1] = 0
    return v / np.linalg.norm(v)

if __name__ == '__main__':
    name, step = sys.argv[1], int(sys.argv[2])
    b, F, rest = load(name)
    a, z = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) > 4 else (0, len(F) - 1)
    fwd = facing(F, a, z)
    sheet(name, F[a:z + 1], fwd, step, 'sheets/x_%s_%d.png' % (name, a))
    prev = None; acc = 0.0
    for f in range(a, z + 1, step):
        d = p2(F[f]['Spine1'], fwd) - p2(F[f]['Hips'], fwd)
        ang = np.degrees(np.arctan2(d[0], -d[1]))
        if prev is not None: acc += (ang - prev + 180) % 360 - 180
        prev = ang
        print(f, 'hipY %.1f trunk %.0f cum %.0f' % (F[f]['Hips'][1], ang, acc))
