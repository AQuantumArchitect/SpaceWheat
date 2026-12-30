"""What a Chart costs (stage 2b.1): the tree's price, row by row and by depth.

tests/chart_prices_probe.gd boots the real game (demos_normal) and reports tagged JSON lines:

- ROWS: every authored row of the world tree charges the campaign row's price (5📜 on every
  priced row, nothing on the free ones), read through WorldTree.price.
- DEPTH: generated insides under 🦅/🐇 (the Forest) at depth 1, 2 and 3, one under 💰/⚙ (the
  Village) and one under 👥/🍞 (the Woodlot, charted first) charge the entry formula at the depth
  counted from the nearest authored graph, so a generated inside under the Woodlot is depth 1.
- REFUSE: depth 4 refuses with the depth-cap message; an unincorporated pair refuses with the
  incorporate message; both again through Farm.can_chart; a priced Chart that cannot pay leaves
  the path, the grid and the wallet where they were.

A missing Godot is a failure here, not a skip.
"""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT

PROBE = "tests/chart_prices_probe.gd"
TAGS = ("ROWS", "DEPTH", "REFUSE")


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    assert shutil.which("godot") is not None, "godot is not on PATH: this test fails, it does not skip"
    tmp = tmp_path_factory.mktemp("chart_prices")
    env = dict(os.environ, APPDATA=str(tmp), XDG_DATA_HOME=str(tmp), SW_PROBE_USER_DIR_PREFIX=str(tmp))
    result = subprocess.run(["godot", "--headless", "--audio-driver", "Dummy", "--script", PROBE],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
                            timeout=600, env=env)
    out = result.stdout + result.stderr
    lines = {}
    for line in out.splitlines():
        tag, _, payload = line.partition(" ")
        if tag in TAGS:
            lines[tag] = json.loads(payload)
    assert "SCRIPT ERROR" not in out, out[-4000:]
    assert result.returncode == 0, out[-4000:]
    missing = [t for t in TAGS if t not in lines]
    assert not missing, (missing, out[-3000:])
    return lines


def test_every_authored_row_charges_its_campaign_price(probe):
    rows = probe["ROWS"]["rows"]
    assert len(rows) == 11, rows
    for r in rows:
        assert r["price"] == r["want"], r
    priced = [r for r in rows if r["want"]]
    assert len(priced) == 8 and all(r["price"] == {"\U0001f4dc": 5} for r in priced), priced
    assert {r["name"] for r in rows if not r["want"]} == {"TheDemos", "StarterForest", "Village"}, rows


def test_generated_insides_charge_the_entry_formula_at_their_depth(probe):
    d = probe["DEPTH"]
    assert d["woodlot_charted"], d
    for r in d["rows"]:
        assert r["price"] == r["want"] and r["price"], r
        # depth counts from the nearest authored graph
        assert r["depth"] == r["parent_depth"] + 1, r
    chain = [r for r in d["rows"] if r["label"] == "StarterForest/chain"]
    assert [r["depth"] for r in chain] == [2, 3, 4], chain
    for label in ("StarterForest", "Village", "Woodlot"):
        under = [r for r in d["rows"] if r["label"] == label]
        assert [r["depth"] for r in under] == [1], (label, under)
    # the formula itself: the icon injection cost scaled by (depth + 1), so each deeper
    # layer costs proportionally more
    for r in d["rows"]:
        assert r["price"] == {k: v * (r["depth"] + 1) for k, v in r["injection"].items()}, r


def test_depth_four_and_an_unincorporated_pair_refuse_with_their_messages(probe):
    r = probe["REFUSE"]
    assert r["unincorporated"] == "not_incorporated" and r["unincorporated_farm"] == "not_incorporated", r
    assert r["unincorporated_message"] == (
        "This world only opens to icons you've truly incorporated \u2014 track it (Icon-hat F), "
        "then incorporate it (R) once ripe."), r
    assert r["at_cap_ok"] is True and r["at_cap_depth"] == 3, r
    assert r["past_cap"] == "depth_cap" and r["past_cap_farm"] == "depth_cap", r
    assert r["past_cap_depth"] == 4 and r["past_cap_message"] == "Depth 4 exceeds depth_cap 3", r


def test_a_chart_that_cannot_pay_changes_nothing(probe):
    r = probe["REFUSE"]
    assert r["poor_success"] is False and r["poor_short"] is True, r
    assert r["poor_path_same"] and r["poor_still_uncharted"] and r["poor_wallet_same"], r
    assert not r["poor_grid_has_it"], r
