#!/usr/bin/env python3
"""House passability check (round 4): no impassable obstacles in any room.
Reads every room dumped by the game (`--dumplevel`), builds the walkable
surfaces (rect tops with >= player-height headroom) and links them with the
player's moves: walk off an edge and fall, jump a gap, jump + ledge-grab up to
CLIMB_MAX px, and walk up / down stair flights (ramps, both ways). In every room
each surface must be reachable from a door AND that door reachable back from it
(no one-way traps), and every door must reach every other door of the room, so
the whole chain of rooms is connected through its doors."""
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
    rects = d['rects']
    surf = []
    for rx, ry, rw, rh, k in rects:
        if k == 'ceiling':
            continue
        segs = [(rx, rx + rw)]
        for ox, oy, ow, oh, _ in rects:   # cut where something sits within PH above the top
            if oy < ry and oy + oh > ry - PH:
                segs = [s for a, b in segs for s in ((a, min(b, ox)), (max(a, ox + ow), b)) if s[1] - s[0] > 2 * R]
        surf += [(ry, a, b) for a, b in segs]
    return surf

def graph(d, surf):
    rects, C = d['rects'], CLIMB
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


def on(surf, x, y):
    for i, (sy, a, b) in enumerate(surf):
        if a - 1 <= x <= b + 1 and abs(sy - y) < 3:
            return i
    return None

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
    global CLIMB
    dump = load()
    CLIMB = dump['climb']
    fails, walk, area, foes, furn = 0, 0.0, 0.0, 0, 0
    for d in dump['rooms']:
        surf = surfaces(d)
        E = graph(d, surf)
        for x0, y0, x1, y1 in d['ramps']:   # stair flight: both ends linked, both ways
            i, j = on(surf, x0, y0), on(surf, x1, y1)
            if i is None or j is None:
                print('  %s: stair end not on a surface' % d['name']); fails += 1; continue
            E[i].add(j); E[j].add(i)
            walk += ((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5
        doors = [on(surf, x, y) for _, x, y, _t, _k in d['doors']]
        if None in doors:
            print('  %s: door not on a surface' % d['name']); fails += 1; continue
        fwd, back = reach(E, doors[0]), reach(E, doors[0], True)
        bad = [s for i, s in enumerate(surf) if i not in fwd or i not in back]
        bad_doors = [k for k in doors if k not in fwd or k not in back]
        bad_foes = [f for f in d['foes'] if on(surf, f[0], f[1]) not in fwd]
        walk += sum(max(0.0, min(b, d['w'] * 70) - max(a, 0.0)) for _, a, b in surf)
        area += d['w'] * d['h']
        foes += len(d['foes']); furn += d['furniture']
        status = 'ok' if not (bad or bad_doors or bad_foes) else 'FAIL'
        print('%-16s %5.1f x %.1f m  surfaces %2d  doors %d  foes %d  furniture %d  %s' % (d['name'], d['w'], d['h'], len(surf), len(doors), len(d['foes']), d['furniture'], status))
        for s_ in bad:
            print('  UNREACHABLE/ONE-WAY surface y=%.0f x=%.0f..%.0f' % s_)
        if bad_doors or bad_foes:
            print('  doors/foes unreachable:', bad_doors, bad_foes)
        fails += status != 'ok'
    # the house graph (round 7): every door leads somewhere and back, every room is reachable
    # from the garage, and the graph branches (hubs with 3+ doors, loops = more than one route)
    rooms = {d['name']: d for d in dump['rooms']}
    links = 0
    for d in dump['rooms']:
        for i, (_, _x, _y, to, k) in enumerate(d['doors']):
            back = rooms[to]['doors'][k] if to in rooms and 0 <= k < len(rooms[to]['doors']) else None
            if back is None or back[3] != d['name'] or back[4] != i:
                print('  %s door %d -> %s: no door back' % (d['name'], i, to)); fails += 1
            links += 1
    seen, q = {'Garage'}, deque(['Garage'])
    while q:
        for dd in rooms[q.popleft()]['doors']:
            if dd[3] not in seen:
                seen.add(dd[3]); q.append(dd[3])
    hubs = sum(1 for d in dump['rooms'] if len(d['doors']) >= 3)
    loops = links // 2 - len(rooms) + 1
    dead = sum(1 for d in dump['rooms'] if len(d['doors']) == 1)
    print('graph: %d rooms reachable of %d, %d door links, %d hubs (3+ doors), %d independent loops, %d side rooms (dead ends), back doors %d' % (
        len(seen), len(rooms), links // 2, hubs, loops, dead, sum(1 for d in dump['rooms'] for dd in d['doors'] if dd[0] == 0)))
    if len(seen) != len(rooms) or loops < 2 or hubs < 3:
        print('  graph FAIL'); fails += 1
    print('rooms %d, floor area %.0f m2, walkable %.0f m, enemies %d, furniture %d' % (len(dump['rooms']), area, walk / 70, foes, furn))
    print('PASS: every surface reachable both ways from the doors, all rooms linked' if not fails else 'FAIL: %d rooms' % fails)
    sys.exit(1 if fails else 0)

main()
