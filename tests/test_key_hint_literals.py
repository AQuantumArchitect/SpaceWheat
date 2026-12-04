"""Every bracketed shortcut in shipped copy must follow the live binding registry."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# Match quoted strings before interpreting any brackets. A # inside a string
# (e.g. a BBCode colour) is text, while a GDScript comment can contain quotes.
# The triple delimiter has to come first so a multiline literal is one token.
GD_TOKENS = re.compile(
    r"""\#[^\n]*|(?P<quote>'''|"{3}|'|")(?P<body>(?:\\.|(?!(?P=quote)).)*)(?P=quote)""",
    re.DOTALL,
)
SCENE_TOKENS = re.compile(r';[^\n]*|"(?P<body>(?:\\.|[^"\\])*)"', re.DOTALL)
JSON_TOKENS = re.compile(r'(?P<body>"(?:\\.|[^"\\])*")(?P<key>\s*:)?')

# Also cover chords, rows and ranges such as [Shift+R], [G H J K L ;]
# and [4–0]. Leave mathematical intervals [0,1] and BBCode tags alone.
KEY = (
    r"(?:[a-zA-Z0-9;',.=/+\[\]\\\x60\-−]|WASD|QERF|TYUIOP|GHJKL;|ZXCVBNM|"
    r"(?i:F(?:[1-9]|1[0-9]|2[0-4])|Esc(?:ape)?|Space(?:bar)?|Tab|Enter|Return|"
    r"Shift|Ctrl|Control|Alt|Meta|Cmd|Backspace|Delete|Insert|Home|End|"
    r"Page ?Up|Page ?Down|Up|Down|Left|Right))"
)
KEY_LITERAL = re.compile(rf"\[{KEY}(?:(?:\s*[-–+/]\s*|[ \t]+){KEY})*\]")

# Only exact strings in the named source are exempt. Each is data, never a hint.
NON_HINTS = {
    ("Core/GameMechanics/Grid/GridPlotManager.gd", "[M]"): "Planted cell in the verbose ASCII grid dump.",
    ("UI/Core/InputBindingRegistry.gd", r"\\{key:([a-z][a-z0-9_]*)\\}"): "Regex for binding identifiers.",
}


def copy_strings(path):
    source = path.read_text(encoding="utf-8")
    if path.suffix == ".md":
        yield 1, source
        return
    lexer = {".gd": GD_TOKENS, ".tscn": SCENE_TOKENS, ".json": JSON_TOKENS}[path.suffix]
    line, offset = 1, 0
    for match in lexer.finditer(source):
        line += source.count("\n", offset, match.start())
        offset = match.start()
        if match["body"] is None:
            continue
        if path.suffix == ".json":
            if match["key"] is None:
                yield line, json.loads(match["body"])
        else:
            yield line, match["body"]


def copy_paths():
    for base in ("Core", "UI", "scenes", "Assets"):
        for path in (ROOT / base).rglob("*"):
            if path.suffix in {".gd", ".tscn", ".json"}:
                yield path
    # GlossaryRegistry loads each term's Markdown into the Guide, except INDEX.
    for path in (ROOT / "Core/Documentation/glossary").glob("*.md"):
        if path.name.lower() != "index.md":
            yield path


def literal_shortcuts(value):
    for match in KEY_LITERAL.finditer(value):
        token = match.group()
        # Lowercase BBCode formatting such as [b]F[/b] has a matching end tag.
        if token in {"[b]", "[i]", "[s]", "[u]"} and "[/" + token[1:] in value[match.end():]:
            continue
        yield match


def test_no_literal_shortcuts_in_player_copy():
    violations = []
    for path in sorted(copy_paths()):
        rel = path.relative_to(ROOT).as_posix()
        for line, value in copy_strings(path):
            if (rel, value) in NON_HINTS:
                continue
            for match in literal_shortcuts(value):
                location = line + value.count("\n", 0, match.start())
                violations.append(f"{rel}:{location}  {match.group()}")
    assert not violations, "Use a live {key:...} reference for each shortcut:\n" + "\n".join(violations)


def test_shortcut_lint_distinguishes_keys_from_source_syntax(tmp_path):
    path = tmp_path / "sample.gd"
    path.write_text(
        '# "hint [X]"\n'
        'var x = data[0] # [G]\n'
        'var coloured = "[color=#fff]tap [Shift+R][/color]"\n'
        "var text = '''pick [G H J K L ;]\nthen [Esc]'''\n"
        'var mark = "[b]p ∈ [0,1][/b] [{key:board}]"\n',
        encoding="utf-8",
    )
    hits = [m.group() for _, value in copy_strings(path) for m in literal_shortcuts(value)]
    assert hits == ["[Shift+R]", "[G H J K L ;]", "[Esc]"]

    path = tmp_path / "sample.json"
    path.write_text(r'{"[A]": "tap \u005bF11\u005d or [b]"}', encoding="utf-8")
    assert [m.group() for _, v in copy_strings(path) for m in literal_shortcuts(v)] == ["[F11]", "[b]"]

    path = tmp_path / "sample.tscn"
    path.write_text('; "[A]" is a comment\ntext = "use [WASD]"', encoding="utf-8")
    assert [m.group() for _, v in copy_strings(path) for m in literal_shortcuts(v)] == ["[WASD]"]
