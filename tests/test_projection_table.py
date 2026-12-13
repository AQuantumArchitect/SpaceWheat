"""Pins Core/Story/ProjectionTable.gd: a mark on screen is one field of the GlyphReading
record, and each field has one mark per surface (the owner's "1 to 1").

The table describes the screen as the code draws it, so any breach of the rule that is left
is listed in it with `duplicate_of` and printed here as findings. The cage retired the
equator torus, the axis line, the phase light, the ripeness torus and the selection light:
r, theta, phi and ask now have one mark each on the 3D field. The test fails on a mark with no
name, a field that is not in the record, a field-less mark with no source, and any
duplicate the table has not marked (or marks wrongly).
"""
import json
import re

from conftest import read_source

TABLE = "Core/Story/ProjectionTable.gd"
READING = "Core/Story/GlyphReading.gd"


def _strip(src):
    out = []
    for line in src.splitlines():
        if line.lstrip().startswith("#"):
            continue
        out.append(line)
    return "\n".join(out)


def load_surfaces():
    """Read the const dict out of the .gd: it is written in the JSON subset on purpose."""
    src = _strip(read_source(TABLE))
    body = src.split("const SURFACES :=", 1)[1]
    body = re.sub(r",(\s*[}\]])", r"\1", body)
    return json.loads(body)


def record_fields():
    src = read_source(READING)
    m = re.search(r"const FIELDS := \[(.*?)\]", src, re.S)
    return set(re.findall(r'"([a-z_0-9]+)"', m.group(1)))


def reads(mark):
    return [mark["field"]] * bool(mark.get("field")) + list(mark.get("also", []))


def test_the_table_has_the_field3d_surface():
    surfaces = load_surfaces()
    assert "field3d" in surfaces
    assert surfaces["field3d"]["marks"]


def test_the_cage_replaced_the_marks_it_retired_and_left_no_duplicate_of_the_vector():
    marks = {m["name"]: m for m in load_surfaces()["field3d"]["marks"]}
    for gone in ("equator torus", "axis line", "ripeness torus", "phase light", "selection light"):
        assert gone not in marks, f"{gone} was retired by the cage"
    assert marks["cage rings"]["field"] == "ask", "ripeness is ask: the cage's brightness"
    assert {marks["cage bars"]["field"], *marks["cage bars"].get("also", [])} == {"theta", "phi"}
    for name in ("ball", "cage rings", "cage bars", "state dot", "focus dial", "checked dial"):
        assert "duplicate_of" not in marks[name], f"{name} must not duplicate another mark"
    for fld in ("r", "theta", "phi", "ask"):
        readers = [m["name"] for m in marks.values() if fld in reads(m)]
        assert len(readers) == 1, f"{fld} is read by {readers}"


def test_the_menus_surface_exists_and_is_checked(capsys):
    menus = load_surfaces()["menus"]
    assert menus["gate"] in record_fields()
    assert isinstance(menus["marks"], list)
    # The Arc page and the Self standings register their marks, and so does the Deals page.
    names = {m["name"] for m in menus["marks"]}
    assert {"arc scope", "step position", "charge light", "standing count", "dark reading"} <= names
    assert {"operator", "forecast tilde", "moved arrow", "owed counts", "wallet light"} <= names
    assert menus["file"] == "UI/Widgets/GlyphPage.gd"


def test_every_mark_is_named_and_reads_a_real_field_or_says_what_it_reads():
    fields = record_fields()
    assert {"lit", "pole", "p", "p0", "r", "theta", "phi", "ask", "news", "ties", "target",
            "kind", "text", "poles"} <= fields
    for surface, spec in load_surfaces().items():
        assert spec["gate"] in fields, surface
        names = [m.get("name", "") for m in spec["marks"]]
        assert all(names), f"{surface}: a mark has no name"
        assert len(set(names)) == len(names), f"{surface}: duplicate mark names"
        for m in spec["marks"]:
            where = f"{surface}/{m['name']}"
            assert "field" in m, where
            if m["field"] == "":
                assert m.get("source", "").strip(), f"{where}: reads outside the record, so it needs a source"
                assert not m.get("also"), where
            else:
                assert m["field"] in fields, f"{where}: {m['field']} is not a GlyphReading field"
            for extra in m.get("also", []):
                assert extra in fields, f"{where}: also {extra} is not a GlyphReading field"


def test_no_field_is_read_by_two_marks_unless_the_table_says_so(capsys):
    findings = []
    for surface, spec in load_surfaces().items():
        first_reader = {}
        for m in spec["marks"]:
            marked = m.get("duplicate_of", {})
            for f in reads(m):
                if f not in first_reader:
                    first_reader[f] = m["name"]
                    assert f not in marked, f"{surface}/{m['name']}: {f} marked duplicate but no earlier mark reads it"
                    continue
                where = f"{surface}/{m['name']}"
                assert f in marked, f"{where} also reads {f}, already read by {first_reader[f]}: mark it duplicate_of"
                assert marked[f] == first_reader[f], f"{where}: {f} is first read by {first_reader[f]}, not {marked[f]}"
                findings.append((surface, f, m["name"], first_reader[f]))
            for f in marked:
                assert f in reads(m), f"{surface}/{m['name']}: duplicate_of names {f} which the mark does not read"
    with capsys.disabled():
        print("\nKNOWN DUPLICATES (later work retires these):")
        for surface, f, mark, first in findings:
            print(f"  {surface}: {f} is read by '{mark}' and by '{first}'")
    assert findings, "the table is meant to record today's duplicates"
