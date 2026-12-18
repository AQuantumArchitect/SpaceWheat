#!/usr/bin/env python3
"""Compile a spine walk from quest/flag fields.

Derive the walk from signed lessons, quest predicates, reward pairs,
and PredicateGloss TARGETS.

  from spine_recipe import compile_flag, live_recipe, gold_off_spine
"""
from __future__ import annotations

import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
FLAGS = ROOT / "Core" / "Quests" / "data" / "story_flags.json"
TUTORIAL = ROOT / "Core" / "Quests" / "data" / "tutorial_arc.json"
GLOSS = ROOT / "Core" / "Quests" / "PredicateGloss.gd"
TOOLCONFIG = ROOT / "Core" / "GameState" / "ToolConfig.gd"

# Mirror ChartRoutes.parent_of: home seats are bookmarks, deeper seats
# require selecting the parent's register and Charting, even on re-entry.
WEB = json.loads((ROOT / "Core/Biomes/data/chart_routes.json").read_text(encoding="utf-8"))
BOOT_BIOMES = tuple(row["target"] for row in WEB["home"])
BOOKMARKS = dict(zip(BOOT_BIOMES, "TYUIOP"))
PARENTS = {
    row["target"]: (parent, int(seat))
    for parent, seats in WEB["routes"].items()
    for seat, row in seats.items()
}
UNSIGNED_KEYS = ("X", "Y", "R", "G")
MARKET_KEYS = ("C", "Y", "U", "R", "G")
PLOT_KEYS = ("G", "H", "J", "K", "L", ";")
# Dump fails gold_off_spine only on this band until mill consumes the compiler.
STRICT_IDS = frozenset({
    "arc_handover", "village_stirs", "new_voices", "woodlot_door",
    "woodlot_wakes", "lumber_flows", "spring_door", "mill_wakes",
    "timber_rhythm",
})




def _load_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def load_flags() -> list[dict]:
    raw = _load_json(FLAGS)
    return raw if isinstance(raw, list) else []


def load_tutorial() -> list[dict]:
    raw = _load_json(TUTORIAL)
    return list(raw.get("steps") or [])


def _block(src: str, const_name: str) -> str:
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


def load_hat_keys() -> dict[str, str]:
    """frame id -> hat key, read from ToolConfig.gd (the one table)."""
    src = TOOLCONFIG.read_text(encoding="utf-8")
    names = dict(re.findall(r'const (FRAME_[A-Z]+)\s*:=\s*"([a-z]+)"', src))
    body = _block(src, "HAT_KEY_TO_FRAME")
    return {names[f]: k for k, f in re.findall(r'"([0-9`])"\s*:\s*(FRAME_[A-Z]+)', body)}


def load_verb_keys() -> dict[tuple[str, str, str], str]:
    """(frame id, verb id, chord) -> Q/E/R/F key, from ToolConfig.gd's
    ARCHETYPE_FRAMES: the first mode that offers the verb wins. chord is "",
    "shift" or "ctrl+shift"."""
    src = TOOLCONFIG.read_text(encoding="utf-8")
    names = dict(re.findall(r'const (FRAME_[A-Z]+)\s*:=\s*"([a-z]+)"', src))
    body = _block(src, "ARCHETYPE_FRAMES")
    out: dict[tuple[str, str, str], str] = {}
    frames = list(re.finditer(r'^\t(FRAME_[A-Z]+): \{', body, re.M))
    for i, fm in enumerate(frames):
        seg = body[fm.end(): frames[i + 1].start() if i + 1 < len(frames) else len(body)]
        keys = list(re.finditer(r'"([QERF])": \{', seg))
        for j, km in enumerate(keys):
            kseg = seg[km.end(): keys[j + 1].start() if j + 1 < len(keys) else len(seg)]
            for slot, chord in (("action", ""), ("shift_action", "shift"), ("ctrl_shift_action", "ctrl+shift")):
                am = re.search(r'"%s":\s*"([a-z_]+)"' % slot, kseg)
                if am:
                    out.setdefault((names[fm.group(1)], am.group(1), chord), km.group(1))
    return out


HAT_FRAME_TO_KEY = load_hat_keys()
VERB_KEYS = load_verb_keys()


def verb_key(frame: str, verb: str, chord: str = "") -> str:
    """The Q/E/R/F key that presses `verb` on `frame` (ToolConfig.verb_key)."""
    return VERB_KEYS.get((frame, verb, chord), "")


def hat_key(frame: str) -> str:
    return HAT_FRAME_TO_KEY.get(frame, "")


def hat_for_verb(verb: str) -> str:
    """The hat that carries `verb` (ToolConfig.hat_for_action): plain slots first,
    then Shift, then Ctrl+Shift, in the table's hat order."""
    for chord in ("", "shift", "ctrl+shift"):
        for (frame, v, c) in VERB_KEYS:
            if v == verb and c == chord:
                return frame
    return ""


def key_of(verb: str) -> str:
    """The Q/E/R/F key `verb` sits on (ToolConfig.verb_slot), whatever its chord."""
    frame = hat_for_verb(verb)
    for chord in ("", "shift", "ctrl+shift"):
        k = verb_key(frame, verb, chord)
        if k:
            return k
    return ""


# The farm loop: attend and gather on one hat, strike on another; both hat keys and the three verb keys.
FARM_KEYS = (hat_key(hat_for_verb("attend")), hat_key(hat_for_verb("measure")), hat_key(hat_for_verb("pop")),
             key_of("attend"), key_of("measure"), key_of("pop"))


def captain_mode_key(mode: str) -> str:
    frames = _block(TOOLCONFIG.read_text(encoding="utf-8"), "ARCHETYPE_FRAMES")
    captain = frames.split("FRAME_CAPTAIN: {", 1)[1]
    modes = json.loads(captain.split('"modes":', 1)[1].split("]", 1)[0] + "]")
    return str(modes.index(mode) + 1)


DISCOVER_KEYS = (hat_key("captain"), captain_mode_key("tending"), verb_key("captain", "discover_biome"))
GROW_KEYS = (hat_key("captain"), captain_mode_key("shaping"), verb_key("captain", "inject_icon"))
BERRY_KEYS = (hat_key("icon"), verb_key("icon", "toggle_berry_track"), verb_key("icon", "incorporate_icon"))


def route_keys(graph: str) -> list[str]:
    """Bookmark, then each seat and Chart in order. Only the allowlist deduplicates."""
    seats = []
    visited = set()
    while graph not in BOOKMARKS:
        if graph not in PARENTS or graph in visited:
            return []
        visited.add(graph)
        graph, seat = PARENTS[graph]
        seats.append(PLOT_KEYS[seat])
    keys = [BOOKMARKS[graph]]
    if seats:
        captain, tend, chart = DISCOVER_KEYS
        keys.extend((captain, tend))
        for key in reversed(seats):
            keys.extend((key, chart))
    return keys


def load_targets() -> dict[str, dict]:
    src = GLOSS.read_text(encoding="utf-8")
    body = _block(src, "TARGETS")
    out: dict[str, dict] = {}
    for m in re.finditer(
        r'"([a-z0-9_]+)"\s*:\s*\{([^}]*)\}',
        body,
    ):
        spec = {}
        for km in re.finditer(r'"(\w+)"\s*:\s*"([^"]*)"', m.group(2)):
            spec[km.group(1)] = km.group(2)
        out[m.group(1)] = spec
    return out


def load_gate_frames() -> dict[str, str]:
    src = GLOSS.read_text(encoding="utf-8")
    body = _block(src, "GATE_FRAMES")
    return dict(re.findall(r'"([a-z0-9_]+)"\s*:\s*"([a-z]+)"', body))


TARGETS = load_targets()
GATE_FRAMES = load_gate_frames()


def prereq_ids(flag: dict) -> list[str]:
    return [
        str(p.get("id", ""))
        for p in (flag.get("predicates") or [])
        if isinstance(p, dict) and p.get("type") == "story_flag_set" and p.get("id")
    ]


def taught_pair(quest: dict) -> tuple[str, ...]:
    seen: list[str] = []
    for k in ("reward_north", "reward_south", "reward_icon_north", "reward_icon_south"):
        g = str(quest.get(k) or "").strip()
        if g and g not in seen:
            seen.append(g)
    return tuple(seen)


def is_delivery(quest: dict) -> bool:
    if str(quest.get("resource") or "").strip() and int(quest.get("quantity") or 0) > 0:
        return True
    t = quest.get("type")
    if isinstance(t, str) and t.upper() in ("DELIVERY", "DELIVER"):
        return bool(str(quest.get("resource") or "").strip())
    return False


def auto_accept_of(quest: dict) -> bool:
    return quest.get("category") == "TUTORIAL" and not quest.get("signed", False)


def auto_claim_of(quest: dict) -> bool:
    preds = quest.get("state_predicates") or []
    if auto_accept_of(quest):
        return isinstance(preds, list) and bool(preds)
    return (
        (quest.get("source") == "story" or quest.get("category") == "ARC")
        and not str(quest.get("resource") or "").strip()
        and not taught_pair(quest)
        and not preds
    )


def _kind_for_pred(pred: dict) -> str:
    t = str(pred.get("type") or "")
    if t == "standing_gte":
        return "standing"
    if t in ("atom_in_biome", "atom_count_gte", "home_biome_has_emoji"):
        return "plant"
    if t == "biome_evolving":
        b = str(pred.get("biome") or "")
        return "discover" if b and b not in BOOT_BIOMES else "travel"
    if t == "active_biome_is":
        return "travel"
    if t in ("gate_sequence_contains", "gate_order", "lesson_receipt", "biome_explored"):
        return "gate"
    if t in ("berry_consumed_count_gte", "berry_total_phase_gte", "icon_incorporated"):
        return "berry"
    if t in ("biome_state_gte", "biome_attractor_emoji_gte", "coherence_at_least"):
        return "steer"
    if t in ("story_flag_set", "story_flag_any"):
        return "parent"
    return t or "unknown"


def kind(quest: dict) -> str:
    if is_delivery(quest):
        return "delivery"
    preds = [p for p in (quest.get("state_predicates") or []) if isinstance(p, dict)]
    if not preds:
        return "handshake"
    kinds = []
    for p in preds:
        k = _kind_for_pred(p)
        if k not in kinds:
            kinds.append(k)
    if len(kinds) == 1:
        return kinds[0]
    return "mixed"


def _hat_key(frame: str) -> str:
    return HAT_FRAME_TO_KEY.get(frame, "")


def pred_keys(pred: dict, unlocked: tuple[str, ...] = BOOT_BIOMES) -> list[str]:
    t = str(pred.get("type") or "")
    biome = str(pred.get("biome") or "")
    keys = route_keys(biome)
    if t == "biome_evolving" and biome and not keys and biome not in unlocked:
        keys.extend(DISCOVER_KEYS)
    # The event ledger still calls Grow inject_icon. Resolve it before
    # consulting older gloss entries that associate planting with Icon.
    gate = str(pred.get("gate") or "").lower()
    if t in ("atom_in_biome", "atom_count_gte", "home_biome_has_emoji") or gate in ("plant", "inject_icon"):
        return _uniq(keys + list(GROW_KEYS) + [verb_key("captain", "remove_icon")])
    if gate == "incorporate_icon":
        return _uniq(keys + list(BERRY_KEYS))
    spec = TARGETS.get(t) or {}
    knd = str(spec.get("kind") or "")
    if knd == "hat":
        hk = _hat_key(str(spec.get("frame") or ""))
        if hk:
            keys.append(hk)
    elif knd == "menu":
        mk = str(spec.get("key") or "")
        if mk:
            keys.append(mk.upper())
    elif knd == "gate":
        gname = str(pred.get("gate") or "").strip().lower()
        if not gname:
            gates = pred.get("gates") or []
            if gates:
                gname = str(gates[0]).strip().lower()
        frame = GATE_FRAMES.get(gname) or hat_for_verb(gname)
        hk = _hat_key(frame)
        if hk:
            keys.append(hk)
    if t in ("gate_sequence_contains", "lesson_receipt"):
        g = str(pred.get("gate") or "").lower()
        rec = str(pred.get("receipt") or "")
        if g in ("attend", "batch_attend"):
            keys.append(key_of("attend"))
        if g in ("measure", "bell_collapse") or rec == "superpose_warmth":
            keys.extend((key_of("measure"), key_of("pop")))
        if g == "pop":
            keys.append(key_of("pop"))
        if g == "hadamard":
            keys.append(key_of("hadamard"))
        if g in ("attend", "measure", "pop", "reap", "batch_attend", "bell_collapse"):
            keys.extend(FARM_KEYS)
    # UIProgression._is_board_ask routes gear objectives to Market.
    gear_market = (
        (t == "biome_attractor_emoji_gte" and pred.get("emoji") == "⚙")
        or (t == "biome_state_gte" and pred.get("atom") == "⚙")
    )
    if t in ("standing_gte", "contracts_kept_gte") or gear_market:
        keys.extend(MARKET_KEYS)
    if t in ("berry_consumed_count_gte", "berry_total_phase_gte", "icon_incorporated"):
        keys.extend(BERRY_KEYS)
    if t in ("active_biome_is", "biome_explored", "biome_state_gte", "biome_attractor_emoji_gte", "biome_evolving"):
        keys.extend(FARM_KEYS)
    return _uniq(keys)


def _uniq(keys: list[str]) -> list[str]:
    out: list[str] = []
    for k in keys:
        u = str(k).upper()
        if u and u not in out:
            out.append(u)
    return out


def allowed_keys(quest: dict, unlocked: tuple[str, ...] = BOOT_BIOMES) -> list[str]:
    scope = quest.get("scope") or {}
    graph = scope.get("graph") or quest.get("biome") or ""
    destination = scope.get("action_graph") or graph
    keys = route_keys(destination)
    if graph in PARENTS and PARENTS[graph][0] == destination:
        keys.extend((hat_key("captain"), verb_key("captain", "forecast_biome_discovery")))
    k = kind(quest)
    if is_delivery(quest) or k == "standing":
        keys.extend(MARKET_KEYS)
        keys.extend(FARM_KEYS)
        keys.extend(PLOT_KEYS)
    if not auto_accept_of(quest) and not is_delivery(quest):
        keys.extend(UNSIGNED_KEYS)
        if not auto_claim_of(quest):
            keys.append("U")
    for p in quest.get("state_predicates") or []:
        if isinstance(p, dict):
            keys.extend(pred_keys(p, unlocked))
            if p.get("type") == "biome_state_gte" and "captain" in scope.get("hats", []):
                # A missing word may have to be grown before steering its state.
                keys.extend(GROW_KEYS)
    return _uniq(keys)


def compile_quest(quest: dict, **ctx) -> dict:
    unlocked = tuple(ctx.get("unlocked_biomes") or BOOT_BIOMES)
    return {
        "kind": kind(quest),
        "auto_accept": auto_accept_of(quest),
        "auto_claim": auto_claim_of(quest),
        "pair": list(taught_pair(quest)),
        "keys": allowed_keys(quest, unlocked),
        "predicates": [
            str(p.get("type"))
            for p in (quest.get("state_predicates") or [])
            if isinstance(p, dict)
        ],
    }


def compile_flag(flag: dict, **ctx) -> dict:
    aq = flag.get("arc_quest") if isinstance(flag.get("arc_quest"), dict) else {}
    rec = compile_quest({**aq, "source": "story", "scope": flag.get("scope") or aq.get("scope")} if aq else {}, **ctx)
    rec["id"] = str(flag.get("id") or "")
    rec["display_name"] = str(flag.get("display_name") or rec["id"])
    rec["act"] = int(flag.get("act") or 0)
    rec["parents"] = prereq_ids(flag)
    rec["teaches"] = list(taught_pair(aq or {}))
    if not aq:
        rec["kind"] = "flag_only"
        rec["keys"] = []
        for p in flag.get("predicates") or []:
            if isinstance(p, dict) and p.get("type") != "story_flag_set":
                rec["keys"].extend(pred_keys(p, tuple(ctx.get("unlocked_biomes") or BOOT_BIOMES)))
        rec["keys"] = _uniq(rec["keys"])
    return rec


def poles_of(known) -> set[str]:
    poles: set[str] = set()
    for ic in known or []:
        if isinstance(ic, dict):
            for k in ("north", "south"):
                g = str(ic.get(k) or "").strip()
                if g:
                    poles.add(g)
        elif isinstance(ic, str) and ic.strip():
            poles.add(ic.strip())
    return poles


def _plant_target(flag: dict) -> tuple[str, str]:
    aq = flag.get("arc_quest") if isinstance(flag.get("arc_quest"), dict) else {}
    for p in (aq.get("state_predicates") or []):
        if isinstance(p, dict) and p.get("type") == "atom_in_biome":
            return str(p.get("atom") or ""), str(p.get("biome") or "")
    return "", ""


def _discover_biome(flag: dict) -> str:
    aq = flag.get("arc_quest") if isinstance(flag.get("arc_quest"), dict) else {}
    for p in (aq.get("state_predicates") or []):
        if isinstance(p, dict) and p.get("type") == "biome_evolving":
            b = str(p.get("biome") or "")
            if b and b not in BOOT_BIOMES:
                return b
    return ""


def _axes_in(biome: str, ctx: dict) -> list:
    per = ctx.get("biome_axes") or {}
    if biome in per:
        return list(per.get(biome) or [])
    if biome == "Village":
        return list(ctx.get("village_axes") or [])
    return []


def _tabs(ctx: dict) -> set[str]:
    names: set[str] = set()
    for t in ctx.get("biome_tabs") or []:
        if isinstance(t, dict):
            names.add(str(t.get("biome") or ""))
        elif t:
            names.add(str(t))
    return {n for n in names if n}


def quest_complete(rec: dict, flag: dict, fired: set[str], poles: set[str], ctx: dict) -> bool:
    """FLAG fire is not quest-complete. Teaching pair, planted atom, or
    discovered biome are the clocks the dump can see."""
    fid = rec.get("id") or ""
    pair = list(rec.get("teaches") or [])
    if pair and set(pair).issubset(poles):
        return True
    k = rec.get("kind")
    if k == "handshake" and fid in fired:
        return True
    if k == "plant":
        atom, biome = _plant_target(flag)
        if not atom:
            return False
        return any(atom in str(ax) for ax in _axes_in(biome, ctx))
    if k == "discover":
        biome = _discover_biome(flag)
        if not biome:
            return False
        return biome in _tabs(ctx)
    return False


def _frontier_rec(flag: dict, poles: set[str], ctx: dict) -> dict:
    rec = compile_flag(flag, **ctx)
    pair = taught_pair(flag.get("arc_quest") or {})
    rec["clock"] = (
        "unsigned_or_language" if pair and not set(pair).issubset(poles) else "work"
    )
    if rec["clock"] == "unsigned_or_language":
        rec["keys"] = _uniq(list(UNSIGNED_KEYS) + rec["keys"])
    return rec


def live_recipe(flags_fired, known_icons=None, **ctx) -> dict | None:
    """Choose an open quest, preferring a fired teaching with missing language.

    A fired child is evidence of a passed door on dumps without its claim
    record. Keep the existing teaching and field observations for old dumps.
    """
    fired = {str(x) for x in (flags_fired or [])}
    poles = poles_of(known_icons)
    flags = load_flags()
    claims = ctx.get("completed_flags")
    completed = set(claims or [])
    passed = {parent for flag in flags if flag["id"] in fired for parent in prereq_ids(flag)}
    resolved = completed | passed
    for flag in flags:
        if flag["id"] not in fired:
            continue
        rec = compile_flag(flag, **ctx)
        if rec["kind"] == "flag_only":
            resolved.add(flag["id"])
        elif claims is None and quest_complete(rec, flag, fired, poles, ctx):
            resolved.add(flag["id"])

    field: dict | None = None
    upcoming: dict | None = None
    for flag in flags:
        fid = flag["id"]
        if fid in completed or not flag.get("arc_quest"):
            continue
        if claims is not None and fid in passed:
            continue
        rec = _frontier_rec(flag, poles, ctx)
        if fid in fired and rec["clock"] == "unsigned_or_language":
            return rec
        if fid in resolved:
            continue
        if fid in fired:
            if field is None:
                field = rec
        elif upcoming is None and set(rec["parents"]).issubset(fired & resolved):
            upcoming = rec
    return field or upcoming


def gold_off_spine(recipe: dict | None, farm_keys: list[str]) -> bool:
    if not recipe or recipe.get("id") not in STRICT_IDS:
        return False
    allowed = {str(k).upper() for k in (recipe.get("keys") or [])}
    if not allowed or not farm_keys:
        return False
    gold = str(farm_keys[0]).upper()
    return gold not in allowed


def hint_keys(text: str) -> list[str]:
    return [m.upper() for m in re.findall(r"\[([A-Z0-9;,'\.\-]+)\]", str(text or "").upper())]


def hint_off_recipe(quest: dict, hint: str, **ctx) -> list[str]:
    allowed = set(allowed_keys(quest, tuple(ctx.get("unlocked_biomes") or BOOT_BIOMES)))
    # G is gold markup on Accept rows, not always a press.
    allowed.add("G")
    # SHIFT is a modifier, not a room key.
    stray = []
    for k in hint_keys(hint):
        if k in ("SHIFT", "ESC", "ESCAPE", "CTRL", "SPACE"):
            continue
        if k not in allowed:
            stray.append(k)
    return stray


def to_mermaid(limit: int | None = None) -> str:
    flags = load_flags()
    lines = ["flowchart TD"]
    previous = None
    for step in load_tutorial():
        node = "T%s" % step["tutorial_step"]
        lines.append("  %s[%s]" % (node, step["tutorial_teaches"]))
        if previous is not None:
            lines.append("  %s --> %s" % (previous, node))
        for flag_id in step.get("unlock_flags", []):
            lines.append("  %s --> %s" % (node, flag_id))
        previous = node
    n = 0
    for flag in flags:
        fid = str(flag.get("id") or "")
        if not fid:
            continue
        if limit is not None and n >= limit:
            break
        n += 1
        rec = compile_flag(flag)
        label = "%s %s" % (fid, rec["kind"])
        if rec["teaches"]:
            label += " " + "".join(rec["teaches"])
        safe = fid
        for p in rec["parents"]:
            lines.append("  %s --> %s" % (p, safe))
        if not rec["parents"]:
            lines.append("  %s[%s]" % (safe, label.replace('"', "'")))
    return "\n".join(lines) + "\n"


def compile_live_from_dump(dump: dict) -> dict | None:
    return live_recipe(
        dump.get("flags_fired") or [],
        dump.get("known_icons") or [],
        village_axes=dump.get("village_axes") or [],
        biome_tabs=dump.get("biome_tabs") or [],
        completed_flags=dump.get("completed_flags"),
    )


if __name__ == "__main__":
    import sys
    if len(sys.argv) > 1 and sys.argv[1] == "mermaid":
        print(to_mermaid())
        raise SystemExit(0)
    steps = load_tutorial()
    print("tutorial", [(s.get("tutorial_teaches"), compile_quest({**s, "category": "TUTORIAL"})) for s in steps])
    for fid in ("arc_handover", "village_stirs", "new_voices", "woodlot_door", "mill_wakes"):
        flag = next(f for f in load_flags() if f["id"] == fid)
        print(fid, compile_flag(flag))
