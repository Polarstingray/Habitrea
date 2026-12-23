#!/usr/bin/env python3
"""Builds the Level 1 scenes (the broken castle) from the layout below.

    python3 tools/build_level1.py

Writes scenes/areas/castle_courtyard.tscn, castle_ground.tscn,
castle_upper.tscn and royal_corridor.tscn. Rerunning overwrites them, so
change the layout here rather than in the editor (or stop using this script
once you start hand-editing the scenes). Reference picture:
docs/level1-layout.html. Coordinates are world pixels, north up (y negative),
the same numbers as the diagram.

How a room is described:
  floor(region, color, x, y, w, h)  rectangles, may overlap (first one wins).
      Every rect edge must sit on the 8 px grid. Adjacent rects join up.
  Walls are generated: every non-floor cell within 16 px of a floor cell
  becomes wall, except cells inside hole(...) rects (fog gate gaps).
  wall(x, y, w, h) / pillar(x, y, r) add interior obstacles (rubble, rails).
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CELL = 8
WALL_CELLS = 2  # 16 px walls
AREAS = "res://scenes/areas/"

DRUNK = "res://scenes/enemies/drunk_goblin.tscn"
CROSSBOW = "res://scenes/enemies/crossbow_goblin.tscn"
MUTATED = "res://scenes/enemies/mutated_goblin.tscn"
ORC = "res://scenes/enemies/mutated_orc.tscn"
DUMMY = "res://scenes/enemies/training_dummy.tscn"

C_GRASS = (0.15, 0.18, 0.12)
C_PAVING = (0.17, 0.17, 0.15)
C_PATH = (0.18, 0.16, 0.13)
C_CASTLE = (0.17, 0.16, 0.16)
C_ROOM = (0.15, 0.14, 0.15)
C_STAIRS = (0.26, 0.24, 0.21)
C_ROYAL = (0.21, 0.11, 0.11)
C_WALL = (0.3, 0.28, 0.26)
C_RUBBLE = (0.27, 0.25, 0.21)


def v2(x, y):
    return "Vector2(%s, %s)" % (_n(x), _n(y))


def _n(x):
    return str(int(x)) if float(x).is_integer() else repr(float(x))


def color(c, a=1):
    return "Color(%s, %s, %s, %s)" % (c[0], c[1], c[2], a)


def poly(points):
    return "PackedVector2Array(%s)" % ", ".join("%s, %s" % (_n(x), _n(y)) for x, y in points)


def rect_pts(x, y, w, h):
    return [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]


def merge_cells(cells):
    """Cells (cx, cy) -> list of (x, y, w, h) rects in px: row runs, then
    identical runs stacked vertically."""
    rows = {}
    for cx, cy in cells:
        rows.setdefault(cy, []).append(cx)
    runs = {}  # (x0, x1) -> list of rows
    out = []
    open_runs = {}  # (x0, x1) -> [y_start, y_end]
    for cy in sorted(rows):
        xs = sorted(rows[cy])
        cur = []
        start = prev = xs[0]
        for x in xs[1:]:
            if x == prev + 1:
                prev = x
                continue
            cur.append((start, prev + 1))
            start = prev = x
        cur.append((start, prev + 1))
        new_open = {}
        for run in cur:
            if run in open_runs and open_runs[run][1] == cy:
                open_runs[run][1] = cy + 1
                new_open[run] = open_runs.pop(run)
            else:
                new_open[run] = [cy, cy + 1]
        for run, (y0, y1) in open_runs.items():
            out.append((run[0], y0, run[1] - run[0], y1 - y0))
        open_runs = new_open
    for run, (y0, y1) in open_runs.items():
        out.append((run[0], y0, run[1] - run[0], y1 - y0))
    return [(x * CELL, y * CELL, w * CELL, h * CELL) for x, y, w, h in sorted(out, key=lambda r: (r[1], r[0]))]


class Room:
    def __init__(self, file, root_name):
        self.file = file
        self.root_name = root_name
        self.ext = {}      # path -> (type, id)
        self.subs = {}     # key -> (id, text)
        self.regions = []  # [name, color, [rects]]
        self.extra_walls = []
        self.pillars = []
        self.holes = []
        self.decor = []    # node blocks under Decor
        self.blocks = []   # node blocks after Walls
        self.player = None

    # --- resources ---
    def res(self, path, kind=None):
        if path not in self.ext:
            kind = kind or ("Script" if path.endswith(".gd") else "PackedScene")
            self.ext[path] = (kind, "r%d" % (len(self.ext) + 1))
        return 'ExtResource("%s")' % self.ext[path][1]

    def rect_shape(self, w, h):
        key = ("rect", w, h)
        if key not in self.subs:
            sid = "Rect_%s_%s" % (_n(w), _n(h))
            self.subs[key] = (sid, '[sub_resource type="RectangleShape2D" id="%s"]\nsize = %s\n' % (sid, v2(w, h)))
        return 'SubResource("%s")' % self.subs[key][0]

    def circle_shape(self, r):
        key = ("circle", r)
        if key not in self.subs:
            sid = "Circle_%s" % _n(r)
            self.subs[key] = (sid, '[sub_resource type="CircleShape2D" id="%s"]\nradius = %s\n' % (sid, float(r)))
        return 'SubResource("%s")' % self.subs[key][0]

    # --- layout ---
    def floor(self, region, col, x, y, w, h):
        for r in self.regions:
            if r[0] == region:
                r[2].append((x, y, w, h))
                return
        self.regions.append([region, col, [(x, y, w, h)]])

    def wall(self, x, y, w, h, col=C_RUBBLE):
        self.extra_walls.append((x, y, w, h, col))

    def pillar(self, x, y, r):
        self.pillars.append((x, y, r))

    def hole(self, x, y, w, h):
        self.holes.append((x, y, w, h))

    def deco(self, name, col, pts, alpha=1.0, z=None):
        props = {"color": color(col, alpha), "polygon": poly(pts)}
        if z is not None:
            props = {"z_index": str(z), **props}
        self.decor.append(node(name, "Polygon2D", "Decor", props=props))

    def add(self, text):
        self.blocks.append(text)

    # --- actors ---
    def enemy(self, name, scene, x, y, **props):
        paths = [k for k, v in props.items() if isinstance(v, (NP, list))]
        p = {k: fmt(v) for k, v in props.items()}
        p = {"position": v2(x, y), **p}
        self.add(node(name, parent=".", instance=self.res(scene), props=p, node_paths=paths))

    def area(self, name, x, y, w, h):
        """Player-detecting Area2D (aggro zone / aggro line)."""
        self.add(node(name, "Area2D", props={"position": v2(x, y), "collision_layer": "0", "collision_mask": "2"}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))

    def gate(self, name, x, y, w, h):
        self.add(node(name, "StaticBody2D", props={"position": v2(x, y), "collision_layer": "1", "collision_mask": "0"}))
        self.add(node("Visual", "Polygon2D", name, props={"color": "Color(0.8, 0.15, 0.1, 1)",
                                                           "polygon": poly(rect_pts(-w / 2, -h / 2, w, h))}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))

    def door(self, name, x, y, w, h, target, spawn, label):
        self.add(node(name, "Area2D", props={
            "position": v2(x, y), "collision_layer": "0", "collision_mask": "2",
            "script": self.res("res://scripts/areas/door.gd"),
            "target_scene": '"%s%s.tscn"' % (AREAS, target) if target else '""',
            "target_spawn": v2(*spawn), "label_text": '"%s"' % label}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))

    def checkpoint(self, name, x, y, cid):
        self.add(node(name, parent=".", instance=self.res(AREAS + "checkpoint.tscn"),
                      props={"position": v2(x, y), "id": '&"%s"' % cid}))

    def shard(self, name, x, y):
        self.add(node(name, parent=".", instance=self.res(AREAS + "shard_pickup.tscn"), props={"position": v2(x, y)}))

    def item(self, name, x, y, item_id):
        """Any item pickup (id from autoload/items.gd), e.g. a weapon."""
        self.add(node(name, parent=".", instance=self.res(AREAS + "shard_pickup.tscn"),
                      props={"position": v2(x, y), "item": '"%s"' % item_id}))

    def lever(self, name, x, y):
        self.add(node(name, parent=".", instance=self.res(AREAS + "ambush_lever.tscn"), props={"position": v2(x, y)}))

    def ambush(self, name, lines, spawns, gate, exit_gate=None, lever=None, reward_gate=None):
        """lines: [(x, y, w, h)] trigger rects (world). spawns: [(name, scene, x, y)]."""
        self.add(node(name + "Spawns", "Node2D"))
        for sname, _scene, sx, sy in spawns:
            self.add(node(sname, "Marker2D", name + "Spawns", props={"position": v2(sx, sy)}))
        refs = {"spawns": NP(name + "Spawns"), "gate": NP(gate)}
        if exit_gate:
            refs["exit_gate"] = NP(exit_gate)
        if lever:
            refs["lever"] = NP(lever)
        if reward_gate:
            refs["reward_gate"] = NP(reward_gate)
        scenes = "Array[PackedScene]([%s])" % ", ".join(self.res(s[1]) for s in spawns)
        props = {"collision_layer": "0", "collision_mask": "2",
                 "script": self.res("res://scripts/areas/ambush_encounter.gd"), "enemy_scenes": scenes}
        props.update({k: fmt(v) for k, v in refs.items()})
        self.add(node(name, "Area2D", props=props, node_paths=list(refs)))
        for i, (lx, ly, lw, lh) in enumerate(lines):
            self.add(node("Line%d" % (i + 1), "CollisionShape2D", name,
                          props={"position": v2(lx, ly), "shape": self.rect_shape(lw, lh)}))

    def pedestal(self, name, x, y):
        """Placeholder for an item that isn't in the game yet."""
        self.deco(name, (0.89, 0.73, 0.23), rect_pts(x - 9, y - 9, 18, 18))
        self.deco(name + "Top", (0.2, 0.17, 0.12), rect_pts(x - 6, y - 6, 12, 12))

    # --- output ---
    def _cells(self):
        owner = {}
        for i, (_name, _col, rects) in enumerate(self.regions):
            for x, y, w, h in rects:
                assert x % CELL == 0 and y % CELL == 0 and w % CELL == 0 and h % CELL == 0, (self.file, x, y, w, h)
                for cy in range(y // CELL, (y + h) // CELL):
                    for cx in range(x // CELL, (x + w) // CELL):
                        owner.setdefault((cx, cy), i)
        return owner

    def write(self):
        owner = self._cells()
        out_blocks = []
        out_blocks.append(node(self.root_name, "Node2D", None, props={"script": self.res("res://scripts/areas/room.gd")}))
        # Floors: one Polygon2D per merged rect, named <Region>Floor (room.gd bakes them).
        for i, (rname, col, _rects) in enumerate(self.regions):
            cells = [c for c, o in owner.items() if o == i]
            for j, (x, y, w, h) in enumerate(merge_cells(cells)):
                nm = "%s%sFloor" % (rname, "" if j == 0 else j + 1)
                out_blocks.append(node(nm, "Polygon2D", ".", props={"z_index": "-1", "color": color(col),
                                                                     "polygon": poly(rect_pts(x, y, w, h))}))
        out_blocks.append(node("Decor", "Node2D", ".", props={"z_index": "-1"}))
        out_blocks.extend(self.decor)
        # Walls.
        floor = set(owner)
        holes = set()
        for x, y, w, h in self.holes:
            for cy in range(y // CELL, (y + h) // CELL):
                for cx in range(x // CELL, (x + w) // CELL):
                    holes.add((cx, cy))
        wall_cells = set()
        for cx, cy in floor:
            for dy in range(-WALL_CELLS, WALL_CELLS + 1):
                for dx in range(-WALL_CELLS, WALL_CELLS + 1):
                    c = (cx + dx, cy + dy)
                    if c not in floor and c not in holes:
                        wall_cells.add(c)
        out_blocks.append(node("Walls", "StaticBody2D", ".", props={"collision_layer": "1", "collision_mask": "0"}))
        for k, (x, y, w, h) in enumerate(merge_cells(wall_cells)):
            out_blocks.append(node("Wall%d" % (k + 1), "CollisionShape2D", "Walls",
                                   props={"position": v2(x + w / 2, y + h / 2), "shape": self.rect_shape(w, h)}))
            out_blocks.append(node("Wall%dVisual" % (k + 1), "Polygon2D", "Walls",
                                   props={"color": color(C_WALL), "polygon": poly(rect_pts(x, y, w, h))}))
        for k, (x, y, w, h, col) in enumerate(self.extra_walls):
            out_blocks.append(node("Rubble%d" % (k + 1), "CollisionShape2D", "Walls",
                                   props={"position": v2(x + w / 2, y + h / 2), "shape": self.rect_shape(w, h)}))
            out_blocks.append(node("Rubble%dVisual" % (k + 1), "Polygon2D", "Walls",
                                   props={"color": color(col), "polygon": poly(rect_pts(x, y, w, h))}))
        for k, (x, y, r) in enumerate(self.pillars):
            out_blocks.append(node("Pillar%d" % (k + 1), "CollisionShape2D", "Walls",
                                   props={"position": v2(x, y), "shape": self.circle_shape(r)}))
            import math
            pts = [(x + r * math.cos(a * math.pi / 4 + math.pi / 8), y + r * math.sin(a * math.pi / 4 + math.pi / 8)) for a in range(8)]
            pts = [(round(px, 1), round(py, 1)) for px, py in pts]
            out_blocks.append(node("Pillar%dVisual" % (k + 1), "Polygon2D", "Walls",
                                   props={"color": color((0.36, 0.34, 0.3)), "polygon": poly(pts)}))
        out_blocks.extend(self.blocks)
        out_blocks.append(node("DebugShapes", "Node2D", ".", props={"script": self.res("res://scripts/areas/debug_shapes.gd")}))
        out_blocks.append(node("DeathScreen", parent=".", instance=self.res("res://scenes/ui/death_screen.tscn")))
        out_blocks.append(node("HUD", parent=".", instance=self.res("res://scenes/ui/hud.tscn"),
                               props={"player": 'NodePath("../Player")'}, node_paths=["player"]))

        head = '[gd_scene load_steps=%d format=3]\n\n' % (len(self.ext) + len(self.subs) + 1)
        head += "".join('[ext_resource type="%s" path="%s" id="%s"]\n' % (k, p, i) for p, (k, i) in self.ext.items())
        head += "\n" + "\n".join(t for _id, t in self.subs.values())
        text = head + "\n" + "\n".join(out_blocks)
        path = os.path.join(ROOT, "scenes", "areas", self.file + ".tscn")
        with open(path, "w") as f:
            f.write(text)
        print("wrote", path, "(%d floor cells, %d wall rects)" % (len(floor), len(merge_cells(wall_cells))))


class NP(str):
    """A NodePath relative to the room root (written as ../Name)."""


def fmt(v):
    if isinstance(v, NP):
        return 'NodePath("../%s")' % v
    if isinstance(v, list):
        return "[%s]" % ", ".join(fmt(x) for x in v)
    if isinstance(v, float):
        return repr(v)
    return str(v)


def node(name, kind=None, parent=".", instance=None, props=None, node_paths=None):
    head = '[node name="%s"' % name
    if kind:
        head += ' type="%s"' % kind
    if parent is not None:
        head += ' parent="%s"' % parent
    if node_paths:
        head += ' node_paths=PackedStringArray(%s)' % ", ".join('"%s"' % p for p in node_paths)
    if instance:
        head += " instance=%s" % instance
    head += "]\n"
    for k, val in (props or {}).items():
        head += "%s = %s\n" % (k, val)
    return head


def add_player(room, x, y):
    room.add(node("Player", parent=".", instance=room.res("res://scenes/player/player.tscn"), props={"position": v2(x, y)}))


# ---------------------------------------------------------------------------
# Scene 1: outdoors. Tutorial strip, Fragment 1, crossroads, both courtyards
# (west one with ambush 1 in the walkway), gate plaza.
# ---------------------------------------------------------------------------
def courtyard():
    r = Room("castle_courtyard", "CastleCourtyard")
    r.floor("Tutorial", C_GRASS, -104, -1280, 208, 1280)
    r.floor("ShardAlcove", C_GRASS, 104, -648, 64, 72)
    r.floor("NarrowCorridor", C_PATH, -48, -1448, 96, 168)
    r.floor("Crossroads", C_PAVING, -160, -1680, 320, 232)
    r.floor("EastPassage", C_PATH, 160, -1600, 64, 96)
    r.floor("EastCourtyard", C_GRASS, 224, -1856, 640, 528)
    r.floor("WestPassage", C_PATH, -224, -1600, 64, 96)
    r.floor("WestCourtyard", C_GRASS, -704, -1824, 480, 448)
    r.floor("Walkway", C_PATH, -704, -2304, 128, 480)
    r.floor("PlazaStep", C_PAVING, -64, -1720, 128, 40)
    r.floor("GatePlaza", C_PAVING, -192, -1984, 384, 264)

    # Castle front (decor beyond the plaza's north wall) and its towers.
    # z -2: under the floors and walls.
    r.deco("CastleFront", (0.12, 0.11, 0.11), rect_pts(-320, -2080, 640, 80), z=-2)
    for tx in (-320, 320):
        r.deco("Tower%s" % ("W" if tx < 0 else "E"), (0.16, 0.15, 0.14), rect_pts(tx - 40, -2072, 80, 80), z=-2)

    # Tutorial: threshold rubble, crossbow cover, scattered stones.
    r.wall(-104, -320, 48, 16)
    r.wall(56, -320, 48, 16)
    r.wall(-64, -840, 88, 16)
    r.wall(-104, -1008, 32, 40)
    r.wall(72, -1064, 32, 24)
    # East courtyard ruins + the broken wall around the north-east corner.
    r.wall(296, -1720, 88, 16)
    r.wall(472, -1472, 24, 80)
    r.wall(616, -1688, 24, 56)
    r.wall(400, -1384, 48, 24)
    r.wall(776, -1408, 72, 16)
    r.wall(672, -1856, 16, 144, C_WALL)
    r.wall(688, -1728, 64, 16, C_WALL)
    r.pillar(464, -1576, 20)
    # West courtyard ruins.
    r.pillar(-480, -1616, 20)
    r.pillar(-304, -1488, 20)
    r.wall(-376, -1768, 56, 16)
    # Gate plaza rubble.
    r.wall(-160, -1960, 40, 40)
    r.wall(120, -1944, 40, 40)

    add_player(r, 0, -40)
    r.add(node("TrainingDummy", parent=".", instance=r.res(DUMMY), props={"position": v2(0, -170)}))
    r.enemy("TutorialGoblin1", DRUNK, -40, -472)
    r.enemy("TutorialGoblin2", DRUNK, 48, -504)
    r.shard("TutorialShard", 136, -612)
    r.enemy("TutorialCrossbow", CROSSBOW, 32, -904)
    r.enemy("TutorialGoblin3", DRUNK, -48, -1112)
    r.enemy("TutorialGoblin4", DRUNK, 40, -1144)
    r.enemy("TutorialGoblin5", DRUNK, 0, -1192)
    r.checkpoint("Fragment1", 0, -1424, "castle_fragment_1")

    # East courtyard.
    for i, (x, y) in enumerate([(384, -1480), (424, -1640), (560, -1600), (608, -1424)]):
        r.enemy("EastGoblin%d" % (i + 1), DRUNK, x, y)
    for i, (x, y) in enumerate([(520, -1776), (736, -1560), (704, -1376)]):
        r.enemy("EastCrossbow%d" % (i + 1), CROSSBOW, x, y)
    r.area("EastCornerZone", 776, -1792, 176, 128)  # x 688..864, y -1856..-1728
    r.enemy("EastCornerMutated", MUTATED, 800, -1784, aggro_zone=NP("EastCornerZone"))
    r.pedestal("EastFutureItem", 836, -1828)
    r.shard("EastShard", 832, -1360)

    # West courtyard: mutated trio in the south-west corner.
    r.area("WestCornerZone", -608, -1468, 192, 184)  # x -704..-512, y -1560..-1376
    for i, (x, y) in enumerate([(-640, -1472), (-600, -1440), (-656, -1416)]):
        r.enemy("WestMutated%d" % (i + 1), MUTATED, x, y, aggro_zone=NP("WestCornerZone"))
    r.pedestal("WestFutureItem", -684, -1396)

    # Ambush 1: the walkway north of the west courtyard. Gate behind you,
    # a second gate keeps the shard shut away until the gang is dead.
    r.gate("WalkwayGate", -640, -1828, 128, 8)
    r.gate("WalkwayShardGate", -640, -2228, 128, 8)
    r.lever("WalkwayLever", -684, -1952)
    r.ambush("WalkwayAmbush", [(-640, -2000, 128, 20)], [
        ("BehindEast", DRUNK, -608, -1880), ("BehindWest", DRUNK, -672, -1904),
        ("AheadEast", DRUNK, -608, -2120), ("AheadWest", DRUNK, -664, -2136),
        ("AheadFar", CROSSBOW, -640, -2184)],
        gate="WalkwayGate", lever="WalkwayLever", reward_gate="WalkwayShardGate")
    r.shard("WalkwayShard", -640, -2272)

    # Gate plaza: the orc only wakes once you're in the plaza.
    r.area("PlazaZone", 0, -1852, 384, 264)
    r.enemy("GateOrc", ORC, 0, -1840, aggro_zone=NP("PlazaZone"))
    r.door("CastleGate", 0, -1978, 96, 12, "castle_ground", (0, -2048), "Castle")
    r.write()


# ---------------------------------------------------------------------------
# Scene 2: castle ground floor. Corridor, 4 hard rooms, stair hall with the
# stairs up and the royal door behind them.
# ---------------------------------------------------------------------------
def ground():
    r = Room("castle_ground", "CastleGround")
    r.floor("Corridor", C_CASTLE, -64, -2416, 128, 416)
    for side, x in (("W", -304), ("E", 88)):
        r.floor("Room%s1" % side, C_ROOM, x, -2192, 216, 176)
        r.floor("Room%s2" % side, C_ROOM, x, -2400, 216, 176)
    for x in (-88, 64):
        r.floor("Doorways", C_CASTLE, x, -2128, 24, 48)
        r.floor("Doorways", C_CASTLE, x, -2336, 24, 48)
    r.floor("Stairs", C_STAIRS, -48, -2552, 96, 80)
    r.floor("StairHall", C_CASTLE, -176, -2624, 352, 208)
    # Stair rails (enter from the south only), step lines. 56 px of hall
    # below the stairs so bodies can get round them; 64 px behind them.
    r.wall(-56, -2560, 8, 88, C_WALL)
    r.wall(48, -2560, 8, 88, C_WALL)
    r.wall(-56, -2560, 112, 8, C_WALL)
    for y in range(-2544, -2472, 12):
        r.deco("Step%d" % (-y), (0.18, 0.17, 0.15), rect_pts(-48, y, 96, 2))
    for x in (-180, 172):
        for y in (-2368, -2160):
            r.deco("Banner%d_%d" % (-x, -y), (0.55, 0.12, 0.1), rect_pts(x, y, 8, 32))

    add_player(r, 0, -2048)
    r.door("CourtyardDoor", 0, -2006, 96, 12, "castle_courtyard", (-96, -1944), "Courtyard")
    r.door("StairsUp", 0, -2544, 96, 12, "castle_upper", (0, -2532), "Upstairs")
    r.door("RoyalDoor", 0, -2618, 64, 12, "royal_corridor", (0, -2640), "Royal corridor")

    # Each room wakes when you step into its doorway (line on the room side).
    rooms = {
        "G1": ((-100, -2104, 8, 48), [("Orc", ORC, -232, -2104), ("MutatedA", MUTATED, -160, -2072), ("MutatedB", MUTATED, -160, -2144)]),
        "G2": ((100, -2104, 8, 48), [("OrcA", ORC, 168, -2072), ("OrcB", ORC, 240, -2144)]),
        "G3": ((-100, -2312, 8, 48), [("MutatedA", MUTATED, -240, -2280), ("MutatedB", MUTATED, -184, -2320), ("MutatedC", MUTATED, -232, -2360)]),
        "G4": ((100, -2312, 8, 48), [("Orc", ORC, 232, -2288), ("Mutated", MUTATED, 160, -2344), ("Crossbow", CROSSBOW, 272, -2368)]),
    }
    for room, (line, enemies) in rooms.items():
        r.area(room + "Line", *line)
        for name, scene, x, y in enemies:
            r.enemy(room + name, scene, x, y, aggro_lines=[NP(room + "Line")])
    r.write()


# ---------------------------------------------------------------------------
# Scene 3: castle upper floor. Walkway ring along the outer walls, 4 easier
# rooms inside it, open gallery in the middle, pillars in the corners, and
# ambush 2 in the south hallway (fires from either end, gates both ends).
# ---------------------------------------------------------------------------
def upper():
    r = Room("castle_upper", "CastleUpper")
    r.floor("NorthRing", C_CASTLE, -320, -2592, 640, 96)
    r.floor("SouthHall", C_CASTLE, -320, -2080, 640, 80)
    r.floor("WestRing", C_CASTLE, -320, -2496, 80, 416)
    r.floor("EastRing", C_CASTLE, 240, -2496, 80, 416)
    r.floor("Landing", C_STAIRS, -48, -2496, 96, 40)
    for side, x, dx in (("W", -232, -240), ("E", 88, 232)):
        r.floor("Room%s1" % side, C_ROOM, x, -2224, 144, 136)
        r.floor("Room%s2" % side, C_ROOM, x, -2440, 144, 136)
        r.floor("Doorways", C_CASTLE, dx, -2184, 8, 48)
        r.floor("Doorways", C_CASTLE, dx, -2400, 8, 48)
    # The open middle: you'd see the ground floor here (transparent later).
    r.deco("Gallery", (0.05, 0.05, 0.06), rect_pts(-240, -2496, 480, 416), z=-2)  # under the floors
    for x, y in ((-320, -2592), (320, -2592), (-320, -2000), (320, -2000)):
        r.pillar(x, y, 44)

    add_player(r, 0, -2532)
    r.door("StairsDown", 0, -2462, 96, 12, "castle_ground", (0, -2440), "Downstairs")

    rooms = {
        "U1": ((-226, -2160, 8, 48), [("Orc", ORC, -160, -2156)]),
        "U2": ((226, -2160, 8, 48), [("Mutated", MUTATED, 160, -2156)]),
        "U3": ((-226, -2376, 8, 48), [("GoblinA", DRUNK, -192, -2392), ("GoblinB", DRUNK, -128, -2400), ("GoblinC", DRUNK, -160, -2344)]),
        "U4": ((226, -2376, 8, 48), [("GoblinA", DRUNK, 128, -2400), ("GoblinB", DRUNK, 192, -2392), ("Crossbow", CROSSBOW, 160, -2344)]),
    }
    for room, (line, enemies) in rooms.items():
        r.area(room + "Line", *line)
        for name, scene, x, y in enemies:
            r.enemy(room + name, scene, x, y, aggro_lines=[NP(room + "Line")])
    # The Arming Sword: U1's reward, against the west wall behind the orc.
    r.item("ArmingSword", -212, -2196, "arming_sword")

    # Ambush 2: south hallway between the corner pillars.
    r.gate("SouthHallWestGate", -236, -2040, 8, 80)
    r.gate("SouthHallEastGate", 236, -2040, 8, 80)
    r.lever("SouthHallLever", -200, -2016)
    r.ambush("SouthHallAmbush", [(-196, -2040, 20, 80), (196, -2040, 20, 80)], [
        ("WestNorth", DRUNK, -128, -2048), ("WestSouth", DRUNK, -64, -2024),
        ("EastNorth", DRUNK, 64, -2056), ("EastSouth", DRUNK, 128, -2032),
        ("Middle", CROSSBOW, 0, -2040)],
        gate="SouthHallWestGate", exit_gate="SouthHallEastGate", lever="SouthHallLever")
    r.write()


# ---------------------------------------------------------------------------
# Scene 4: royal corridor. Long and empty; antechamber with Fragment 2 and
# the boss fog gate in its north wall (walk north into the arena).
# ---------------------------------------------------------------------------
def royal():
    r = Room("royal_corridor", "RoyalCorridor")
    r.floor("Corridor", C_ROYAL, -64, -3216, 128, 624)
    r.floor("Antechamber", C_ROYAL, -128, -3296, 256, 80)
    r.hole(-32, -3312, 64, 16)  # fog gate gap
    r.deco("Carpet", (0.36, 0.12, 0.13), rect_pts(-24, -3208, 48, 608))
    for y in range(-3160, -2620, 110):
        r.deco("BannerW%d" % (-y), (0.75, 0.6, 0.2), rect_pts(-64, y, 6, 28))
        r.deco("BannerE%d" % (-y), (0.75, 0.6, 0.2), rect_pts(58, y, 6, 28))

    add_player(r, 0, -2640)
    r.door("CastleDoor", 0, -2598, 64, 12, "castle_ground", (-96, -2588), "Castle")
    r.checkpoint("Fragment2", 88, -3256, "castle_fragment_2")
    r.add(node("BossFogGate", parent=".", instance=r.res(AREAS + "fog_gate.tscn"), props={
        "position": v2(0, -3304), "target_scene": '"res://scenes/areas/orc_king_arena.tscn"',
        "target_spawn": v2(0, -32), "boss_id": '&"fallen_orc_king"', "label_text": '"Fallen Orc King"',
        "walk_dir": v2(0, -1)}))
    # The prompt reach sits on the room side (south) of the fog.
    r.add('[node name="CollisionShape2D" parent="BossFogGate/Reach" index="0"]\nposition = %s\n' % v2(0, 24))
    r.write()


if __name__ == "__main__":
    courtyard()
    ground()
    upper()
    royal()
