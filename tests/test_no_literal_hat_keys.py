"""Hat keys live in one table, ToolConfig.gd. Game text asks it for them, and
the drivers under the playzone press a hat by name (hat_keys.py)."""
import re

from conftest import ROOT, read_source

HAT = r"(Captain|Ace|Icon|Druid|Operator|Spark|Merchant)"
TYPED_IN_TEXT = re.compile(
    HAT + r"(?: hat)?\W{0,4}[\[\(`][0-9][\]\)`]" + HAT.join((r"|", r"(?: hat)?, ?[0-9]\b"))
    + r"|\[[0-9]\] ?" + HAT + r"|▸ \[[04-9]\]")
# The hat keys are 4-0; 1-3 pick a mode and stay legal to press.
HAT_DIGIT = r"""["'][04-9]["']"""
PRESSED = re.compile(
    # press("8"), press(client, "0"), wear(k="5"): the key first, or after the client
    r"""(?:\b(?:press\w*|key|wear|ensure_hat)\(\s*(?:[\w.]+\s*,\s*)?(?:k(?:ey)?=)?""" + HAT_DIGIT
    # key="8", key, shift = "8", False
    + r"""|\bkey(?:\s*,\s*\w+)*\s*=(?!=)\s*""" + HAT_DIGIT
    # (key, name) pairs walked by a loop
    + r"""|(?:^\s*|[\[(,]\s*)\(\s*""" + HAT_DIGIT + r"""\s*,\s*["']"""
    + r"""|\bkeys\([^\n]*\[\s*""" + HAT_DIGIT + r""")""")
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


def test_the_text_guard_sees_the_hat_key_spellings():
    for text in ("Captain [7]", "Icon hat (5)", "your own gates (Druid, 0).", "[4] Spark"):
        assert TYPED_IN_TEXT.search(text), text
    for text in ("your own gates (Druid).", "Spark hat (%s)", "Ace, Captain and The Demos"):
        assert not TYPED_IN_TEXT.search(text), text


def test_no_driver_presses_a_hat_key_by_digit():
    found = []
    for path in sorted((ROOT / "🍄" / "🧪").rglob("*.py")):
        for n, line in enumerate(read_source(path).splitlines(), 1):
            if PRESSED.search(line.split("#", 1)[0]):
                found.append(f"{path.relative_to(ROOT)}:{n}: {line.strip()}")
    assert not found, "press the hat by name (hat_keys.py):\n" + "\n".join(found)


def test_the_driver_guard_sees_every_way_a_driver_spells_a_press():
    for line in ('press("8")', 'press(c, "0", 3)', 'self.press(client, "9")', 'wear(k="5")',
                 't("press_key", key="7")', 'key, shift = "8", False', 'key = "4"',
                 'for key, name in [("5","03_icon"), ("7","04_captain")]:',
                 '    ("6", "druid"),'):
        assert PRESSED.search(line), line
    # menu keys, mode keys and env flags are not hat presses
    for line in ('return self._p("4", settle=settle)', 'press("1")', 'key == "4"',
                 'if x in ("0", "false"):', 'env.setdefault("RIG_UNLOCK_ALL", "0")'):
        assert not PRESSED.search(line), line
