"""Campaign text never stores a hat key: it says {$hat.<id>} and the compiler
fills it from ToolConfig.gd. So the compiled text names the live keys, and the
validator refuses a key typed by hand."""
import json
import re
import sys

from conftest import ROOT

sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as S  # noqa: E402
import validate as V  # noqa: E402

COMPILED = [ROOT / "Core" / "Quests" / "data" / name
            for name in ("story_flags.json", "tutorial_arc.json", "campaign_runtime.json")]
HAT = r"(Captain|Ace|Icon|Druid|Operator|Spark|Merchant)"
NAME_THEN_KEY = re.compile(HAT + r"(?: hat)? ?[\[\(]([0-9`])[\]\)]")
KEY_THEN_NAME = re.compile(r"\[([0-9`])\] ?" + HAT)


def _strings(node):
    if isinstance(node, str):
        yield node
    elif isinstance(node, dict):
        for v in node.values():
            yield from _strings(v)
    elif isinstance(node, list):
        for v in node:
            yield from _strings(v)


def test_compiled_text_names_the_live_hat_keys():
    keys = S.hat_keys()
    pairs = []
    for path in COMPILED:
        for text in _strings(json.loads(path.read_text(encoding="utf-8"))):
            pairs += [(m.group(1), m.group(2), path.name) for m in NAME_THEN_KEY.finditer(text)]
            pairs += [(m.group(2), m.group(1), path.name) for m in KEY_THEN_NAME.finditer(text)]
    assert len(pairs) > 20, "the compiled campaign names no hat keys; the pattern is stale"
    wrong = [(hat, key, name) for hat, key, name in pairs if keys[hat.lower()] != key]
    assert not wrong


def _report(hint):
    spec = {"campaigns": [{"id": "c", "acts": [{"id": "a", "chapters": [
        {"id": "h", "beats": [{"id": "b", "offer": {"hint": hint}}]}]}]}]}
    report = V.Report()
    V.check_hat_keys(spec, report)
    return report.errors


def test_a_hat_key_typed_by_hand_is_refused():
    errors = _report("Captain [7] then [R] Chart")
    assert len(errors) == 1 and "{$hat.<id>}" in errors[0]


def test_a_hat_key_spelled_from_the_table_is_accepted():
    assert _report("Captain [{$hat.captain}] then [R] Chart") == []
