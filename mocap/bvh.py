"""Minimal BVH reader + forward kinematics (offline mocap retargeting only; not shipped)."""
import numpy as np

def _rot(axis, deg):
    a = np.radians(deg); c, s = np.cos(a), np.sin(a)
    if axis == 'X': return np.array([[1,0,0],[0,c,-s],[0,s,c]])
    if axis == 'Y': return np.array([[c,0,s],[0,1,0],[-s,0,c]])
    return np.array([[c,-s,0],[s,c,0],[0,0,1]])

class BVH:
    def __init__(self, path):
        tok = open(path).read().split()
        self.names, self.parent, self.offset, self.chans, self.ends = [], [], [], [], {}
        stack, i = [], 0
        while tok[i] != 'MOTION':
            t = tok[i]
            if t in ('ROOT', 'JOINT'):
                self.names.append(tok[i+1]); self.parent.append(stack[-1] if stack else -1); i += 2
            elif t == 'End':
                self.ends[stack[-1]] = np.array(list(map(float, tok[i+4:i+7]))); i += 8
            elif t == '{':
                stack.append(len(self.names) - 1); i += 1
            elif t == '}':
                stack.pop(); i += 1
            elif t == 'OFFSET':
                self.offset.append(np.array(list(map(float, tok[i+1:i+4])))); i += 4
            elif t == 'CHANNELS':
                n = int(tok[i+1]); self.chans.append(tok[i+2:i+2+n]); i += 2 + n
            else:
                i += 1
        n = int(tok[i+2]); self.dt = float(tok[i+5])
        self.motion = np.array(list(map(float, tok[i+6:]))).reshape(n, -1)

    def fk(self, f):
        row, c = self.motion[f], 0
        R, P, out = [None]*len(self.names), [None]*len(self.names), {}
        for j, name in enumerate(self.names):
            m, pos = np.eye(3), np.zeros(3)
            for ch in self.chans[j]:
                v = row[c]; c += 1
                if ch.endswith('position'): pos['XYZ'.index(ch[0])] = v
                else: m = m @ _rot(ch[0], v)
            p = self.parent[j]
            if p < 0: R[j], P[j] = m, self.offset[j] + pos
            else: R[j], P[j] = R[p] @ m, P[p] + R[p] @ self.offset[j]
            out[name] = P[j]
            out[name + '_R'] = R[j]
            if j in self.ends: out[name + '_end'] = P[j] + R[j] @ self.ends[j]
        return out

    def frames(self):
        return [self.fk(f) for f in range(len(self.motion))]
