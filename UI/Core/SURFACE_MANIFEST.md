# Surface Manifest

This is the current map of the surfaces and their pages. If this manifest
conflicts with newer runtime code, newer overlay comments, or fresher
timestamps, treat the newer code/comments as authoritative and update this
file on the next pass. Last reconciled against live overlay headers:
**2026-08-03** (Z/X assignments un-swapped; page lists replaced with
pointers to each overlay's own header, which is the authority — the
manifest's staleness came from duplicating them here).

One surface per player-facing overlay, one live instrument surface (farm).
Every entry below extends `UI/Core/Surface.gd` (or is Surface-shaped) and
emits the canonical snapshot `{surface_id, frame_id, context_id,
object_focus, visible_data, available_actions, transitions}`.

| id           | Overlay / Node                                 | Pages (MenuRegistry ids) |
|--------------|------------------------------------------------|-------|
| farm         | `UI/Core/FarmSurface.gd` (headless participant; same snapshot contract as UI surfaces) | derived from plane: `coherent` / `dissipative` / `probe` |
| system       | `UI/Overlays/EscapeMenu.gd` (Z, and ESC on the bare farm) | not a page; its own tabs — see its header |
| controls     | `UI/Overlays/ControlsOverlay.gd`               | arc / guide / self / story |
| quests       | `UI/Overlays/QuestBoard.gd`                    | deals / manifold |
| atlas        | `UI/Overlays/QubitAtlasOverlay.gd`             | lexicon / affinity / alignment / coverage / hints / subspace |
| biome_detail | `UI/Overlays/BiomeInspectorOverlay.gd`         | supports (transparent: field keys pass through) |
| inspector    | `UI/Overlays/InspectorOverlay.gd`              | network / bridges / map / live / whole / matrix |
| map_meta     | `UI/Overlays/MapMetaOverlay.gd`                | vectors / eigen / drift / bits / atlas / graph |
| neighborhood_graph, time | the neighborhood graph; the Ace's time page (see-through: the field shows behind it) | one page each |

## Page Notes

- The system menu is the surface around the player: run ("Now"), save/load,
  new game, the live Balance board and dev tools. It is not a page.
- The Arc page is the story spine: the offered and held teachings of the graph you stand in and the places under it, grouped by arc.
  Guide is how to play; Self is this playthrough's identity; Story is the
  world's chatter.
- Deals is the contract board. It consumes the Network page's handoff when present and
  falls back to current-biome scope when no handoff exists. Its visible
  snapshot surfaces `scope_mode`, `scope_source`, and `scope_counterparty`.
  Held deals are lit lines beside the offers; History is its sub-view (1/2).
- The atlas is the canonical knowledge surface for atoms, icons, signature, and
  affinity.
- The microscope is **a pure visual overlay**: single page, no QERF chips. It
  mirrors the live plot selection and renders a richer view.
- The Network page is the biome network / dissipation view. Its R opens Deals
  scoped to the selected edge, which it also exposes in visible_data. The
  Selector page is the charted places of the world tree, a read-only list.
- The map pages are the biome x faction affinity hypercube: pairwise
  relationships (Vectors), principal-axis ranking (Eigenstate), player
  trajectory (Drift), per-faction axis readout (Bits), the spatial cluster view
  (Map atlas, where Q / R zoom) and the federation graph.

## Explicit Page Model

- No page has a letter. `.` steps forward through the worn hat's pages and `,`
  steps back; the farm is one stop on that walk (`MenuRegistry.pages_for_hat`,
  `OverlayManager.step_page`). The menu row and each panel carry the same two
  arrows.
- Arc, Deals and Guide are on every hat (the Merchant leads with Deals); a
  locked page is skipped.
- GHJKL; selects within the current page or page-local list; A/D turns a long
  page.
- `OverlayManager.show_page` is the one door a page opens through.

## WIP Boundaries

- The atlas `subspace` page is wired to `BiomeStateViews.build_subspace_view` and
  the `matrix` page is the canonical density-matrix view.
- The faction chatter feed lives inside the Story page, not as its own page.
- The system menu keeps `dev` only as a transitional tab.
- The Network-to-contract handoff is part of the intended player loop.

## Invariants

See `UI/Core/KEYBOARD_GRAMMAR.md` for the full keyboard grammar.

- **QERF is the four-chip primary action row.** Q/R carry the depth
  axis (screw out / screw in). E/F carry the time axis
  (pause / inspect / hold / broker / expand vs play / advance / page-text /
  flatten). Empty chips are honest and still part of the row.
- **Stopping time is a verb** (the Ace's Pause, and the middle click).
  An E press elsewhere runs that slot's own verb and the clock keeps running.
- **F is never pagination.** F is a verb (play / advance / page).
- **No QERF "back" key.** ESC unwinds the overlay stack; the step keys leave a
  page for the next one. Between them the player can never get stuck.
- **Hat cycling is Tab.** Tab advances; `4`-`0` and backquote direct-pick.
- **`Shift+'` is select / clear all** (plain `'` is NULL in gameplay: no plot
  focused). Reserved for surfaces that expose a bulk-select affordance.
- **Macro/structural actions route through `MacroActions.dispatch()`**
  (`Core/GameState/MacroActions.gd`). No caller should invoke
  `action_chart` etc. directly.
- **`SurfaceRegistry.get_snapshot_beneath(surface)`** is the sanctioned
  way for a surface to read the snapshot of the surface beneath it —
  never its own snapshot. As of 2026-08-03 the helper exists in
  `UI/Core/SurfaceRegistry.gd` but has no live caller (the page that
  used it retired from the tab rows); it remains the contract for any
  future surface-beneath reader.

## WIP History

- QuestBoard's pages settled as Manifold and Deals; the older comfort / stretch /
  magnitude / ledger page model survives only as sort modes (chord 1/2/3) and
  the history sub-view (chord 1/2).
- The microscope was once multi-frame; whole and matrix moved to the inspector,
  subspace to the atlas, gates and links into Bridges.
- Letters used to open each surface and jump between its tabs. Pages are now one
  list per hat, stepped.
