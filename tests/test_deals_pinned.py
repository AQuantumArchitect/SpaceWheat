"""What a player pays and receives for today's single market contract and today's
supply trade, pinned to the numbers main produced BEFORE the deals refactor (PR "Deals:
one operator shape"). The refactor changes the shape of a deal, never a price, a cost,
a yield, a quote formula, a standing delta or a predicate.

tests/deals_pinned_probe.gd drives the real QuestPipeline / MarketContract /
QuestManager against a fake lattice, economy and farm, and prints one `DEAL_PIN {json}`
line per case. EXPECTED below is that trace as main printed it. The two deliberate
differences (a multi-give trade now settles in pieces, so it takes one R per ask emoji
and `presses` is 2 rather than 1) are asserted separately, not folded into EXPECTED.

The quote itself is pinned by source: the functions that price a contract must be
byte-identical to main's (their hashes are recorded here).
"""
import hashlib
import json
import os
import re
import shutil
import subprocess

import pytest

from conftest import ROOT

PROBE = "tests/deals_pinned_probe.gd"

EXPECTED = json.loads(r"""{
 "market_abandon": {
  "case": "market_abandon",
  "failed_n": 1,
  "ops": [],
  "standing": [
   [
    "Hearth Keepers",
    {
     "attention": 0.03,
     "debt": 0.06,
     "trust": -0.02
    }
   ]
  ]
 },
 "market_deliver": {
  "accepted": true,
  "active": false,
  "case": "market_deliver",
  "completed": true,
  "completed_n": 1,
  "error": "",
  "lattice_calls": [
   [
    "🌾",
    "Hearth Keepers",
    "Village"
   ]
  ],
  "offer": {
   "biome": "Village",
   "faction": "Hearth Keepers",
   "quantity": 3,
   "resource": "🌾",
   "reward_resources": {
    "🍞": 4
   }
  },
  "ops": [
   [
    "add",
    "🍞",
    2,
    "contract_exercise"
   ],
   [
    "remove",
    "🌾",
    3,
    "quest_completion"
   ],
   [
    "add",
    "🍞",
    4,
    "quest_reward:hearth_keepers"
   ]
  ],
  "standing": [
   [
    "Hearth Keepers",
    {
     "access": 0.02,
     "attention": 0.01,
     "trust": 0.05
    }
   ]
  ],
  "wallet": {
   "🌾": 2,
   "🍞": 6
  }
 },
 "market_short": {
  "accepted": true,
  "active": true,
  "case": "market_short",
  "completed": false,
  "completed_n": 0,
  "error": "deliver needs 🌾×3 — you hold 1",
  "lattice_calls": [],
  "offer": {
   "biome": "Village",
   "faction": "Hearth Keepers",
   "quantity": 3,
   "resource": "🌾",
   "reward_resources": {
    "🍞": 4
   }
  },
  "ops": [],
  "standing": [],
  "wallet": {
   "🌾": 1
  }
 },
 "supply_abandon": {
  "case": "supply_abandon",
  "failed_n": 1,
  "ops": [],
  "standing": [
   [
    "Hearth Keepers",
    {
     "attention": 0.03,
     "debt": 0.06,
     "trust": -0.02
    }
   ]
  ]
 },
 "supply_multi": {
  "accepted": true,
  "active": false,
  "case": "supply_multi",
  "completed": true,
  "completed_n": 1,
  "error": "",
  "lattice_calls": [],
  "offer": {
   "faction": "Hearth Keepers",
   "quantity": 3,
   "resource": "🌾",
   "reward_resources": {
    "🍞": 4
   }
  },
  "ops": [
   [
    "remove",
    "🌾",
    3,
    "supply_trade"
   ],
   [
    "remove",
    "🧺",
    1,
    "supply_trade"
   ],
   [
    "add",
    "🍞",
    4,
    "supply_trade:hearth_keepers"
   ]
  ],
  "presses": 1,
  "standing": [
   [
    "Hearth Keepers",
    {
     "access": 0.02,
     "attention": 0.01,
     "trust": 0.05
    }
   ]
  ],
  "wallet": {
   "🌾": 0,
   "🍞": 4,
   "🧺": 0
  }
 },
 "supply_short": {
  "accepted": true,
  "active": true,
  "case": "supply_short",
  "completed": false,
  "completed_n": 0,
  "error": "deliver needs 🌾×3 — you hold 1",
  "lattice_calls": [],
  "offer": {
   "faction": "Hearth Keepers",
   "quantity": 3,
   "resource": "🌾",
   "reward_resources": {
    "🍞": 4
   }
  },
  "ops": [],
  "presses": 0,
  "standing": [],
  "wallet": {
   "🌾": 1
  }
 },
 "supply_single": {
  "accepted": true,
  "active": false,
  "case": "supply_single",
  "completed": true,
  "completed_n": 1,
  "error": "",
  "lattice_calls": [],
  "offer": {
   "faction": "Hearth Keepers",
   "quantity": 3,
   "resource": "🌾",
   "reward_resources": {
    "🍞": 4
   }
  },
  "ops": [
   [
    "remove",
    "🌾",
    3,
    "supply_trade"
   ],
   [
    "add",
    "🍞",
    4,
    "supply_trade:hearth_keepers"
   ]
  ],
  "presses": 1,
  "standing": [
   [
    "Hearth Keepers",
    {
     "access": 0.02,
     "attention": 0.01,
     "trust": 0.05
    }
   ]
  ],
  "wallet": {
   "🌾": 0,
   "🍞": 4
  }
 }
}
""")

# sha256[:16] of each function's text on main (the quote formula, the requote step, the
# arbitrage term, the prior, and the failure/success standing deltas).
PRICE_FUNCTIONS = {
    ("Core/Markets/MarketLattice.gd", "quote"): "1427fdaab931f225",
    ("Core/Markets/MarketLattice.gd", "requote"): "75b4895158ba3183",
    ("Core/Markets/MarketLattice.gd", "_arbitrage_energy"): "35ecfa8d6b42fa1f",
    ("Core/Markets/MarketLattice.gd", "_prior_marginal"): "e9ca58a5263a1dc3",
    ("Core/Quests/QuestRewards.gd", "_standing_deltas_for_quest"): "e026d9d0d8940d85",
}


def _fn_text(path: str, name: str) -> str:
    text = (ROOT / path).read_text(encoding="utf-8")
    m = re.search(r"^(static )?func %s\(.*?(?=^\S)" % re.escape(name), text, re.M | re.S)
    assert m, f"{path}: func {name} not found"
    return m.group(0)


@pytest.fixture(scope="module")
def pins(tmp_path_factory):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    tmp = tmp_path_factory.mktemp("deals_pin")
    env = dict(os.environ)
    env["APPDATA"] = str(tmp)
    env["XDG_DATA_HOME"] = str(tmp)
    env["SW_PROBE_USER_DIR_PREFIX"] = str(tmp)
    r = subprocess.run(["godot", "--headless", "--script", PROBE], cwd=ROOT, capture_output=True,
                       text=True, encoding="utf-8", timeout=300, env=env)
    out = {}
    for line in r.stdout.splitlines():
        if line.startswith("DEAL_PIN "):
            d = json.loads(line[len("DEAL_PIN "):])
            out[d["case"]] = d
    assert r.returncode == 0, (r.stdout + r.stderr)[-3000:]
    assert set(out) == set(EXPECTED), sorted(out)
    return out


@pytest.mark.parametrize("case", sorted(EXPECTED))
def test_a_case_pays_and_receives_what_main_did(pins, case):
    got = dict(pins[case])
    want = dict(EXPECTED[case])
    if case == "supply_multi":
        # Pieces: one R per ask emoji. Totals, order of removals, the grant and the
        # standing delta are unchanged; only the number of presses moved (1 -> 2).
        assert got.pop("presses") == 2
        want.pop("presses")
    assert got == want


def test_the_functions_that_price_a_deal_are_main_s():
    for (path, name), digest in PRICE_FUNCTIONS.items():
        got = hashlib.sha256(_fn_text(path, name).encode()).hexdigest()[:16]
        assert got == digest, f"{path}::{name} changed: a deal's price must not move in this PR"


def test_lock_constants_are_main_s():
    text = (ROOT / "Core/Markets/MarketLattice.gd").read_text(encoding="utf-8")
    assert re.search(r"^const LOCK_SECONDS: float = 60\.0$", text, re.M)
    assert re.search(r"^const LOCK_SLOTS: int = 3$", text, re.M)
