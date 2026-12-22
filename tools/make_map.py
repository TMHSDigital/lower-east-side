#!/usr/bin/env python3
"""Makes lower_east_side/data/les.json from two OpenStreetMap (Overpass) exports.

    python -I tools/make_map.py OLD NEW OUT

OLD is the first map's file (from git: 54cbc96:lower_east_side/data/les.json). Every way in
it is kept, first and in order, so its blocks stay exactly as they were: the baked places and
zones stand on them. From NEW it adds the ways that

  * lie at least partly in the outline (POLY in scripts/world/outline.gd),
  * have an id OLD doesn't have,
  * have less than 90% of their length in the first map's box, and
  * don't redraw something OLD already has: a building mostly on one of OLD's, or a street
    mostly along one of OLD's of the same kind. Mappers split and replace ways between two
    exports, so the ids alone don't show it.

Only the tags the game reads are kept, plus water, coastline and park ways for later.
The exports are data from the internet: nothing in them is run, and -I keeps Python from
importing anything that lies beside them.
"""
import json
import math
import re
import sys
from pathlib import Path

OUTLINE = Path(__file__).resolve().parent.parent / "lower_east_side/scripts/world/outline.gd"
# As in scripts/city_builder.gd: ORIGIN, and the first map's box (M1_BBOX).
ORIGIN = (40.7190, -73.98725)
M1_BOX = (40.7155, -73.9925, 40.7225, -73.9820)  # south, west, north, east
M_PER_LAT = 110540.0
M_PER_LON = 111320.0 * math.cos(math.radians(ORIGIN[0]))
TAGS = {"building", "building:levels", "building:min_level", "height", "min_height", "highway", "name",
        "bridge", "covered", "layer", "location", "tunnel", "natural", "leisure"}
INSIDE_M1 = 0.9  # a new way with this share of its length in the first map's box is left out
SAME = 0.5  # a new way with this share of it on one of OLD's is that one redrawn
STREET_GAP = 0.5  # metres between two drawings of one street; more would catch short paths that only meet it


def read_outline():
    text = OUTLINE.read_text(encoding="utf-8")
    body = re.search(r"const POLY: PackedVector2Array = \[(.*?)\n\]", text, re.S).group(1)
    return [(float(x), float(y)) for x, y in re.findall(r"Vector2\(([-\d.]+), ([-\d.]+)\)", body)]


def read_ways(path):
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    remark = str(data.get("remark", ""))
    if "error" in remark.lower():
        sys.exit(f"{path} is only part of an export: {remark[:200]}")
    ways = []
    for e in data["elements"]:
        if e.get("type") == "way" and len(e.get("geometry") or []) >= 2:
            geometry = [{"lat": float(p["lat"]), "lon": float(p["lon"])} for p in e["geometry"]]
            tags = {k: str(v) for k, v in (e.get("tags") or {}).items() if k in TAGS}
            ways.append({"type": "way", "id": int(e["id"]), "geometry": geometry, "tags": tags})
    return data.get("osm3s", {}), ways


def metres(way):
    return [((p["lon"] - ORIGIN[1]) * M_PER_LON, -(p["lat"] - ORIGIN[0]) * M_PER_LAT) for p in way["geometry"]]


def in_polygon(p, poly):
    inside = False
    for (ax, ay), (bx, by) in zip(poly, poly[-1:] + poly[:-1]):
        if (ay > p[1]) != (by > p[1]) and p[0] < (bx - ax) * (p[1] - ay) / (by - ay) + ax:
            inside = not inside
    return inside


def steps(pts, step=2.0):
    """Points about every `step` metres along a line, each with the length it stands for."""
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        length = math.hypot(bx - ax, by - ay)
        n = max(1, math.ceil(length / step))
        for k in range(n):
            t = (k + 0.5) / n
            yield (ax + (bx - ax) * t, ay + (by - ay) * t), length / n


def share(pts, test):
    """The share of a line's length that passes `test`."""
    total = hit = 0.0
    for p, length in steps(pts):
        total += length
        hit += length if test(p) else 0.0
    return hit / total if total else 0.0


def box_of(pts):
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    return min(xs), min(ys), max(xs), max(ys)


def boxes_meet(a, b):
    return a[0] <= b[2] and b[0] <= a[2] and a[1] <= b[3] and b[1] <= a[3]


def area_share(pts, others):
    """About how much of a footprint lies on the others, on a grid of points."""
    x0, y0, x1, y1 = box_of(pts)
    step = max(1.0, max(x1 - x0, y1 - y0) / 30)
    total = hit = 0
    y = y0 + step / 2
    while y < y1:
        x = x0 + step / 2
        while x < x1:
            if in_polygon((x, y), pts):
                total += 1
                hit += any(in_polygon((x, y), o) for o in others)
            x += step
        y += step
    return hit / total if total else 0.0


def near_line(p, line, gap):
    for (ax, ay), (bx, by) in zip(line, line[1:]):
        dx, dy = bx - ax, by - ay
        d2 = dx * dx + dy * dy
        t = max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - ay) * dy) / d2)) if d2 else 0.0
        if math.hypot(p[0] - ax - t * dx, p[1] - ay - t * dy) <= gap:
            return True
    return False


def underground(tags):
    """As is_underground() in scripts/world/street_trim.gd: the game doesn't build these."""
    try:
        layer = float(tags.get("layer", "0"))
    except ValueError:
        layer = 0.0
    return tags.get("location") == "underground" or layer < 0


def redraws(way, pts, old):
    """True if `way` is one of the old ways drawn again under another id."""
    box = box_of(pts)
    if "building" in way["tags"]:
        below = underground(way["tags"])  # a building over a subway station isn't the station
        on = [o for t, b, o in old if "building" in t and underground(t) == below and boxes_meet(box, b)]
        return bool(on) and area_share(pts, on) >= SAME
    kind = way["tags"].get("highway")
    if kind is None:
        return False
    grown = (box[0] - STREET_GAP, box[1] - STREET_GAP, box[2] + STREET_GAP, box[3] + STREET_GAP)
    on = [o for t, b, o in old if t.get("highway") == kind and boxes_meet(grown, b)]
    return bool(on) and share(pts, lambda p: any(near_line(p, o, STREET_GAP) for o in on)) >= SAME


def wanted(way):
    tags = way["tags"]
    return "building" in tags or "highway" in tags or tags.get("natural") in ("water", "coastline") or tags.get("leisure") == "park"


def main(old_path, new_path, out_path):
    outline = read_outline()
    _, kept = read_ways(old_path)
    stamp, new = read_ways(new_path)
    old = [(w["tags"], box_of(pts), pts) for w in kept for pts in [metres(w)]]
    ids = {w["id"] for w in kept}
    south, west, north, east = M1_BOX
    x0, x1 = (west - ORIGIN[1]) * M_PER_LON, (east - ORIGIN[1]) * M_PER_LON
    y0, y1 = -(north - ORIGIN[0]) * M_PER_LAT, -(south - ORIGIN[0]) * M_PER_LAT
    added = []
    for way in sorted(new, key=lambda w: w["id"]):
        pts = metres(way)
        if way["id"] in ids or not wanted(way):
            continue
        if not (any(in_polygon(p, outline) for p in pts) or any(in_polygon(p, outline) for p, _ in steps(pts))):
            continue
        if share(pts, lambda p: x0 <= p[0] <= x1 and y0 <= p[1] <= y1) >= INSIDE_M1:
            continue
        if redraws(way, pts, old):
            print(f"left out {way['id']} {way['tags']}: the old file has it under another id")
            continue
        ids.add(way["id"])
        added.append(way)
    head = {"version": 0.6, "generator": "tools/make_map.py, from two Overpass API exports", "osm3s": stamp}
    lines = [json.dumps(w, ensure_ascii=False, separators=(",", ":")) for w in kept + added]
    text = json.dumps(head, ensure_ascii=False)[:-1] + ', "elements": [\n' + ",\n".join(lines) + "\n]}\n"
    json.loads(text)
    Path(out_path).write_text(text, encoding="utf-8", newline="\n")
    print(f"kept {len(kept)} ways and added {len(added)}: "
          f"{sum('building' in w['tags'] for w in kept + added)} buildings, "
          f"{sum('highway' in w['tags'] for w in kept + added)} streets and paths, {len(text.encode()) / 1e6:.1f} MB")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
