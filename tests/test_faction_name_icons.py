"""A faction is named by one private icon pair (docs/GLYPH_LANGUAGE.md, the quoted faction name).

Core/Factions/data/factions.json gives every real faction one `name_icon`: an ordered
pair ({pole_0, pole_1}) taken from the faction's own icon list that no other real
faction lists. `orphaned_icons` is a catalogue entry, not a faction: it lists icons
nobody owns, is not counted as a lister, and has no name_icon.
"""
import json
import re
from collections import Counter

from conftest import ROOT

CATALOGUE = "orphaned_icons"


def _factions():
    data = json.loads((ROOT / "Core/Factions/data/factions.json").read_text(encoding="utf-8"))
    return [f for f in data if f["name"] != CATALOGUE], data


def _plain(text):
    """The canonical glyph (docs/GLYPH_LANGUAGE.md section 5), which is what is printed."""
    return re.sub("[\ufe0e\ufe0f\U0001F3FB-\U0001F3FF]", "", text)


def _pair(icon):
    """The pair as the player sees it: two stored pairs that differ only by a
    variation selector are one pair."""
    return (_plain(icon["pole_0"]), _plain(icon["pole_1"]))


def _stored(icon):
    return (icon["pole_0"], icon["pole_1"])


def test_every_real_faction_has_exactly_one_name_icon_from_its_own_icons():
    real, _ = _factions()
    assert len(real) > 0
    for f in real:
        ni = f.get("name_icon")
        assert isinstance(ni, dict) and set(ni) == {"pole_0", "pole_1"}, f["name"]
        assert all(isinstance(ni[k], str) and ni[k] for k in ni), f["name"]
        assert _stored(ni) in {_stored(i) for i in f["icons"]}, \
            f"{f['name']}: name_icon is not one of its own icons"


def test_no_two_factions_share_a_name_icon_and_no_other_faction_lists_it():
    real, _ = _factions()
    named = Counter(_pair(f["name_icon"]) for f in real)
    assert [p for p, n in named.items() if n > 1] == []
    listers = Counter()
    for f in real:
        for p in {_pair(i) for i in f["icons"]}:
            listers[p] += 1
    for f in real:
        assert listers[_pair(f["name_icon"])] == 1, f"{f['name']}: its name_icon is listed by another faction"


def test_the_name_icon_is_the_first_private_pair_in_the_icon_list():
    real, _ = _factions()
    listers = Counter()
    for f in real:
        for p in {_pair(i) for i in f["icons"]}:
            listers[p] += 1
    for f in real:
        first = next(_pair(i) for i in f["icons"] if listers[_pair(i)] == 1)
        assert _pair(f["name_icon"]) == first, f["name"]


def test_the_catalogue_entry_is_not_a_faction_and_has_no_name_icon():
    _, data = _factions()
    cat = [f for f in data if f["name"] == CATALOGUE]
    assert len(cat) == 1 and "name_icon" not in cat[0]


def test_a_faction_graph_in_the_tree_hangs_from_that_factions_name_icon():
    """A biome tagged `neighborhood` with one native faction is that faction's graph."""
    real, _ = _factions()
    by_name = {f["name"]: f for f in real}
    campaign = json.loads((ROOT / "Core/Campaign/campaign.json").read_text(encoding="utf-8"))
    biomes = json.loads((ROOT / "Core/Biomes/data/biomes.json").read_text(encoding="utf-8"))
    biomes = {b["name"]: b for b in biomes}
    checked = 0
    for row in campaign["world_tree"]["nodes"]:
        biome = biomes[row["name"]]
        natives = [n for n in biome.get("native_factions", []) if n != CATALOGUE]
        if "neighborhood" not in biome.get("tags", []) or len(natives) != 1:
            continue
        name_icon = "/".join(_pair(by_name[natives[0]]["name_icon"]))
        assert _plain(row["path"][-1]) == _plain(name_icon), row["name"]
        checked += 1
    assert checked >= 1
