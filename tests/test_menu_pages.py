"""One menu: the page table, what each hat lists, and one route vocabulary.

A page id is "<overlay>/<frame>" (or "<overlay>" for a single-page overlay). The table and the
hats' lists live in UI/Core/MenuRegistry.gd; the lists as the game computes them are checked
in tests/menu_pages_smoke.gd."""
import re

from conftest import ROOT, read_source

REGISTRY = read_source("UI/Core/MenuRegistry.gd")
TOOLCONFIG = read_source("Core/GameState/ToolConfig.gd")

SURFACES = {
    "controls": "ControlsOverlay",
    "quests": "QuestBoard",
    "atlas": "QubitAtlasOverlay",
    "biome_detail": "BiomeInspectorOverlay",
    "inspector": "InspectorOverlay",
    "map_meta": "MapMetaOverlay",
}
SINGLE_PAGE = {"neighborhood_graph", "time"}


def _consts():
    return dict(re.findall(r'(?m)^const (\w+) := "([^"]*)"', REGISTRY))


def _block(name):
    return REGISTRY.split("const %s := {" % name, 1)[1].split("\n}", 1)[0]


def _pages():
    return re.findall(r'(?m)^\t"([a-z_/]+)": \{"label"', _block("PAGES"))


def _items(text):
    """The ids a GDScript array literal names, constants resolved."""
    consts = _consts()
    return [a or consts[b] for a, b in re.findall(r'"([^"]+)"|(PAGE_\w+)', text)]


def _shared():
    return _items(REGISTRY.split("const SHARED_PAGES := [", 1)[1].split("]", 1)[0])


def _hats():
    return {hat: _items(body) for hat, body in
            re.findall(r'(?m)^\t"(\w+)": \[([^\]]*)\]', _block("HAT_PAGES"))}


def test_every_page_is_on_some_hat():
    listed = set(_shared()).union(*_hats().values())
    assert sorted(set(_pages()) - listed) == []
    assert sorted(listed - set(_pages())) == []
    assert len(_pages()) == len(set(_pages()))


def test_every_hat_has_a_list_and_only_the_merchant_reorders_the_shared_pages():
    names = dict(re.findall(r'const (FRAME_\w+) := "(\w+)"', TOOLCONFIG))
    frames = re.findall(r"FRAME_\w+", TOOLCONFIG.split("const FRAME_IDS: Array = [")[1].split("]")[0])
    assert sorted(_hats()) == sorted(names[f] for f in frames)
    leading = {hat: [p for p in pages if p in _shared()] for hat, pages in _hats().items()}
    assert {hat: lead for hat, lead in leading.items() if lead} == {"merchant": ["quests/deals"]}


def test_pages_are_the_overlays_frames():
    mounted = set(SINGLE_PAGE)
    for menu, panel in SURFACES.items():
        src = read_source(f"UI/Overlays/{panel}.gd")
        frames = dict(re.findall(r'const (FRAME_\w+)\s*:=\s*"(\w+)"', src))
        listed = re.search(r"(?m)^\s*frame_ids = \[([^\]]+)\]", src).group(1)
        mounted.update(f"{menu}/{frames[key.strip()]}" for key in listed.split(","))
    assert set(_pages()) == mounted
    assert len(_pages()) == 27
    assert not any(page.startswith("escape_menu") for page in _pages())


def test_the_page_table_is_the_plan_table():
    assert _shared() == ["controls/arc", "quests/deals", "controls/guide"]
    assert _hats() == {
        "icon": ["controls/self", "atlas/lexicon", "atlas/affinity", "atlas/alignment",
                 "atlas/coverage", "atlas/hints"],
        "merchant": ["quests/deals"],
        "druid": ["biome_detail/supports", "atlas/subspace", "inspector/whole", "inspector/matrix"],
        "operator": ["quests/manifold", "inspector/bridges"],
        "spark": ["inspector/bridges"],
        "ace": ["time"],
        "captain": ["inspector/network", "inspector/map", "map_meta/atlas", "map_meta/graph",
                    "neighborhood_graph"],
        "demos": ["map_meta/vectors", "map_meta/eigen", "map_meta/drift", "map_meta/bits",
                  "controls/story", "inspector/live"],
    }


OLD_ROUTES = {"arc", "story", "self", "guide", "board", "X", "XY", "XT", "XO", "XI", "C", "V", "Q"}
DOORS = ("_push(", "open_event_home(", "is_event_home_open(", "flatten_toasts_for_home(")


def _calls(src, door):
    """The argument text of every call of `door`, parentheses balanced."""
    for match in re.finditer(r"(?<![\w])" + re.escape(door), src):
        depth, at = 1, match.end()
        while at < len(src) and depth:
            depth += {"(": 1, ")": -1}.get(src[at], 0)
            at += 1
        yield src[match.end():at - 1]


def _top_level(args):
    """The arguments of a call, split at its own commas."""
    out, depth, start = [], 0, 0
    for at, char in enumerate(args):
        depth += {"(": 1, "[": 1, ")": -1, "]": -1}.get(char, 0)
        if char == "," and depth == 0:
            out.append(args[start:at])
            start = at + 1
    return out + [args[start:]]


def _old(text):
    return sorted(OLD_ROUTES.intersection(re.findall(r'"([^"\\\n]*)"', text)))


def test_routes_are_page_ids():
    bad = []
    for path in [*ROOT.glob("Core/**/*.gd"), *ROOT.glob("UI/**/*.gd")]:
        src = path.read_text(encoding="utf-8")
        for door in DOORS:
            for args in _calls(src, door):
                # _push(message, importance, icon, category, path, route, detail): the
                # category "story" is not a route.
                if door == "_push(":
                    args = ",".join(_top_level(args)[4:6])
                if _old(args):
                    bad.append((path.name, door, args))
        bad += [(path.name, line) for line in
                re.findall(r'(?m)^.*(?:\broute\b|\bhome\b|_ROUTE\b)\s*(?::?=|==)\s*"[^"]*".*$', src)
                if _old(line)]
        if path.name == "IntroVoice.gd":
            bad += [(path.name, line) for line in re.findall(r'"(?:path|route)": [^\n]*', src)
                    if _old(line.split(":", 1)[1])]
    assert bad == []
    assert "_x_tab_for" not in read_source("UI/Managers/OverlayManager.gd")


def _gd(*roots):
    for root in roots:
        for path in ROOT.glob(root + "/**/*.gd"):
            yield path.name, path.read_text(encoding="utf-8")


def test_no_letter_opens_a_page():
    table = REGISTRY.split("const TOP_LEVEL_MENUS", 1)[1].split("\n]", 1)[0]
    keys = re.findall(r'"keycode": (-?\w+)', table)
    assert keys == ["-1", "KEY_Z"], "only the farm (no key) and the system menu: %s" % keys
    shell = read_source("UI/PlayerShell.gd")
    assert "_toggle_farm_overlay" not in shell and 'menu_group == "game"' not in shell
    for path in ROOT.glob("UI/Overlays/*.gd"):
        if path.name == "EscapeMenu.gd":
            continue  # the system menu is not a page; its own tabs stay
        src = path.read_text(encoding="utf-8")
        assert "TAB_BY_KEYCODE" not in src and "biome_index_for_keycode" not in src, path.name
        for row in re.findall(r"const TAB_ROW := \[(.*?)\n\]", src, re.S):
            assert '"key"' not in row, path.name
    assert "_on_unhandled_key" not in read_source("UI/Core/Surface.gd")
    assert "KEY_" not in read_source("UI/Core/SurfaceRooms.gd")


def test_one_door_per_page():
    pages = "|".join(SURFACES) + "|neighborhood_graph|time"
    door = re.compile(r'(?:open_overlay|toggle_overlay)\(\s*"(?:%s)"' % pages)
    bad = [name for name, src in _gd("UI", "Core") if name != "OverlayManager.gd" and door.search(src)]
    assert bad == []


def test_the_step_keys_are_claimed_once():
    bindings = read_source("UI/Core/InputBindingRegistry.gd")
    assert "SUBSPACE_" not in bindings and "OVERLAY_SHORTCUTS" not in bindings
    assert "_handle_subspace_row_input" not in read_source("UI/Core/QuantumInstrumentInput.gd")
    claims = sorted(name for name, src in _gd("UI", "Core") if re.search(r"\bKEY_(COMMA|PERIOD)\b", src))
    assert claims == ["InputBindingRegistry.gd"]
    assert re.findall(r'(?m)^const STEP_(?:NEXT|PREV)_KEY := "(.)"', REGISTRY) == [".", ","]


def test_guide_targets_are_on_every_hat():
    """A walk is a number of steps through the worn hat's list, so what the guide and the
    banner send the player to has to be on all of them."""
    shared = {name for name, value in _consts().items() if name.startswith("PAGE_") and value in _shared()}
    door = re.compile(r"\b(?:_go|page_walk|_way_to|_way_lead|_page_key)\(\s*MenuRegistry\.(PAGE_\w+)")
    asked = set()
    for path in ("Core/Campaign/Guide.gd", "UI/Core/UIProgression.gd"):
        src = read_source(path)
        asked.update(door.findall(src))
        assert set(re.findall(r'\b(?:_go|page_walk)\(\s*"([^"]*)"', src)) <= {"quests/"}, path
    assert {"PAGE_ARC", "PAGE_DEALS"} <= asked <= shared, asked
    surfaces = set(re.findall(r'\b_open_surface\("(\w+)"', read_source("Core/Campaign/Guide.gd")))
    assert surfaces == {"deals"}, "the one board walk built from a name"
