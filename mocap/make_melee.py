"""Melee clips (round 4): punch and front kick, CMU subject 86 trial 01
("jumps kicks and punches"). Absolute side-view angles like make.py (trunk, head,
legs) PLUS the striking arm (mocap right arm), projected onto the plane the
subject faces (hips are nearly static, so the travel-direction plane of make.py
does not apply). Per key: 10 KEYS angles, RightArm, RightForeArm (deg), hip lift
(H, solved so the lowest foot point is on the floor). The game maps the mocap
right arm onto the far (left) arm: the near hand keeps the rifle."""
import numpy as np
from retarget import load, angles, rest_foot_angles, ORDER
from bake import KEYS, KI, resample, game_fk
from explore import facing

ARM = [ORDER.index('RightArm'), ORDER.index('RightForeArm')]
CLIPS = {
    # extension and retraction of a right cross; the ~0.4 s hold at full extension is cut out
    'PUNCH': ('86_01', [(2140, 2178), (2208, 2240)], 14, '86_01 frames 2140-2178 + 2208-2240: right cross (hold at full extension cut)'),
    'KICK': ('86_01', [(3592, 3700)], 16, '86_01 frames 3592-3700: right front kick (chamber, extend, retract, plant)'),
}

def bake_melee(name, spans, n):
    b, F, rest = load(name)
    a0, z0 = spans[0][0], spans[-1][1]
    fwd = facing(F, a0, z0)
    rf = rest_foot_angles(rest)
    rows = []
    for a, z in spans:
        for f in range(a, z + 1):
            A = angles(F[f], fwd, rf)
            d = {ORDER[i]: A[i] for i in range(len(ORDER))}
            _, low = game_fk(d)
            rows.append([np.degrees(A[i]) for i in KI] + [np.degrees(A[i]) for i in ARM] + [-low])
    K = resample(np.array(rows), n, False)
    return K, (sum(z - a + 1 for a, z in spans)) * b.dt

if __name__ == '__main__':
    path = '../project/scripts/mocap_data.gd'
    src = open(path).read().split('\n## ---- melee clips')[0].rstrip('\n')
    out = ['', '## ---- melee clips (make_melee.py): slots 0-9 = absolute angles as above, 10-11 = striking',
           '## arm (upper arm, forearm; mocap right arm), slot 12 = hip lift (H). STRIKE = time of full extension (0..1).',
           'const MELEE_STRIDE := 13']
    for k, (c, spans, n, desc) in CLIPS.items():
        K, dur = bake_melee(c, spans, n)
        # strike = key where the hand (punch) / foot (kick) reaches furthest forward
        ext = []
        for r in K:
            if k == 'PUNCH':
                ext.append(-np.sin(np.radians(r[10])) * 0.186 - np.sin(np.radians(r[11])) * 0.146)
            else:
                ext.append(-np.sin(np.radians(r[4])) * 0.245 - np.sin(np.radians(r[5])) * 0.246)
        s = int(np.argmax(ext)) / (len(K) - 1)
        vals = []
        for r in K:
            vals += ['%.1f' % v for v in r[:12]] + ['%.3f' % r[12]]
        out.append('\n## %s (%.2f s real time, %d keys)\nconst %s := [%s]\nconst %s_STRIKE := %.2f' % (desc, dur, len(K), k, ', '.join(vals), k, s))
        print(k, len(K), 'keys, %.2f s, strike u=%.2f, max reach %.2f H' % (dur, s, max(ext)))
    open(path, 'w').write(src + '\n' + '\n'.join(out) + '\n')
