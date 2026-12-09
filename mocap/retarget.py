"""Retarget CMU BVH clips to the game's strict side-view skeleton.
Projects every joint onto the sagittal plane (forward = clip travel direction,
up = BVH +Y), converts each segment to an absolute 2D angle in the game's
convention and bakes compact keyframes. Offline tool; output -> project/scripts/mocap_data.gd"""
import numpy as np, sys
from bvh import BVH
from PIL import Image, ImageDraw

# game segment -> (proximal joint, distal joint, kind) ; kind: 'down' limb, 'up' trunk, 'foot'
SEG = {
 'Hips': ('Hips', 'Spine', 'up'), 'Spine': ('Spine', 'Spine1', 'up'), 'Spine1': ('Spine1', 'Spine1_axis', 'up'),
 'Head': ('Neck1', 'Head_end', 'up'),
 'RightArm': ('RightArm', 'RightForeArm', 'down'), 'RightForeArm': ('RightForeArm', 'RightHand', 'down'),
 'RightHand': ('RightHand', 'RightFingerBase', 'down'),
 'LeftArm': ('LeftArm', 'LeftForeArm', 'down'), 'LeftForeArm': ('LeftForeArm', 'LeftHand', 'down'),
 'LeftHand': ('LeftHand', 'LeftFingerBase', 'down'),
 'RightUpLeg': ('RightUpLeg', 'RightLeg', 'down'), 'RightLeg': ('RightLeg', 'RightFoot', 'down'),
 'RightFoot': ('RightFoot', 'RightToeBase', 'foot'),
 'LeftUpLeg': ('LeftUpLeg', 'LeftLeg', 'down'), 'LeftLeg': ('LeftLeg', 'LeftFoot', 'down'),
 'LeftFoot': ('LeftFoot', 'LeftToeBase', 'foot'),
}
ORDER = list(SEG)

def load(name):
    b = BVH('raw/%s.bvh' % name)
    F = b.frames()[1:]          # frame 0 is the added T-pose
    rest = b.fk(0)
    return b, F, rest

def plane(F, a=0, z=None):
    z = len(F) - 1 if z is None else z
    d = F[z]['Hips'] - F[a]['Hips']; d[1] = 0
    fwd = d / np.linalg.norm(d)
    return fwd

def p2(p, fwd):   # sagittal 2D, game convention: x forward, y down
    return np.array([p @ fwd, -p[1]])

def seg_angle(d, kind):
    if kind == 'down': return np.arctan2(-d[0], d[1])
    return np.arctan2(d[0], -d[1])

def angles(Fi, fwd, rest_foot):
    out = []
    for n in ORDER:
        a, b, k = SEG[n]
        if b.endswith('_axis'):   # bone with no usable child offset: use its own local +Y axis
            ax = Fi[a + '_R'] @ np.array([0.0, 1.0, 0.0])
            d = p2(Fi[a] + ax, fwd) - p2(Fi[a], fwd)
        else:
            d = p2(Fi[b], fwd) - p2(Fi[a], fwd)
        if k == 'foot':
            out.append(np.arctan2(d[1], d[0]) - rest_foot[n])
        else:
            out.append(seg_angle(d, k))
    return np.array(out)

def rest_foot_angles(rest):
    r = {}
    for n in ('RightFoot', 'LeftFoot'):
        a, b, _ = SEG[n]
        d = rest[b] - rest[a]; h = np.hypot(d[0], d[2])
        r[n] = np.arctan2(-d[1], h)
    return r

def sheet(name, F, fwd, step, path, mark=None):
    pairs = [('Hips','Spine'),('Spine','Spine1'),('Spine1','Neck'),('Neck','Head_end'),
             ('RightUpLeg','RightLeg'),('RightLeg','RightFoot'),('RightFoot','RightToeBase'),
             ('LeftUpLeg','LeftLeg'),('LeftLeg','LeftFoot'),('LeftFoot','LeftToeBase'),
             ('RightArm','RightForeArm'),('RightForeArm','RightHand'),('LeftArm','LeftForeArm'),('LeftForeArm','LeftHand'),
             ('Hips','RightUpLeg'),('Hips','LeftUpLeg'),('Spine1','RightArm'),('Spine1','LeftArm')]
    idx = list(range(0, len(F), step)); cols = 10; rows = (len(idx) + cols - 1) // cols
    W, Hh = 120, 170; img = Image.new('RGB', (cols * W, rows * Hh), 'white'); dr = ImageDraw.Draw(img)
    for k, f in enumerate(idx):
        ox, oy = (k % cols) * W + 60, (k // cols) * Hh + 150
        base = p2(F[f]['Hips'], fwd)[0]
        def P(j): q = p2(F[f][j], fwd); return (ox + (q[0] - base) * 3.2, oy + q[1] * 3.2)
        dr.line([(ox-55, oy), (ox+55, oy)], fill=(180,180,180))
        for a, b in pairs:
            col = (200,0,0) if a.startswith('Right') or b.startswith('Right') else ((0,0,200) if 'Left' in a+b else (0,0,0))
            dr.line([P(a), P(b)], fill=col, width=2)
        dr.text((ox-55, oy-145), '%d' % f, fill=(0,0,0) if f != mark else (255,0,0))
    img.save(path)

if __name__ == '__main__':
    name, step = sys.argv[1], int(sys.argv[2])
    b, F, rest = load(name)
    fwd = plane(F)
    sheet(name, F, fwd, step, 'sheets/%s.png' % name)
    hy = np.array([F[i]['Hips'][1] for i in range(len(F))])
    lt = np.array([min(F[i]['LeftToeBase'][1], F[i]['LeftFoot'][1]) for i in range(len(F))])
    rt = np.array([min(F[i]['RightToeBase'][1], F[i]['RightFoot'][1]) for i in range(len(F))])
    for i in range(0, len(F), step):
        print(i, 'hip %.1f  L %.2f R %.2f' % (hy[i], lt[i], rt[i]))
