# The Demos chapter coverage

Candidate `c705e1504a9aa7e0a19271ebd7ae88298826cf25` on `codex/demos-ui`. Story and Arc now have native illustrated cards for all 16 Demos chapters. The cards use the compiled chapter names and the player's story record. Arc can page through the full catalog of open offers, including all five Village branches. The Empire card uses the Blood Ledger painting while Stay Many is open and changes to the island painting on claim.

[The Village Chooses on Arc page 2](2026-11-30-demos-chapters/village-chooses.png) · [Six Lessons in the exact browser build](2026-11-30-demos-chapters/six-lessons.png)

| Exact CI download | SHA-256 of the tested file |
|---|---|
| [Windows](https://github.com/AQuantumArchitect/SpaceWheat/actions/runs/46595472271/artifacts/15460618821) | `e9da77ba11e8eed0c7aa31ca67a7a7be95b91dd095c257ed596db3e04d6894b5` (SpaceWheat.exe) |
| [Web-Slim](https://github.com/AQuantumArchitect/SpaceWheat/actions/runs/46595472271/artifacts/15460583986) | `7dc01ebce95088fc61bdddb94de9cfd6cd743b597b332d5da19e1aef40d87632` (index.pck) |

Artifacts expire December 7 at about 11:06 p.m. Pacific. Rebuild this commit with `./tools/build.ps1 -Preset windows` and `./tools/build.ps1 -Preset web-slim`.

- **Windows.** Default simulation, fresh isolated user data, and ordinary keyboard events reached the actual Stay Many claim in 656 presses over 583.6 seconds. The driver verified the completion autosave. Windows log SHA-256 `3b1713ebff34aba7a5243adfe76c9b942ca29bc28897f305dfaab20471b93cac`.
- **Windows cross-check.** The same executable also completed with native direct stepping in 445 presses. Both runs exited 0. Godot reported a retained resource during shutdown in both modes.
- **Web-Slim.** Fresh start, authored Millwright settlement, and Continue after page reload passed. The full pack added 833,228 bytes compared with the original rescue candidate. All 12 approved illustrations were present. The pack contained zero scratch paths.
- **Chapter matrix.** All 20 native fixture cases passed. They covered the compiled chapter catalog, all five Village branches, a fresh-run spoiler check, and the claimed ending.
- **Hold Commerce.** The guide recovered a reproduced zero-stock wallet through both an affordable Village contract and an affordable Reap in isolated checkpoints. These routes use the existing payouts and inventory. The authored campaign and compiled gameplay tables match the rescue revision.
- **Tests.** CI completed with 793 passed, 69 skipped, and 76 expected failures. The campaign compiler and validator reported zero errors and warnings. The local Windows suite reproduced the seven baseline failures.

## Illustration sources

Five new chapter paintings use the same palette as the biome rail. The existing biome artwork anchors the rest of the chapter cards. The victory plate appears after the final claim. Each chapter title comes from the compiled campaign.

The built-in ImageGen prompt begins **An original SpaceWheat game chapter illustration, pure environment art.** and ends **Wide 16:9 layout with the salient subjects clustered in the middle horizontal third for a wider chapter-banner crop. Match the game's established painterly island atlas, realistic tactile wood and stone, indigo twilight and restrained copper light, unified brushwork, clear silhouettes. Atmospheric only, no typography, no interface, no watermark, no border.**

| Production plate in `Assets/DemosUI` | Scene in the prompt |
|---|---|
| `FirstFruits.webp` | At the edge of a small island wheat terrace, dew-streaked golden heads and a simple wicker harvest basket catching dawn light |
| `Millwright.webp` | A village watermill workshop built in timber and stone, with an iron gear, chalk-marked tools without writing, a wheat sack and fresh loaves in a warm window |
| `TwoTables.webp` | Two timber worktables in an open highland shelter overlooking two countries, one with wood shavings and an axe resting flat, the other with a clear spring-water basin and smooth stones, dawn mist between forest and spring |
| `DarkTeachers.webp` | The dusk boundary of an island forest, a quiet stone teaching circle, weathered timber benches and two subtly contrasting lanterns; high above, a small eagle silhouette is almost lost in blue haze. No figures or occult symbols |
| `FiveKeys.webp` | A close view of a worn oak table in the island Village, five small offerings kept distinctly apart in pools of lantern light: a rainwater bowl, a cast iron cog, a hammer, an eagle feather, and a pale carved bone. Each is given equal space and light |
