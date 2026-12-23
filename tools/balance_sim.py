#!/usr/bin/env python3
"""Balance simulation for Level 1 and the Fallen Orc King. Standard library only.

    python3 tools/balance_sim.py              # the working tree
    python3 tools/balance_sim.py --ref REV    # the same tables for a git revision

Every game number is read from the repo: enemy scenes and scripts,
data/items/*.tres, autoload/stats.gd, inventory.gd and tasks.gd, and the
placements in the generated scenes (rerun build_level1.py first if the layout
changed). A value that can't be found ends the run with exit code 1. A missed
target doesn't: the table says NOT MET.

What isn't in the game data is an assumption, and all of them are in the block
below: which rooms are the critical path, how a player spends points, and what
the targets' words ("sliver", "about 15") mean in numbers.
"""
import argparse
import math
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# --- assumptions ----------------------------------------------------------------

# The shortest route from the start to the boss: tutorial, gate plaza, bailey,
# great hall, east wing for the Rampart Key (behind the drill
# yard ambush), up the stairs, along the north ring to the keep door, ramparts
# east past the gatehouse, down the tower, through the cloister to Fragment 2.
# scene -> [(room, (x, y, w, h))]. Enemies standing in these rooms, and
# ambushes whose trigger line is in them, count as fought.
CRITICAL = {
    "castle_courtyard": [("tutorial", (-104, -1448, 208, 1448)), ("gate plaza", (-192, -1984, 384, 264)),
                         ("outer bailey", (-512, -2560, 1024, 576))],
    "castle_ground": [("great hall", (-576, -3808, 1152, 448))],
    "castle_east": [("guard room", (640, -3072, 576, 384)), ("drill yard", (640, -3584, 1216, 448)),
                    ("captain's quarters", (1344, -3968, 512, 320))],
    "castle_upper": [("north ring", (-576, -4000, 1152, 112))],
    "castle_ramparts": [("gatehouse", (-224, -4352, 448, 320)), ("east wall walk", (224, -4352, 2080, 256))],
    "royal_corridor": [("cloister", (448, -5056, 1216, 640))],
}
# Never needed to finish. "Side areas" = the other rooms of the CRITICAL
# scenes; "full clear" = those plus all of these.
OPTIONAL = ["east_grounds", "west_grounds", "castle_west", "castle_library", "castle_undercroft"]

ENEMIES = ["drunk_goblin", "crossbow_goblin", "mutated_goblin", "mutated_orc", "fallen_orc_king"]
WEAPONS = ["rusted_sword", "arming_sword", "estoc", "crossbow", "hunting_bow"]
SETS = {"no armor": [], "Rusted set": ["rusted_helm", "rusted_chestplate", "rusted_leggings", "rusted_boots"],
        "Castle Guard": ["guard_helm", "guard_chestplate", "guard_leggings", "guard_boots"]}

BUILD = ["vitality", "strength", "stamina"]  # points are bought in this order, over and over
EXPLORER_LEVELS = (8, 10, 12)                # the spec's "typical explorer"; judged at the middle one
SLIVER = 0.25                                # a "sliver" is at most this share of max HP
PHASE2_HITS = (14, 16)                       # "about 15" light hits
TASKS_PER_DAY = 5                            # "one full day of medium tasks"
EARLY_LEVELS = (1, 2, 3, 4)                  # "early on"

# --- reading the repo -------------------------------------------------------------

REF = None
_cache = {}


def fail(msg):
    sys.exit("balance_sim: ERROR: " + msg)


def read(path):
    if path not in _cache:
        if REF:
            p = subprocess.run(["git", "show", "%s:%s" % (REF, path)], cwd=ROOT, capture_output=True, text=True)
            if p.returncode:
                fail("can't read %s at %s: %s" % (path, REF, p.stderr.strip()))
            _cache[path] = p.stdout
        else:
            try:
                with open(os.path.join(ROOT, path)) as fh:
                    _cache[path] = fh.read()
            except OSError as e:
                fail("can't read %s: %s" % (path, e))
    return _cache[path]


def find(pattern, text, what, flags=re.M):
    m = re.search(pattern, text, flags)
    if not m:
        fail("%s not found" % what)
    return m


def number(text, what):
    try:
        return float(text)
    except ValueError:
        fail("%s is not a plain number: %r" % (what, text))


def script_var(path, name):
    """Default of a script's exported variable, looking up the `extends` chain. None if absent."""
    while path:
        text = read(path)
        m = re.search(r"^@export[^\n]*?\bvar %s\b[^=\n]*=\s*([^#\n]+)" % name, text, re.M)
        if m:
            return m.group(1).strip()
        parent = find(r"^extends (.+)$", text, "extends line of " + path).group(1).strip()
        if parent.startswith('"res://'):
            path = parent[7:-1]
        else:
            path = {"Enemy": "scripts/ai/enemy.gd"}.get(parent)
    return None


def nodes(path):
    """(resources {id: path}, [node dicts: name, parent, res, props]) of a .tscn."""
    res, out = {}, []
    for block in re.split(r"\n(?=\[)", read(path)):
        head, _, body = block.partition("\n")
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', head))
        if head.startswith("[ext_resource"):
            res[attrs["id"]] = attrs["path"].replace("res://", "")
        elif head.startswith("[node"):
            inst = re.search(r'instance=ExtResource\("([^"]+)"\)', head)
            out.append({"name": attrs["name"], "parent": attrs.get("parent", ""), "res": inst and inst.group(1),
                        "props": dict(re.findall(r"^([\w/]+) = (.*)$", body, re.M))})
    if not out:
        fail("%s has no nodes" % path)
    return res, out


def res_id(value, what):
    return find(r'ExtResource\("([^"]+)"\)', value or "", what).group(1)


def enemy(kind):
    path = "scenes/enemies/%s.tscn" % kind
    res, ns = nodes(path)
    root = ns[0]["props"]
    script = res[res_id(root.get("script"), path + " script")]

    def value(name, required=True):
        raw = root.get(name) or script_var(script, name)
        if raw is None:
            if required:
                fail("%s: %s not found in the scene or its scripts" % (kind, name))
            return None
        return number(raw, "%s %s" % (kind, name))

    health = next((n["props"] for n in ns if n["name"] == "Health"), None)
    if health is None or "max_hp" not in health:
        fail("%s: Health max_hp not found" % kind)
    e = {"hp": number(health["max_hp"], kind + " max_hp"), "reward": value("reward"), "drops": []}
    for entry in re.findall(r"\{([^}]*)\}", root.get("drops", "")):
        e["drops"].append((find(r'"item": &"(\w+)"', entry, kind + " drop item").group(1),
                           number(find(r'"chance": ([\d.]+)', entry, kind + " drop chance").group(1), "drop chance")))
    if kind in ("mutated_orc", "fallen_orc_king"):
        for name in ("slam_damage", "lunge_damage", "stampede_damage", "combo_lunges", "heavy_windup", "slam_time",
                     "heavy_recover", "combo_windup", "lunge_time", "combo_gap", "combo_recover"):
            e[name] = value(name)
        e["combo"] = e["lunge_damage"] * e["combo_lunges"]
    if kind == "fallen_orc_king":
        e["phase3"] = value("phase3_threshold")
        e["p3_bonus"] = value("p3_punish_bonus")
    return e


def item(iid):
    """Item field reader: the .tres value, else the script's default."""
    path = "data/items/%s.tres" % iid
    text = read(path)
    sid = res_id(find(r"^script = (.*)$", text, path + " script").group(1), path + " script")
    script = find(r'path="res://([^"]+)"[^\n]*id="%s"' % re.escape(sid), text, path + " script path").group(1)

    def value(name):
        m = re.search(r"^%s = (.*)$" % name, text, re.M)
        raw = m.group(1) if m else script_var(script, name)
        if raw is None:
            fail("%s: %s not found" % (iid, name))
        return number(raw, "%s %s" % (iid, name))
    return value


def is_currency(iid):
    text = read("data/items/%s.tres" % iid)
    enum = find(r"^enum Effect \{([^}]*)\}", read("scripts/items/consumable_def.gd"), "consumable Effect enum").group(1)
    names = [re.sub(r"#.*", "", n).strip().split(" ")[0] for n in enum.split(",")]
    if "CURRENCY" not in names:
        fail("Effect.CURRENCY not found in consumable_def.gd")
    m = re.search(r"^effect = (\d+)$", text, re.M)
    return bool(m) and int(m.group(1)) == names.index("CURRENCY")


class Stats:
    """autoload/stats.gd's DERIVED table and cost curve."""

    def __init__(self):
        self.text = read("autoload/stats.gd")
        self.base = self.const("COST_BASE")
        self.growth = self.const("COST_GROWTH")

    def const(self, name):
        return number(find(r"^const %s := ([\d.]+)" % name, self.text, "stats.gd " + name).group(1), name)

    def derived(self, stat, level_of_attr):
        row = find(r'&"%s": \{(.*?)\}' % stat, self.text, "stats.gd DERIVED row " + stat, re.S).group(1)

        def f(k):
            return number(find(r'"%s": ([\d.]+)' % k, row, "%s.%s" % (stat, k)).group(1), k)
        points = level_of_attr - 1
        full = min(points, f("soft_cap") - 1)
        v = f("base") + full * f("per_point") + (points - full) * f("per_point_after")
        return float(math.floor(v + 0.0001)) if '"whole": true' in row else v

    def cost(self, level):
        return math.floor(self.base * self.growth ** (level - 1) + 0.5)

    def level_for(self, currency):
        level = 1
        while currency >= self.cost(level):
            currency -= self.cost(level)
            level += 1
        return level


def attributes(level):
    a = dict.fromkeys(BUILD, 1)
    for i in range(level - 1):
        a[BUILD[i % len(BUILD)]] += 1
    return a


def vec(value, what):
    m = find(r"Vector2\((-?[\d.]+), (-?[\d.]+)\)", value or "", what)
    return float(m.group(1)), float(m.group(2))


def placements(scene):
    """[(kind 'enemy'/'ambush'/'item', id, x, y)] of one generated scene."""
    path = "scenes/areas/%s.tscn" % scene
    res, ns = nodes(path)
    out = []
    for n in ns:
        target = res.get(n["res"], "")
        props = n["props"]
        kind = os.path.basename(target)[:-5]
        if target.startswith("scenes/enemies/") and kind != "training_dummy":
            if kind not in ENEMIES:
                fail("%s: unknown enemy %s" % (path, kind))
            if "reward" in props:
                fail("%s: %s overrides its reward, which this script doesn't model" % (path, n["name"]))
            out.append(("enemy", kind, *vec(props.get("position"), "%s %s position" % (path, n["name"]))))
        elif target == "scenes/areas/shard_pickup.tscn" and "item" in props:
            out.append(("item", props["item"].strip('&"'), *vec(props.get("position"), n["name"] + " position")))
        elif "enemy_scenes" in props:
            line = next((c for c in ns if c["parent"] == n["name"]), None)
            if line is None:
                fail("%s: ambush %s has no trigger line" % (path, n["name"]))
            x, y = vec(line["props"].get("position"), "%s %s line position" % (path, n["name"]))
            for rid in re.findall(r'ExtResource\("([^"]+)"\)', props["enemy_scenes"].split("(", 1)[1]):
                out.append(("ambush", os.path.basename(res[rid])[:-5], x, y))
    if not out:
        fail("%s: no enemies or items found" % path)
    return out


# --- the simulation -----------------------------------------------------------------

def table(title, head, rows):
    print("\n### %s\n" % title)
    print("| " + " | ".join(head) + " |")
    print("|" + "---|" * len(head))
    for r in rows:
        print("| " + " | ".join(str(c) for c in r) + " |")


def num(v):
    return ("%.2f" % v).rstrip("0").rstrip(".")


def hits(hp, dmg):
    return math.ceil(hp / dmg - 1e-9)


def main():
    global REF
    ap = argparse.ArgumentParser(description="Level 1 balance tables. See the top of this file.")
    ap.add_argument("--ref", help="git revision to read instead of the working tree")
    REF = ap.parse_args().ref

    stats = Stats()
    foes = {k: enemy(k) for k in ENEMIES}
    king, orc = foes["fallen_orc_king"], foes["mutated_orc"]
    inv = read("autoload/inventory.gd")
    cap = number(find(r"^const ABSORB_CAP := ([\d.]+)", inv, "ABSORB_CAP").group(1), "ABSORB_CAP")
    tiers = re.findall(r'"name": "(\w+)", "below": ([\d.]+|INF)', inv) or fail("LOAD_TIERS not found")
    adds = number(script_var("scripts/areas/boss_encounter.gd", "add_count") or fail("add_count not found"), "add_count")
    alive = number(script_var("scripts/areas/boss_encounter.gd", "max_adds_alive") or fail("max_adds_alive not found"),
                   "max_adds_alive")
    boss = next((n["props"] for n in nodes("scenes/areas/orc_king_arena.tscn")[1] if n["name"] == "BossEncounter"),
                None) or fail("BossEncounter not found in the arena")
    adds, alive = float(boss.get("add_count", adds)), float(boss.get("max_adds_alive", alive))
    absorb = {s: min(sum(item(i)("defense") for i in ids), cap) for s, ids in SETS.items()}

    def max_hp(level):
        return stats.derived("max_hp", attributes(level)["vitality"])

    def damage(weapon, heavy, level):
        w = item(weapon)
        bonus = stats.derived("strength_bonus", attributes(level)["strength"])
        return w("heavy_damage" if heavy else "light_damage") * (1 + w("str_scaling") * bonus)

    def loot(kind):  # average currency from one enemy's drops
        return sum(c * item(i)("power") for i, c in foes[kind]["drops"] if is_currency(i))

    print("Source: %s" % (REF or "working tree"))

    # Currency and level per route.
    route_names = ["critical path", "critical + side areas", "full clear"]
    totals = {r: {"kills": 0.0, "relics": 0.0, "drops": 0.0, "count": dict.fromkeys(ENEMIES, 0)} for r in route_names}
    for scene in list(CRITICAL) + OPTIONAL:
        found = placements(scene)
        inside = set()
        for room, (x, y, w, h) in CRITICAL.get(scene, []):
            here = [i for i, p in enumerate(found) if x <= p[2] <= x + w and y <= p[3] <= y + h]
            if not any(found[i][0] != "item" for i in here):
                fail("critical room %s/%s has no enemies: did the layout change?" % (scene, room))
            inside.update(here)
        for i, (kind, iid, _x, _y) in enumerate(found):
            first = 0 if i in inside else (1 if scene in CRITICAL else 2)
            for r in route_names[first:]:
                t = totals[r]
                if kind == "item":
                    t["relics"] += item(iid)("power") if is_currency(iid) else 0
                else:
                    t["kills"] += foes[iid]["reward"]
                    t["drops"] += loot(iid)
                    t["count"][iid] += 1
    level = {}
    rows = []
    for r in route_names:
        t = totals[r]
        total = t["kills"] + t["relics"] + t["drops"]
        level[r] = stats.level_for(total)
        c = t["count"]
        rows.append([r, "/".join(str(c[k]) for k in ENEMIES[:4]), num(t["kills"]), num(t["relics"]), round(t["drops"]),
                     round(total), stats.level_for(t["kills"]), "**%d**" % level[r]])
    table("Currency per route, each enemy killed once, before the boss",
          ["Route", "Drunk/Crossbow/Mutated/Orc", "Kills", "Placed relics", "Drops (average)", "Total",
           "Level, kills only", "Level"], rows)
    table("Rewards, HP and level cost", ["Enemy", "HP", "Currency", "Average drop"],
          [[k, num(foes[k]["hp"]), num(foes[k]["reward"]), num(loot(k))] for k in ENEMIES])
    print("\nLevel-up cost: " + ", ".join("L%d %d" % (l, stats.cost(l)) for l in (1, 2, 3, 4, 5, 8, 10, 12, 15)))

    # Hits to kill.
    lv = []
    for l in [level[r] for r in route_names] + [EXPLORER_LEVELS[1]]:
        if l not in lv:
            lv.append(l)
    lv.sort()
    for l in lv:
        a = attributes(l)
        rows = []
        for w in WEAPONS:
            lo, hi = damage(w, False, l), damage(w, True, l)
            rows.append([w, "%s / %s" % (num(lo), num(hi))]
                        + ["%d / %d" % (hits(foes[k]["hp"], lo), hits(foes[k]["hp"], hi)) for k in ENEMIES])
        table("Hits to kill at level %d (%s), light / heavy" % (l, ", ".join("%s %d" % (k, v) for k, v in a.items())),
              ["Weapon", "Damage"] + ENEMIES, rows)

    # Hits survived.
    for who, e in (("king", king), ("orc", orc)):
        rows = []
        for l in lv:
            hp = max_hp(l)
            for s, a in absorb.items():
                k = 1 - a
                # "survives" = hits taken from full HP that leave the player alive
                rows.append([l, num(hp), "%s (%d%%)" % (s, round(a * 100))]
                            + ["%s, %d" % (num(e[m] * k), hits(hp, e[m] * k) - 1)
                               for m in ("slam_damage", "lunge_damage", "stampede_damage")]
                            + ["%s, %s" % (num(e["combo"] * k), "left %s (%d%%)" % (
                                num(hp - e["combo"] * k), round(100 * (1 - e["combo"] * k / hp)))
                                if e["combo"] * k < hp else "dead")])
        table("What the %s does to the player: damage, hits survived" % who,
              ["Level", "Max HP", "Armor", "Slam", "Lunge", "Stampede", "Full combo from full HP"], rows)

    capacity = stats.derived("equip_load", 1)
    rows = []
    for s, ids in SETS.items():
        for held in (["arming_sword"], ["arming_sword", "rusted_sword"]):
            ratio = sum(item(i)("weight") for i in ids + held) / capacity
            tier = next(n for n, below in tiers if below == "INF" or ratio < float(below))
            rows.append([s, " + ".join(held), "%d%%" % round(ratio * 100), tier])
    table("Equip load at Endurance 1", ["Armor", "Weapons", "Load", "Tier"], rows)

    # Phase pressure: average damage an enemy throws per second x how long it
    # lives (its HP; the player's own damage rate cancels out). Slam and combo
    # count equally. Left out: stampedes, chasing and the phase 3 fog.
    def rate(e, bonus=0.0):
        slam = e["slam_damage"] / (e["heavy_windup"] + e["slam_time"] + e["heavy_recover"] + bonus)
        n = e["combo_lunges"]
        combo = e["combo"] / (e["combo_windup"] + n * e["lunge_time"] + (n - 1) * e["combo_gap"] + e["combo_recover"] + bonus)
        return (slam + combo) / 2
    p1 = sum(min(adds - i, alive) for i in range(int(adds))) * orc["hp"] * rate(orc)
    p2 = king["hp"] * (1 - king["phase3"]) * rate(king)
    p3 = king["hp"] * king["phase3"] * rate(king, king["p3_bonus"])
    table("Boss phase pressure (HP to cut through x damage thrown per second)",
          ["Phase 1 (%d orcs)" % adds, "Phase 2", "Phase 3, no fog", "Phase 1 / phase 2"],
          [[round(p1), round(p2), round(p3), "%.2f" % (p1 / p2)]])

    # Tasks.
    reward = number(find(r"Rank\.MEDIUM: (\d+)", find(r"^const REWARD := (.*)$", read("autoload/tasks.gd"), "REWARD")
                         .group(1), "medium task reward").group(1), "medium reward")
    day = reward * TASKS_PER_DAY

    def levels_bought(l):
        n = 0
        cash = day
        while cash >= stats.cost(l + n):
            cash -= stats.cost(l + n)
            n += 1
        return n
    bought = [levels_bought(l) for l in EARLY_LEVELS]

    # Targets.
    out = []

    def target(name, ok, text):
        out.append([name, "MET" if ok else "**NOT MET**", text])

    cl = level["critical path"]
    hp = max_hp(cl)
    rusted = damage("rusted_sword", False, cl)
    worst = max(king["slam_damage"], king["lunge_damage"], king["stampede_damage"])
    target("Critical path, Rusted Sword, no armor: very hard but possible", hp > 2 * worst and hp - king["combo"] <= SLIVER * hp,
           "L%d: %s HP. Survives any 2 hits (worst %s). A full combo does %s, leaves %s. King takes %d light hits"
           % (cl, num(hp), num(worst), num(king["combo"]), num(max(hp - king["combo"], 0)), hits(king["hp"], rusted)))
    lo, mid, hi = EXPLORER_LEVELS
    taken = king["combo"] * (1 - absorb["Rusted set"])
    left = {l: max_hp(l) - taken for l in EXPLORER_LEVELS}
    target("Explorer, Rusted set: survives one lunge combo with a sliver (at most %d%% at L%d, alive at L%d to L%d)"
           % (SLIVER * 100, mid, lo, hi), min(left.values()) > 0 and left[mid] <= SLIVER * max_hp(mid),
           "; ".join("L%d %s of %s HP left (%d%%)" % (l, num(v), num(max_hp(l)), round(100 * v / max_hp(l)))
                     for l, v in left.items()))
    n = {l: hits(king["hp"] * (1 - king["phase3"]), damage("arming_sword", False, l)) for l in EXPLORER_LEVELS}
    target("Explorer, Arming Sword: phase 2 in about 15 light hits (%d to %d at L%d)" % (*PHASE2_HITS, mid),
           PHASE2_HITS[0] <= n[mid] <= PHASE2_HITS[1], ", ".join("L%d %d" % kv for kv in n.items()))
    side = level["critical + side areas"]
    target("Explorer level 8 to 12 is what critical path + side areas gives", lo <= side <= hi, "L%d" % side)
    target("Phase 1 is the hardest part", p1 > max(p2, p3), "pressure %d, then %d and %d" % (round(p1), round(p2), round(p3)))
    target("A day of %d medium tasks = 1 or 2 levels early on" % TASKS_PER_DAY, all(1 <= b <= 2 for b in bought),
           "%d currency: %s" % (day, ", ".join("+%d at L%d" % (b, l) for b, l in zip(bought, EARLY_LEVELS))))
    table("Targets", ["Target", "Result", "Simulation"], out)


if __name__ == "__main__":
    main()
