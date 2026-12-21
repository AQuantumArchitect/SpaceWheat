"""Rig scripts must resolve hat bindings through hat_keys, even in local wrappers."""
import ast
from pathlib import Path


HAT_DIGITS = frozenset("0456789")
PLAYZONE = Path(__file__).resolve().parents[1] / "🍄"


def literal_digits(expr):
    if isinstance(expr, ast.Constant) and str(expr.value) in HAT_DIGITS:
        yield expr
    elif isinstance(expr, ast.Dict):
        for key, value in zip(expr.keys, expr.values):
            if isinstance(key, ast.Constant) and key.value == "key":
                yield from literal_digits(value)
    elif isinstance(expr, ast.IfExp):
        yield from literal_digits(expr.body)
        yield from literal_digits(expr.orelse)
    elif isinstance(expr, (ast.List, ast.Tuple)):
        for item in expr.elts:
            yield from literal_digits(item)


def offenders(source):
    for call in ast.walk(ast.parse(source)):
        if not isinstance(call, ast.Call):
            continue
        name = getattr(call.func, "attr", getattr(call.func, "id", None))
        if name in {"press", "press_key", "key", "ensure_hat", "keys"}:
            # turn_driver also supports press(client, seq, settle).
            args = call.args
            if name == "keys":
                args = args[2:]  # visual_playthrough.keys(client, label, seq)
            elif args and isinstance(args[0], ast.Name) and args[0].id in {"c", "client"}:
                args = args[1:]
            if args:
                yield from literal_digits(args[0])
        else:
            actions = [*call.args, *(kw.value for kw in call.keywords if kw.arg == "action")]
            if not any(isinstance(a, ast.Constant) and a.value == "press_key" for a in actions):
                continue
        for kw in call.keywords:
            if kw.arg in {"key", "k", "seq"}:
                yield from literal_digits(kw.value)


def test_guard_recognizes_rig_call_styles():
    source = """
press("4", 8)
press(c, "5", 4)
rig.press_key(key="6")
go("press_key", key="7")
rig.run_turn(8, "press_key", key="8")
press("9" if active else "0")
press("1", settle=5)
hats.select_mode("druid", "X")
"""
    assert sorted(node.value for node in offenders(source)) == sorted(HAT_DIGITS)


def test_no_probe_spells_a_hat_digit():
    hits = []
    for path in sorted(PLAYZONE.rglob("*.py")):
        if path == PLAYZONE / "🧪" / "hat_keys.py":
            continue
        for node in offenders(path.read_text(encoding="utf-8")):
            hits.append(f"{path.relative_to(PLAYZONE)}:{node.lineno}")
    assert not hits, "Use Hats or MenuKeys:\n" + "\n".join(hits)
