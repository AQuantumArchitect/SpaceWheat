# Captain destination picker

Design for #202. The prices below are worked examples. The owner still needs to approve the curve, scale and native tender before implementation.

## How the Icon picker works today

Icon R on an eligible empty plot opens the plant picker. On an occupied plot the contextual R action can be Incorporate instead. The picker lists valid ordered pairs from the player's known icons, deduplicates them, ranks them by biome affinity and shows the cost and affordability of each choice. The action bar presents three choices at a time on Q, E and R. F shows **More (page/total)** and wraps after the last page. On a single page F closes. Escape backs out, and keyboard navigation away from the picker dismisses it. An unaffordable choice cannot plant.

`QuantumInstrument.current_submenu_data` owns the open picker's actions and page metadata. `QuantumInstrumentInput` mirrors that state and emits `submenu_changed`. `UIContextController` projects the actions into chips, and `ActionPreviewRow` renders them, including the cost badges. Keyboard Q/E/R/F and a click or touch on the corresponding chip reach the same dispatcher. While the picker is open, E selects the middle choice and F pages or closes. The underlying hat verbs do not fire. `UIP._in_icon_submenu()` identifies the picker for `SurfaceGraph` as `field:icon`. The Guide reads the current actions, pages to the desired affordable pair and selects its slot. [Icon provider](../../UI/Core/Submenus/IconInjectionSubmenu.gd) · [Shared paging](../../UI/Core/Submenus/BaseSubmenu.gd) · [Input](../../UI/Core/QuantumInstrumentInput.gd) · [Projection](../../UI/Managers/UIContextController.gd) · [Rendering](../../UI/Widgets/ActionPreviewRow.gd) · [Surface graph](../../Core/Campaign/SurfaceGraph.gd) · [Guide](../../Core/Campaign/Guide.gd) · [Paging test](../../tests/test_submenu_paging.py)

## Captain flow

Today Captain E shows the Compass, a forecast of affinity-weighted discovery that also calls out the waiting story chart. R charts that story biome when a door is open, or draws from the eligible unexplored pool. A successful discovery opens, loads and switches to the destination. Switching among loaded biomes uses the spindle and carries no discovery price. `biome_explored` separately requires at least one live register and all of its live-register plots revealed. Buying a chart grants access to land where exploration can begin. [Hat bindings](../../Core/GameState/ToolConfig.gd) · [Compass](../../UI/Core/QuantumInstrumentInput.gd) · [Discovery and charting](../../Core/Farm.gd) · [Exploration predicate](../../Core/Quests/QuestManager.gd)

- Captain R opens the choice list. Reconnect the dormant `BiomeDiscoverySubmenu` as the destination provider for the same shared picker, action bar and input dispatch. Opening and paging are free. Each slot shows the destination, exact native tender and quantity, and affordability. Selecting Q/E/R charts the named entry and closes on success. F retains the existing paging behavior. Keep a shared way to close via keyboard and pointer or touch, including on an empty result.
- Build the list from the current discovery pool plus the active chart target if absent from the pool. Preserve the Captain unlock, slot capacity and campaign eligibility rules. Pin the open story destination first and label it **Chart**, then order the others by Compass affinity with a stable name tie-break. Hold that destination order for the open picker so affinity changes cannot move another biome into a displayed slot. Rebuild the list on refresh and require a fresh selection. Keep unaffordable choices visible with their shortfall and a source for their tender. Travel to already loaded land stays a spindle action. If a cull makes a chartable destination eligible again, it goes through the same offer path.
- Keep E as a read-only Compass summary of those same offers and quotes. Replace draw odds with destination and price information. Add a `field:captain` submenu node to `SurfaceGraph`, with the shared route back to the field. The Guide opens R, finds the destination by ID across the pages and selects its displayed slot. Route insufficient funds to procurement guidance. [Dormant Captain provider](../../UI/Core/Submenus/BiomeDiscoverySubmenu.gd)

## One rule for every destination

Derive the graph from the canonical registry's exportable biome definitions, including biomes the player has yet to load. Give each biome a node and connect two nodes with a unit edge when their authored atom sets intersect. Use each definition's `emojis` as a set, removing variation selectors consistently. This is a proposed graph for charting, independent of spindle position and live registers. Snapshot the authored sets before the player's plantings mutate the registry. Opening land or planting icons should leave the geography used for pricing stable.

Start shortest-path search from every home biome in the player's faction's `governing_biome_slots`. The Demos have StarterForest and Village. Let **d** be the distance to the nearest home, capped at five hops in this example. An unreachable node has infinite distance before the same cap is applied. Let **u/n** be the share of the destination's authored atoms missing from the union of home atoms, where **u** is the count missing and **n** is the size of the destination set. This measures alienness by unfamiliar atoms. A single shared atom can give a nearby hop while the many unfamiliar ones still raise the price. [Biome records](../../Core/Biomes/data/biomes.json) · [Exportable registry filter](../../Core/Biomes/BiomeRegistry.gd) · [Home slots](../../Core/Factions/data/factions.json)

The illustrative convex quote adds **one base unit, the square of the capped hop count and up to five units for alienness**, rounding up the alienness term.

`quantity = 1 + d² + ceil(5 × u / n)`

Pay that quantity in one native resource. To make the example uniform, the tables use the first authored atom of each destination as candidate tender. Actual tender needs the owner's approval and a source the player can reach before charting. Use one procurement policy across destinations. For example, a reachable board could expose a supply trade for the selected native tender when ordinary gathering or trading cannot supply it yet. Derive quantity and shortfall from the quote, and verify repeat access if the same destination can be charted again. A resource available only behind its own chart would block the purchase. The illustrative amounts are resource units. Their gameplay burden still depends on acquisition yields and trade rates.

## Worked prices

The following calculations cover all 163 exportable records in the canonical data, including the home and faction biomes. The underscore-prefixed helper record is excluded by the registry's exportable filter. The table is an audit of the rule across the data. The live picker is filtered by player eligibility. For example, Woodlot shares 🌲 with StarterForest, with two of its six atoms absent from the combined home sets. Its example quote is `1 + 1² + ceil(5 × 2/6) = 4`. A disconnected biome uses the five-hop cap and reaches 31 units when all its atoms are unfamiliar.

| Biome | Capped hops | Unfamiliar atoms | Quantity calculation | Example payment |
|---|---:|---:|---|---:|
| AbandonedQuarter | 2 | 4/4 | 1 + 4 + 5 | 🏚×10 |
| AntimatterFoundry | 2 | 6/6 | 1 + 4 + 5 | ⚫×10 |
| Apiary | 1 | 3/4 | 1 + 1 + 4 | 🐝×6 |
| Archives | 2 | 6/6 | 1 + 4 + 5 | 📒×10 |
| Archivists | 5 | 4/4 | 1 + 25 + 5 | 📕×31 |
| AshPatch | 1 | 3/4 | 1 + 1 + 4 | 🔥×6 |
| Battlefield | 1 | 5/6 | 1 + 1 + 5 | ⚔×7 |
| BindingCircle | 2 | 4/4 | 1 + 4 + 5 | 🪢×10 |
| BioticFlux | 1 | 1/6 | 1 + 1 + 1 | ☀×3 |
| Black Horizon | 2 | 5/5 | 1 + 4 + 5 | 🕳×10 |
| BloodLedger | 1 | 5/8 | 1 + 1 + 4 | 👥×6 |
| Bone Merchants | 1 | 3/4 | 1 + 1 + 4 | 🦴×6 |
| BrittleDawn | 5 | 2/2 | 1 + 25 + 5 | 🌕×31 |
| BroadcastTower | 2 | 6/6 | 1 + 4 + 5 | 📡×10 |
| Brotherhood of Ash | 2 | 4/4 | 1 + 4 + 5 | ⚔×10 |
| BureaucraticAbyss | 1 | 9/11 | 1 + 1 + 5 | 📜×7 |
| Carrion Throne | 1 | 4/5 | 1 + 1 + 4 | 🦅×6 |
| Cartographers | 2 | 4/4 | 1 + 4 + 5 | 🧭×10 |
| Cartographers of the Impossible | 2 | 4/4 | 1 + 4 + 5 | 🗺×10 |
| Celestial Archons | 1 | 0/2 | 1 + 1 + 0 | ☀×2 |
| Children of the Ember | 2 | 2/2 | 1 + 4 + 5 | ✊×10 |
| Chop Docs | 1 | 3/4 | 1 + 1 + 4 | 💉×6 |
| Chorus of Oblivion | 3 | 2/2 | 1 + 9 + 5 | 🎶×15 |
| Chronicle Keepers | 2 | 2/2 | 1 + 4 + 5 | 🕰×10 |
| Clan of the Hidden Root | 1 | 3/4 | 1 + 1 + 4 | 🌱×6 |
| Clinic | 2 | 6/6 | 1 + 4 + 5 | 💉×10 |
| ColdLab | 1 | 2/4 | 1 + 1 + 3 | ❄×5 |
| Cult of the Drowned Star | 2 | 4/4 | 1 + 4 + 5 | ⭐×10 |
| CyberDebtMegacity | 1 | 8/12 | 1 + 1 + 4 | ⛓×6 |
| CycleKeepers | 5 | 3/3 | 1 + 25 + 5 | 🦋×31 |
| Debt Wardens | 1 | 2/3 | 1 + 1 + 4 | 💸×6 |
| DemolitionSite | 1 | 3/4 | 1 + 1 + 4 | 🧨×6 |
| EchoingChasm | 2 | 10/10 | 1 + 4 + 5 | 🎶×10 |
| EnforcementPost | 2 | 4/4 | 1 + 4 + 5 | 🚔×10 |
| Engram Freighters | 2 | 2/2 | 1 + 4 + 5 | 📡×10 |
| EukaryoticEucharist | 1 | 11/14 | 1 + 1 + 4 | 🌿×6 |
| Fencebreakers | 1 | 1/2 | 1 + 1 + 3 | 🪓×5 |
| Flesh Architects | 2 | 4/4 | 1 + 4 + 5 | 🫀×10 |
| Forgewright Union | 1 | 4/6 | 1 + 1 + 4 | ⚙×6 |
| ForgottenCastle | 1 | 3/4 | 1 + 1 + 4 | 🏰×6 |
| FreshwaterSpring | 1 | 4/6 | 1 + 1 + 4 | 🧊×6 |
| FungalNetworks | 1 | 5/10 | 1 + 1 + 3 | 🦗×5 |
| Gearwright Circle | 1 | 5/6 | 1 + 1 + 5 | ⚙×7 |
| GildedRot | 1 | 9/10 | 1 + 1 + 5 | 👑×7 |
| Granary Guilds | 1 | 0/2 | 1 + 1 + 0 | 🧺×2 |
| Harbor | 2 | 8/8 | 1 + 4 + 5 | 🛶×10 |
| Hearth Keepers | 1 | 0/2 | 1 + 1 + 0 | 🔥×2 |
| Hearth Witches | 2 | 4/4 | 1 + 4 + 5 | 🫖×10 |
| HearthKeepers | 1 | 3/8 | 1 + 1 + 2 | 🔥×4 |
| Helix Conservatory | 2 | 4/4 | 1 + 4 + 5 | 🧬×10 |
| HorizonFracture | 2 | 10/10 | 1 + 4 + 5 | 🕳×10 |
| House of Thorns | 2 | 2/2 | 1 + 4 + 5 | 🍷×10 |
| Ink Wardens | 2 | 2/2 | 1 + 4 + 5 | 📜×10 |
| Iron Confessors | 2 | 2/2 | 1 + 4 + 5 | 🧘×10 |
| Iron Shepherds | 2 | 4/4 | 1 + 4 + 5 | ⚔×10 |
| Irrigation Jury | 1 | 3/4 | 1 + 1 + 4 | 💧×6 |
| IrrigationJury | 1 | 5/6 | 1 + 1 + 5 | ⚖×7 |
| Keepers of Silence | 2 | 4/4 | 1 + 4 + 5 | 🔇×10 |
| Kilowatt Collective | 1 | 3/4 | 1 + 1 + 4 | ⚡×6 |
| Knot-Shriners | 2 | 2/2 | 1 + 4 + 5 | 🪢×10 |
| Lamplighters | 4 | 4/4 | 1 + 16 + 5 | 🌉×22 |
| Lantern Cant | 2 | 3/3 | 1 + 4 + 5 | 🏮×10 |
| Lanternfall | 3 | 6/6 | 1 + 9 + 5 | 🌉×15 |
| LaserGlint | 2 | 4/4 | 1 + 4 + 5 | 💥×10 |
| Laughing Court | 2 | 2/2 | 1 + 4 + 5 | 🎭×10 |
| Ledger Bailiffs | 1 | 3/4 | 1 + 1 + 4 | 💰×6 |
| Locusts | 2 | 2/2 | 1 + 4 + 5 | 🦗×10 |
| Loom Priests | 3 | 2/2 | 1 + 9 + 5 | 🪢×15 |
| MagneticAnomaly | 2 | 4/4 | 1 + 4 + 5 | 🧲×10 |
| Market Spirits | 2 | 2/2 | 1 + 4 + 5 | 🐂×10 |
| MarketDistrict | 1 | 7/8 | 1 + 1 + 5 | 💰×7 |
| Measure Scribes | 3 | 2/2 | 1 + 9 + 5 | 📘×15 |
| MeditationGarden | 2 | 4/4 | 1 + 4 + 5 | 🧘×10 |
| Memory Merchants | 3 | 2/2 | 1 + 9 + 5 | 📼×15 |
| Memory Weavers | 2 | 2/2 | 1 + 4 + 5 | 🫥×10 |
| Millwright's Union | 1 | 0/2 | 1 + 1 + 0 | 👥×2 |
| MirrorChamber | 2 | 4/4 | 1 + 4 + 5 | 🪞×10 |
| MnemonicHive | 5 | 4/4 | 1 + 25 + 5 | 📕×31 |
| Monolith Masons | 2 | 4/4 | 1 + 4 + 5 | 🧱×10 |
| Mossline Brokers | 1 | 3/4 | 1 + 1 + 4 | 🌿×6 |
| MothGarden | 5 | 4/4 | 1 + 25 + 5 | 🦋×31 |
| Mycelial Web | 1 | 0/3 | 1 + 1 + 0 | 🍂×2 |
| Nexus Wardens | 2 | 4/4 | 1 + 4 + 5 | 🚪×10 |
| NullingChamber | 2 | 4/4 | 1 + 4 + 5 | 🗺×10 |
| Obsidian Will | 2 | 4/4 | 1 + 4 + 5 | ⛓×10 |
| OccultSanctum | 2 | 4/4 | 1 + 4 + 5 | 🧿×10 |
| OrbitalStrike | 2 | 4/4 | 1 + 4 + 5 | 🛸×10 |
| Order of the Crimson Scale | 2 | 4/4 | 1 + 4 + 5 | ⚔×10 |
| Pack Lords | 1 | 0/4 | 1 + 1 + 0 | 🐺×2 |
| PastoralCommons | 1 | 6/8 | 1 + 1 + 4 | 🐑×6 |
| Phase Keepers | 5 | 2/2 | 1 + 25 + 5 | 🌕×31 |
| Plague Vectors | 1 | 2/4 | 1 + 1 + 3 | 🦠×5 |
| Pollinator Guild | 1 | 1/2 | 1 + 1 + 3 | 🌿×5 |
| PowerStation | 1 | 3/4 | 1 + 1 + 4 | 🔌×6 |
| Prismatic Cascade | 3 | 2/2 | 1 + 9 + 5 | 🌟×15 |
| Quarantine Sealwrights | 3 | 2/2 | 1 + 9 + 5 | 🩺×15 |
| Quay Rooks | 2 | 2/2 | 1 + 4 + 5 | ⚓×10 |
| QuayRooks | 1 | 5/6 | 1 + 1 + 5 | 🚢×7 |
| Reality Midwives | 2 | 4/4 | 1 + 4 + 5 | 🍼×10 |
| Relay Lattice | 2 | 4/4 | 1 + 4 + 5 | 📡×10 |
| Resonance Dancers | 2 | 2/2 | 1 + 4 + 5 | 💃×10 |
| ResonanceHall | 2 | 6/6 | 1 + 4 + 5 | 💃×10 |
| RevolutionSquare | 1 | 5/6 | 1 + 1 + 5 | ✊×7 |
| Rocketwright Institute | 1 | 3/4 | 1 + 1 + 4 | 🚀×6 |
| Rose Wardens | 2 | 4/4 | 1 + 4 + 5 | 🌹×10 |
| Sacred Flame Keepers | 1 | 3/4 | 1 + 1 + 4 | 🕯×6 |
| Salt Scribes | 3 | 2/2 | 1 + 9 + 5 | 🐚×15 |
| Salt-Runners | 2 | 4/4 | 1 + 4 + 5 | 🛶×10 |
| SaltRunners | 2 | 6/6 | 1 + 4 + 5 | 🧂×10 |
| SatelliteGraveyard | 3 | 4/4 | 1 + 9 + 5 | 🛰×15 |
| ScrapYard | 2 | 6/6 | 1 + 4 + 5 | ♻×10 |
| Scythe Provosts | 2 | 2/2 | 1 + 4 + 5 | ⚔×10 |
| Seamstress Syndicate | 3 | 2/2 | 1 + 9 + 5 | 🧵×15 |
| Seedvault Curators | 2 | 2/2 | 1 + 4 + 5 | 🧪×10 |
| ShrineOfAshes | 1 | 3/4 | 1 + 1 + 4 | ⚱×6 |
| SporeLibrary | 2 | 4/4 | 1 + 4 + 5 | 🪸×10 |
| Star-Charter Enclave | 2 | 4/4 | 1 + 4 + 5 | 🔭×10 |
| Starforge Reliquary | 1 | 1/4 | 1 + 1 + 2 | ☀×4 |
| StarterForest | 0 | 0/12 | 1 + 0 + 0 | ☀×1 |
| Station Lords | 1 | 3/4 | 1 + 1 + 4 | 🚀×6 |
| StellarForges | 1 | 5/6 | 1 + 1 + 5 | ⚡×7 |
| StellarSeed | 2 | 4/4 | 1 + 4 + 5 | 🌠×10 |
| Swift Herd | 1 | 0/3 | 1 + 1 + 0 | 🦌×2 |
| Symphony Smiths | 1 | 4/6 | 1 + 1 + 4 | 🎵×6 |
| Syndicate of Glass | 2 | 4/4 | 1 + 4 + 5 | 🪞×10 |
| Terrarium Collective | 1 | 3/4 | 1 + 1 + 4 | 🫙×6 |
| The Gilded Legacy | 2 | 2/2 | 1 + 4 + 5 | 💎×10 |
| The Indelible Precept | 2 | 4/4 | 1 + 4 + 5 | 📜×10 |
| The Liminal Osmosis | 2 | 4/4 | 1 + 4 + 5 | 📻×10 |
| The Liminal Taper | 2 | 2/2 | 1 + 4 + 5 | 🕯×10 |
| The Opalescent Hegemon | 2 | 4/4 | 1 + 4 + 5 | 🔭×10 |
| The Scavenged Psithurism | 1 | 2/3 | 1 + 1 + 4 | 🧤×6 |
| The Sovereign Ukase | 2 | 4/4 | 1 + 4 + 5 | 💊×10 |
| The Submersed | 2 | 4/4 | 1 + 4 + 5 | 🪸×10 |
| The Vitreous Scrutiny | 2 | 4/4 | 1 + 4 + 5 | 📐×10 |
| TheDemos | 1 | 1/2 | 1 + 1 + 3 | 👥×5 |
| ThePrecession | 2 | 6/6 | 1 + 4 + 5 | ⚫×10 |
| TidalPools | 2 | 13/13 | 1 + 4 + 5 | 🌊×10 |
| Timekeepers | 3 | 2/2 | 1 + 9 + 5 | ⌛×15 |
| Tinker Team | 2 | 4/4 | 1 + 4 + 5 | 🪛×10 |
| TradingFloor | 2 | 4/4 | 1 + 4 + 5 | 🐂×10 |
| TrappersCamp | 1 | 3/6 | 1 + 1 + 3 | 🪤×5 |
| TwofacedTide | 5 | 2/2 | 1 + 25 + 5 | 🌕×31 |
| Umbra Exchange | 1 | 2/4 | 1 + 1 + 3 | 🗝×5 |
| Veiled Sisters | 3 | 2/2 | 1 + 9 + 5 | 🪞×15 |
| Verdant Pulse | 1 | 0/4 | 1 + 1 + 0 | 🌱×2 |
| Village | 0 | 0/8 | 1 + 0 + 0 | 🔥×1 |
| Void Emperors | 2 | 4/4 | 1 + 4 + 5 | ⚫×10 |
| Void Serfs | 1 | 2/4 | 1 + 1 + 3 | 👥×5 |
| Void Troubadours | 3 | 4/4 | 1 + 9 + 5 | 🎸×15 |
| Volcanic Foundry | 2 | 2/2 | 1 + 4 + 5 | 🌫×10 |
| VolcanicFoundry | 1 | 7/8 | 1 + 1 + 5 | 🌋×7 |
| VolcanicWorlds | 1 | 5/6 | 1 + 1 + 5 | 🔥×7 |
| Vortex Readers | 2 | 4/4 | 1 + 4 + 5 | 🌀×10 |
| WeaversCant | 2 | 6/6 | 1 + 4 + 5 | 🧿×10 |
| WeaversLoft | 3 | 6/6 | 1 + 9 + 5 | 🧵×15 |
| WheelOfHours | 2 | 4/4 | 1 + 4 + 5 | ⌛×10 |
| Wildfire | 1 | 0/4 | 1 + 1 + 0 | 🔥×2 |
| Wildwood | 1 | 0/12 | 1 + 1 + 0 | ☀×2 |
| Woodlot | 1 | 2/6 | 1 + 1 + 2 | 🌲×4 |
| Workshop | 2 | 6/6 | 1 + 4 + 5 | 🔧×10 |
| Yeast Prophets | 1 | 2/4 | 1 + 1 + 3 | 🍞×5 |
| ZenoLatch | 4 | 2/2 | 1 + 16 + 5 | 🪔×22 |

## Cost board and charge

The current cost board fixes `action_costs.discover_biome.📜` at 5. Ordinary discovery resolves that action via `ActionCostRuntime`. Story Chart takes its separate `CampaignRuntime.chart_cost()` quote (also 📜×5) through `preflight_cost` and `commit_cost`. `FarmEconomy` resolves fixed overrides ahead of formulas, so leaving the fixed discovery action row in force could mask a context-dependent quote. The board already distinguishes fixed costs from dynamic formulas. [Cost board](../../Core/Config/FarmVariableGraph/default.jsonl) · [Economy overrides](../../Core/GameMechanics/FarmEconomy.gd) · [Action cost runtime](../../Core/GameMechanics/ActionCostRuntime.gd) · [Campaign source](../../Core/Campaign/campaign.json)

When implementing the design:

1. Replace both flat charges with a destination-aware action quote through `ActionCostRuntime`. Resolve the destination ID against canonical data and compute the resource dictionary once per quote. Store only the approved global tuning parameters on the cost board. A destination-less request (such as opening the picker) should produce no payable offer. Update current chart hints and paperwork supply guidance to use the same destination quote and its reachable supply source. Regenerate campaign outputs from their source if needed.
2. Use that resource dictionary for formatting the row, affordability and the eventual debit. At selection, revalidate the destination, open slot, current quote and balance. If the quote changed, redraw it and wait for a new selection. If only the balance fell short, show the shortfall. Commit the exact displayed dictionary through `ActionCostRuntime.commit_cost` once validated. This is the price shown equals price charged contract from #187.
3. Make payment and opening one operation from the player's perspective. Today's discovery opens the destination before charging, and opening can unlock before loading succeeds. A failed load must leave the wallet intact. A rejected debit must leave the destination unopened. Repeated selection must never debit twice or create duplicate land. Publish the successful discovery and switch the spindle only after both steps succeed.

## Owner decisions

- **Curve.** Choose linear for a regular step per hop, convex for a steeper outer range, or a capped total to bound late prices. Approve the treatment of disconnected destinations and the relative contribution of distance and alienness.
- **Scale.** Set the base units, distance and alienness weights, and cap if used. Compare first-chart and outer-biome quotes with expected gather or trade yields before approving the quantities.
- **Native tender.** Decide which resources count as native in each biome by approving a common eligibility and selection rule over its authored atoms or realized icon poles. Decide how to make the selected resource obtainable before first entry, especially for mandatory charts. The examples assume first authored atom, with acquisition routes still to be validated.

Extend the shared submenu paging coverage for Captain. Implementation acceptance should exercise full paging and selection by keyboard, click and touch, including a story chart outside the ordinary pool. Check the priced payload against the exact wallet delta, plus quote changes, shortfall, full slots and load failure. Exercise a first-entry campaign path with no prior access to the charged resource, then verify that arrival alone does not satisfy `biome_explored`.
