#!/usr/bin/env python3
"""Builds the Level 1 scenes (the broken castle) from the layout below.

    python3 tools/build_level1.py

Writes the 11 level 1 scenes in scenes/areas/: castle_courtyard,
east_grounds, west_grounds, castle_ground, castle_west, castle_east,
castle_upper, castle_library, castle_ramparts, royal_corridor and
castle_undercroft. Also writes data/fragments.gd, the travel menu's table of
Fragments (id -> name, scene, position). Rerunning overwrites them, so change the layout here
rather than in the editor (or stop using this script once you start
hand-editing the scenes). Reference picture: docs/level1-x10-layout.html.
Coordinates are world pixels, north up (y negative), the same numbers as the
diagram, shared by every scene (doors line up across scenes).

Checks before it exits: every door, enemy, pickup, lever and ambush spawn
must be reachable on foot from the room's player start, and every door's
spawn must land on reachable floor in its target, clear of that room's
doors. The same goes for the spot below each Fragment where travel and
respawn put the player. It prints PROBLEMS and exits 1 otherwise. Headless runtime checks:
tools/test_level1.gd.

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
C_CAMP = (0.2, 0.17, 0.12)
C_GRAVE = (0.14, 0.16, 0.13)
C_WING = (0.17, 0.16, 0.14)
C_LIB = (0.2, 0.16, 0.12)
C_RAMP = (0.22, 0.21, 0.2)
C_UNDER = (0.13, 0.12, 0.15)
C_CELL = (0.1, 0.1, 0.12)
C_WATER = (0.1, 0.16, 0.2)
C_RUBBLE = (0.27, 0.25, 0.21)
C_TENT = (0.38, 0.32, 0.22)  # canvas: must read against C_CAMP
C_WOOD = (0.34, 0.23, 0.13)  # shelves, cask racks
C_HEDGE = (0.14, 0.32, 0.12)
MIN_CONTRAST = 0.05  # luma gap between a solid wall and its floor (check_contrast)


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
        self.pois = []     # (name, x, y): must be reachable from the player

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
        self.pois.append((name, x, y))

    def area(self, name, x, y, w, h):
        """Player-detecting Area2D (aggro zone / aggro line)."""
        self.add(node(name, "Area2D", props={"position": v2(x, y), "collision_layer": "0", "collision_mask": "2"}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))

    def gate(self, name, x, y, w, h):
        self.add(node(name, "StaticBody2D", props={"position": v2(x, y), "collision_layer": "1", "collision_mask": "0"}))
        self.add(node("Visual", "Polygon2D", name, props={"color": "Color(0.8, 0.15, 0.1, 1)",
                                                           "polygon": poly(rect_pts(-w / 2, -h / 2, w, h))}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))

    LOCKS = {None: 0, "bar_inside": 1, "bar_outside": 2, "key": 3}

    def door(self, name, x, y, w, h, target, spawn, label, lock=None, lock_id="", key=""):
        """lock: None, "bar_inside" (E unbars), "bar_outside" (barred from the
        other side) or "key" (needs `key` in the Inventory). Both sides of a
        door share `lock_id`."""
        props = {
            "position": v2(x, y), "collision_layer": "0", "collision_mask": "2",
            "script": self.res("res://scripts/areas/door.gd"),
            "target_scene": '"%s%s.tscn"' % (AREAS, target) if target else '""',
            "target_spawn": v2(*spawn), "label_text": '"%s"' % label}
        if lock:
            props.update({"lock": str(self.LOCKS[lock]), "lock_id": '"%s"' % lock_id})
            if key:
                props["key_item"] = '&"%s"' % key
        self.add(node(name, "Area2D", props=props))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))
        self.pois.append((name, x, y))
        DOORS.append((self.file, name, x, y, w, h, target, spawn))

    def portcullis(self, name, x, y, w, h, open_id):
        """A gate that stays shut until a winch opens `open_id` (saved)."""
        self.add(node(name, "StaticBody2D", props={"position": v2(x, y), "collision_layer": "1", "collision_mask": "0",
                                                   "script": self.res("res://scripts/areas/portcullis.gd"),
                                                   "open_id": '"%s"' % open_id}))
        self.add(node("Visual", "Polygon2D", name, props={"color": "Color(0.45, 0.42, 0.38, 1)",
                                                           "polygon": poly(rect_pts(-w / 2, -h / 2, w, h))}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))

    def winch(self, name, x, y, open_id):
        self.add(node(name, "Area2D", props={"position": v2(x, y), "collision_layer": "0", "collision_mask": "2",
                                             "script": self.res("res://scripts/areas/winch.gd"),
                                             "open_id": '"%s"' % open_id}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.circle_shape(24)}))
        self.pois.append((name, x, y))

    def stairs(self, name, x, y, w, h):
        """Step lines over a floor (decor only; the door does the travel)."""
        self.deco(name, C_STAIRS, rect_pts(x, y, w, h))
        for k, yy in enumerate(range(y + 8, y + h, 12)):
            self.deco("%sStep%d" % (name, k), (0.18, 0.17, 0.15), rect_pts(x, yy, w, 2))

    def checkpoint(self, name, x, y, cid, title):
        """A Fragment of Light. `title` is its name in the travel menu; the
        id is saved, so don't rename it."""
        self.add(node(name, parent=".", instance=self.res(AREAS + "checkpoint.tscn"),
                      props={"position": v2(x, y), "id": '&"%s"' % cid,
                             "display_name": '"%s"' % title}))
        self.pois.append((name, x, y))
        FRAGMENTS.append((self.file, cid, title, x, y))

    def shard(self, name, x, y):
        self.add(node(name, parent=".", instance=self.res(AREAS + "shard_pickup.tscn"), props={"position": v2(x, y)}))
        self.pois.append((name, x, y))

    def item(self, name, x, y, item_id):
        """Any item pickup (id from autoload/items.gd), e.g. a weapon."""
        self.add(node(name, parent=".", instance=self.res(AREAS + "shard_pickup.tscn"),
                      props={"position": v2(x, y), "item": '"%s"' % item_id}))
        self.pois.append((name, x, y))

    def lever(self, name, x, y):
        self.add(node(name, parent=".", instance=self.res(AREAS + "ambush_lever.tscn"), props={"position": v2(x, y)}))
        self.pois.append((name, x, y))

    def ambush(self, name, lines, spawns, gate, exit_gate=None, lever=None, reward_gate=None):
        """lines: [(x, y, w, h)] trigger rects (world). spawns: [(name, scene, x, y)]."""
        self.add(node(name + "Spawns", "Node2D"))
        for sname, _scene, sx, sy in spawns:
            self.add(node(sname, "Marker2D", name + "Spawns", props={"position": v2(sx, sy)}))
            self.pois.append((name + "/" + sname, sx, sy))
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

    def npc(self, name, npc_id, spot, x, y, reach=True, **props):
        """One spot an NPC can stand at (data/dialogue.gd). Only the spot the
        Story autoload has them at shows. reach=False skips the on-foot check
        (Ronin's cell is behind bars until you unlock it)."""
        p = {"position": v2(x, y), "script": self.res("res://scripts/areas/npc.gd"),
             "npc_id": '&"%s"' % npc_id, "spot": '&"%s"' % spot}
        for k, val in props.items():
            if isinstance(val, str):
                p[k] = ('&"%s"' if k == "unlock_key" else '"%s"') % val
            else:
                p[k] = fmt(val)
        self.add(node(name, "Node2D", props=p))
        if reach:
            self.pois.append((name, x, y))
        NPC_SPOTS.append((self.file, npc_id, spot))

    def flag_zone(self, name, x, y, w, h, flag):
        """Sets a Story flag when the player walks in (x, y, w, h: top-left rect)."""
        self.add(node(name, "Area2D", props={"position": v2(x + w / 2, y + h / 2), "collision_layer": "0", "collision_mask": "2",
                                             "script": self.res("res://scripts/areas/story_flag_zone.gd"),
                                             "flag": '&"%s"' % flag}))
        self.add(node("CollisionShape2D", "CollisionShape2D", name, props={"shape": self.rect_shape(w, h)}))

    def note(self, name, x, y, note_id):
        """An in-world ground note; the text is data/dialogue.gd NOTES[note_id]."""
        self.add(node(name, "Area2D", props={"position": v2(x, y), "script": self.res("res://scripts/areas/ground_note.gd"),
                                             "note_id": '&"%s"' % note_id}))
        self.pois.append((name, x, y))
        NOTES.append((self.file, note_id))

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

    def check_reach(self, owner):
        """Flood fill from the player over floor cells with room for a body
        (8 px from walls, rubble and pillars). Every door, enemy, pickup,
        lever and spawn must be within 16 px of a reached cell."""
        import math
        floor = set(owner)
        blocked = set()
        for x, y, w, h, _c in self.extra_walls:
            for cy in range(math.floor(y / CELL) - 1, math.ceil((y + h) / CELL) + 1):
                for cx in range(math.floor(x / CELL) - 1, math.ceil((x + w) / CELL) + 1):
                    blocked.add((cx, cy))
        for x, y, r in self.pillars:
            rr = r + CELL
            for cy in range(math.floor((y - rr) / CELL), math.ceil((y + rr) / CELL)):
                for cx in range(math.floor((x - rr) / CELL), math.ceil((x + rr) / CELL)):
                    if math.hypot(cx * CELL + 4 - x, cy * CELL + 4 - y) < rr:
                        blocked.add((cx, cy))
        ok = {c for c in floor if c not in blocked and all(
            (c[0] + dx, c[1] + dy) in floor for dx in (-1, 0, 1) for dy in (-1, 0, 1))}
        start = (int(self.player[0] // CELL), int(self.player[1] // CELL))
        assert start in ok, "%s: player start %s not walkable" % (self.file, self.player)
        seen = {start}
        todo = [start]
        while todo:
            cx, cy = todo.pop()
            for n in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                if n in ok and n not in seen:
                    seen.add(n)
                    todo.append(n)
        bad = []
        for name, x, y in self.pois:
            c = (int(x // CELL), int(y // CELL))
            if not any((c[0] + dx, c[1] + dy) in seen for dx in range(-2, 3) for dy in range(-2, 3)):
                bad.append("%s (%s, %s)" % (name, x, y))
        REACH[self.file] = (seen, owner)
        if bad:
            PROBLEMS.append("%s: unreachable: %s" % (self.file, ", ".join(bad)))

    def check_contrast(self, owner):
        """Solid rubble/furniture must stand out from the floor under it
        (playtest 4: the war camp tents matched the ground, so they were
        invisible walls). Luma difference of at least MIN_CONTRAST."""
        def luma(c):
            return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
        bad = []
        for x, y, w, h, col in self.extra_walls:
            seen = set()
            for cy in range(int(y // CELL), int((y + h - 1) // CELL) + 1):
                for cx in range(int(x // CELL), int((x + w - 1) // CELL) + 1):
                    o = owner.get((cx, cy))
                    if o is not None and o not in seen:
                        seen.add(o)
                        fcol = self.regions[o][1]
                        if abs(luma(col) - luma(fcol)) < MIN_CONTRAST:
                            bad.append("wall (%s, %s, %s, %s) on %s" % (x, y, w, h, self.regions[o][0]))
        if bad:
            PROBLEMS.append("%s: walls too close to the floor colour: %s" % (self.file, ", ".join(bad)))

    def write(self):
        owner = self._cells()
        self.check_reach(owner)
        self.check_contrast(owner)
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


DOORS = []     # (file, name, x, y, w, h, target, spawn) for the cross-scene check
FRAGMENTS = []  # (file, id, title, x, y), in travel menu order
REACH = {}     # file -> (reached cells, floor owner)
NPC_SPOTS = []  # (file, npc id, spot): tools/test_story.gd checks them against data/dialogue.gd
NOTES = []      # (file, note id)
PROBLEMS = []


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
    room.player = (x, y)
    room.add(node("Player", parent=".", instance=room.res("res://scenes/player/player.tscn"), props={"position": v2(x, y)}))


def lined_rooms(r, rooms):
    """rooms: {name: ([line rects], [(enemy name, scene, x, y)])}. Each room's
    enemies sleep until the player touches one of its lines (its doorways)."""
    for room, (lines, enemies) in rooms.items():
        names = []
        for i, line in enumerate(lines):
            nm = room + ("Line" if i == 0 else "Line%d" % (i + 1))
            r.area(nm, *line)
            names.append(NP(nm))
        for name, scene, x, y in enemies:
            r.enemy(room + name, scene, x, y, aggro_lines=names)


def zoned(r, zone, rect, enemies):
    """An aggro zone (x, y, w, h top-left) and the enemies that only wake in it."""
    x, y, w, h = rect
    r.area(zone, x + w / 2, y + h / 2, w, h)
    for name, scene, ex, ey in enemies:
        r.enemy(name, scene, ex, ey, aggro_zone=NP(zone))


def enemies(r, prefix, lst):
    kinds = {"g": DRUNK, "c": CROSSBOW, "M": MUTATED, "O": ORC}
    for i, (k, x, y) in enumerate(lst):
        r.enemy("%s%s%d" % (prefix, {"g": "Goblin", "c": "Crossbow", "M": "Mutated", "O": "Orc"}[k], i + 1), kinds[k], x, y)


# ---------------------------------------------------------------------------
# Scene 1: outdoors core. Tutorial strip, Fragment 1, crossroads, both
# courtyards (west one with ambush 1 in the walkway), gate plaza, and the
# outer bailey in front of the keep. Archway doors lead to the east and west
# grounds.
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
    r.floor("OuterBailey", C_PAVING, -512, -2560, 1024, 576)
    r.floor("BarracksArch", C_PATH, 576, -1920, 96, 64)
    r.floor("StableArch", C_PATH, 864, -1664, 40, 96)
    r.floor("GardensArch", C_PATH, -744, -1760, 40, 96)

    # The keep's front beyond the bailey's north wall, and its towers.
    # z -2: under the floors and walls.
    r.deco("CastleFront", (0.12, 0.11, 0.11), rect_pts(-576, -2672, 1152, 96), z=-2)
    for tx in (-576, 576):
        r.deco("Tower%s" % ("W" if tx < 0 else "E"), (0.16, 0.15, 0.14), rect_pts(tx - 48, -2672, 96, 96), z=-2)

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
    # Outer bailey: a wrecked siege engine and scattered stone.
    r.wall(-424, -2424, 120, 120)
    r.wall(-304, -2144, 64, 24)
    r.wall(176, -2120, 88, 24)
    r.wall(296, -2384, 24, 96)
    r.wall(-80, -2304, 56, 24)
    r.wall(40, -2424, 72, 24)

    add_player(r, 0, -40)
    r.add(node("TrainingDummy", parent=".", instance=r.res(DUMMY), props={"position": v2(0, -170)}))
    r.enemy("TutorialGoblin1", DRUNK, -40, -472)
    r.enemy("TutorialGoblin2", DRUNK, 48, -504)
    r.shard("TutorialShard", 136, -612)
    r.enemy("TutorialCrossbow", CROSSBOW, 32, -904)
    r.enemy("TutorialGoblin3", DRUNK, -48, -1112)
    r.enemy("TutorialGoblin4", DRUNK, 40, -1144)
    r.enemy("TutorialGoblin5", DRUNK, 0, -1192)
    r.checkpoint("Fragment1", 0, -1424, "castle_fragment_1", "Courtyard Crossroads")
    r.npc("EmeliaCrossroads", "emelia", "crossroads", 96, -1500)  # moves to the gatehouse (data/dialogue.gd)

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
    r.note("WalkwayNote", -608, -1960, "walkway_lever")

    # Gate plaza: the orc only wakes once you're in the plaza.
    r.area("PlazaZone", 0, -1852, 384, 264)
    r.enemy("GateOrc", ORC, 0, -1840, aggro_zone=NP("PlazaZone"))
    # Outer bailey.
    enemies(r, "Bailey", [("g", -200, -2240), ("g", -128, -2304), ("g", 240, -2200),
                          ("c", -448, -2496), ("c", 448, -2496), ("M", 336, -2448)])
    # The castle entrance: reaching the outer bailey moves Emelia here at your next rest (playtest 4).
    r.flag_zone("CastleEntranceZone", -512, -2560, 1024, 576, "castle_entrance")
    r.npc("EmeliaCastleGate", "emelia", "castle_gate", -128, -2496)

    r.door("CastleGate", 0, -2554, 128, 12, "castle_ground", (0, -2690), "Castle")
    r.door("BarracksArchDoor", 624, -1914, 96, 12, "east_grounds", (624, -1990), "Barracks yard")
    r.door("StableArchDoor", 898, -1616, 12, 96, "east_grounds", (968, -1616), "Stable yard")
    r.door("GardensArchDoor", -738, -1712, 12, 96, "west_grounds", (-808, -1712), "Gardens")
    r.write()


# ---------------------------------------------------------------------------
# Scene 2: east grounds (optional). Barracks yard (servants' door into the
# east wing, barred from inside), stable yard, orchard, goblin war camp.
# ---------------------------------------------------------------------------
def east_grounds():
    r = Room("east_grounds", "EastGrounds")
    r.floor("BarracksArch", C_PATH, 576, -2048, 96, 128)
    r.floor("BarracksYard", C_PAVING, 576, -2560, 1280, 512)
    r.floor("WallBreach", C_PATH, 1536, -2048, 96, 64)  # collapsed wall: barracks yard <-> stable yard
    r.floor("StableArch", C_PATH, 896, -1664, 32, 96)
    r.floor("StableYard", C_GRASS, 928, -1984, 928, 848)
    r.floor("OrchardGap", C_PATH, 1248, -1136, 128, 64)
    r.floor("Orchard", C_GRASS, 928, -1072, 1088, 832)
    r.floor("CampGate", C_PATH, 1856, -1664, 64, 128)
    r.floor("WarCamp", C_CAMP, 1920, -2752, 1216, 1600)

    # Barracks yard: practice posts, a collapsed wall.
    for x in (704, 784, 864):
        r.wall(x, -2400, 24, 24)
    r.wall(1320, -2200, 160, 24)
    r.wall(1600, -2420, 24, 120)
    # Stable stalls along the north wall, a cart, a trough.
    for i in range(7):
        r.wall(960 + i * 128, -1984, 16, 120)
    r.wall(1240, -1520, 120, 48)
    r.wall(1560, -1360, 48, 96)
    # Orchard trees.
    for x, y in [(1040, -960), (1200, -900), (1380, -980), (1560, -880), (1760, -960), (1100, -720), (1300, -660),
                 (1500, -740), (1700, -640), (1860, -760), (1040, -460), (1240, -420), (1460, -500), (1660, -400),
                 (1900, -480)]:
        r.pillar(x, y, 20)
    # Camp tents; the chief's tent is open to the south.
    for x, y in [(2000, -1440), (2240, -1320), (2520, -1460), (2760, -1300), (2040, -1880), (2360, -1760),
                 (2700, -1900), (2120, -2300), (2440, -2200)]:
        r.wall(x, y, 160, 112, C_TENT)
    r.wall(2720, -2704, 320, 16, C_TENT)
    r.wall(2720, -2704, 16, 200, C_TENT)
    r.wall(3024, -2704, 16, 200, C_TENT)

    add_player(r, 624, -1990)
    enemies(r, "Barracks", [("g", 760, -2200), ("g", 832, -2288), ("g", 1104, -2152), ("g", 1184, -2264),
                            ("c", 1504, -2480), ("c", 1760, -2200), ("O", 1424, -2360)])
    enemies(r, "Stable", [("M", 1104, -1504), ("M", 1168, -1440), ("g", 1400, -1800), ("g", 1504, -1720),
                          ("g", 1640, -1304), ("c", 1784, -1896)])
    enemies(r, "Orchard", [("g", 1120, -880), ("g", 1320, -560), ("g", 1600, -816), ("c", 1880, -1000), ("M", 1760, -424)])
    enemies(r, "Camp", [("g", 2080, -1288), ("g", 2144, -1336), ("g", 2424, -1520), ("g", 2488, -1560), ("g", 2904, -1440),
                        ("g", 2240, -1976), ("g", 2304, -2016), ("g", 2840, -1760), ("g", 3064, -1600),
                        ("c", 1984, -1216), ("c", 2960, -1216), ("c", 2960, -2064), ("c", 2000, -2400), ("c", 3080, -1216),
                        ("M", 2600, -1656), ("M", 2664, -1696)])
    # The chief's tent holds Ronin's Cell Key (playtest 4 design session), so a second mutated goblin joins the guard.
    zoned(r, "ChiefZone", (2560, -2752, 576, 400), [("ChiefOrc", ORC, 2680, -2440), ("ChiefMutated", MUTATED, 3000, -2440),
                                                   ("ChiefMutatedB", MUTATED, 2840, -2456)])
    r.item("CellKey", 2784, -2648, "cell_key")  # in the chief's tent, west of the pedestal
    r.item("RustedBoots", 1820, -1180, "rusted_boots")  # stable yard, south-east corner
    r.item("BarracksPurse", 1800, -2510, "nobles_purse")  # barracks yard, north-east corner
    r.item("OrchardShard", 1910, -340, "shard_of_might")  # orchard, south-east corner
    r.pedestal("ChiefFutureItem", 2880, -2624)
    r.note("CampNote", 1968, -1560, "war_camp")
    r.note("ServantsDoorNote", 912, -2520, "servants_door")

    r.door("CourtyardArchDoor", 624, -1926, 96, 12, "castle_courtyard", (624, -1830), "Courtyard")
    r.door("StableArchDoor", 902, -1616, 12, 96, "castle_courtyard", (836, -1616), "Courtyard")
    r.door("ServantsDoor", 912, -2554, 96, 12, "castle_east", (912, -2620), "East wing",
           lock="bar_outside", lock_id="servants_door")
    r.write()


# ---------------------------------------------------------------------------
# Scene 3: west grounds (optional). Ruined gardens, graveyard (postern into
# the west wing and the mausoleum ladder to the undercroft, both barred from
# the far side), chapel.
# ---------------------------------------------------------------------------
def west_grounds():
    r = Room("west_grounds", "WestGrounds")
    r.floor("GardensArch", C_PATH, -768, -1760, 32, 96)
    r.floor("Gardens", C_GRASS, -1920, -1888, 1152, 928)
    r.floor("GraveyardGate", C_PATH, -1280, -1952, 128, 64)
    r.floor("Graveyard", C_GRAVE, -1792, -2624, 1024, 672)
    r.floor("ChapelDoor", C_PATH, -1856, -2304, 64, 128)
    r.floor("Chapel", C_CASTLE, -2432, -2560, 576, 640)

    for x, y, w, h in [(-1560, -1760, 320, 24), (-1120, -1760, 240, 24), (-1560, -1560, 24, 280), (-1360, -1460, 360, 24),
                       (-1000, -1640, 24, 300), (-1560, -1180, 280, 24), (-1160, -1240, 24, 200), (-1000, -1120, 160, 24),
                       (-1840, -1600, 160, 24), (-1840, -1360, 24, 200)]:
        r.wall(x, y, w, h, C_HEDGE)  # hedges
    r.pillar(-1304, -1336, 24)  # dry fountain
    for i in range(6):
        for j in range(3):
            r.wall(-1700 + i * 150, -2300 + j * 110, 40, 16)  # gravestones
    # Mausoleum against the north wall, open to the south; the ladder down is
    # barred from below.
    r.wall(-1640, -2624, 16, 120, C_WALL)
    r.wall(-1464, -2624, 16, 120, C_WALL)
    r.deco("MausoleumFloor", (0.11, 0.11, 0.12), rect_pts(-1624, -2624, 160, 120))
    for j in range(5):
        r.wall(-2380, -2200 + j * 64, 180, 16)  # pews
        r.wall(-2088, -2200 + j * 64, 180, 16)
    r.wall(-2200, -2520, 112, 40, C_WALL)  # altar

    add_player(r, -808, -1712)
    enemies(r, "Gardens", [("g", -904, -1296), ("g", -1064, -1504), ("g", -1304, -1104), ("g", -1784, -1504),
                           ("c", -1600, -1832), ("c", -1200, -1704), ("c", -1840, -1240), ("M", -1504, -1360), ("M", -1440, -1296)])
    enemies(r, "Graveyard", [("g", -1000, -2200), ("g", -1104, -2384), ("g", -1424, -2104), ("M", -1304, -2480),
                             ("c", -840, -2576), ("c", -1720, -2008)])
    zoned(r, "AltarZone", (-2432, -2560, 576, 280), [("ChapelOrc", ORC, -2144, -2384), ("ChapelMutatedA", MUTATED, -2304, -2424),
                                                       ("ChapelMutatedB", MUTATED, -1984, -2424)])
    r.item("RustedHelm", -1860, -1000, "rusted_helm")  # gardens, south-west corner
    r.pedestal("ChapelFutureItem", -2144, -2464)

    r.door("CourtyardArchDoor", -742, -1712, 12, 96, "castle_courtyard", (-664, -1712), "Courtyard")
    r.door("PosternDoor", -1000, -2618, 96, 12, "castle_west", (-1000, -2740), "West wing",
           lock="bar_outside", lock_id="west_postern")
    r.door("MausoleumLadder", -1544, -2618, 64, 12, "castle_undercroft", (-1552, -2790), "Undercroft",
           lock="bar_outside", lock_id="mausoleum")
    r.write()


# ---------------------------------------------------------------------------
# Scene 4: castle ground floor, the hub. Gatehouse hall (Fragment), corridor
# with G1-G4, great hall, stair hall. G1 -> west wing, G2 -> east wing,
# G3 -> stairs down to the undercroft. The royal portcullis behind the stair
# hall only opens from the royal corridor's winch.
# ---------------------------------------------------------------------------
def ground():
    r = Room("castle_ground", "CastleGround")
    r.floor("GatehouseHall", C_CASTLE, -160, -2816, 320, 192)
    r.floor("Corridor", C_CASTLE, -96, -3328, 192, 512)
    for side, x in (("W", -544), ("E", 160)):
        r.floor("Room%s1" % side, C_ROOM, x, -3072, 384, 224)
        r.floor("Room%s2" % side, C_ROOM, x, -3328, 384, 224)
    for x in (-160, 96):
        r.floor("Doorways", C_CASTLE, x, -3000, 64, 64)
        r.floor("Doorways", C_CASTLE, x, -3256, 64, 64)
    r.floor("HallArch", C_CASTLE, -96, -3360, 192, 32)
    r.floor("GreatHall", C_CASTLE, -576, -3808, 1152, 448)
    r.floor("StairArch", C_CASTLE, -64, -3840, 128, 32)
    r.floor("Stairs", C_STAIRS, 128, -3984, 96, 80)
    r.floor("StairHall", C_CASTLE, -256, -4000, 512, 160)

    # Great hall: long tables, pillars, the dais.
    for x in (-320, 80):
        r.wall(x, -3720, 240, 32, C_WALL)
        r.wall(x, -3520, 240, 32, C_WALL)
    for x in (-512, -384, 384, 512):
        for y in (-3740, -3600, -3440):
            r.pillar(x, y, 22)
    r.deco("Dais", (0.22, 0.2, 0.18), rect_pts(-320, -3808, 640, 64))
    # Stair rails (enter from the south only).
    r.wall(120, -3992, 8, 88, C_WALL)
    r.wall(224, -3992, 8, 88, C_WALL)
    for y in range(-3976, -3904, 12):
        r.deco("Step%d" % (-y), (0.18, 0.17, 0.15), rect_pts(128, y, 96, 2))
    r.stairs("CellarStairs", -544, -3328, 64, 64)
    for x in (-164, 156):
        for y in (-2800, -2700):
            r.deco("Banner%d_%d" % (-x, -y), (0.55, 0.12, 0.1), rect_pts(x, y, 8, 32))

    add_player(r, 0, -2690)
    r.checkpoint("FragmentGate", 96, -2720, "castle_fragment_gate", "Gatehouse Hall")
    # NPCs in the hall, clear of the Fragment's reach (40 px) and the doors.
    r.npc("SurvivorGatehouse", "survivor", "gatehouse", -112, -2776)
    r.npc("RoninGatehouse", "ronin", "gatehouse", 40, -2792)
    r.note("G3Note", -56, -3192, "g3_trio")
    r.door("CourtyardDoor", 0, -2630, 128, 12, "castle_courtyard", (0, -2500), "Courtyard")
    r.door("WestWingDoor", -538, -2960, 12, 96, "castle_west", (-680, -2952), "West wing")
    r.door("EastWingDoor", 538, -2960, 12, 96, "castle_east", (690, -2952), "East wing")
    r.door("UndercroftStairs", -512, -3296, 48, 48, "castle_undercroft", (-448, -3256), "Undercroft")
    r.door("StairsUp", 176, -3944, 96, 48, "castle_upper", (176, -3920), "Upstairs")
    r.door("RoyalDoor", 0, -3994, 64, 12, "royal_corridor", (0, -4070), "Royal corridor")
    r.portcullis("RoyalPortcullis", 0, -3984, 96, 8, "royal_portcullis")

    # Rooms wake at their doorways (and at the wing doors / stairs, for
    # whoever comes in the back way).
    lined_rooms(r, {
        "G1": ([(-104, -2968, 8, 64), (-496, -2960, 48, 96)],
               [("Orc", ORC, -400, -2952), ("MutatedA", MUTATED, -256, -2920), ("MutatedB", MUTATED, -256, -3008)]),
        "G2": ([(104, -2968, 8, 64), (496, -2960, 48, 96)],
               [("OrcA", ORC, 304, -2928), ("OrcB", ORC, 432, -3008)]),
        "G3": ([(-104, -3224, 8, 64), (-448, -3248, 48, 48)],
               # Playtest 4: they guard the Guard Chestplate in the far (south-west) corner,
               # between it and both ways in (corridor doorway east, undercroft stairs north-west).
               [("MutatedA", MUTATED, -440, -3168), ("MutatedB", MUTATED, -392, -3232), ("MutatedC", MUTATED, -480, -3216)]),
        "G4": ([(104, -3224, 8, 64)],
               [("Orc", ORC, 304, -3200), ("Mutated", MUTATED, 440, -3168), ("Crossbow", CROSSBOW, 472, -3280)]),
    })
    r.item("GuardChestplate", -520, -3128, "guard_chestplate")  # G3, far corner (playtest 4)
    enemies(r, "Hall", [("g", -296, -3616), ("g", -240, -3584), ("g", 240, -3616), ("g", 296, -3584),
                        ("c", -224, -3776), ("c", 224, -3776), ("M", 0, -3640)])
    r.write()


# ---------------------------------------------------------------------------
# Scene 5: west wing (optional): servants' hall, larders, kitchen, well
# court, scullery with the cellar stairs. Postern to the graveyard (the bar
# is on this side).
# ---------------------------------------------------------------------------
def west_wing():
    r = Room("castle_west", "CastleWest")
    r.floor("ToKeep", C_CASTLE, -640, -3000, 96, 96)
    r.floor("ServantsHall", C_WING, -1216, -3072, 576, 384)
    r.floor("Larders", C_WING, -1856, -3072, 576, 384)
    r.floor("Doorways", C_CASTLE, -1280, -2944, 64, 96)
    r.floor("Kitchen", C_WING, -1856, -3520, 1216, 384)
    r.floor("Doorways", C_CASTLE, -992, -3136, 128, 64)
    r.floor("Doorways", C_CASTLE, -1632, -3136, 96, 64)
    r.floor("WellCourt", C_GRASS, -1856, -3968, 640, 384)
    r.floor("Doorways", C_CASTLE, -1600, -3584, 96, 64)
    r.floor("Scullery", C_WING, -1152, -3968, 512, 384)
    r.floor("Doorways", C_CASTLE, -1216, -3808, 64, 96)
    r.floor("Doorways", C_CASTLE, -960, -3584, 96, 64)

    for x, y, w, h in [(-1104, -2960, 280, 24), (-1104, -2840, 280, 24),            # servants' tables
                       (-1824, -3040, 24, 296), (-1664, -3040, 24, 296), (-1504, -3040, 24, 296),  # larder shelves
                       (-1400, -3504, 200, 72), (-1704, -3304, 160, 32), (-1000, -3304, 160, 32),  # hearth, tables
                       (-760, -3504, 96, 96), (-1040, -3944, 24, 200), (-880, -3944, 24, 200)]:
        r.wall(x, y, w, h)
    r.pillar(-1536, -3776, 30)  # the well
    r.stairs("CellarStairs", -704, -3648, 64, 64)

    add_player(r, -680, -2952)
    enemies(r, "Hall", [("g", -1000, -2896), ("g", -904, -2776), ("g", -800, -2896), ("c", -704, -3040)])
    enemies(r, "Larder", [("M", -1760, -2760), ("M", -1584, -2744)])
    enemies(r, "Kitchen", [("O", -1256, -3328), ("g", -1504, -3216), ("g", -1104, -3200), ("g", -904, -3416), ("g", -1704, -3416)])
    enemies(r, "Well", [("c", -1704, -3920), ("c", -1360, -3640), ("g", -1600, -3704), ("g", -1456, -3864)])
    enemies(r, "Scullery", [("M", -800, -3704)])

    r.item("RustedLeggings", -1824, -2720, "rusted_leggings")  # larders, behind the last shelf
    r.item("WellCoin", -1820, -3936, "faded_coin")  # well court, north-west corner

    r.door("KeepDoor", -550, -2952, 12, 96, "castle_ground", (-490, -2960), "Castle")
    r.door("PosternDoor", -1000, -2694, 96, 12, "west_grounds", (-1000, -2560), "Graveyard",
           lock="bar_inside", lock_id="west_postern")
    r.door("CellarDoor", -672, -3616, 48, 48, "castle_undercroft", (-704, -3590), "Cellar")
    r.write()


# ---------------------------------------------------------------------------
# Scene 6: east wing (required): guard room, dormitory, drill yard with
# ambush 3, armory (Arming Sword), captain's quarters (Rampart Key).
# Servants' door to the barracks yard (the bar is on this side).
# ---------------------------------------------------------------------------
def east_wing():
    r = Room("castle_east", "CastleEast")
    r.floor("ToKeep", C_CASTLE, 544, -3000, 96, 96)
    r.floor("GuardRoom", C_WING, 640, -3072, 576, 384)
    r.floor("ServantsPassage", C_CASTLE, 864, -2688, 96, 128)
    r.floor("Dormitory", C_WING, 1280, -3072, 576, 384)
    r.floor("Doorways", C_CASTLE, 1216, -2944, 64, 96)
    r.floor("DrillYard", C_PAVING, 640, -3584, 1216, 448)
    r.floor("Doorways", C_CASTLE, 864, -3136, 128, 64)
    r.floor("Doorways", C_CASTLE, 1504, -3136, 128, 64)
    r.floor("Armory", C_WING, 640, -3968, 512, 320)
    r.floor("Doorways", C_CASTLE, 832, -3648, 128, 64)
    r.floor("CaptainsQuarters", C_WING, 1344, -3968, 512, 320)
    r.floor("Doorways", C_CASTLE, 1536, -3648, 128, 64)

    r.wall(704, -2904, 200, 24)
    r.wall(1000, -2808, 24, 96)
    for i in range(5):  # bunks
        r.wall(1320 + i * 96, -3000, 48, 100)
        r.wall(1320 + i * 96, -2840, 48, 100)
    # Weapon racks flush against the side walls: no gap behind them that fits
    # the player but not the orc (playtest 4 cheese).
    r.wall(640, -3944, 24, 264)
    r.wall(1128, -3944, 24, 264)
    r.wall(1400, -3904, 160, 48)  # the captain's desk

    add_player(r, 690, -2952)
    enemies(r, "Guard", [("g", 800, -2848), ("g", 904, -2784), ("g", 1104, -2952), ("c", 1152, -2736)])
    enemies(r, "Dorm", [("g", 1392, -2872), ("g", 1584, -2872), ("g", 1776, -2960), ("g", 1680, -2792)])
    for i, x in enumerate((904, 1104, 1304, 1504)):
        r.add(node("DrillDummy%d" % (i + 1), parent=".", instance=r.res(DUMMY), props={"position": v2(x, -3480)}))

    # Ambush 3: the drill yard. Lines just inside both doorways from the
    # south, gates on both; the armory and quarters behind are dead ends.
    r.gate("DrillWestGate", 928, -3132, 128, 8)
    r.gate("DrillEastGate", 1568, -3132, 128, 8)
    r.lever("DrillLever", 672, -3360)
    r.ambush("DrillAmbush", [(928, -3160, 128, 16), (1568, -3160, 128, 16)], [
        ("WestA", DRUNK, 760, -3296), ("WestB", DRUNK, 824, -3424), ("EastA", DRUNK, 1696, -3296),
        ("EastB", DRUNK, 1760, -3424), ("North", DRUNK, 1200, -3536),
        ("CrossbowA", CROSSBOW, 1048, -3232), ("CrossbowB", CROSSBOW, 1000, -3560)],
        gate="DrillWestGate", exit_gate="DrillEastGate", lever="DrillLever")

    r.enemy("ArmoryOrc", ORC, 904, -3856)
    r.item("ArmingSword", 720, -3904, "arming_sword")
    # Castle Guard, the heavy set: three pieces in the dormitory (the guards'
    # barracks). The chestplate is in ground-floor room G3, behind its three
    # Mutated Goblins (playtest 4: the full set should be harder to get).
    r.item("GuardHelm", 1392, -2784, "guard_helm")
    r.item("GuardBoots", 1584, -3040, "guard_boots")
    r.item("GuardLeggings", 1816, -2720, "guard_leggings")
    enemies(r, "Captain", [("O", 1600, -3856), ("M", 1504, -3784), ("c", 1784, -3920)])
    r.item("RampartKey", 1800, -3800, "rampart_key")

    r.door("KeepDoor", 550, -2952, 12, 96, "castle_ground", (490, -2960), "Castle")
    r.door("ServantsDoor", 912, -2566, 96, 12, "east_grounds", (912, -2500), "Barracks yard",
           lock="bar_inside", lock_id="servants_door")
    r.write()


# ---------------------------------------------------------------------------
# Scene 7: castle upper floor. Walkway ring along the outer walls, 4 rooms
# inside it, open gallery over the great hall, ambush 2 in the south hall.
# West ring -> library; north ring -> keep door (Rampart Key) -> ramparts.
# ---------------------------------------------------------------------------
def upper():
    r = Room("castle_upper", "CastleUpper")
    r.floor("NorthRing", C_CASTLE, -576, -4000, 1152, 112)
    r.floor("SouthHall", C_CASTLE, -576, -2736, 1152, 112)
    r.floor("WestRing", C_CASTLE, -576, -3888, 112, 1152)
    r.floor("EastRing", C_CASTLE, 464, -3888, 112, 1152)
    r.floor("Landing", C_STAIRS, 128, -3888, 96, 56)
    for side, x, dx in (("W", -432, -464), ("E", 144, 432)):
        r.floor("Room%s1" % side, C_ROOM, x, -3072, 288, 224)
        r.floor("Room%s2" % side, C_ROOM, x, -3328, 288, 224)
        r.floor("Doorways", C_CASTLE, dx, -2992, 32, 64)
        r.floor("Doorways", C_CASTLE, dx, -3248, 32, 64)
    # The open middle: you'd see the great hall here (transparent later).
    r.deco("Gallery", (0.05, 0.05, 0.06), rect_pts(-464, -3888, 928, 1152), z=-2)  # under the floors
    for x, y in ((-576, -4000), (576, -4000), (-576, -2624), (576, -2624)):
        r.pillar(x, y, 44)

    add_player(r, 176, -3920)
    r.door("StairsDown", 176, -3838, 96, 12, "castle_ground", (176, -3870), "Downstairs")
    r.door("LibraryDoor", -570, -3280, 12, 96, "castle_library", (-660, -3280), "Library")
    r.door("KeepDoor", -432, -3994, 96, 12, "castle_ramparts", (-432, -4072), "Ramparts",
           lock="key", lock_id="keep_door", key="rampart_key")

    lined_rooms(r, {
        "U1": ([(-448, -2960, 8, 64)], [("Orc", ORC, -288, -2960)]),
        "U2": ([(448, -2960, 8, 64)], [("Mutated", MUTATED, 288, -2960)]),
        "U3": ([(-448, -3216, 8, 64)], [("GoblinA", DRUNK, -336, -3216), ("GoblinB", DRUNK, -256, -3240), ("GoblinC", DRUNK, -288, -3168)]),
        "U4": ([(448, -3216, 8, 64)], [("GoblinA", DRUNK, 256, -3240), ("GoblinB", DRUNK, 336, -3216), ("Crossbow", CROSSBOW, 288, -3168)]),
    })
    enemies(r, "Ring", [("g", -520, -3600), ("c", 520, -3704), ("g", 304, -3944), ("g", 368, -3944)])

    r.item("SilverNecklace", -400, -3040, "silver_necklace")  # U1, behind the orc
    r.item("U2Shard", 400, -3040, "shard_of_sacrifice")
    r.item("U3Coin", -400, -3300, "faded_coin")
    r.item("U4Shard", 400, -3300, "shard_of_light")

    # Ambush 2: the south hall between the corner columns.
    r.gate("SouthHallWestGate", -456, -2680, 8, 112)
    r.gate("SouthHallEastGate", 456, -2680, 8, 112)
    r.lever("SouthHallLever", -420, -2648)
    r.ambush("SouthHallAmbush", [(-400, -2680, 20, 112), (400, -2680, 20, 112)], [
        ("WestNorth", DRUNK, -256, -2688), ("WestSouth", DRUNK, -128, -2664),
        ("EastNorth", DRUNK, 128, -2704), ("EastSouth", DRUNK, 256, -2672),
        ("Middle", CROSSBOW, 0, -2680)],
        gate="SouthHallWestGate", exit_gate="SouthHallEastGate", lever="SouthHallLever")
    r.write()


# ---------------------------------------------------------------------------
# Scene 8: library (optional), over the west wing: reading hall, scriptorium,
# map room.
# ---------------------------------------------------------------------------
def library():
    r = Room("castle_library", "CastleLibrary")
    r.floor("Bridge", C_CASTLE, -704, -3328, 128, 96)
    r.floor("ReadingHall", C_LIB, -1792, -3904, 1088, 832)
    r.floor("Scriptorium", C_LIB, -1792, -3008, 640, 320)
    r.floor("Doorways", C_CASTLE, -1536, -3072, 128, 64)
    r.floor("MapRoom", C_LIB, -1088, -3008, 384, 320)
    r.floor("Doorways", C_CASTLE, -960, -3072, 96, 64)
    for j in range(5):
        for x in (-1740, -1480, -1200, -940):
            r.wall(x, -3820 + j * 140, 180, 24, C_WOOD)  # shelves
    r.wall(-1700, -2960, 440, 24)
    r.wall(-1700, -2820, 440, 24)
    r.wall(-1000, -2900, 200, 120)

    add_player(r, -660, -3280)
    enemies(r, "Reading", [("c", -1600, -3880), ("c", -1000, -3880), ("c", -760, -3496), ("g", -1600, -3560),
                           ("g", -1344, -3424), ("g", -1080, -3704), ("g", -824, -3304), ("M", -1360, -3712), ("M", -1104, -3296)])
    enemies(r, "Scriptorium", [("g", -1504, -2760), ("g", -1304, -2880)])
    enemies(r, "MapRoom", [("M", -904, -2736)])
    r.item("ScriptoriumPurse", -1760, -2720, "nobles_purse")  # scriptorium, south-west corner
    r.item("MapRoomShard", -760, -2720, "shard_of_might")  # map room, south-east corner
    r.item("Estoc", -1768, -3880, "estoc")  # reading hall, north-west corner behind the shelves
    r.pedestal("LibraryFutureItem", -1248, -3872)
    r.door("UpperDoor", -582, -3280, 12, 96, "castle_upper", (-520, -3280), "Upper floor")
    r.write()


# ---------------------------------------------------------------------------
# Scene 9: ramparts (required): the wall walk along the whole north wall,
# towers at each end, the gatehouse (2 orcs) over the royal corridor. The
# north-east tower's stairs lead down to the royal cloister.
# ---------------------------------------------------------------------------
def ramparts():
    r = Room("castle_ramparts", "CastleRamparts")
    r.floor("RampartStair", C_STAIRS, -480, -4112, 96, 112)
    r.floor("WallWalk", C_RAMP, -2048, -4224, 4096, 112)
    r.floor("NWTower", C_RAMP, -2304, -4352, 256, 256)
    r.floor("NETower", C_RAMP, 2048, -4352, 256, 256)
    r.floor("Gatehouse", C_RAMP, -224, -4352, 448, 320)
    for x in range(-1920, 2048, 192):
        if not -300 < x < 260:
            r.deco("Merlon%d" % (x + 2000), (0.32, 0.3, 0.27), rect_pts(x, -4248, 56, 16))
    r.stairs("TowerStairs", 2128, -4336, 96, 64)
    r.deco("Drop", (0.03, 0.03, 0.04), rect_pts(-2400, -4100, 4800, 120), z=-2)

    add_player(r, -432, -4072)
    enemies(r, "West", [("c", -2176, -4256), ("g", -1504, -4168), ("g", -1104, -4168), ("g", -1000, -4168)])
    zoned(r, "GatehouseZone", (-224, -4352, 448, 320), [("GatehouseOrcA", ORC, -96, -4256), ("GatehouseOrcB", ORC, 96, -4160)])
    enemies(r, "East", [("c", 896, -4168), ("g", 1000, -4168), ("g", 1104, -4168), ("M", 1600, -4168), ("M", 1704, -4168),
                        ("c", 2176, -4248)])
    r.item("Crossbow", -2260, -4320, "crossbow")  # north-west tower, the crossbow goblin's post
    r.note("KingNote", 2240, -4160, "king_warning")  # north-east tower, before the stairs down to the king
    r.door("KeepDoor", -432, -4006, 96, 12, "castle_upper", (-432, -3944), "Upper floor")
    r.door("TowerStairsDoor", 2176, -4304, 96, 48, "royal_corridor", (2176, -4470), "Royal cloister")
    r.write()


# ---------------------------------------------------------------------------
# Scene 10: royal corridor and cloister. The corridor runs north from the
# portcullis (winch: opens it for good) to the antechamber with Fragment 2
# and the boss fog gate. The cloister (the king's last guards) joins it
# from the east; the north-east tower base comes down from the ramparts.
# ---------------------------------------------------------------------------
def royal():
    r = Room("royal_corridor", "RoyalCorridor")
    r.floor("Corridor", C_ROYAL, -80, -4992, 160, 992)
    r.floor("CloisterWalk", C_PATH, 80, -4800, 368, 96)
    r.floor("Cloister", C_GRASS, 448, -5056, 1216, 640)
    r.floor("TowerPassage", C_PATH, 1664, -4544, 384, 96)
    r.floor("TowerBase", C_ROYAL, 2048, -4608, 256, 256)
    r.floor("Antechamber", C_ROYAL, -224, -5120, 448, 128)
    r.hole(-32, -5136, 64, 16)  # fog gate gap
    r.deco("Carpet", (0.36, 0.12, 0.13), rect_pts(-24, -4984, 48, 976))
    for y in range(-4940, -4040, 120):
        r.deco("BannerW%d" % (-y), (0.75, 0.6, 0.2), rect_pts(-80, y, 6, 28))
        r.deco("BannerE%d" % (-y), (0.75, 0.6, 0.2), rect_pts(74, y, 6, 28))
    r.pillar(1056, -4736, 40)  # dry fountain
    for x, y in [(624, -4920), (824, -4560), (1304, -4920), (1480, -4560), (704, -4704), (1424, -4704)]:
        r.pillar(x, y, 20)
    r.stairs("TowerStairs", 2128, -4600, 96, 64)

    add_player(r, 0, -4070)
    r.door("CastleDoor", 0, -4006, 64, 12, "castle_ground", (0, -3930), "Castle")
    r.portcullis("RoyalPortcullis", 0, -4020, 96, 8, "royal_portcullis")
    r.winch("PortcullisWinch", 48, -4112, "royal_portcullis")
    r.door("TowerStairsDoor", 2176, -4576, 96, 48, "castle_ramparts", (2176, -4200), "Ramparts")
    zoned(r, "CloisterZone", (448, -5056, 1216, 640), [
        ("CloisterOrcA", ORC, 864, -4896), ("CloisterOrcB", ORC, 1256, -4896), ("CloisterMutatedA", MUTATED, 760, -4560),
        ("CloisterMutatedB", MUTATED, 1360, -4560), ("CloisterCrossbowA", CROSSBOW, 520, -5000), ("CloisterCrossbowB", CROSSBOW, 1600, -5000)])
    r.shard("CloisterShard", 1632, -5024)  # playtest 4: north-east corner, next to the crossbow goblin
    r.checkpoint("Fragment2", 128, -5072, "castle_fragment_2", "Royal Antechamber")
    r.add(node("BossFogGate", parent=".", instance=r.res(AREAS + "fog_gate.tscn"), props={
        "position": v2(0, -5128), "target_scene": '"res://scenes/areas/orc_king_arena.tscn"',
        "target_spawn": v2(0, -32), "boss_id": '&"fallen_orc_king"', "label_text": '"Fallen Orc King"',
        "walk_dir": v2(0, -1)}))
    # The prompt reach sits on the room side (south) of the fog.
    r.add('[node name="CollisionShape2D" parent="BossFogGate/Reach" index="0"]\nposition = %s\n' % v2(0, 24))
    r.write()


# ---------------------------------------------------------------------------
# Scene 11: undercroft (optional), under the keep and the west wing. Guard
# post (stairs from G3), cells (the locked-up NPC goes in the north-east
# one later), pit chamber, sewer (stairs up to the scullery), cask hall,
# flooded vault (Fragment) with the level's one Stamina Draught in a niche, and the
# ladder up to the graveyard mausoleum (the bar is on this side).
# ---------------------------------------------------------------------------
def undercroft():
    r = Room("castle_undercroft", "CastleUndercroft")
    r.floor("GuardPost", C_UNDER, -576, -3360, 448, 320)
    r.floor("CellCorridor", C_UNDER, -128, -3264, 704, 128)
    for k in range(6):
        r.floor("Cells", C_CELL, -96 + k * 112, -3360, 96, 96)
        r.floor("Cells", C_CELL, -96 + k * 112, -3136, 96, 96)
    r.floor("PitDoor", C_UNDER, -416, -3456, 96, 96)
    r.floor("PitChamber", C_UNDER, -576, -3904, 1152, 448)
    r.floor("StairAlcove", C_UNDER, -736, -3712, 64, 64)
    r.floor("Sewer", C_UNDER, -1216, -3648, 640, 96)
    r.floor("CaskHall", C_UNDER, -1856, -3904, 640, 640)
    r.floor("VaultDoor", C_UNDER, -1760, -3264, 96, 64)
    r.floor("Niche", C_WATER, -1920, -2880, 64, 80)
    # Dry landing at the foot of the mausoleum ladder (playtest 4: the Fragment
    # goes here, out of the water). Listed before the vault, so it wins the overlap.
    r.floor("LadderLanding", C_UNDER, -1664, -2816, 192, 64)
    r.floor("FloodedVault", C_WATER, -1856, -3200, 384, 448)
    r.floor("Ladder", C_UNDER, -1600, -2752, 96, 96)

    r.stairs("KeepStairs", -576, -3360, 64, 64)
    r.stairs("ScullerySteps", -736, -3712, 64, 32)
    r.stairs("LadderRungs", -1584, -2688, 64, 32)
    # Cell bars: broken open, except the north-east cell (the prisoner).
    for k in range(6):
        x = -96 + k * 112
        if k == 5:
            r.portcullis("RoninCellBars", x + 48, -3268, 96, 8, "ronin_cell")  # lifted by the Cell Key
        else:
            r.wall(x, -3272, 24, 8, C_WALL)
            r.wall(x + 72, -3272, 24, 8, C_WALL)
        r.wall(x, -3136, 24, 8, C_WALL)
        r.wall(x + 72, -3136, 24, 8, C_WALL)
    r.wall(-240, -3800, 480, 240, (0.03, 0.03, 0.04))  # the pit
    for j in range(4):
        r.wall(-1800, -3840 + j * 140, 220, 40, C_WOOD)  # cask racks
        r.wall(-1500, -3840 + j * 140, 220, 40, C_WOOD)
    r.wall(-1840, -3000, 120, 40, C_WOOD)
    r.wall(-1664, -2864, 140, 40, C_WOOD)

    add_player(r, -448, -3256)
    enemies(r, "Guard", [("g", -360, -3104), ("g", -256, -3160), ("c", -200, -3096)])
    enemies(r, "Cells", [("g", 200, -3200), ("M", 360, -3200), ("g", 480, -3200)])
    enemies(r, "Pit", [("O", -424, -3560), ("O", 424, -3560), ("M", 0, -3504)])
    # Ronin talks through the bars; with the Cell Key, E unlocks them.
    r.npc("RoninCell", "ronin", "cell", 512, -3304, reach=False, talk_radius=60.0, unlock_id="ronin_cell", unlock_key="cell_key")
    r.note("CellNote", 304, -3176, "cell_corridor")
    r.shard("PitShard", 544, -3488)  # playtest 4: pit chamber, south-east corner by the east orc
    enemies(r, "Sewer", [("g", -1000, -3600), ("g", -800, -3600)])
    enemies(r, "Cask", [("M", -1504, -3496), ("M", -1360, -3336), ("g", -1704, -3752), ("g", -1304, -3608)])
    # On the dry landing by the ladder (playtest 4), west of the ladder's arrival spot.
    r.checkpoint("FragmentVault", -1632, -2800, "castle_fragment_vault", "Flooded Vault")
    r.item("RustedChestplate", -1824, -3880, "rusted_chestplate")  # cask hall, north-west corner
    r.item("StaminaDraught", -1888, -2840, "stamina_draught")

    r.door("KeepStairsDoor", -544, -3328, 48, 48, "castle_ground", (-448, -3240), "Castle")
    r.door("SculleryDoor", -704, -3700, 48, 16, "castle_west", (-760, -3700), "West wing")
    r.door("MausoleumLadder", -1552, -2662, 96, 12, "west_grounds", (-1552, -2540), "Graveyard",
           lock="bar_inside", lock_id="mausoleum")
    r.write()


def check_doors():
    """Every door's spawn must land on a reached floor cell of its target."""
    for f, name, x, y, w, h, target, spawn in DOORS:
        if target not in REACH:
            PROBLEMS.append("%s/%s: unknown target %s" % (f, name, target))
            continue
        seen, _owner = REACH[target]
        c = (int(spawn[0] // CELL), int(spawn[1] // CELL))
        if c not in seen:
            PROBLEMS.append("%s/%s: spawn %s is not reachable floor in %s" % (f, name, spawn, target))
        # ...and not inside a door of the target (it would bounce you back).
        for f2, n2, x2, y2, w2, h2, _t, _s in DOORS:
            if f2 == target and abs(spawn[0] - x2) < w2 / 2 + 24 and abs(spawn[1] - y2) < h2 / 2 + 24:
                PROBLEMS.append("%s/%s: spawn %s is within 24 px of %s/%s" % (f, name, spawn, f2, n2))


REST_OFFSET = 28  # the player stands this far below a Fragment (checkpoint.gd)


def check_fragments():
    """Fragment ids are unique, and the spot where the player appears is
    reached floor, clear of doors."""
    ids = [f[1] for f in FRAGMENTS]
    for cid in sorted(set(ids)):
        if ids.count(cid) > 1:
            PROBLEMS.append("Fragment id %s is used %d times" % (cid, ids.count(cid)))
    for f, cid, _title, x, y in FRAGMENTS:
        y += REST_OFFSET
        if (int(x // CELL), int(y // CELL)) not in REACH[f][0]:
            PROBLEMS.append("%s/%s: the player would appear at (%s, %s), not reachable floor" % (f, cid, x, y))
        for f2, n2, x2, y2, w2, h2, _t, _s in DOORS:
            if f2 == f and abs(x - x2) < w2 / 2 + 24 and abs(y - y2) < h2 / 2 + 24:
                PROBLEMS.append("%s/%s: the player would appear within 24 px of %s" % (f, cid, n2))


def write_fragments():
    """The travel registry, from the checkpoints placed above."""
    path = os.path.join(ROOT, "data", "fragments.gd")
    out = ["extends RefCounted",
           "## GENERATED by tools/build_level1.py: don't edit, rerun the script.",
           "## Fragments you can travel to, in menu order. `pos` is the Fragment itself,",
           "## `spawn` is where the player stands.",
           "## Rooms the script doesn't build (test_room, ambush_room) aren't listed:",
           "## you can rest there but not travel there.", "",
           "const ALL: Dictionary = {"]
    for f, cid, title, x, y in FRAGMENTS:
        out.append('\t&"%s": {"name": "%s", "scene": "%s%s.tscn", "pos": %s, "spawn": %s},'
                   % (cid, title, AREAS, f, v2(x, y), v2(x, y + REST_OFFSET)))
    out.append("}")
    with open(path, "w") as fh:
        fh.write("\n".join(out) + "\n")
    print("wrote", path, "(%d Fragments)" % len(FRAGMENTS))


if __name__ == "__main__":
    courtyard()
    east_grounds()
    west_grounds()
    ground()
    west_wing()
    east_wing()
    upper()
    library()
    ramparts()
    royal()
    undercroft()
    check_doors()
    check_fragments()
    write_fragments()
    if PROBLEMS:
        print("\nPROBLEMS:")
        for p in PROBLEMS:
            print("  " + p)
        raise SystemExit(1)
    print("all doors, enemies and pickups reachable")
