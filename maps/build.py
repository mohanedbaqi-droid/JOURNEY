"""Builds the offline search and routing files for each Iraqi governorate.

Input: iraq-latest.osm.pbf (OpenStreetMap, ODbL). Output in out/:
  <code>.graph        road graph for routing (format below)
  <code>.places.json  [[name, lat, lon, kind], ...] for search
  index.json          the governorates, their boxes and file sizes
The map tiles are made separately by planetiler from the same boxes.

Graph, little endian: "SIQG", u32 version, u32 nodes, u32 edges, u32 names;
nodes x (i32 lat e6, i32 lon e6); (nodes+1) x u32 first edge;
edges x (u32 to, u32 decimetres, u8 km/h, u8 flags, u32 name index);
names x (u16 length, utf-8). Flags: 1 = a car may go this way, 2 = roundabout.
Every road is stored both ways, so walking may go against a one-way street.
"""
import heapq
import json
import math
import os
import struct
import sys

import osmium

SPEEDS = {"motorway": 100, "trunk": 80, "primary": 60, "secondary": 50, "tertiary": 45,
          "unclassified": 35, "residential": 30, "living_street": 15, "service": 15, "road": 30,
          "track": 15, "motorway_link": 50, "trunk_link": 45, "primary_link": 40,
          "secondary_link": 35, "tertiary_link": 30}
KINDS = ("amenity", "shop", "tourism", "leisure", "office", "healthcare", "historic", "aeroway",
         "place", "man_made", "craft", "public_transport", "landuse", "building")


# The names the owner uses.
CALLED = {"IQ-QA": "الديوانية"}


def name_of(tags):
    return tags.get("name:ar") or tags.get("name") or tags.get("name:en") or ""


def meters(a, b):
    y = math.radians(b[0] - a[0])
    x = math.radians(b[1] - a[1]) * math.cos(math.radians((a[0] + b[0]) / 2))
    return 6371000.0 * math.hypot(x, y)


class Regions(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.found = {}

    def area(self, a):
        t = a.tags
        code = t.get("ISO3166-2", "")
        if t.get("boundary") != "administrative" or not code.startswith("IQ-") or t.get("admin_level") != "4":
            return
        lats, lons = [], []
        for ring in a.outer_rings():
            for n in ring:
                lats.append(n.lat)
                lons.append(n.lon)
        if not lats:
            return
        self.found[code] = {
            "code": code,
            "ar": CALLED.get(code) or t.get("name:ar") or t.get("name") or code,
            "en": t.get("name:en") or code,
            "bbox": [round(min(lons) - 0.02, 4), round(min(lats) - 0.02, 4),
                     round(max(lons) + 0.02, 4), round(max(lats) + 0.02, 4)],
        }


class Data(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.roads = []    # (node ids, [(lat, lon)], kmh, one way, roundabout, name)
        self.places = []   # (name, lat, lon, kind)
        self.streets = set()

    def place(self, tags, lat, lon):
        name = name_of(tags)
        if not name:
            return
        for k in KINDS:
            v = tags.get(k)
            if v:
                self.places.append((name, lat, lon, v if v != "yes" else k))
                return

    def node(self, n):
        if n.tags and n.location.valid():
            self.place(n.tags, n.location.lat, n.location.lon)

    def way(self, w):
        try:
            points = [(n.location.lat, n.location.lon) for n in w.nodes]
        except osmium.InvalidLocationError:
            return
        if not points:
            return
        t = w.tags
        highway = t.get("highway")
        if highway in SPEEDS and len(points) > 1:
            if t.get("access") in ("private", "no") or t.get("motor_vehicle") == "no" or t.get("area") == "yes":
                return
            kmh = SPEEDS[highway]
            limit = t.get("maxspeed", "")
            if limit.isdigit():
                kmh = min(130, max(10, int(limit)))
            ids = [n.ref for n in w.nodes]
            roundabout = t.get("junction") in ("roundabout", "circular")
            oneway = t.get("oneway")
            if oneway == "-1":
                ids.reverse()
                points = points[::-1]
            one = oneway in ("yes", "1", "true", "-1") or roundabout or highway == "motorway"
            name = name_of(t)
            self.roads.append((ids, points, kmh, one, roundabout, name))
            if name:
                mid = points[len(points) // 2]
                key = (name, round(mid[0] * 50), round(mid[1] * 50))
                if key not in self.streets:
                    self.streets.add(key)
                    self.places.append((name, mid[0], mid[1], "street"))
        else:
            lat = sum(p[0] for p in points) / len(points)
            lon = sum(p[1] for p in points) / len(points)
            self.place(t, lat, lon)


def overture(path, places):
    """Adds the shops and services of Overture Maps (overturemaps.org) that
    OpenStreetMap does not name: confident ones, inside Iraq, and not one on
    the same spot as a named OpenStreetMap place."""
    def cell(lat, lon):
        return int(lat * 2000), int(lon * 2000)

    taken = {}
    for name, lat, lon, kind in places:
        if kind != "street":
            taken.setdefault(cell(lat, lon), []).append((lat, lon))

    def near(lat, lon):
        y, x = cell(lat, lon)
        return any(meters((lat, lon), p) < 25 for i in (-1, 0, 1) for j in (-1, 0, 1)
                   for p in taken.get((y + i, x + j), ()))

    seen, added = set(), 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip().lstrip("\x1e")
            if not line:
                continue
            feature = json.loads(line)
            t = feature.get("properties") or {}
            name = ((t.get("names") or {}).get("primary") or "").strip()
            countries = [a.get("country") for a in t.get("addresses") or [] if a]
            point = (feature.get("geometry") or {}).get("coordinates")
            if not name or "IQ" not in countries or (t.get("confidence") or 0) < 0.5 or not point:
                continue
            lon, lat = point
            key = (name.lower(), cell(lat, lon))
            if key in seen or near(lat, lon):
                continue
            seen.add(key)
            places.append((name, lat, lon, (t.get("categories") or {}).get("primary") or "place"))
            added += 1
    print("Overture places added:", added, flush=True)
    if not added:
        sys.exit("no Overture places were read")


def inside(box, lat, lon):
    return box[0] <= lon <= box[2] and box[1] <= lat <= box[3]


def kept(ids, points, shared):
    """The points of a way that routing needs: its ends, where roads meet, and
    where leaving a point out would move the road more than 6 m."""
    k = math.cos(math.radians(points[0][0]))
    xy = [(p[1] * 111320 * k, p[0] * 110540) for p in points]
    keep = {0, len(points) - 1}
    keep.update(i for i, ref in enumerate(ids) if ref in shared)
    marks = sorted(keep)
    todo = list(zip(marks, marks[1:]))
    while todo:
        a, b = todo.pop()
        (ax, ay), (bx, by) = xy[a], xy[b]
        dx, dy = bx - ax, by - ay
        square = dx * dx + dy * dy
        worst, at = 6.0, None
        for i in range(a + 1, b):
            px, py = xy[i][0] - ax, xy[i][1] - ay
            t = max(0.0, min(1.0, (px * dx + py * dy) / square)) if square else 0.0
            d = math.hypot(px - t * dx, py - t * dy)
            if d > worst:
                worst, at = d, i
        if at is not None:
            keep.add(at)
            todo += [(a, at), (at, b)]
    return sorted(keep)


def graph(roads, box, shared):
    index, nodes, adjacency, names, name_index = {}, [], [], [""], {"": 0}
    parent = []

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    def node(ref, p):
        i = index.get(ref)
        if i is None:
            i = index[ref] = len(nodes)
            nodes.append(p)
            adjacency.append([])
            parent.append(i)
        return i

    for ids, points, kmh, one, roundabout, name in roads:
        if name not in name_index:
            name_index[name] = len(names)
            names.append(name)
        n = name_index[name]
        flag = 2 if roundabout else 0
        marks = kept(ids, points, shared)
        for k, m in zip(marks, marks[1:]):
            if not (inside(box, *points[k]) and inside(box, *points[m])):
                continue
            a, b = node(ids[k], points[k]), node(ids[m], points[m])
            if a == b:
                continue
            # The length along the road as drawn, not along the straight piece.
            length = max(1, int(sum(meters(points[i], points[i + 1]) for i in range(k, m)) * 10))
            adjacency[a].append((b, length, kmh, flag | 1, n))
            adjacency[b].append((a, length, kmh, flag | (0 if one else 1), n))
            parent[root(a)] = root(b)

    # Small islands of road would catch the start or the end and give no route.
    size = {}
    for i in range(len(nodes)):
        size[root(i)] = size.get(root(i), 0) + 1
    keep = [i for i in range(len(nodes)) if size[root(i)] >= 40]
    new = {old: i for i, old in enumerate(keep)}
    nodes = [nodes[i] for i in keep]
    adjacency = [[(new[e[0]],) + e[1:] for e in adjacency[i]] for i in keep]
    return nodes, adjacency, names


def write_graph(path, nodes, adjacency, names):
    edges = sum(len(a) for a in adjacency)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sIIII", b"SIQG", 1, len(nodes), edges, len(names)))
        for lat, lon in nodes:
            f.write(struct.pack("<ii", int(round(lat * 1e6)), int(round(lon * 1e6))))
        at = 0
        for a in adjacency:
            f.write(struct.pack("<I", at))
            at += len(a)
        f.write(struct.pack("<I", at))
        for a in adjacency:
            for e in a:
                f.write(struct.pack("<IIBBI", *e))
        for name in names:
            raw = name.encode("utf-8")[:60000]
            f.write(struct.pack("<H", len(raw)) + raw)


def check(nodes, adjacency, start, goal):
    """The road distance between two points, or None."""
    usable = [i for i in range(len(nodes)) if any(e[3] & 1 for e in adjacency[i])]
    s = min(usable, key=lambda i: meters(nodes[i], start))
    g = min(usable, key=lambda i: meters(nodes[i], goal))
    best, queue = {s: 0}, [(0, s, 0)]
    while queue:
        cost, u, length = heapq.heappop(queue)
        if u == g:
            return length / 10
        if cost > best[u]:
            continue
        for to, dm, kmh, flags, _ in adjacency[u]:
            if not flags & 1:
                continue
            c = cost + dm / kmh
            if c < best.get(to, 1e18):
                best[to] = c
                heapq.heappush(queue, (c, to, length + dm))
    return None


def main(pbf):
    os.makedirs("out", exist_ok=True)
    regions = Regions()
    regions.apply_file(pbf, locations=True)
    if "IQ-BA" not in regions.found:
        sys.exit("no governorate boundaries found: %s" % sorted(regions.found))
    data = Data()
    data.apply_file(pbf, locations=True)
    if len(sys.argv) > 2:
        overture(sys.argv[2], data.places)
    # The whole country as one download, so routes may cross governorates.
    boxes = [r["bbox"] for r in regions.found.values()]
    regions.found["IQ"] = {"code": "IQ", "ar": "العراق كله", "en": "All of Iraq",
                           "bbox": [min(b[0] for b in boxes), min(b[1] for b in boxes),
                                    max(b[2] for b in boxes), max(b[3] for b in boxes)]}
    seen, shared = set(), set()
    for road in data.roads:
        for ref in road[0]:
            (shared if ref in seen else seen).add(ref)
    del seen
    index = []
    for code, region in sorted(regions.found.items()):
        box = region["bbox"]
        nodes, adjacency, names = graph(data.roads, box, shared)
        write_graph("out/%s.graph" % code, nodes, adjacency, names)
        places = [[n, round(a, 5), round(o, 5), k] for n, a, o, k in data.places if inside(box, a, o)]
        with open("out/%s.places.json" % code, "w", encoding="utf-8") as f:
            json.dump(places, f, ensure_ascii=False, separators=(",", ":"))
        print(code, region["en"], "nodes", len(nodes), "places", len(places), flush=True)
        if code == "IQ-BA":
            km = check(nodes, adjacency, (30.5085, 47.7804), (30.3890, 47.7010))
            print("check Basra to Zubair:", km, "m")
            if not km or not 10000 < km < 60000:
                sys.exit("the Basra route check failed")
        index.append(region)
    with open("out/index.json", "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False)


def sizes():
    """After the tiles are made: the size of every file, for the apps."""
    index = json.load(open("out/index.json", encoding="utf-8"))
    for r in index:
        for key, suffix in (("map", ".mbtiles"), ("graph", ".graph"), ("places", ".places.json")):
            r[key] = os.path.getsize("out/" + r["code"] + suffix)
        print(r["code"], r["en"], "map %.1f MB, graph %.1f MB, places %.1f MB" %
              (r["map"] / 1e6, r["graph"] / 1e6, r["places"] / 1e6))
    json.dump(index, open("out/index.json", "w", encoding="utf-8"), ensure_ascii=False)


if __name__ == "__main__":
    sizes() if sys.argv[1] == "sizes" else main(sys.argv[1])
