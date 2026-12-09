#!/usr/bin/env python3
"""Level passability check (round 3): no impassable obstacles.
Reads the level geometry dumped by the game (`--dumplevel`), builds the walkable
surfaces (rect tops with >= player-height headroom) and links them with the
player's moves: walk off an edge and fall, jump a gap, or jump + ledge-grab up
to CLIMB_MAX px. Every surface (roofs excluded) must be reachable from the spawn
AND the spawn reachable back from it (no one-way traps)."""
import json, subprocess, sys
from collections import deque

PH = 122.0      # player standing height (capsule) px
REACH = 60.0    # horizontal reach to a ledge edge
GAP = 250.0     # running jump gap at no rise
R = 8.0         # player half-width

def load():
    out = subprocess.run(['/home/box/bin/godot', '--headless', '--path', 'project', '--', '--dumplevel'],
                         capture_output=True, text=True, timeout=120).stdout
    line = [l for l in out.splitlines() if l.startswith('{"')][0]
    return json.loads(line)

def solid(rects, x0, x1, y0, y1):
    """any rect overlapping the open box?"""
    return any(rx < x1 and rx + rw > x0 and ry < y1 and ry + rh > y0 for rx, ry, rw, rh, _ in rects)

def surfaces(d):
    rects, roofs = d['rects'], [tuple(r) for r in d['roofs']]
    surf = []
    for rx, ry, rw, rh, k in rects:
        if (rx, ry, rw, rh) in roofs:
            continue
        segs = [(rx, rx + rw)]
        for ox, oy, ow, oh, _ in rects:   # cut where something sits within PH above the top
            if oy < ry and oy + oh > ry - PH:
                segs = [s for a, b in segs for s in ((a, min(b, ox)), (max(a, ox + ow), b)) if s[1] - s[0] > 2 * R]
        surf += [(ry, a, b) for a, b in segs]
    return surf

def graph(d, surf):
    rects, C = d['rects'], d['climb']
    def below(x, y):   # first surface under (x, y)
        best = None
        for i, (sy, a, b) in enumerate(surf):
            if a <= x <= b and sy >= y and (best is None or sy < surf[best][0]):
                best = i
        return best
    E = {i: set() for i in range(len(surf))}
    for i, (y, a, b) in enumerate(surf):
        for side, ex in ((-1, a), (1, b)):
            x = ex + side * (R + 2)
            if not solid(rects, x - R, x + R, y - PH, y - 1):        # step off the edge and fall
                j = below(x, y)
                if j is not None:
                    E[i].add(j)
                for j, (y2, a2, b2) in enumerate(surf):               # jump a gap
                    near = a2 if side > 0 else b2
                    g = (near - ex) * side
                    if j != i and 0 <= g <= GAP and y - 60 <= y2 <= y + 400 and not solid(rects, min(ex, near), max(ex, near), min(y, y2) - PH, min(y, y2) - 1):
                        E[i].add(j)
        for j, (y2, a2, b2) in enumerate(surf):                       # ledge climb up
            rise = y - y2
            if j == i or rise <= 0 or rise > C:
                continue
            for edge, side in ((a2, 1), (b2, -1)):   # approach edge from outside the target
                xs = edge - side * (R + 1)
                xs = min(max(xs, a + R), b - R)
                if abs(xs - edge) > REACH or (a2 < xs < b2):
                    continue
                if not solid(rects, xs - R, xs + R, y2 - PH, y - 1):
                    E[i].add(j)
                    break
    return E

def reach(E, s, rev=False):
    if rev:
        R_ = {i: set() for i in E}
        for i in E:
            for j in E[i]:
                R_[j].add(i)
        E = R_
    seen, q = {s}, deque([s])
    while q:
        for j in E[q.popleft()]:
            if j not in seen:
                seen.add(j); q.append(j)
    return seen

def main():
    d = load()
    surf = surfaces(d)
    E = graph(d, surf)
    sx, sy = d['spawn']
    start = min(range(len(surf)), key=lambda i: (surf[i][1] - 1 > sx or sx > surf[i][2] + 1, abs(surf[i][0] - sy - 10)))
    fwd, back = reach(E, start), reach(E, start, True)
    bad = [s for i, s in enumerate(surf) if i not in fwd or i not in back]
    walk = sum(b - a for _, a, b in surf)
    bx, by, bw, bh = d['bounds']
    print('surfaces %d, walkable %.0f px (%.0f m), bounds %.0fx%.0f px, enemies %d, furniture %d' %
          (len(surf), walk, walk / 70, bw, bh, d['enemies'], d['furniture']))
    for s in bad:
        print('  UNREACHABLE/ONE-WAY surface y=%.0f x=%.0f..%.0f (fwd=%s back=%s)' % (s[0], s[1], s[2], surf.index(s) in fwd, surf.index(s) in back))
    print('PASS: every surface reachable both ways' if not bad else 'FAIL: %d surfaces' % len(bad))
    sys.exit(1 if bad else 0)

main()
