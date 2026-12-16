"""Keep gameplay Focus writes on QuantumInstrument's selection API."""

import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
INSTRUMENT = ROOT / "Core/Instrumentation/QuantumInstrument.gd"
SELECTION_WRITE = re.compile(
    r"\b_instrument\s*\.\s*"
    r"(?:current_plot_idx|last_plot_idx|current_biome|last_selected_position)"
    r"\s*(?:[+*/%&|^\-]?=)(?!=)"
)


def test_selection_writes_go_through_quantum_instrument():
    violations = []
    for directory in ("UI", "Core"):
        for path in sorted((ROOT / directory).rglob("*.gd")):
            if path == INSTRUMENT:
                continue
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if SELECTION_WRITE.search(line.split("#", 1)[0]):
                    violations.append(f"{path.relative_to(ROOT)}:{number}")

    assert not violations, "Use QuantumInstrument's selection API for Focus writes:\n" + "\n".join(violations)
