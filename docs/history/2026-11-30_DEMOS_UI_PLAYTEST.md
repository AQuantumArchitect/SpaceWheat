# The Demos illustrated playtest evidence

Candidate `56509dd92f8c7f535b43045167dc2ad7857c26fa` on `codex/demos-ui`. The archived build from the first rescue run reached the **Stay Many** offer. The updated driver requires the claim, its story payoff, and a saved completion ledger.

| Exact CI download | Artifact ID | SHA-256 of the tested file |
|---|---|---|
| [Windows](https://github.com/AQuantumArchitect/SpaceWheat/actions/runs/46587743233/artifacts/15457632020) | 15457632020 | `e54379e08afe6be711e4cc64736affb472534edd405eaf9ef93f41f2a8d6cb59` (`SpaceWheat.exe`) |
| [Web-Slim](https://github.com/AQuantumArchitect/SpaceWheat/actions/runs/46587743233/artifacts/15456809957) | 15456809957 | `38d3eb152d4f24891ee00d4ec2cd2044d28fc73e1db39235f2f8c8d9f90e3115` (`index.pck`) |

The artifacts expire on December 7 at about 10:07 p.m. Pacific. Rebuild this commit with `./tools/build.ps1 -Preset windows` and `./tools/build.ps1 -Preset web-slim`. Serve Web-Slim with `python scripts/serve-web-local.py build/web-slim --port 8060`.

## What passed

- **Windows.** The exact CI executable booted through the title with ordinary keyboard input, fresh isolated user data, and native direct stepping (`SW_DISABLE_LOOKAHEAD=1`). It claimed `island_free` and verified its autosave in **471 presses over 335.9 seconds**. The driver read the rendered objective. The SHA-256 of the complete log is `25b1a07a8f3a18d30abfa42d1ee1c7c535b71814dfb787cb8b66e6188778f6d4`.
- **Web-Slim.** Chrome booted the exact CI package, signed the lesson, held and settled authored offer `900085403` for 2 wheat and 3 bread, claimed the lesson, and restored a save through title Continue after a page reload. The SHA-256 of the browser log is `2ad40b5b8292a8b4cf9fdfd3b6820d5f9546de19a31b3daa85915a25e452ebe5`. The pack added **682,156 bytes** versus the rescue baseline, including **655,547 bytes** for all seven campaign illustrations and their import records. The pack directory contains zero scratch `build/` entries.
- **Headed opening and finale.** The opening check used keyboard Explore, Strike, and Gather, then pointer travel to Starter Forest and keyboard return. A headed run proceeded from a real late-campaign save to Stay Many and showed the finale on claim. A separate headed Continue restored that completion without a repeat ceremony. Chapter fixtures covered New Voices, Two Tables, The Mill Wakes, The Dark Teachers, The Blood Ledger, and The Empire Imposes. Fixtures were used for visual and navigation checks.
- **CI and local tests.** [CI](https://github.com/AQuantumArchitect/SpaceWheat/actions/runs/46587743233) reported 790 passed, 51 skipped, 76 expected failures, zero boot errors, and a clean campaign compiler and validator. The local Windows pytest floor reproduced the same seven [documented platform failures](https://github.com/AQuantumArchitect/SpaceWheat/blob/66eecf4d/docs/history/2026-11-30_DEMOS_PLAYTEST_EVIDENCE.md#windows-baseline-failures). The compiled campaign tables and authored campaign are byte-identical to the rescue baseline in Git.
- **Blood Ledger recovery.** In a previous packaged drive the wallet ran out of bread after charting Blood Ledger. The guide bounced between the field and its supplier. The revised guide used the captured save to buy four bread in Village, return to Blood Ledger, then Explore and Track.
- **Hold Commerce recovery.** A prior packaged drive tried to Explore a resource plot that already had a probe attached. The revised guide used the captured state to refocus that plot, Strike, and bank 13 axes through ordinary keyboard play.
- **Default Windows run.** A separate automated run stalled at Hold Commerce after spending its people and wheat. The guide tried to earn wheat by striking when Strike itself cost people. The full passing run used direct stepping on the same packaged executable. In a disposable copy of the captured save with both stocks zeroed for reproduction, the team returned to The Demos, selected plot G, explored it, and used Reap Season (Ctrl+Shift+F). It restored 14 wheat and 3 people in that sample. That recovery needs an affordable Reap and its yield varies.
- **Human playtest.** Opening comprehension, the Hold Commerce economy, and Blood Ledger pacing still need human play. Some Web-Slim separator glyphs appear as boxes. Action labels and keyboard shortcuts remain readable.

## Screenshots

- [Field after browser Continue](2026-11-30-demos-ui/field.png), from exact Web-Slim artifact.
- [Victory ceremony](2026-11-30-demos-ui/ending.png), from the headed source replay of a late save.

## Build identity

- Windows ZIP SHA-256 `9024475a54f488c32f6ef1f8031f4d9611429ced105fe84d10c8b8ab6a46d22a`
- Web-Slim ZIP SHA-256 `5bf94c1474775ae32f0da26d5f97603f2410a2253f52f9a31e6e83dcd01f6115`
- Authored campaign Git blob SHA-256 `312192bc67b42c50427a6b351cdaccebb61fce8973326f1a424096029778ec02`
- Compiled runtime Git blob SHA-256 `f791e451c2394b99e0afb29b6347a50380219a76804c26f225522023595697c0`

## Illustration sources

Built-in ImageGen produced three original environment plates. Production plates were resized and compressed to WebP for the game. The Village, Starter Forest, Woodlot, and Freshwater Spring use derivatives of the existing biome paintings.

`Assets/DemosUI/TheDemos.webp`

> The tiny early home circuit called The Demos, a close island terrace of autumnal golden wheat, two modest working timber farmhouses and a communal hearth glowing on the upper left. A rough stone wall crosses the edge. In the dusk sky a very fine amber interference pattern suggests a strange ecology, subtle and airy. Warm straw, copper, near-black blue. Wheat terraces are the recognizable silhouette. This is the player’s first farm and feels small and hand-built.

`Assets/DemosUI/BloodLedger.webp`

> The Blood Ledger district of a quantum farming island under an empire. A strictly symmetrical stone administrative courtyard, four long narrow monolithic columns like archives of stone facing a single warm crimson aperture; lead-colored ground, traces of wet iron-red pigment, tiny points of amber light. Oppressive institutional geometry and an empty approach. No gore, no people, no weapons. The four columns and red opening stand out in a small thumbnail.

`Assets/DemosUI/island_free.webp`

> The final illustrated beat of The Demos: the island's farming terraces and common hearths at first light after a long night. From a broad overlook, multiple hamlets and several distinct colors of lantern glow exist side by side across wheat, dark forest, spring, and shoreline. A far cold monument is only a remote silhouette. The settlements and lights are spread across the horizon with equal visual weight, conveying many modes that persist. Morning amber and dusty teal, dark edges, a quiet and earned victory without figures. The lower center stays dark to accommodate a native title.

Each prompt begins with “Use case: illustration-story. Landscape 16:9 pure game environment illustration for SpaceWheat, a graph-first quantum farming fable.” Each ends with “Consistent art direction: richly painted but restrained illustrated field atlas, tactile oils/ink, realistic materials, crepuscular light, broad silhouettes that read at a 150px crop. Put all main scene landmarks in middle half of the image vertically so a very wide crop still works. Crop-safe clear edges. No UI, charts, captions, typography, letters, logo, abstract border, emojis, or watermark.”
