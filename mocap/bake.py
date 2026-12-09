"""Bake retargeted CMU clips into project/scripts/mocap_data.gd (compact keyframes).
Per key: absolute side-view angles (deg) of Hips, Spine, Spine1, Head,
RightUpLeg, RightLeg, RightFoot, LeftUpLeg, LeftLeg, LeftFoot + root lift (H fractions).
Root lift is solved on the GAME skeleton so mocap foot contacts land exactly on the floor."""
import numpy as np
from retarget import load, plane, p2, angles, rest_foot_angles, ORDER
from PIL import Image, ImageDraw

KEYS = ['Hips', 'Spine', 'Spine1', 'Head', 'RightUpLeg', 'RightLeg', 'RightFoot', 'LeftUpLeg', 'LeftLeg', 'LeftFoot']
KI = [ORDER.index(k) for k in KEYS]
THIGH, SHIN = 0.245, 0.246
HEEL, TOE = np.array([-0.032, 0.039]), np.array([0.112, 0.036])
OFF = {'Spine': (-0.01, -0.07), 'Spine1': (0.0, -0.10), 'Head': (0.01, -0.15)}

def rot(v, a):
    c, s = np.cos(a), np.sin(a); return np.array([v[0]*c - v[1]*s, v[0]*s + v[1]*c])

def game_fk(a):   # a: dict name->angle (rad); returns joints (H units, hip origin) and lowest foot y
    P = {'Hips': np.zeros(2)}
    P['Spine'] = rot(np.array(OFF['Spine']), a['Hips']); P['Spine1'] = P['Spine'] + rot(np.array(OFF['Spine1']), a['Spine'])
    P['Neck'] = P['Spine1'] + rot(np.array(OFF['Head']), a['Spine1']); P['HeadTop'] = P['Neck'] + rot(np.array([0, -0.15]), a['Head'])
    low = -9
    for s in ('Right', 'Left'):
        k = rot(np.array([0, THIGH]), a[s+'UpLeg']); an = k + rot(np.array([0, SHIN]), a[s+'Leg'])
        P[s+'Knee'], P[s+'Ankle'] = k, an
        P[s+'Heel'], P[s+'Toe'] = an + rot(HEEL, a[s+'Foot']), an + rot(TOE, a[s+'Foot'])
        low = max(low, P[s+'Heel'][1], P[s+'Toe'][1])
    return P, low

def bake(name, a, z, fwd_range=None):
    b, F, rest = load(name)
    fwd = plane(F, *(fwd_range or (0, len(F) - 1)))
    rf = rest_foot_angles(rest)
    leg_m = np.linalg.norm(rest['RightUpLeg'] - rest['RightLeg']) + np.linalg.norm(rest['RightLeg'] - rest['RightFoot'])
    s = (THIGH + SHIN) / leg_m                      # mocap units -> H
    a0 = rest['RightFoot'][1] - rest['RightToeBase'][1]   # ankle height above toe base when flat
    ground = np.percentile([min(f['LeftToeBase'][1], f['RightToeBase'][1], f['LeftFoot'][1] - a0, f['RightFoot'][1] - a0) for f in F], 2)
    out = []
    for f in range(a, z + 1):
        A = angles(F[f], fwd, rf)
        d = {ORDER[i]: A[i] for i in range(len(ORDER))}
        _, low = game_fk(d)
        clear = max(0.0, (min(F[f]['LeftToeBase'][1], F[f]['RightToeBase'][1], F[f]['LeftFoot'][1] - a0, F[f]['RightFoot'][1] - a0) - ground) * s)
        out.append([np.degrees(A[i]) for i in KI] + [-low - clear])
    hips = [p2(F[f]['Hips'], fwd)[0] * s for f in range(a, z + 1)]
    return np.array(out), b.dt, hips

def contacts(name, foot, thr=0.75):
    b, F, rest = load(name)
    a0 = rest['RightFoot'][1] - rest['RightToeBase'][1]
    h = np.array([min(f[foot + 'ToeBase'][1], f[foot + 'Foot'][1] - a0) for f in F])
    return h - np.percentile(h, 2)

def resample(K, n, loop):
    m = len(K) - (1 if loop else 0)
    x = np.linspace(0, m, n, endpoint=not loop)
    out = []
    for xi in x:
        i = min(int(xi), len(K) - 2); t = xi - i
        r = K[i] + (K[i+1] - K[i]) * t
        out.append(r)
    return np.array(out)

def preview(K, path, cols=12):
    W, Hh, S = 90, 130, 100
    rows = (len(K) + cols - 1) // cols
    img = Image.new('RGB', (cols * W, rows * Hh), 'white'); dr = ImageDraw.Draw(img)
    for k, r in enumerate(K):
        d = {KEYS[i]: np.radians(r[i]) for i in range(10)}
        P, _ = game_fk(d); ox, oy = (k % cols) * W + 45, (k // cols) * Hh + 120
        L = lambda p: (ox + p[0] * S, oy + (p[1] + r[10]) * S)
        dr.line([(ox - 40, oy), (ox + 40, oy)], fill=(170, 170, 170))
        dr.line([L(P['Hips']), L(P['Spine']), L(P['Spine1']), L(P['Neck']), L(P['HeadTop'])], fill=(0, 0, 0), width=3)
        for s, c in (('Left', (0, 0, 200)), ('Right', (200, 0, 0))):
            dr.line([L(P['Hips']), L(P[s+'Knee']), L(P[s+'Ankle']), L(P[s+'Heel']), L(P[s+'Toe']), L(P[s+'Ankle'])], fill=c, width=2)
        dr.text((ox - 40, oy - 115), str(k), fill=(0, 0, 0))
    img.save(path)
