"""Campaign spec loader — shared by build.py, validate.py and the tests.

The spec (Core/Campaign/campaign.json) is the ONE authoring source for the
story. Model: Campaign > Act > Chapter > Beat.

  * A beat OPENS when every beat in `requires` is complete (and its optional
    `trigger` predicates hold — used only for player choices such as which
    village path to take).
  * An offered beat (`offer`) is taken as it is offered and completes by itself
    when its `objective` holds. A beat with a `branch_group` waits on the Arc
    for Accept first.
  * A beat with no `offer` completes the moment it opens and its objective
    holds (milestones such as First Harvest).
  * `on_open` effects (standing grants, unlocks, world changes) apply when the
    beat opens.

Runtime mapping (build.py): each beat compiles to one story flag. The flag
fires when the beat opens; its arc quest is the offer, scored on the
objective; QuestManager's door rule (a child waits until the parent's arc
quest is claimed or dismissed) is exactly "requires = complete".
"""
from __future__ import annotations

import copy
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC_PATH = ROOT / "Core" / "Campaign" / "campaign.json"
TOOLCONFIG_PATH = ROOT / "Core" / "GameState" / "ToolConfig.gd"

# Post-game campaigns share global act numbers starting here (act = 7 + campaign_act - 1).
POSTGAME_ACT_BASE = 7


class SpecError(ValueError):
    pass


def block(src: str, const_name: str) -> str:
    """The `{...}` literal of GDScript const `const_name` in `src` ("" if absent)."""
    m = re.search(r"const %s\s*(?::\s*\w+\s*)?:?=\s*\{" % const_name, src)
    if not m:
        return ""
    i = m.end() - 1
    depth = 0
    for j, ch in enumerate(src[i:], i):
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return src[i : j + 1]
    return ""


def hat_keys() -> dict:
    """frame id -> hat key, read from ToolConfig.gd (the one table)."""
    src = TOOLCONFIG_PATH.read_text(encoding="utf-8")
    names = dict(re.findall(r'const (FRAME_[A-Z]+)\s*:=\s*"([a-z]+)"', src))
    body = block(src, "HAT_KEY_TO_FRAME")
    return {names[f]: k for k, f in re.findall(r'"([0-9\x60])"\s*:\s*(FRAME_[A-Z]+)', body)}


def frame_ids() -> set:
    """The frame ids a beat or lesson may name as its `hat`."""
    return set(hat_keys())


def load(path: Path | None = None) -> dict:
    """The spec, with `params.hat` filled from ToolConfig.gd so text can say
    {$hat.<id>}. campaign.json never stores a hat key."""
    spec = json.loads((path or SPEC_PATH).read_text(encoding="utf-8"))
    params = spec.setdefault("params", {})
    if "hat" in params:
        raise SpecError("hat keys come from ToolConfig.gd")
    params["hat"] = hat_keys()
    return spec


def _lookup(params: dict, ref: str):
    node = params
    for part in ref[1:].split("."):
        if not isinstance(node, dict) or part not in node:
            raise SpecError(f"unknown param {ref!r}")
        node = node[part]
    if isinstance(node, dict):
        raise SpecError(f"param {ref!r} names a group, not a value")
    return node


_INTERP = re.compile(r"\{(\$[A-Za-z_][\w]*\.[\w.]+)\}")


def _fmt(v) -> str:
    if isinstance(v, float) and v.is_integer():
        return str(int(v))
    return str(v)


def resolve(obj, params: dict):
    """Deep-copy obj with every "$group.name" string replaced by its param value,
    and every "{$group.name}" inside longer text (hints, beat prose) replaced by
    the value's text — so a hint can never quote a stale threshold."""
    if isinstance(obj, dict):
        return {k: resolve(v, params) for k, v in obj.items()}
    if isinstance(obj, list):
        return [resolve(v, params) for v in obj]
    if isinstance(obj, str):
        if obj.startswith("$") and len(obj) > 1 and "." in obj and " " not in obj:
            return _lookup(params, obj)
        if "{$" in obj:
            return _INTERP.sub(lambda m: _fmt(_lookup(params, m.group(1))), obj)
    return obj


def global_act(campaign: dict, act: dict) -> int:
    if campaign.get("kind") == "postgame":
        return POSTGAME_ACT_BASE + int(act["act"]) - 1
    return int(act["act"])


def iter_beats(spec: dict, resolved: bool = True):
    """Yield (campaign, act, chapter, beat) in reading order. Beats are resolved
    (params substituted) copies when resolved=True."""
    params = spec.get("params", {})
    for camp in spec["campaigns"]:
        for act in camp["acts"]:
            for ch in act["chapters"]:
                for b in ch.get("beats", []):
                    yield camp, act, ch, (resolve(b, params) if resolved else b)


def tutorial_steps(spec: dict) -> list:
    for camp in spec["campaigns"]:
        for act in camp["acts"]:
            for ch in act["chapters"]:
                if ch.get("kind") == "tutorial":
                    return copy.deepcopy(ch["steps"])
    return []


def tutorial_chapter(spec: dict) -> dict:
    for camp in spec["campaigns"]:
        for act in camp["acts"]:
            for ch in act["chapters"]:
                if ch.get("kind") == "tutorial":
                    return ch
    return {}


def beats_by_id(spec: dict) -> dict:
    return {b["id"]: (c, a, ch, b) for c, a, ch, b in iter_beats(spec)}


def ancestors(spec: dict, beat_id: str, index: dict | None = None) -> list:
    """All beats that must be complete before beat_id opens, in a stable
    topological order (parents before children)."""
    index = index or beats_by_id(spec)
    order: list = []
    seen: set = set()

    def visit(bid: str):
        if bid in seen:
            return
        seen.add(bid)
        for r in index[bid][3].get("requires", []):
            visit(r)
        order.append(bid)

    for r in index[beat_id][3].get("requires", []):
        visit(r)
    return order


# --------------------------------------------------------------- world tree
#
# `world_tree` in the spec: the one place a node's parent, hanging icon, seat,
# door and price are written. Build, validate and fixture_order read rows
# through these functions and nothing else.

def tree_rows(spec: dict) -> list:
    """The rows of the world tree, in authored order (the first is the root)."""
    return list(spec.get("world_tree", {}).get("nodes", []))


def node_for_path(spec: dict, pairs: list) -> dict | None:
    """The row whose path is `pairs` (icon pairs from the root), or None."""
    return next((r for r in tree_rows(spec) if list(r["path"]) == list(pairs)), None)


def place_name(spec: dict, pairs: list) -> str:
    """The name of the place at that path, "" when no row sits there."""
    row = node_for_path(spec, pairs)
    return row["name"] if row else ""


def parent_row(spec: dict, row: dict):
    """The row this row hangs from (its path minus the last pair), or None for the root."""
    path = list(row["path"])[:-1]
    if not path:
        return None
    return next((r for r in tree_rows(spec) if list(r["path"]) == path), None)


def door_charts(spec: dict) -> dict:
    """{door beat id: node name} for every door beat that is not "boot", in the
    reading order of the beats (the order the compiled `charts` table keeps)."""
    by_beat = {}
    for row in tree_rows(spec):
        for beat_id in row["door"]:
            if beat_id != "boot":
                by_beat[beat_id] = row["name"]
    return {b["id"]: by_beat[b["id"]]
            for _c, _a, _ch, b in iter_beats(spec, resolved=False) if b["id"] in by_beat}


def start_biomes(spec: dict) -> list:
    """The free opening, as the validator models it: every row whose door is
    "boot" and whose price is free. A fresh boot charts only the root; the player
    charts the others for nothing, so the replay treats them as open from the start."""
    return [r["name"] for r in tree_rows(spec) if r["door"] == ["boot"] and not r["price"]]


# --------------------------------------------------------------------- arcs
#
# The arcs layer (docs/design/ARC_CHARGE_STRUCTURE.md). Per campaign, next to
# `acts`: an `arcs` list. An arc is an ordered list of STEPS; a step is a list
# of 1 to 6 CHARGES open together; a charge is {"beat": id}, {"arc": id},
# {"lesson": id} or {"branch": group}. An offered beat takes one Charge slot, a
# milestone (a beat with no `offer`) takes none, and neither does a nested arc:
# arcs nest as places nest, so its charges are counted on its own place. An arc's
# peak is its own widest step.

CHARGE_ALLOTMENT = 6
STEP_WIDTH_MAX = 6
ARC_DEPTH_MAX = 3
ARCS_ON_OFFER_WARN = 3
CHARGE_KINDS = ("beat", "arc", "lesson", "branch")


def charge_kind(charge: dict) -> str:
    kinds = [k for k in CHARGE_KINDS if k in charge]
    if len(kinds) != 1 or len(charge) != 1:
        raise SpecError(f"a charge names exactly one of {CHARGE_KINDS}: {charge!r}")
    return kinds[0]


def iter_arcs(spec: dict):
    """Yield (campaign, arc) in authored order."""
    for camp in spec["campaigns"]:
        for arc in camp.get("arcs", []):
            yield camp, arc


def arcs_by_id(spec: dict) -> dict:
    return {a["id"]: (c, a) for c, a in iter_arcs(spec)}


def _is_offered(beat: dict) -> bool:
    return beat.get("offer") is not None


def charge_slots(spec: dict, charge: dict, _beats=None) -> int:
    """Charge slots the charge takes in its own arc's step (a nested arc: none)."""
    beats = _beats if _beats is not None else beats_by_id(spec)
    kind = charge_kind(charge)
    if kind == "beat":
        entry = beats.get(charge["beat"])
        return 1 if entry and _is_offered(entry[3]) else 0
    if kind in ("lesson", "branch"):
        return 1
    return 0


def step_slots(spec: dict, step: list, _beats=None) -> int:
    return sum(charge_slots(spec, c, _beats) for c in step)


def arc_peak(spec: dict, arc: dict, _beats=None) -> int:
    """The widest of the arc's own steps, in slots."""
    beats = _beats if _beats is not None else beats_by_id(spec)
    return max((step_slots(spec, s, beats) for s in arc["steps"]), default=0)


def arc_depth(spec: dict, arc: dict, _arcs=None, _stack=()) -> int:
    """1 for an arc with no nested arc; a cycle counts as the limit, so the
    validator reports it once instead of recursing."""
    arcs = _arcs if _arcs is not None else arcs_by_id(spec)
    if arc["id"] in _stack:
        return ARC_DEPTH_MAX + 1
    best = 0
    for step in arc["steps"]:
        for ch in step:
            if "arc" in ch and ch["arc"] in arcs:
                best = max(best, arc_depth(spec, arcs[ch["arc"]][1], arcs, _stack + (arc["id"],)))
    return 1 + best


def charge_beats(spec: dict, charge: dict, _arcs=None, _stack=()) -> list:
    """Every beat id the charge stands for, nested arcs flattened, in order."""
    arcs = _arcs if _arcs is not None else arcs_by_id(spec)
    kind = charge_kind(charge)
    if kind == "beat":
        return [charge["beat"]]
    if kind == "branch":
        return [b["id"] for _c, _a, _ch, b in iter_beats(spec, resolved=False)
                if b.get("branch_group") == charge["branch"]]
    if kind == "arc":
        aid = charge["arc"]
        if aid in arcs and aid not in _stack:
            return arc_beats(spec, arcs[aid][1], arcs, _stack + (aid,))
    return []


def arc_beats(spec: dict, arc: dict, _arcs=None, _stack=()) -> list:
    arcs = _arcs if _arcs is not None else arcs_by_id(spec)
    out: list = []
    for step in arc["steps"]:
        for ch in step:
            out += charge_beats(spec, ch, arcs, _stack + (arc["id"],))
    return out


def nested_arc_ids(spec: dict) -> set:
    return {ch["arc"] for _c, a in iter_arcs(spec) for st in a["steps"] for ch in st if "arc" in ch}


def arc_act(spec: dict, arc: dict) -> int:
    """The arc's act, derived: the least campaign-local act of the beats it
    holds (nested arcs included); a lesson counts as act 0."""
    act_of = {b["id"]: int(a["act"]) for _c, a, _ch, b in iter_beats(spec, resolved=False)}
    arcs = arcs_by_id(spec)
    acts: list = []

    def walk(a: dict, stack: tuple):
        for step in a["steps"]:
            for ch in step:
                kind = charge_kind(ch)
                if kind == "lesson":
                    acts.append(0)
                elif kind == "arc":
                    nid = ch["arc"]
                    if nid in arcs and nid not in stack:
                        walk(arcs[nid][1], stack + (nid,))
                else:
                    acts.extend(act_of[b] for b in charge_beats(spec, ch, arcs) if b in act_of)

    walk(arc, (arc["id"],))
    return min(acts, default=0)


def beat_arc_index(spec: dict) -> dict:
    """beat id -> {"arc": innermost arc id, "step": step index in that arc}."""
    out: dict = {}
    for _c, a in iter_arcs(spec):
        for k, step in enumerate(a["steps"]):
            for ch in step:
                if "arc" in ch:
                    continue
                for bid in charge_beats(spec, ch):
                    out.setdefault(bid, {"arc": a["id"], "step": k})
    return out


def arc_of(spec: dict, beat_id: str):
    return beat_arc_index(spec).get(beat_id)


def lesson_arc_index(spec: dict) -> dict:
    """lesson (tutorial_teaches) -> {"arc": id, "step": index}: beat_arc_index's twin."""
    out: dict = {}
    for _c, a in iter_arcs(spec):
        for k, step in enumerate(a["steps"]):
            for ch in step:
                if "lesson" in ch:
                    out.setdefault(ch["lesson"], {"arc": a["id"], "step": k})
    return out


def is_place_path(at) -> bool:
    """True when `at` is written as a place: a non-empty list of "N/S" strings."""
    return isinstance(at, list) and bool(at) and all(isinstance(p, str) and "/" in p for p in at)


def place_of_beats(spec: dict) -> dict:
    """beat id -> the `at` of its innermost arc. An arc whose `at` is missing or
    not written as a place gives none (the validator reports the arc)."""
    arcs = arcs_by_id(spec)
    out = {}
    for bid, v in beat_arc_index(spec).items():
        at = arcs[v["arc"]][1].get("at")
        if is_place_path(at):
            out[bid] = at
    return out


def _first_offered(spec: dict, charge: dict, arcs: dict, beats: dict, _stack=()) -> list:
    """The offered beats a charge opens with: a beat itself, or a nested arc's
    first step, recursively."""
    if "arc" in charge:
        aid = charge["arc"]
        if aid not in arcs or aid in _stack or not arcs[aid][1]["steps"]:
            return []
        out: list = []
        for ch in arcs[aid][1]["steps"][0]:
            out += _first_offered(spec, ch, arcs, beats, _stack + (aid,))
        return out
    return [b for b in charge_beats(spec, charge, arcs) if b in beats and _is_offered(beats[b][3])]


def step_open_waits(spec: dict) -> list:
    """Where charges of one step open at different times.

    A step opens when every charge in it has its outside `requires` (design
    section 2), so a charge whose own `requires` hold early would still wait
    for its step-mates'. `fold_arc_order` does not model that wait (the game
    today opens each beat on its own requires), so it is stricter than
    `requires` only once Accept takes a whole arc. Returns (arc id, step index,
    beat, sorted beats it would wait for), over the folded spec."""
    folded = fold_arc_order(spec)
    beats = beats_by_id(folded)
    arcs = arcs_by_id(folded)
    out = []
    for _c, a in iter_arcs(folded):
        inside = set(arc_beats(folded, a, arcs))
        for k, step in enumerate(a["steps"]):
            if len(step) < 2:
                continue
            anc = {}
            for ch in step:
                for b in _first_offered(folded, ch, arcs, beats):
                    anc[b] = set(ancestors(folded, b, beats))
            union = set().union(*anc.values()) if anc else set()
            for b, own in anc.items():
                extra = union - own - inside
                if extra:
                    out.append((a["id"], k, b, sorted(extra)))
    return out


def fold_arc_order(spec: dict) -> dict:
    """Deep copy of the spec whose `requires` also carry the step order: every
    offered beat of step k+1 gains every beat of step k (nested arcs flattened,
    and a nested arc's beats inherit the wait of the charge that holds them).
    Milestones never wait for a step. It adds only waits not already implied by
    `requires`, so an arc order the graph already holds moves nothing."""
    out = copy.deepcopy(spec)
    arcs = arcs_by_id(out)
    index = {b["id"]: b for _c, _a, _ch, b in iter_beats(out, resolved=False)}
    original = beats_by_id(spec)
    extra: dict = {}

    def walk(arc: dict, inherited: list, stack: tuple):
        prev: list = []
        for step in arc["steps"]:
            own = list(dict.fromkeys(inherited + prev))
            for ch in step:
                if "arc" in ch:
                    if ch["arc"] in arcs and ch["arc"] not in stack:
                        walk(arcs[ch["arc"]][1], own, stack + (ch["arc"],))
                    continue
                for bid in charge_beats(out, ch, arcs):
                    if bid in index and _is_offered(index[bid]):
                        extra.setdefault(bid, [])
                        extra[bid] += [x for x in own if x not in extra[bid]]
            prev = [b for ch in step for b in charge_beats(out, ch, arcs)]

    top = nested_arc_ids(out)
    for _c, a in iter_arcs(out):
        if a["id"] not in top:
            walk(a, [], (a["id"],))
    for bid, add in extra.items():
        implied = set(ancestors(spec, bid, original))
        add = [x for x in add if x not in implied]
        if not add:
            continue
        req = index[bid].setdefault("requires", [])
        for x in add:
            if x != bid and x not in req:
                req.append(x)
    return out
