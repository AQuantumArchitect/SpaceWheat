#!/usr/bin/env python3
"""Compile Core/Campaign/campaign.json into the runtime data files.

    python3 tools/campaign/build.py          # write the generated files
    python3 tools/campaign/build.py --check  # exit 1 if they are stale

Generated (do not hand-edit — tests/test_campaign_spec.py fails if they drift):
  Core/Quests/data/story_flags.json     one story flag per beat
  Core/Quests/data/tutorial_arc.json    the Act-0 lesson chain
  Core/Quests/data/campaign_runtime.json  campaign/act/chapter titles, UI unlock
                                         tables, chartable story biomes, resources,
                                         the arcs layer (`arcs`, `beat_arcs`,
                                         `lesson_arcs`)
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import spec as S  # noqa: E402

DATA = S.ROOT / "Core" / "Quests" / "data"
OUT_FLAGS = DATA / "story_flags.json"
OUT_TUTORIAL = DATA / "tutorial_arc.json"
OUT_RUNTIME = DATA / "campaign_runtime.json"

OFFER_KEYS = ("body", "hint", "faction", "type", "category", "math_note")


def compile_flag(camp: dict, act: dict, ch: dict, b: dict) -> dict:
    preds = [{"type": "story_flag_set", "id": r} for r in b.get("requires", [])]
    preds += b.get("trigger", [])
    offer = b.get("offer")
    if offer is None:
        preds += b.get("objective", [])
    flag = {
        "id": b["id"],
        "display_name": b["display_name"],
        "act": S.global_act(camp, act),
        "campaign": camp["id"],
        "campaign_act": int(act["act"]),
        "act_title": act["title"],
        "chapter": ch["id"],
        "chapter_title": ch.get("title", ch["id"]),
        "arc_beat": b.get("beat", ""),
    }
    if "conditional_beat" in b:
        flag["conditional_beat"] = b["conditional_beat"]
    flag["predicates"] = preds
    on_open = b.get("on_open", {})
    flag["standing_grants"] = on_open.get("standing", {})
    if offer is not None:
        aq = {k: offer[k] for k in OFFER_KEYS if k in offer}
        aq["state_predicates"] = b.get("objective", [])
        # `done` is the payoff prose, read when the quest is claimed. `beat`
        # is read when the door opens, so it must not describe the deed as done.
        if str(b.get("done", "")).strip():
            aq["done_beat"] = b["done"]
        teaches = offer.get("teaches")
        if teaches:
            n, s = teaches
            aq.update({"reward_north": n, "reward_south": s,
                       "reward_icon_north": n, "reward_icon_south": s})
        aq["hat"] = b["hat"]
        flag["arc_quest"] = aq
    else:
        flag["arc_quest"] = None
    for k in ("regime_changes", "physics_changes"):
        if k in on_open:
            flag[k] = on_open[k]
    for k in ("hat", "branch_group", "ending", "win"):
        if k in b:
            flag[k] = b[k]
    if "fired_by" in b:
        flag["fired_by"] = b["fired_by"]
    return flag


def compile_world_tree(spec: dict) -> dict:
    """The tree for the runtime file: rows verbatim, plus `depth` (0 for every
    authored row: depth counts from the nearest authored graph) and `parent`
    (the parent row's name, "" for the root)."""
    nodes = []
    for row in S.tree_rows(spec):
        parent = S.parent_row(spec, row)
        nodes.append({**row, "depth": 0, "parent": parent["name"] if parent else ""})
    block = spec.get("world_tree", {})
    return {"generated": block.get("generated", {}), "nodes": nodes}


def compile_arcs(spec: dict) -> dict:
    """The arcs layer for the runtime file: per arc its steps, peak width, depth
    and member beats (nested arcs flattened); per beat its arc and step."""
    arcs_idx = S.arcs_by_id(spec)
    beats = S.beats_by_id(spec)
    parent = {}
    for _c, a in S.iter_arcs(spec):
        for st in a["steps"]:
            for ch in st:
                if "arc" in ch:
                    parent[ch["arc"]] = a["id"]
    arcs = []
    for camp, a in S.iter_arcs(spec):
        arcs.append({
            "id": a["id"],
            "title": a.get("title", a["id"]),
            "campaign": camp["id"],
            "at": a["at"],
            "act": S.arc_act(spec, a),
            "parent": parent.get(a["id"], ""),
            "steps": a["steps"],
            "peak": S.arc_peak(spec, a, beats),
            "depth": S.arc_depth(spec, a, arcs_idx),
            "beats": S.arc_beats(spec, a, arcs_idx),
        })
    return {"arcs": arcs, "beat_arcs": S.beat_arc_index(spec),
            "lesson_arcs": S.lesson_arc_index(spec)}


def compile_verb_unlocks(spec: dict) -> dict:
    """campaign.json `verb_unlocks` -> {action: {"step": int, "flags": [...]}}.
    "after_tutorial" compiles to the last tutorial step plus one: out of reach
    while any tutorial quest is live, behind the no-tutorial sentinel after."""
    steps = [int(s["tutorial_step"]) for s in S.tutorial_steps(spec)]
    after = (max(steps) + 1) if steps else 0
    out = {}
    for action, row in spec.get("verb_unlocks", {}).items():
        if action.startswith("_"):
            continue
        comp = {}
        if "step" in row:
            comp["step"] = after if row["step"] == "after_tutorial" else int(row["step"])
        if "flags" in row:
            comp["flags"] = list(row["flags"])
        out[action] = comp
    return out


def compile_unlocks(spec: dict) -> dict:
    """{kind: {name: [beat ids]}}: the unlock tables the game reads. A name is
    open once any of its beats has fired; a name with no row is always open."""
    unlocks = {"hats": {}, "menus": {}, "viz": {}}
    for _c, _a, _ch, b in S.iter_beats(spec):
        unlock = b.get("on_open", {}).get("unlock", {})
        for kind in ("hats", "menus", "viz"):
            for name in unlock.get(kind, []):
                unlocks[kind].setdefault(name, []).append(b["id"])
    for kind, table in spec.get("legacy_unlocks", {}).items():
        if kind.startswith("_"):
            continue
        for name, ids in table.items():
            unlocks[kind].setdefault(name, []).extend(i for i in ids if i not in unlocks[kind].get(name, []))
    return unlocks


def compile_runtime(spec: dict) -> dict:
    campaigns = []
    for camp in spec["campaigns"]:
        acts = []
        for act in camp["acts"]:
            acts.append({
                "act": int(act["act"]),
                "global_act": S.global_act(camp, act),
                "title": act["title"],
                "chapters": [{"id": ch["id"], "title": ch.get("title", ch["id"])}
                             for ch in act["chapters"]],
            })
        campaigns.append({"id": camp["id"], "title": camp["title"], "kind": camp.get("kind", "main"),
                          "status": camp.get("status", "complete"),
                          "ending": camp.get("ending", ""), "acts": acts,
                          "opens_after": camp.get("opens_after", "")})
    res = {k: v for k, v in spec.get("resources", {}).items() if not k.startswith("_")}
    return {
        "_generated": "from Core/Campaign/campaign.json by tools/campaign/build.py — do not edit",
        "campaigns": campaigns,
        "unlocks": compile_unlocks(spec),
        "menu_steps": spec.get("menu_steps", {}),
        "verb_unlocks": compile_verb_unlocks(spec),
        "world_tree": compile_world_tree(spec),
        "resources": res,
        "guide": {k: v for k, v in spec.get("guide", {}).items() if not k.startswith("_")},
        **compile_arcs(spec),
    }


def compile_lessons(spec: dict) -> list:
    """The tutorial steps, each with its `biome`: the place of the arc that holds
    the lesson (the arc's `at` is the one source)."""
    steps = S.resolve(S.tutorial_chapter(spec).get("steps", []), spec.get("params", {}))
    held = S.lesson_arc_index(spec)
    arcs = S.arcs_by_id(spec)
    for step in steps:
        teaches = step.get("tutorial_teaches")
        if teaches not in held:
            raise S.SpecError(f"lesson {teaches} sits in no arc; its place comes from its arc")
        step["biome"] = S.place_name(spec, arcs[held[teaches]["arc"]][1]["at"])
    return steps


def compile_all(spec: dict) -> dict:
    # Lessons and arcs both read an arc's place: name the arc that has none.
    for _c, a in S.iter_arcs(spec):
        if not S.is_place_path(a.get("at")):
            raise S.SpecError(f"arc {a['id']}: `at` is {a.get('at')!r}, not a list of \"N/S\" pairs")
    # Step order folds into `requires` (a no-op while every arc is one step).
    flags = [compile_flag(c, a, ch, b) for c, a, ch, b in S.iter_beats(S.fold_arc_order(spec))]
    # File order is the Arc tab's documented tiebreak: act order, stable.
    flags.sort(key=lambda f: f["act"])
    tch = S.tutorial_chapter(spec)
    tutorial = {"_generated": "from Core/Campaign/campaign.json by tools/campaign/build.py — do not edit",
                "_doc": tch.get("_doc", ""),
                "steps": compile_lessons(spec)}
    return {
        OUT_FLAGS: flags,
        OUT_TUTORIAL: tutorial,
        OUT_RUNTIME: compile_runtime(spec),
    }


def dump(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, indent=2) + "\n"


def main(argv: list[str]) -> int:
    spec = S.load()
    outputs = compile_all(spec)
    if "--check" in argv:
        stale = [p for p, obj in outputs.items()
                 if not p.exists() or p.read_text(encoding="utf-8") != dump(obj)]
        for p in stale:
            print(f"stale: {p.relative_to(S.ROOT)} — run python3 tools/campaign/build.py")
        return 1 if stale else 0
    for p, obj in outputs.items():
        p.write_text(dump(obj), encoding="utf-8")
        print(f"wrote {p.relative_to(S.ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
