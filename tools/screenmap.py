#!/usr/bin/env python3
"""Print the iso screen map of a level's walkable +Y tiles (default view).

Usage: tools/screenmap.py data/levels/w2_l3.json [group=stop ...] [view=0..3]
Each screen cell (u, v) = (x - y*Dx, z - y*Dz) for view D shows the front-most top tile as
<group letter><height>; '*' marks cells where two top tiles overlap.
Tiles that touch on screen connect in the game, whatever their real height.
"""
import json, sys

def rot(v, axis, q):
    x, y, z = v
    for _ in range(q % 4):
        if axis == 0: x, y, z = x, -z, y
        elif axis == 1: x, y, z = z, y, -x
        else: x, y, z = -y, x, z
    return (x, y, z)

AX = {"+x": 0, "-x": 0, "+y": 1, "-y": 1, "+z": 2, "-z": 2}
VEC = {"+x": (1,0,0), "-x": (-1,0,0), "+y": (0,1,0), "-y": (0,-1,0), "+z": (0,0,1), "-z": (0,0,-1)}

def cells(b):
    if "box" in b:
        x0,y0,z0,x1,y1,z1 = b["box"]
        for x in range(min(x0,x1), max(x0,x1)+1):
            for y in range(min(y0,y1), max(y0,y1)+1):
                for z in range(min(z0,z1), max(z0,z1)+1):
                    yield (x,y,z)
    else:
        yield tuple(b["at"])

def main():
    lv = json.load(open(sys.argv[1]))
    over = dict(a.split("=") for a in sys.argv[2:])
    views = [(1, 1), (1, -1), (-1, -1), (-1, 1)]
    dx, dz = views[int(over.pop("view", lv.get("camera", {}).get("view", 0)))]
    solid = {}
    tops = []
    for gi, g in enumerate(lv["groups"]):
        stops = g.get("stops", [0]); idx = int(over.get(g["id"], g.get("initial", 0)))
        val = stops[idx]; t = g.get("type", "static")
        letter = g["id"][0].upper() if g["id"] != "static" else "s"
        for b in g["blocks"]:
            for c in cells(b):
                if t == "rotator":
                    p2 = [round(v*2) for v in g["pivot"]]
                    rel = tuple(c[i]*2 - p2[i] for i in range(3))
                    r = rot(rel, AX[g.get("axis", "+y")], val)
                    w = tuple((p2[i] + r[i]) // 2 for i in range(3))
                    faces = [rot(VEC[f], AX[g.get("axis", "+y")], val) for f in b.get("faces", ["+y"])]
                elif t == "slider":
                    a = VEC[g.get("axis", "+y")]
                    w = tuple(c[i] + a[i]*val for i in range(3)); faces = [VEC[f] for f in b.get("faces", ["+y"])]
                else:
                    w = c; faces = [VEC[f] for f in b.get("faces", ["+y"])]
                solid[w] = letter
                if b.get("walk", True) and b.get("kind", "cube") == "cube" and (0,1,0) in faces:
                    tops.append((w, letter))
    grid = {}
    for (x,y,z), l in tops:
        if (x, y+1, z) in solid: continue
        k = (x - y*dx, z - y*dz); d = x*dx + y + z*dz
        if k in grid:
            grid[k] = ("*", max(grid[k][1], d), y)
        else:
            grid[k] = (l, d, y)
    us = [k[0] for k in grid]; vs = [k[1] for k in grid]
    print("     " + "".join("%4d" % u for u in range(min(us), max(us)+1)))
    for v in range(min(vs), max(vs)+1):
        row = "%4d " % v
        for u in range(min(us), max(us)+1):
            e = grid.get((u,v))
            row += "   ." if not e else ("%4s" % ("%s%d" % (e[0], e[2])))
        print(row)

main()
