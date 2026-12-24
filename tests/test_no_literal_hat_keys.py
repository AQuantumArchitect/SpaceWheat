"""Hat keys live in one table, ToolConfig.gd. Game text asks it for them, and
the drivers under the playzone press a hat by name (hat_keys.py)."""
import re

from conftest import ROOT, read_source

HAT = r"(Captain|Ace|Icon|Druid|Operator|Spark|Merchant)"
TYPED_IN_TEXT = re.compile(
    HAT + r"(?: hat)?\W{0,4}[\[\(`][0-9][\]\)`]" + r"|\[[0-9]\] ?" + HAT + r"|▸ \[[04-9]\]")
# The hat keys are 4-0; 1-3 pick a mode and stay legal to press.
HAT_DIGIT = r"""["'][04-9]["']"""
PRESSED = re.compile(
    r"""(?:\b(?:press\w*|key|wear|ensure_hat)\(\s*(?:k=)?|\bkey=)""" + HAT_DIGIT
    + r"""|\bkeys\([^\n]*\[\s*""" + HAT_DIGIT)
LITERAL = re.compile(r'"(?:[^"\\\n]|\\.)*"')


def test_no_hat_key_is_typed_into_game_text():
    found = []
    for folder in ("Core", "UI"):
        for path in sorted((ROOT / folder).rglob("*.gd")):
            for n, line in enumerate(read_source(path).splitlines(), 1):
                if line.lstrip().startswith("#"):
                    continue
                for literal in LITERAL.findall(line):
                    if TYPED_IN_TEXT.search(literal):
                        found.append(f"{path.relative_to(ROOT)}:{n}: {literal}")
    assert not found, "\n".join(found)


def test_no_driver_presses_a_hat_key_by_digit():
    found = []
    for path in sorted((ROOT / "🍄" / "🧪").rglob("*.py")):
        for n, line in enumerate(read_source(path).splitlines(), 1):
            if PRESSED.search(line.split("#", 1)[0]):
                found.append(f"{path.relative_to(ROOT)}:{n}: {line.strip()}")
    assert not found, "press the hat by name (hat_keys.py):\n" + "\n".join(found)
