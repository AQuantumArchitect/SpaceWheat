# The world tree — icon to world (the fractal atlas, now saved)

## Runtime

| File | Role |
|------|------|
| Core/Instrumentation/WorldTree.gd | The one tree: authored rows from the campaign plus the generated insides; where you stand; saved whole (`world_tree/v1`, save version 12) |
| Core/Instrumentation/FractalWorldService.gd | enter / ascend / inject hook, walking `farm.world_tree`; `Farm.build_inside` builds and registers the world |
| Core/Environment/ProceduralIconBiome.gd | Closed DynamicBiome materialize from icon seed |
| Core/Visualization/QuantumField3D.gd | Render + input: an indigo descend satellite per register, a cyan ascend portal when the active biome is a fractal child — the real depth mechanic, distinct from the flat sibling-biome portal rail |

## Physics of an inner world

An inner world is closed and pure: no Lindblad terms, ρ starts at the H ground
state with the dawn kick, and it evolves unitarily in `BiomeEvolutionBatcher`
like any other biome (same activity gate, same evolution count the music reads).
Its H comes from the Icon library, the same builder an outer biome uses
(`BiomeBuilder.build_biome_quantum_system` → `HamiltonianBuilder.build_from_icons`):

- the opening pair plus up to five library icons that share a pole with it;
  a neighbour whose record has no physics is skipped (it would be a frozen qubit);
- a pair whose own record has no physics is assembled from its two atoms
  (`ProceduralIconBiome.pair_physics`: per-pole self-energy plus the atoms'
  Hamiltonian couplings, no invented rabi term);
- the viz cache is seeded with those icons' couplings, so the field draws H.

Save/load: the tree is saved whole in `GameState.world_tree`: every generated
node with its seed, which are charted, and where you stand. A version 12 load
rebuilds each charted generated node with `Farm.build_inside` (same seed, same
H, checked by `physics_signature`) before the grid refresh, then restores the
saved ρ onto it; ascend from a loaded inside works, because the tree knows its
parent. A version 11 load has no tree: the authored places come from the
campaign and the generated insides are recovered from the saved biome states by
matching the hash of their parent, register and poles; one no parent
reproduces is not built, its state is dropped and the load says so.
Plots restore onto the row their biome has now, not the row they had when saved.

Coverage: `tests/test_inner_world_hamiltonian.py` (real game boot, 🦅/🐇).

## Rig actions

```json
{"action":"inject_icon","biome":"StarterForest","north":"☀","south":"⚡"}
{"action":"enter_icon","biome":"StarterForest","register_id":0}
{"action":"fractal_atlas"}
{"action":"ascend_fractal"}
```

Drive script: `python3 🍄/🧪/fractal_drive.py`

Automated regression coverage: `tests/test_world_tree.py` (runs `tests/world_tree_probe.gd`: boots the
game, exercises the inject → incorporate → enter → ascend chain, force-fails an injection to prove a
failed inject mints no node, saves and loads a tree with two generated insides, and loads a version 11 save).

## The snapshot

The rig verb `fractal_atlas` returns the tree (`world_tree/v1`). Nothing is written to
`user://` or `BUTLER_VITALS` any more: the export files `fractal_atlas.json` are retired; the tree is
in the save.

The real visual home for this system is the shipped 3D renderer: `QuantumField3D.gd` now
draws descend/ascend portals directly (P2 of `refactored-juggling-acorn.md`, 2026-08-02) —
depth-cap enforcement stays server-side in `FractalWorldService`, the renderer just no-ops a
click past the cap for now (a friendlier dead-end message is P4/playable-first-arc scope).
