# Player-facing key hints

A hint names the action, surface or slot it means. For example, campaign authors write
`Open the board [{key:board}]`. The brackets are part of the sentence. At presentation,
`InputBindingRegistry.render()` substitutes the key that opens the board. A widget that
draws its own keycap can request `key_label("board")` directly. A route across several
surfaces asks `SurfaceGraph` for each step from the player's current location.

## Inventory

Paths below are relative to the repository root. The table includes keys written in
sentences, keys interpolated into labels, and keys shown as separate chips.

| Where the player sees the key | Sources of the text and the binding |
| --- | --- |
| Campaign lessons, offers, chapter hints and travel instructions | `Core/Campaign/campaign.json` holds the authored copy. The compiler preserves its key tokens in `Core/Quests/data/story_flags.json` and `tutorial_arc.json`. The guide configuration in `campaign_runtime.json` describes rooms and walks. `Core/Campaign/CampaignRuntime.gd` supplies supply routes. |
| Next-step banner, spotlight, route into a menu and route back to the field | `Core/Campaign/Guide.gd` chooses the live quest, target biome, plot, hat, submode and verb. `SurfaceGraph.gd` supplies the route. `UI/Core/UIProgression.gd` supplies fallback and refusal instructions. `SurfaceRooms.gd` supplies Arc, Charge, Market and Commitments captions. |
| Welcome loop, postcards, offers, objective details and follow-up toasts | `Core/Story/IntroVoice.gd` supplies the Explore, Strike and Gather keys and the event destinations. `PlayerEventBridge.gd` passes the destinations to the shell. `Core/Quests/PredicateGloss.gd` supplies the explanatory prose on progress, prerequisites, and what to do next. `UI/Widgets/ActFilament.gd`, `HintToast.gd`, `ContractChip.gd` and `UI/Core/ClickLadder.gd` display the follow, detail, and board cues. |
| Title, menu bar, action bar, hats and modes | `scenes/AppRoot.gd` displays the start and menu shortcuts. `UI/Core/MenuRegistry.gd` and `Core/GameState/ToolConfig.gd` supply the menu and tool rows. `UI/Widgets/MenuSelectionRow.gd`, `ActionPreviewRow.gd`, `ToolSelectionRow.gd`, `ModeSelectionRow.gd` and `SelectionButtonRow.gd` display keycaps, tooltips and captions. |
| Clock, batch actions, submenus, confirmations and refusals on the farm | `UI/PlayerShell.gd`, `UI/Core/QuantumInstrumentInput.gd`, `VerbGrammar.gd`, `RefusalVoice.gd`, `OverlayBase.gd`, `Submenus/GateSelectionSubmenu.gd`, `UI/Widgets/ClockSpeedRow.gd` and `UI/HUD/FpsDisplay.gd` supply time, modifier, mark, navigate and confirm hints. `Core/Actions/ProbeActions.gd`, `Core/Instrumentation/QuantumInstrument.gd` and `Handlers/GaugeActionHandler.gd` supply action results. `Core/UI/AceChipResolvers.gd` and `IconChipResolvers.gd` explain the verb under the current hat. `Core/Instrumentation/SnapshotService.gd` shows the probe cycle on screen. |
| System menu, playthrough tabs, in-game controls guide and contract board | `UI/Overlays/EscapeMenu.gd`, `LoggerConfigPanel.gd`, `ControlsOverlay.gd` and `QuestBoard.gd` own their footer, tab, row, page and verb hints. These include save/load, Arc acceptance, Charge claims, Market locks/deliveries and abandonment confirmation. `UI/Core/Surface.gd` and `OverlayChrome.gd` draw shared frame tabs and keycaps. |
| Microscope, qubit atlas, network inspector and map | `UI/Overlays/BiomeInspectorOverlay.gd`, `QubitAtlasOverlay.gd`, `InspectorOverlay.gd` and `MapMetaOverlay.gd` show biome/plot selectors, tab names, paging, inspect and drill-down hints. `Core/Visualization/BiomeStateViews.gd` supplies register and cell selection text. `Core/GameState/ActiveBiomeManager.gd` supplies biome slot labels. `UI/Managers/OverlayManager.gd` shows the handoff to the board. |
| In-game documentation | `Core/Documentation/GlossaryRegistry.gd` reads Markdown and renders the definition and body when the Guide requests a term. The terms containing controls are **coherence**, **count_gate**, **harvest**, **incorporation**, **resonance**, **signature**, **soul**, **standing**, and **wilson**. The remaining term files contain prose, mathematical symbols and cross-references. The registry skips the author-facing `INDEX.md`. |
| Scene resources | Scene files under `UI/` and `scenes/` contain no authored key prompts. Their widgets receive captions from the scripts above. |

## Regression coverage

`tests/test_key_hint_literals.py` scans quoted strings in shipped GDScript and scenes,
JSON values throughout `Core/`, `UI/`, `scenes/` and `Assets/` (including compiled campaign
files), and the Markdown that the glossary actually loads. It reports the file, line
and offending bracketed key, chord, row or range. GDScript indexing, comments,
BBCode formatting, numerical intervals and scientific symbols have different meanings.
Exact source-specific exceptions and their reasons live in the test.

A source scan cannot establish what a formatted label displays. When changing a route
or keycap, exercise the binding through both the input router and the hint producer.
The headless fixture in `tests/key_hint_smoke.gd` resolves the compiled Timber Teaching
hint with alternate board, Market, Deliver and Commitments bindings. It also checks
the ready Charge card displays Claim and retires the instructions for the completed work.

### Exceptions added

- The literal guard exempts the exact debug grid marker `[M]` and the registry's
  token regex. Both use brackets for syntax unrelated to player controls.

### Exceptions removed

- The campaign's guide configuration formerly repeated the hat, verb, plot, and
  menu bindings. It now supplies the quest walks and surface topology, while the
  registry supplies the keys.
- Overlay tab and menu captions formerly carried their own key values. Input
  routing and captions now read the same named bindings.
