#!/usr/bin/env python3
"""Prove every campaign in Core/Campaign/campaign.json can be played through.

    python3 tools/campaign/validate.py            # errors + warnings, exit 1 on errors
    python3 tools/campaign/validate.py --report   # also print the per-beat supply table

No Godot needed. The checks replay the campaign beat by beat with a SUPPLY
MODEL built from the repo's own data (scenario start, biome/faction/icon
registries, the spec's teachings, plants, charts, grants and unlocks):

  structure   ids unique, requires resolve, no cycles, one root per campaign,
              act order never runs backwards, every ending reachable,
              post-game campaigns open only after the main ending
  verbs       every objective's verb (hat) is unlocked by then
  biomes      every biome an objective names is loaded by then, and every
              non-start story biome has a guaranteed Captain chart beat
  world tree  `world_tree` is one tree: one root; each row hangs from a register
              its parent graph has when its door opens, parent charted first;
              at most six registers a graph; every biome a beat names is a row
  vocabulary  every planted word is known by then; Incorporate is taught
              before any objective counts berries
  supply      every resource a step spends has a live source by then, and a
              rescue offer if it is spent on the critical path
  thresholds  signature / diversity / village-ring gates sit at or below what
              the story makes reachable at that beat (with margin); standing
              ladders ask for at least one and at most `max_deliveries` kept
              deliveries beyond what the story already grants
  one ask     an offered beat's objective is not a copy of its own trigger
  arcs        every offered beat and every lesson in exactly one arc; step
              width 1 to 6, peak (the arc's own widest step) at most 6, depth
              at most 3; at most 6 charges open at once on one place; arc order
              never contradicts `requires` (a charge may wait on a nested arc
              of its own step); warns above 3 arcs on offer at once; prints,
              as information, every point with more than 6 charges open
  arc places  every arc sits on an authored place (`at`); a nested arc sits on
              its parent's place or directly under it; a door beat sits on its
              door's place
  hats        every beat and lesson names a `hat`; one whose objective needs a
              hat names one of those; The Demos only where no hat is needed; the
              named hat is open, by the compiled unlock table, no later than that
              beat or lesson
  arc paths   every place on an arc's path is a boot place, or is charted by a
              door beat that is, or comes before, each beat of the arc
  lessons     no two lessons share a `tutorial_step`; the lessons of an arc are
              in `tutorial_step` order, one to an arc step
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build  # noqa: E402
import spec as S  # noqa: E402

ROOT = S.ROOT
VS = "️"


def n(e: str) -> str:
    return str(e).replace(VS, "")


# ---------------------------------------------------------------- world data

def load_world():
    factions = json.loads((ROOT / "Core/Factions/data/factions.json").read_text(encoding="utf-8"))
    biomes = json.loads((ROOT / "Core/Biomes/data/biomes.json").read_text(encoding="utf-8"))
    fs = {f["name"]: f for f in factions if isinstance(f, dict) and "name" in f}
    bs = {b["name"]: b for b in biomes if isinstance(b, dict) and "name" in b}
    # Ordered pair identity (IconRegistry): A/B and B/A can be two words with
    # two owners (Commerce ⚖/💰 is the Throne's, Levy 💰/⚖ the Bailiffs').
    pair_owners: dict = {}
    for f in fs.values():
        for ic in f.get("icons", []) or []:
            key = (n(ic["pole_0"]), n(ic["pole_1"]))
            pair_owners.setdefault(key, []).append(f["name"])
    return fs, bs, pair_owners


def owners_of(pair_owners: dict, p: tuple) -> list:
    """Port of IconRegistry.get_factions_for_pair(): the exact orientation's
    owners; the reversed word's only when this orientation is not a word."""
    if p in pair_owners:
        return pair_owners[p]
    return pair_owners.get((p[1], p[0]), [])


def boot_pairs(bs: dict, fs: dict, name: str) -> list:
    """Port of Biome.get_neighborhood_icons(): the register pairs a biome boots with."""
    b = bs.get(name)
    if not b:
        return []
    basis = {n(e) for e in b.get("emojis", [])}
    claimed: set = set()
    seen: set = set()
    out = []
    for fn in b.get("native_factions", []):
        for ic in (fs.get(fn, {}).get("icons") or []):
            p0, p1 = n(ic.get("pole_0", "")), n(ic.get("pole_1", ""))
            if not p0 or not p1 or p0 not in basis or p1 not in basis:
                continue
            if p0 in claimed or p1 in claimed:
                continue
            key = (p0, p1)
            if key in seen:
                continue
            seen.add(key)
            claimed |= {p0, p1}
            out.append((p0, p1))
    return out


def market_cloud(bs, fs, pair_owners, name: str) -> set:
    """Emojis the factions admitted in a biome can pay out (contract rewards)."""
    out = set()
    for p in boot_pairs(bs, fs, name):
        for fac in owners_of(pair_owners, p):
            out |= {n(c) for c in (fs.get(fac, {}).get("cloud") or [])}
    return out


def admitted(bs, fs, pair_owners, name: str) -> set:
    out = set()
    for p in boot_pairs(bs, fs, name):
        out |= set(owners_of(pair_owners, p))
    return out


def scenario_start(path: Path) -> dict:
    """The starting wallet and known icons. The starting biomes are the tree's (spec.start_biomes)."""
    txt = path.read_text(encoding="utf-8")
    wallet = {n(k): int(v) for k, v in re.findall(r'"([^"]+)":\s*(\d+)', txt.split("tributes_paid")[0])}
    icons = [(n(a), n(b)) for a, b in re.findall(r'"north":\s*"([^"]+)",\s*"south":\s*"([^"]+)"', txt)]
    return {"wallet": wallet, "icons": icons}


def scenario_biomes(path: Path) -> list:
    """The biomes a scenario file names at boot: none. The world tree holds which places are charted."""
    m = re.search(r'unlocked_biomes = Array\[String\]\(\[(.*?)\]\)', path.read_text(encoding="utf-8"))
    return re.findall(r'"([^"]+)"', m.group(1)) if m else []


# ---------------------------------------------------------------- verbs

def hat_gates(spec: dict) -> tuple:
    """(start hats, gate -> hat, predicate type -> hat), all from the spec's hat_gates block."""
    g = spec.get("hat_gates", {})
    return set(g.get("start", [])), g.get("gate_hat", {}), g.get("predicate_hat", {})


def _pair(text: str):
    """"N/S" -> (north, south) with variation selectors removed, or None when malformed."""
    parts = str(text).split("/")
    if len(parts) != 2 or not parts[0] or not parts[1]:
        return None
    return (n(parts[0]), n(parts[1]))


def check_world_tree(spec: dict, R: "Report", index: dict) -> None:
    """The world tree in the spec is one tree: one root, every row hung from a
    register its parent graph really has when the door opens, charted parent
    first, at most six registers a graph, real biomes, one price, and every
    biome a beat names is a row."""
    fs, bs, _owners = load_world()
    rows = S.tree_rows(spec)
    if not rows:
        R.err("world_tree", "has no rows")
        return
    by_path = {tuple(r["path"]): r for r in rows}
    roots = [r for r in rows if len(r["path"]) == 1]
    if len(roots) > 1:
        R.err("world_tree", "more than one root: " + ", ".join(r["name"] for r in roots))
    if not roots:
        R.err("world_tree", "has no root (a row with a one-pair path)")
    names = [r["name"] for r in rows]
    for row in rows:
        name = row["name"]
        pairs = [_pair(p) for p in row["path"]]
        if not pairs or any(p is None for p in pairs):
            R.err(name, f"path {row['path']!r} has a pair that is not N/S with both poles")
            continue
        if names.count(name) > 1:
            R.err(name, "appears in more than one row")
        if name not in bs:
            R.err(name, "is not a biome in biomes.json")
        for bid in [row["seat"]] + [d for d in row["door"] if d != "boot"]:
            if bid != "boot" and bid not in index:
                R.err(name, f"names unknown beat {bid!r}")
        if len(row["path"]) > 1 and tuple(row["path"][:-1]) not in by_path:
            R.err(name, f"parent path {row['path'][:-1]!r} is not the path of another row")
    sibling_pairs: dict = {}
    registers: dict = {}
    for row in rows:
        path = tuple(row["path"])
        if len(path) < 2 or tuple(path[:-1]) not in by_path:
            continue
        name = row["name"]
        parent = by_path[path[:-1]]
        pname = parent["name"]
        pair = _pair(path[-1])
        if pair is None or any(_pair(p) is None for p in path):
            continue
        held = boot_pairs(bs, fs, pname)
        # 2: the hanging pair is a register of the parent when the door opens
        for door in row["door"]:
            if door == "boot":
                ok = row["seat"] == "boot" or pair in held
            else:
                before = set(S.ancestors(spec, door, index)) if door in index else set()
                ok = pair in held or row["seat"] in ("boot", door) or row["seat"] in before
            if not ok:
                R.err(name, f"{path[-1]} is not a register of {pname} when {door} opens")
        # 3: the parent graph is charted before the door opens
        pdoors = parent["door"]
        for door in row["door"]:
            if pdoors == ["boot"]:
                continue
            before = set(S.ancestors(spec, door, index)) if door in index else set()
            if door == "boot" or not (set(pdoors) & before):
                R.err(name, f"parent not charted before {door} opens ({pname} opens at {pdoors})")
        sibling_pairs.setdefault(pname, []).append((pair, name))
        registers.setdefault(pname, set()).add(pair)
    # 4: at most six registers a graph, one row to a pair
    for pname, hung in sibling_pairs.items():
        seen: dict = {}
        for pair, name in hung:
            if pair in seen:
                R.err(name, f"{pair[0]}/{pair[1]} is seated twice under {pname} (also {seen[pair]})")
            seen[pair] = name
        total = set(boot_pairs(bs, fs, pname)) | registers[pname]
        if len(total) > 6:
            R.err(pname, f"more than 6 registers ({len(total)})")
    # 6: every biome a beat names is part of the tree
    rowed = set(names)
    for _c, _a, _ch, b in S.iter_beats(spec):
        for pred in list(b.get("objective", [])) + list(b.get("trigger", [])):
            biome = pred.get("biome") if isinstance(pred, dict) else None
            if isinstance(biome, str) and biome not in rowed:
                R.err(b["id"], f"{biome} is not part of the world tree")
    # 8: the scenario file names no charted places; the tree's boot rows are the start set
    if scenario_biomes(ROOT / "Scenarios" / "demos_normal.tres"):
        R.err("world_tree", "Scenarios/demos_normal.tres names unlocked_biomes; the world tree holds the start set")


TOOL_CONFIG = ROOT / "Core" / "GameState" / "ToolConfig.gd"


def tool_config_actions() -> set:
    """Every verb id the hat table runs (plain, Shift and hold-Shift slots)."""
    txt = TOOL_CONFIG.read_text(encoding="utf-8")
    return set(re.findall(r'"(?:action|shift_action|shift_hold_action)": "([a-z_]+)"', txt))


def check_verb_unlocks(spec: dict, R: "Report", index: dict) -> None:
    """Every verb unlock names a verb the hat table has, a tutorial step that
    exists (or "after_tutorial") and story flags that are beats."""
    actions = tool_config_actions()
    steps = {int(s["tutorial_step"]) for s in S.tutorial_steps(spec)}
    for action, row in spec.get("verb_unlocks", {}).items():
        if action.startswith("_"):
            continue
        if action not in actions:
            R.err(f"verb_unlocks.{action}", "names a verb no hat in ToolConfig carries")
        if not isinstance(row, dict) or not (row.keys() & {"step", "flags"}) or row.keys() - {"step", "flags"}:
            R.err(f"verb_unlocks.{action}", "a row is {step?, flags?} and names at least one")
            continue
        if "step" in row and row["step"] != "after_tutorial" and row["step"] not in steps:
            R.err(f"verb_unlocks.{action}", f"step {row['step']!r} is not a tutorial step")
        for f in row.get("flags", []):
            if f not in index:
                R.err(f"verb_unlocks.{action}", f"flag {f!r} is not a story flag (beat id)")



BERRY_TYPES = {"berry_consumed_count_gte", "berry_total_phase_gte", "icon_incorporated"}


def hats_needed(pred: dict, gate_hat: dict, predicate_hat: dict) -> set:
    t = pred.get("type", "")
    if t == "gate_sequence_contains":
        h = gate_hat.get(str(pred.get("gate", "")))
        return {h} if h else set()
    if t == "gate_order":
        return {gate_hat[g] for g in pred.get("gates", []) if g in gate_hat}
    if t in predicate_hat:
        return {predicate_hat[t]}
    return set()


# ---------------------------------------------------------------- the replay

class Report:
    def __init__(self):
        self.errors: list = []
        self.warnings: list = []
        self.info: list = []

    def err(self, bid, msg):
        self.errors.append(f"{bid}: {msg}")

    def warn(self, bid, msg):
        self.warnings.append(f"{bid}: {msg}")

    def note(self, msg):
        self.info.append(msg)


DELIVERY_DELTA = {"trust": 0.05, "access": 0.02}
TYPE1_DELTA = {"trust": 0.04}


def claim_delta(offer: dict) -> dict:
    t = offer.get("type", 0)
    if isinstance(t, str):
        t = 0 if t in ("DELIVERY", "DELIVER") else 1
    return DELIVERY_DELTA if int(t) == 0 else (TYPE1_DELTA if int(t) in (1, 2, 3) else {})


def validate(spec: dict, report_table: bool = False) -> Report:
    R = Report()
    fs, bs, owners = load_world()
    start = scenario_start(ROOT / "Scenarios" / "demos_normal.tres")
    params = spec.get("params", {})
    ladder = params.get("ladder", {})
    max_deliv = int(ladder.get("max_deliveries", 4))
    index = S.beats_by_id(spec)
    start_hats, gate_hat, predicate_hat = hat_gates(spec)
    check_verb_unlocks(spec, R, index)
    check_world_tree(spec, R, index)
    resources = {k: v for k, v in spec.get("resources", {}).items() if not k.startswith("_")}

    # ---------------- structure
    ids = [b["id"] for _, _, _, b in S.iter_beats(spec)]
    for bid in {i for i in ids if ids.count(i) > 1}:
        R.err(bid, "duplicate beat id")
    for c, a, ch, b in S.iter_beats(spec):
        for r in b.get("requires", []):
            if r not in index:
                R.err(b["id"], f"requires unknown beat {r!r}")
    # cycles
    state: dict = {}

    def dfs(bid, stack):
        if state.get(bid) == 1:
            R.err(bid, "dependency cycle: " + " -> ".join(stack + [bid]))
            return
        if state.get(bid) == 2 or bid not in index:
            return
        state[bid] = 1
        for r in index[bid][3].get("requires", []):
            dfs(r, stack + [bid])
        state[bid] = 2
    for bid in index:
        dfs(bid, [])
    if R.errors:
        return R

    camp_of = {bid: v[0]["id"] for bid, v in index.items()}
    main = next(c for c in spec["campaigns"] if c.get("kind", "main") == "main")
    for c, a, ch, b in S.iter_beats(spec):
        bid = b["id"]
        req = b.get("requires", [])
        gact = S.global_act(c, a)
        if not req and not (c["id"] == main["id"] and (b.get("fired_by") or a["act"] == 0)):
            R.err(bid, "has no requires — only Act-0 milestones may be roots")
        for r in req:
            rc, ra = index[r][0], index[r][1]
            if rc["id"] == c["id"]:
                if int(ra["act"]) > int(a["act"]):
                    R.err(bid, f"act {a['act']} requires {r} from a LATER act {ra['act']}")
            elif rc.get("kind", "main") != "main":
                R.err(bid, f"post-game campaigns may not feed other campaigns ({r} is {rc['id']})")
        if c.get("kind") == "postgame":
            anc = set(S.ancestors(spec, bid, index))
            if c.get("opens_after") and c["opens_after"] not in anc and bid != c.get("opens_after"):
                R.err(bid, f"post-game beat does not wait on {c['opens_after']}")
        _ = gact
    for c in spec["campaigns"]:
        end = c.get("ending")
        if not end or end not in index:
            R.err(c["id"], f"campaign ending {end!r} is not a beat")
        elif not index[end][3].get("ending"):
            R.err(end, "named as campaign ending but not marked ending: true")
    # tutorial unlock_flags
    for step in S.tutorial_steps(spec):
        for f in step.get("unlock_flags", []):
            if f not in index or not index[f][3].get("fired_by"):
                R.err(f"tutorial step {step.get('tutorial_step')}", f"unlock_flags {f!r} is not a fired_by beat")

    # ---------------- per-beat replay
    start_biomes = set(S.start_biomes(spec))
    door_of = S.door_charts(spec)
    charts = {biome: bid for bid, biome in door_of.items()}
    row_of = {r["name"]: r for r in S.tree_rows(spec)}
    tut_hats_steps = S.tutorial_steps(spec)

    def contributions(bid: str) -> dict:
        b = index[bid][3]
        out = {"biomes": set(), "teach": [], "plants": [], "hats": set(), "standing": {}}
        for p in b.get("objective", []) + b.get("trigger", []):
            if p.get("type") == "biome_evolving":
                out["biomes"].add(p["biome"])
            if p.get("type") == "atom_in_biome":
                out["plants"].append((p["biome"], n(p["atom"])))
        if bid in door_of:
            out["biomes"].add(door_of[bid])
        off = b.get("offer")
        if off and off.get("teaches"):
            out["teach"].append(tuple(n(x) for x in off["teaches"]))
        on_open = b.get("on_open", {})
        out["hats"] |= set(on_open.get("unlock", {}).get("hats", []))
        for fac, ch in on_open.get("standing", {}).items():
            for k, v in ch.items():
                out["standing"][(fac, k)] = out["standing"].get((fac, k), 0) + v
        return out

    def add_standing(acc, fac, deltas):
        for k, v in deltas.items():
            acc[(fac, k)] = acc.get((fac, k), 0.0) + v

    # tutorial standing (every step is a claimed quest of its faction; DELIVERY default)
    tut_standing: dict = {}
    for st in tut_hats_steps:
        add_standing(tut_standing, st.get("faction", "Unknown"), DELIVERY_DELTA)

    rows = []
    for c, a, ch, b in S.iter_beats(spec):
        bid = b["id"]
        anc = S.ancestors(spec, bid, index)
        # state at OPEN: all ancestors complete (+claimed), this beat's on_open applied
        biomes = set(start_biomes)
        known = [tuple(p) for p in start["icons"]]
        plants = []
        hats = set(start_hats)
        stand = dict(tut_standing)
        for x in anc:
            con = contributions(x)
            biomes |= con["biomes"]
            known += con["teach"]
            plants += con["plants"]
            hats |= con["hats"]
            for k, v in con["standing"].items():
                stand[k] = stand.get(k, 0) + v
            # the player MET that ancestor's standing gates (standing never decays)
            for gp in index[x][3].get("objective", []):
                if gp.get("type") == "standing_gte" and isinstance(gp.get("value"), (int, float)):
                    k = (gp["faction"], gp["channel"])
                    stand[k] = max(stand.get(k, 0.0), float(gp["value"]))
            off = index[x][3].get("offer")
            if off:
                add_standing(stand, off.get("faction", "Unknown"), claim_delta(off))
        me = contributions(bid)
        hats |= me["hats"]
        for k, v in me["standing"].items():
            stand[k] = stand.get(k, 0) + v
        own_chart = door_of.get(bid)
        avail_biomes = biomes | ({own_chart} if own_chart else set())
        incorporates_taught = "first_breath" in anc or bid == "first_breath"

        # vocabulary reachable: start + taught + incorporable from loaded biomes (north-uniqueness rule)
        poles: set = set()
        sig: list = []

        def learn(p):
            if p[0] in poles:
                return
            if p not in sig and (p[1], p[0]) not in sig:
                sig.append(p)
                poles.update(p)
        for p in known:
            learn(p)
        if incorporates_taught:
            for bn in sorted(avail_biomes):
                for p in boot_pairs(bs, fs, bn):
                    learn(p)
        # atoms reachable: loaded registers + plants done + any known pair
        atoms_guaranteed = set()
        for bn in avail_biomes:
            for p in boot_pairs(bs, fs, bn):
                atoms_guaranteed |= set(p)
        for bn, atom in plants:
            for p in known:
                if atom in p:
                    atoms_guaranteed |= set(p)
        atoms_reach = set(atoms_guaranteed)
        for p in sig:
            atoms_reach |= set(p)
        village_seats = len(boot_pairs(bs, fs, "Village"))
        village_planted = {atom for bn, atom in plants if bn == "Village"}
        village_guaranteed = 2 * min(6, village_seats + len(village_planted))

        # gatherable / market emojis
        gather = set()
        market = set()
        for bn in avail_biomes:
            for p in boot_pairs(bs, fs, bn):
                gather |= set(p)
            market |= market_cloud(bs, fs, owners, bn)
        # a word planted by an ancestor is a live register: both poles gather
        # from then on (learn an icon, plant it, harvest into it)
        for bn, atom in plants:
            for p in known:
                if atom in p and bn in avail_biomes:
                    gather |= set(p)
        # standing trades: always on a loaded biome's board
        for res, info in resources.items():
            for tr in info.get("trades", []):
                if tr.get("biome") in avail_biomes:
                    market.add(res)
        have_start = {k for k, v in start["wallet"].items() if v > 0}

        preds = b.get("objective", []) + b.get("trigger", [])
        for p in preds:
            t = p.get("type", "")
            # verbs
            for h in hats_needed(p, gate_hat, predicate_hat):
                if h not in hats:
                    R.err(bid, f"objective needs the {h} hat, not unlocked by then")
            if t == "biome_evolving" and p["biome"] not in start_biomes:
                if "captain" not in hats:
                    R.err(bid, "charting a biome needs the captain hat")
                if p["biome"] not in charts:
                    R.err(bid, f"{p['biome']} has no guaranteed chart beat")
            # biomes
            bn = p.get("biome")
            if bn and t != "biome_evolving" and bn not in avail_biomes:
                R.err(bid, f"objective names {bn}, which is not loaded by then")
            # berries
            if t in BERRY_TYPES and not incorporates_taught:
                R.err(bid, "counts berries before Incorporate is taught (first_breath)")
            # plants
            if t == "atom_in_biome":
                atom = n(p["atom"])
                bn = p["biome"]
                if atom in {x for q in boot_pairs(bs, fs, bn) for x in q}:
                    continue
                pair = next((q for q in sig if atom in q), None)
                if pair is None:
                    R.err(bid, f"plants {atom} in {bn} but no known word carries it")
                    continue
                south = pair[1]
                for need in ("🌱", south):
                    if need not in gather | market:
                        R.err(bid, f"planting {pair[0]}/{pair[1]} costs {need}, which no loaded plot or board supplies by then")
            # thresholds
            v = p.get("value", p.get("count"))
            if t == "signature_size_gte" and isinstance(v, (int, float)):
                if v > len(sig) - 1:
                    R.err(bid, f"signature ≥ {v}, but only {len(sig)} words are reachable by then (margin 1)")
            if t == "atom_diversity_gte" and isinstance(v, (int, float)):
                if v > len(atoms_reach) - 2:
                    R.err(bid, f"diversity ≥ {v}, but only {len(atoms_reach)} atoms are reachable by then (margin 2)")
            if t == "atom_count_gte" and p.get("biome") == "Village" and isinstance(v, (int, float)):
                if v > 12 - 2:
                    R.err(bid, f"Village ring ≥ {v} leaves no room for one wasted seat (cap 12)")
                if v > village_guaranteed + 2:
                    R.warn(bid, f"Village ring ≥ {v} needs plants beyond the story's own ({village_guaranteed})")
            if t == "standing_gte" and isinstance(v, (int, float)):
                fac, chn = p["faction"], p["channel"]
                have = stand.get((fac, chn), 0.0)
                step = DELIVERY_DELTA.get(chn, 0.0)
                if step <= 0:
                    R.warn(bid, f"{fac} {chn} has no per-delivery increment; gate {v} untested")
                    continue
                need = (v - have) / step
                if need > max_deliv + 1e-9:
                    R.err(bid, f"{fac} {chn} ≥ {v}: story grants {have:.2f}, needs {need:.1f} deliveries (max {max_deliv})")
                elif need < 1 - 1e-9:
                    R.warn(bid, f"{fac} {chn} ≥ {v} is already met by story grants ({have:.2f}) — no real ask")
                off = b.get("offer") or {}
                fac_live = (fac == off.get("faction")) or any(fac in admitted(bs, fs, owners, x) for x in avail_biomes)
                if not fac_live:
                    R.err(bid, f"{fac} has no contract board in any loaded biome")
        # chart cost
        if own_chart:
            price = row_of[own_chart]["price"]
            for res in price:
                if res not in gather | market:
                    R.err(bid, f"charting costs {res}, which no loaded plot or board supplies")
            # the hint names the price the chart actually charges
            hint = str((b.get("offer") or {}).get("hint", ""))
            for amt, res in re.findall(r"Need (\d+)(\S+)", hint):
                if int(price.get(res, -1)) != int(amt):
                    R.err(bid, f"hint asks {amt}{res}, but the chart costs {price}")
        # one ask
        if b.get("offer") and b.get("trigger") and b.get("objective") == b.get("trigger"):
            R.err(bid, "objective is a copy of its own trigger")
        rows.append((S.global_act(c, a), c["id"], bid, sorted(hats), sorted(avail_biomes), len(sig),
                     len(atoms_reach), {f"{k[0][:10]}.{k[1]}": round(v, 2) for k, v in stand.items()
                                        if k[1] in ("trust", "access")}))

    # resources: every resource listed has a source somewhere and a rescue
    home = set()
    for bn in start_biomes:
        for p in boot_pairs(bs, fs, bn):
            home |= set(p)
    for res, info in resources.items():
        rescue = [t for t in info.get("trades", []) if t.get("biome") == "Village"]
        if not rescue:
            R.err(res, "spent on the story path but has no Village rescue trade")
        for tr in info.get("trades", []):
            here = {x for p in boot_pairs(bs, fs, tr.get("biome", "")) for x in p}
            for give in tr.get("give", {}):
                if give not in here | home:
                    R.err(res, f"{tr.get('biome')} trade asks for {give}, which no plot there or at home yields")
            if tr.get("biome") not in bs:
                R.err(res, f"trade names unknown biome {tr.get('biome')!r}")
    for row in S.tree_rows(spec):
        for res in row["price"]:
            if res not in resources:
                R.err(res, "chart cost has no resources entry (supply + rescue)")

    check_guide(spec, R)
    check_hints(spec, R)
    check_hint_keys(spec, R)
    check_hat_keys(spec, R)
    check_arcs(spec, R)
    check_arc_places(spec, R)
    check_arc_paths(spec, R)
    check_lesson_order(spec, R)
    check_hats(spec, R)
    check_hats_open(spec, R)

    if report_table:
        print(f"{'act':>3} {'campaign':<11} {'beat':<24} sig atoms hats / biomes")
        for r in rows:
            print(f"{r[0]:>3} {r[1]:<11} {r[2]:<24} {r[5]:>3} {r[6]:>5} {','.join(r[3])} / {','.join(r[4])}")
    return R


# Step kinds Core/Campaign/Guide.gd implements (`kind` or `kind:arg`).
GUIDE_STEPS = {"travel", "hat", "berry", "deliver_to", "chart", "gate", "plant_atom", "plant_new",
               "learn_word", "berry_axis", "take_door", "go", "strike", "deliver_lesson", "plot_verb", "pair_gate", "gate_word", "spinor", "entangle", "fence", "braid", "fuse", "gray", "reap", "measure", "superpose", "still", "evolve", "steer", "survey", "reveal", "attend_each", "orbit", "mass_strike", "mass_gather"}


def check_guide(spec: dict, R: "Report") -> None:
    """The guide block (docs/design/GUIDANCE_FROM_THE_SPEC.md): every step is a
    kind Guide.gd implements, every hat a walk names has a key, and every
    objective type the MAIN campaign uses has a walk — a main-road beat with
    no walk falls back to the legacy banner, which is how the walls came back."""
    g = spec.get("guide")
    if not g:
        R.err("guide", "campaign.json has no guide block")
        return
    km, walks = g.get("keymap", {}), g.get("walks", {})
    for wtype, steps in walks.items():
        for st in steps:
            kind, _, arg = str(st).partition(":")
            if kind not in GUIDE_STEPS:
                R.err("guide", f"walk {wtype!r} uses unknown step {st!r}")
            if kind == "hat" and arg not in spec["params"]["hat"]:
                R.err("guide", f"walk {wtype!r} names hat {arg!r} with no key")
    main = next(c for c in spec["campaigns"] if c.get("kind", "main") == "main")
    for c, a, ch, b in S.iter_beats(spec):
        if c["id"] != main["id"]:
            continue
        for p in b.get("objective", []):
            if p["type"] not in walks:
                R.warn(b["id"], f"objective {p['type']} has no guide walk (legacy banner)")
    for c in spec["campaigns"]:
        for a in c["acts"]:
            for ch in a["chapters"]:
                for st in ch.get("steps", []):
                    t = st.get("tutorial_teaches")
                    if t and f"lesson:{t}" not in walks:
                        R.err(t, f"Act 0 lesson {t} has no guide walk (lesson:{t})")


HINT_FIRST_SENTENCE_MAX = 70


def check_hints(spec: dict, R: "Report") -> None:
    """Hints ARE the ask: the first sentence of every main-campaign hint must stand
    alone on the banner, so it is capped at HINT_FIRST_SENTENCE_MAX characters.
    Later sentences carry the keys and may run longer."""
    main = next(c for c in spec["campaigns"] if c.get("kind", "main") == "main")
    for c, a, ch, b in S.iter_beats(spec):
        if c["id"] != main["id"]:
            continue
        h = str((b.get("offer") or {}).get("hint", "") or b.get("tutorial_hint", ""))
        if not h:
            continue
        first = re.split(r"(?<=[.;:!?])\s", h, maxsplit=1)[0]
        if len(first) > HINT_FIRST_SENTENCE_MAX:
            R.err(b["id"], f"hint's first sentence is {len(first)} chars (> {HINT_FIRST_SENTENCE_MAX}): {first!r}")
    for c in spec["campaigns"]:
        if c["id"] != main["id"]:
            continue
        for a in c["acts"]:
            for ch in a["chapters"]:
                for st in ch.get("steps", []):
                    h = str(st.get("tutorial_hint", ""))
                    first = re.split(r"(?<=[.;:!?])\s", h, maxsplit=1)[0]
                    if len(first) > HINT_FIRST_SENTENCE_MAX:
                        R.err(st.get("tutorial_teaches", "lesson"), f"hint's first sentence is {len(first)} chars (> {HINT_FIRST_SENTENCE_MAX})")


# A bracketed digit in campaign text is a hat key typed by hand.
_LITERAL_HAT_KEY = re.compile(r"[\[\(\x60][0-9][\]\)\x60]")


def _raw_strings(node):
    if isinstance(node, str):
        yield node
    elif isinstance(node, dict):
        for k, v in node.items():
            if not str(k).startswith("_"):
                yield from _raw_strings(v)
    elif isinstance(node, list):
        for v in node:
            yield from _raw_strings(v)


# A menu letter or a tab key typed into campaign text. A biome rail key
# ("Village [Y]") is not one.
# Square or round brackets, touching a word or not.
_MENU_KEY = re.compile(
    r"\[(?:X|C|V|B|N|M|\[)\]|\((?:X|C|V|B|N|M)\)|\[C\]ontracts"
    r"|\b(?:Arc|Deals|Market|Commitments|Self|Guide|Story|Manifold)\s*[\[\(][TYUIOP][\]\)]")
# Not menu keys: the maths W(C) and area_axis(B). Cut from the text before the search.
NOT_A_MENU_KEY = ("W(C)", "area_axis(B)")


def check_hat_keys(spec: dict, R: "Report") -> None:
    """Hat keys are compiled from ToolConfig.gd, so text spells them as
    {$hat.<id>}. Read RAW: once resolved, {$hat.captain} is a bracketed digit."""
    rows = [(b["id"], b) for _c, _a, _ch, b in S.iter_beats(spec, resolved=False)]
    rows += [(str(st.get("tutorial_teaches", "lesson")),
              {"body": st.get("body", ""), "tutorial_hint": st.get("tutorial_hint", "")})
             for st in S.tutorial_steps(spec)]
    for where, node in rows:
        for text in _raw_strings(node):
            m = _LITERAL_HAT_KEY.search(text)
            if m:
                R.err(where, f"spell the hat key as {{$hat.<id>}}, not {m.group(0)}")
            plain = text
            for allowed in NOT_A_MENU_KEY:
                plain = plain.replace(allowed, "")
            m = _MENU_KEY.search(plain)
            if m:
                R.err(where, f"name the page, not {m.group(0)}; the Guide gives the keys")


# A verb named as "[k] Label" in a hint uses the key the guide keymap gives that
# verb.
HINT_VERB_LABELS = {"Chart": "chart", "Up": "up", "Cull": "cull", "Grow": "grow"}


def _hint_texts(spec: dict):
    """Every player-facing hint string of the spec: offers, tutorial steps."""
    for c, a, ch, b in S.iter_beats(spec):
        h = str((b.get("offer") or {}).get("hint", "") or b.get("tutorial_hint", ""))
        if h:
            yield b["id"], h
    for step in S.tutorial_steps(spec):
        h = str(step.get("tutorial_hint", ""))
        if h:
            yield str(step.get("tutorial_teaches", "lesson")), h


def check_hint_keys(spec: dict, R: "Report") -> None:
    keymap = spec.get("guide", {}).get("keymap", {})
    verbs = keymap.get("verbs", {})
    for where, h in _hint_texts(spec):
        for m in re.finditer(r"\[(\w)\]\s+(Chart|Up|Cull|Grow)\b", h):
            verb = HINT_VERB_LABELS[m.group(2)]
            if verb in verbs and verbs[verb] != m.group(1):
                R.err(where, f"hint says [{m.group(1)}] {m.group(2)} but the keymap puts {verb} on {verbs[verb]}")


# ---------------------------------------------------------------- arcs

def check_arcs(spec: dict, R: "Report") -> None:
    """The arcs layer (docs/design/ARC_CHARGE_STRUCTURE.md, section 4)."""
    beats = S.beats_by_id(spec)
    arcs = S.arcs_by_id(spec)
    all_arcs = [(c, a) for c, a in S.iter_arcs(spec)]
    lessons = {st.get("tutorial_teaches") for st in S.tutorial_steps(spec)}
    groups = {b.get("branch_group") for _c, _a, _ch, b in S.iter_beats(spec, resolved=False)} - {None}

    # ids unique
    ids = [a["id"] for _c, a in all_arcs]
    for aid in {i for i in ids if ids.count(i) > 1}:
        R.err(aid, "duplicate arc id")

    parents: dict = {}
    owners: dict = {}
    taught: dict = {}
    structural = len(R.errors)
    for camp, a in all_arcs:
        aid = a["id"]
        if "act" in a:
            R.err(aid, "arc act is derived; remove it")
        if not a.get("steps"):
            R.err(aid, "arc has no steps")
        for k, step in enumerate(a.get("steps", [])):
            if not (1 <= len(step) <= S.STEP_WIDTH_MAX):
                R.err(aid, f"step {k + 1} holds {len(step)} charges (must be 1 to {S.STEP_WIDTH_MAX})")
            for ch in step:
                try:
                    kind = S.charge_kind(ch)
                except S.SpecError as e:
                    R.err(aid, str(e))
                    continue
                if kind == "beat":
                    bid = ch["beat"]
                    if bid not in beats:
                        R.err(aid, f"charge names unknown beat {bid!r}")
                        continue
                    owners.setdefault(bid, []).append(aid)
                    bc = beats[bid][0]
                    if bc["id"] != camp["id"]:
                        R.err(aid, f"beat {bid} belongs to campaign {bc['id']}, not {camp['id']}")
                elif kind == "arc":
                    nid = ch["arc"]
                    if nid not in arcs:
                        R.err(aid, f"nested arc {nid!r} does not exist")
                        continue
                    parents.setdefault(nid, []).append(aid)
                    nc = arcs[nid][0]
                    if nc["id"] != camp["id"]:
                        R.err(aid, f"nested arc {nid} is not in the same campaign")
                elif kind == "lesson":
                    if ch["lesson"] not in lessons:
                        R.err(aid, f"charge names unknown lesson {ch['lesson']!r}")
                        continue
                    taught.setdefault(ch["lesson"], []).append(aid)
                elif kind == "branch":
                    if ch["branch"] not in groups:
                        R.err(aid, f"charge names unknown branch_group {ch['branch']!r}")
    for nid, ps in parents.items():
        if len(ps) > 1:
            R.err(nid, f"nested arc has {len(ps)} parents: {sorted(ps)}")
    # exactly one arc per offered beat; a milestone in at most one
    for bid, (_c, _a, _ch, b) in beats.items():
        n_own = len(owners.get(bid, []))
        if b.get("offer") is not None and n_own != 1:
            R.err(bid, f"offered beat is in {n_own} arcs (must be exactly 1)")
        elif b.get("offer") is None and n_own > 1:
            R.err(bid, f"milestone is in {n_own} arcs (at most 1)")
    for teaches in sorted(lessons):
        n_own = len(taught.get(teaches, []))
        if n_own != 1:
            R.err(teaches, f"lesson is in {n_own} arcs (must be exactly 1)")
    # arc cycle, then widths and depth (a cycle would not terminate sensibly)
    state: dict = {}
    cyclic = False

    def dfs(aid, stack):
        nonlocal cyclic
        if state.get(aid) == 1:
            cyclic = True
            R.err(aid, "arc cycle: " + " -> ".join(stack + [aid]))
            return
        if state.get(aid) == 2 or aid not in arcs:
            return
        state[aid] = 1
        for st in arcs[aid][1]["steps"]:
            for ch in st:
                if "arc" in ch:
                    dfs(ch["arc"], stack + [aid])
        state[aid] = 2
    for aid in arcs:
        dfs(aid, [])
    if cyclic or any("unknown" in e or "does not exist" in e for e in R.errors[structural:]):
        return
    for camp, a in all_arcs:
        peak = S.arc_peak(spec, a, beats)
        if peak > S.CHARGE_ALLOTMENT:
            R.err(a["id"], f"peak {peak} charge slots is over the allotment of {S.CHARGE_ALLOTMENT}")
        for k, step in enumerate(a["steps"]):
            w = S.step_slots(spec, step, beats)
            if w > S.CHARGE_ALLOTMENT:
                R.err(a["id"], f"step {k + 1} needs {w} charge slots (over {S.CHARGE_ALLOTMENT})")
        depth = S.arc_depth(spec, a, arcs)
        if a["id"] not in parents and depth > S.ARC_DEPTH_MAX:
            R.err(a["id"], f"nests {depth} deep (limit {S.ARC_DEPTH_MAX})")
    # arc order never contradicts requires: no edge from a charge to one in a
    # later step, nor to one in its own step unless either end is a nested arc
    # (places side by side, not one moment). Checked per arc, between its direct
    # charges.
    for camp, a in all_arcs:
        where = {}
        for k, step in enumerate(a["steps"]):
            for j, ch in enumerate(step):
                for bid in S.charge_beats(spec, ch, arcs):
                    where.setdefault(bid, (k, j, "arc" in ch))
        for bid, (k, j, nested) in where.items():
            for r in beats[bid][3].get("requires", []):
                if r not in where or where[r][:2] == (k, j):
                    continue
                rk, _rj, r_nested = where[r]
                if rk > k or (rk == k and not (nested or r_nested)):
                    R.err(bid, f"arc {a['id']} puts it in step {k + 1} but it requires {r} from step {rk + 1}")
    # playable: the folded requires must still be acyclic
    folded = S.fold_arc_order(spec)
    findex = S.beats_by_id(folded)
    fstate: dict = {}

    def fdfs(bid, stack):
        if fstate.get(bid) == 1:
            R.err(bid, "arc order makes a dependency cycle: " + " -> ".join(stack + [bid]))
            return False
        if fstate.get(bid) == 2 or bid not in findex:
            return True
        fstate[bid] = 1
        for r in findex[bid][3].get("requires", []):
            if not fdfs(r, stack + [bid]):
                return False
        fstate[bid] = 2
        return True
    for bid in findex:
        if not fdfs(bid, []):
            return
    check_place_width(spec, folded, R)
    # a step opens when all its charges have their outside requires: charges
    # that open at different times make the early one wait (stricter than
    # requires once Accept takes a whole arc), which every regroup must list
    for aid, k, bid, extra in S.step_open_waits(spec):
        R.warn(aid, f"step {k + 1} opens together, so {bid} would wait for {', '.join(extra)} "
                    f"(stricter than requires once Accept takes the arc)")
    report_open_points(spec, folded, R)


def check_place_width(spec: dict, folded: dict, R: "Report") -> None:
    """At every open point, at most the allotment of charges open on one place."""
    place = S.place_of_beats(spec)
    for label, opened in open_sets(folded):
        here: dict = {}
        for bid in opened:
            if bid in place:   # a bad `at` is check_arc_places' error
                path = "›".join(p.replace("/", "") for p in place[bid])
                here.setdefault(path, []).append(bid)
        for path, ids in here.items():
            if len(ids) > S.CHARGE_ALLOTMENT:
                R.err("arcs", f"{len(ids)} charges open at once on {path} at [{label}] "
                              f"(over {S.CHARGE_ALLOTMENT})")


def check_arc_places(spec: dict, R: "Report") -> None:
    """Every arc sits on a place of the world tree, arcs nest as places nest, and
    a door beat sits on its door. (check_world_tree holds the door's parent to
    being charted first.)"""
    arcs = S.arcs_by_id(spec)
    at: dict = {}
    for _c, a in S.iter_arcs(spec):
        here = a.get("at")
        if not (S.is_place_path(here) and S.node_for_path(spec, here)):
            R.err(a["id"], f"arc {a['id']} sits at {here}, which is no authored place")
            continue
        at[a["id"]] = here
    for _c, a in S.iter_arcs(spec):
        for step in a["steps"]:
            for ch in step:
                child = ch.get("arc")
                if a["id"] in at and child in at and at[a["id"]] not in (at[child], at[child][:-1]):
                    R.err(child, f"arcs nest as places nest: {child} at {at[child]} "
                                 f"is under {a['id']} at {at[a['id']]}")
    doors = S.door_charts(spec)
    owner = S.beat_arc_index(spec)
    for bid, name in doors.items():
        row = next(r for r in S.tree_rows(spec) if r["name"] == name)
        arc_id = owner.get(bid, {}).get("arc")
        if arc_id not in arcs:
            R.err(bid, f"a door beat sits in no arc; it opens {name}")
        elif arc_id in at and at[arc_id] != list(row["path"]):
            R.err(bid, f"door beat of {name} sits at {at[arc_id]}, not on its door")


def check_hats(spec: dict, R: "Report") -> None:
    """Every beat and lesson names the hat that moves it on."""
    _start, gate_hat, predicate_hat = hat_gates(spec)
    ids = S.frame_ids()
    rows = [(b["id"], b.get("hat"), b.get("objective", []) + b.get("trigger", []))
            for _c, _a, _ch, b in S.iter_beats(spec)]
    rows += [(str(st.get("tutorial_teaches", "lesson")), st.get("hat"), st.get("state_predicates", []))
             for st in S.tutorial_steps(spec)]
    for where, hat, preds in rows:
        if hat not in ids:
            R.err(where, f"{where} has no hat, or names one that is no frame id: {hat!r}")
            continue
        need: set = set()
        for p in preds:
            need |= hats_needed(p, gate_hat, predicate_hat)
        if need and hat not in need:
            R.err(where, f"{where} names hat {hat}; its objective is done by {', '.join(sorted(need))}")
        if hat == "demos" and need:
            R.err(where, f"{where} names The Demos, which carries no verb")


def check_hats_open(spec: dict, R: "Report") -> None:
    """A row names no hat the player cannot wear. The compiled unlock table the
    game reads is replayed: at a beat its ancestors and itself have fired; at a
    lesson, what the earlier lessons hand off (`unlock_flags`)."""
    table = build.compile_unlocks(spec)["hats"]
    index = S.beats_by_id(spec)

    def check(where, hat, fired):
        if hat in table and not fired & set(table[hat]):
            R.err(where, f"{where} names hat {hat}, which opens at {', '.join(table[hat])}: not by then")

    for bid, (_c, _a, _ch, b) in index.items():
        check(bid, b.get("hat"), set(S.ancestors(spec, bid, index)) | {bid})
    handed: set = set()
    for step in sorted(S.tutorial_steps(spec), key=lambda s: int(s.get("tutorial_step", 0))):
        check(str(step.get("tutorial_teaches", "lesson")), step.get("hat"), handed)
        for flag in step.get("unlock_flags", []):
            if flag in index:
                handed |= {flag} | set(S.ancestors(spec, flag, index))


def check_arc_paths(spec: dict, R: "Report") -> None:
    """A beat is asked only where the player can be: every place on its arc's path
    is charted at boot, or by a door beat that is the beat or comes before it."""
    index = S.beats_by_id(spec)
    for _c, a in S.iter_arcs(spec):
        here = a.get("at")
        if not (S.is_place_path(here) and S.node_for_path(spec, here)):
            continue   # check_arc_places' error
        rows = [S.node_for_path(spec, here[:k]) for k in range(1, len(here) + 1)]
        for step in a["steps"]:
            for ch in step:
                bid = ch.get("beat")
                if bid not in index:
                    continue
                by_then = set(S.ancestors(spec, bid, index)) | {bid}
                for row in rows:
                    if row and "boot" not in row["door"] and not by_then & set(row["door"]):
                        R.err(bid, f"arc {a['id']} asks {bid} on {row['name']}, which is not charted "
                                   f"by then (it opens at {', '.join(row['door'])})")


def check_lesson_order(spec: dict, R: "Report") -> None:
    """Lessons are taught one at a time, by `tutorial_step`: no two share one, and
    an arc holds its own in that order, one to an arc step."""
    number = {str(st.get("tutorial_teaches", "")): int(st.get("tutorial_step", 0))
              for st in S.tutorial_steps(spec)}
    for step in sorted(set(number.values())):
        sharing = [name for name, k in number.items() if k == step]
        if len(sharing) > 1:
            R.err(sharing[1], f"lessons {', '.join(sharing)} share tutorial_step {step}")
    for _c, a in S.iter_arcs(spec):
        last = None
        for k, step in enumerate(a.get("steps", [])):
            here = [ch["lesson"] for ch in step if ch.get("lesson") in number]
            if len(here) > 1:
                R.err(a["id"], f"step {k + 1} holds two lessons: {', '.join(here)}")
            for name in here:
                if last is not None and number[name] <= number[last]:
                    R.err(a["id"], f"lesson {name} comes after {last} but its tutorial_step is not higher")
                last = name


def open_points(spec: dict) -> list:
    """States of play worth checking, as (label, complete set): each depth of
    the requires DAG with everything shallower complete (the note's "widest
    set at one depth"). Milestones fire on their own, so they join the
    complete set once their requires hold."""
    index = S.beats_by_id(spec)
    req = {bid: list(v[3].get("requires", [])) for bid, v in index.items()}
    offered = {bid for bid, v in index.items() if v[3].get("offer") is not None}

    def settle(done: set) -> set:
        done = set(done)
        grew = True
        while grew:
            grew = False
            for bid in index:
                if bid not in offered and bid not in done and all(r in done for r in req[bid]):
                    done.add(bid)
                    grew = True
        return done

    depth: dict = {}

    def dep(bid):
        if bid not in depth:
            depth[bid] = 1 + max((dep(r) for r in req[bid]), default=-1)
        return depth[bid]
    for bid in index:
        dep(bid)
    points = []
    for d in range(max(depth.values(), default=-1) + 1):
        points.append((f"depth {d}", settle({b for b in index if depth[b] < d})))
    return points, req, offered


def open_sets(spec: dict) -> list:
    """(label, open offered beat ids) for each point, de-duplicated."""
    points, req, offered = open_points(spec)
    seen: dict = {}
    for label, done in points:
        opened = frozenset(b for b in offered if b not in done and all(r in done for r in req[b]))
        seen.setdefault(opened, label)
    return [(lab, sorted(s)) for s, lab in seen.items()]


def report_open_points(spec: dict, folded: dict, R: "Report") -> None:
    """Information: where more than the allotment of charges would be open at
    once, and where more than 3 innermost arcs are on offer."""
    sets = open_sets(folded)
    owner = {bid: v["arc"] for bid, v in S.beat_arc_index(spec).items()}
    over = sorted(((lab, s) for lab, s in sets if len(s) > S.CHARGE_ALLOTMENT),
                  key=lambda x: -len(x[1]))
    maximal = [(lab, s) for lab, s in over if not any(set(s) < set(o) for _l, o in over)]
    if maximal:
        R.note(f"{len(maximal)} points open more than {S.CHARGE_ALLOTMENT} charges at once "
               f"(widest {len(maximal[0][1])}):")
        for lab, s in maximal:
            R.note(f"  {len(s):>2} open at [{lab}]: {', '.join(s)}")
    kids: dict = {}
    for _c, _a, _ch, b in S.iter_beats(folded, resolved=False):
        if b.get("offer") is not None:
            for r in b.get("requires", []):
                kids.setdefault(r, []).append(b["id"])
    for r, ks in sorted(kids.items(), key=lambda x: -len(x[1])):
        if len(ks) > S.CHARGE_ALLOTMENT:
            R.note(f"{r} opens {len(ks)} offered beats at once: {', '.join(ks)}")
    wide = []
    for lab, s in sets:
        n_arcs = len({owner.get(b, b) for b in s})
        if n_arcs > S.ARCS_ON_OFFER_WARN:
            wide.append((n_arcs, lab))
    if wide:
        wide.sort(reverse=True)
        R.warn("arcs", f"{len(wide)} points have more than {S.ARCS_ON_OFFER_WARN} arcs on offer at once "
                       f"(most: {wide[0][0]} at [{wide[0][1]}])")


def main(argv):
    spec = S.load()
    R = validate(spec, "--report" in argv)
    for w in R.warnings:
        print("warn ", w)
    for e in R.errors:
        print("ERROR", e)
    for line in R.info:
        print("info ", line)
    print(f"{len(R.errors)} errors, {len(R.warnings)} warnings")
    return 1 if R.errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
