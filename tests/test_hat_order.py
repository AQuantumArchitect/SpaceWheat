"""The number row runs from the personal to the abstract: 4 Icon, 5 Merchant,
6 Druid, 7 Operator, 8 Spark, 9 Ace, 0 Captain, then backquote for The Demos,
the hat with no verbs that reads the world."""
import re

from conftest import ROOT, read_source

TOOLCONFIG = ROOT / "Core" / "GameState" / "ToolConfig.gd"

ORDER = [("icon", "4"), ("merchant", "5"), ("druid", "6"), ("operator", "7"),
         ("spark", "8"), ("ace", "9"), ("captain", "0"), ("demos", "`")]


def _source():
    return read_source(TOOLCONFIG)


def _names():
    return dict(re.findall(r'const (FRAME_[A-Z]+) := "([a-z]+)"', _source()))


def test_hats_are_listed_in_order():
    listed = re.findall(r"FRAME_[A-Z]+", _source().split("const FRAME_IDS: Array = [")[1].split("]")[0])
    assert [_names()[f] for f in listed] == [hat for hat, _ in ORDER]


def test_hat_keys_run_along_the_row():
    block = _source().split("const HAT_KEY_TO_FRAME: Dictionary = {")[1].split("}")[0]
    bound = [(_names()[f], k) for k, f in re.findall(r'"([0-9`])": (FRAME_[A-Z]+)', block)]
    assert bound == ORDER


def test_the_demos_has_no_verb():
    """Every one of its modes has an empty action table: no key, on any chord."""
    block = _source().split("\tFRAME_DEMOS: {", 1)[1].split("\n\t},", 1)[0]
    modes = re.findall(r'"([a-z_]+)"', block.split('"modes":', 1)[1].split("]", 1)[0])
    assert modes, "The Demos has no mode at all"
    actions = block.split('"actions":', 1)[1]
    assert re.sub(r"\s", "", actions).rstrip(",") == "{%s}" % ",".join('"%s":{}' % m for m in modes)


def test_every_frame_has_a_reading():
    """What the bottom strip says for a hat is data on the hat."""
    for name, hat in _names().items():
        block = _source().split("\t%s: {" % name, 1)[1].split("\n\t},", 1)[0]
        assert re.search(r'"reading": "[a-z]+"', block), hat
