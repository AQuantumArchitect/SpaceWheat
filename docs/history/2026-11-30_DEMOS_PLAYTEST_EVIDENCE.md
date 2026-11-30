# The Demos playtest evidence · 2026-11-30

The playtest candidate is `4469bfd5a09992a53ad9fc0ece5b2fba52df1c7b`.
[CI and both build artifacts](https://github.com/AQuantumArchitect/SpaceWheat/actions/runs/46497502003).

| Check | Observed result |
| --- | --- |
| Packaged Windows, default simulation | From the title through ordinary keyboard dispatch in an empty profile. The objective follower reached `island_free` in 479 presses over 914.8 seconds, prospectively following the visible banner. The process exited successfully. |
| Packaged Windows, direct simulation comparison | The same binary reached `island_free` in 507 presses over 333.1 seconds with lookahead disabled. |
| Packaged Web-Slim | A fresh Chrome profile started The Demos, signed A Kept Contract, accepted and delivered a Millwright contract, claimed the lesson, reaped the season, and saved to slot 1. After a page reload, X opened System and Continue restored slot 1. |
| Source control run | The candidate source reached `island_free` in 587 presses over 623.3 seconds with default simulation. |
| Linux CI | 784 passed, 51 skipped, 76 xfailed. Zero boot script errors. Campaign compiler and validator passed with zero errors and warnings. |
| Local Windows pytest floor | 722 passed, 107 skipped, 75 xfailed, and the same seven baseline failures listed below. |

Windows used the release executable with `--headless -- --playtest-demos`.
The test driver supplies standard key events and reads the visible objective.
It starts through Enter on the title and observes the ending through the story ledger.
All saves came from the session under test. The package emitted one resource leak
diagnostic while shutting down after the successful run.

## Blockers and changes

- The contract lesson stayed open after the old driver expected it to advance. The player signs on Arc, takes an offer in Market, delivers from Commitments, and claims the lesson on Charge. The keyboard driver now follows those surfaces. It also follows the current Arc, Charge, and First Breath prompts.
- The saved Web-Slim run showed “X for menu” on reload. X opened Story, where Continue was unavailable. The title now gives X to System until the farm attaches. The browser replay and the title regression test both restored a saved run.
- The final Windows drive paused for a long ripening interval in Blood Ledger. It incorporated ⚖/💰 through the usual Icon action and continued. Check the cue and elapsed time during the human run.
- Web-Slim used text on the title screen because the full title art was absent. Fresh start and Continue remained available.

## Digests

| Exact CI file | SHA-256 |
| --- | --- |
| Windows `SpaceWheat.exe` | `db170fff0e71fd6ae7bc23baa68502a8ce5af23f931b6e3e88fb20b66e61b150` |
| Web-Slim `index.pck` | `4c30515600ee0fa7069e50c3e0d7f41890504b44535f6b73ec0faaed54f2f7b9` |
| Shared gameplay bundle manifest | `5ef98bce5f05044bb092980140a015304c3af7bc7c4bcafa35cf71965bd10fa1` |

## Windows baseline failures

- `test_build_identity.py::test_the_source_guard_baseline_survives_into_the_caller`
- `test_no_thrash_no_fallback.py::test_every_write_site_is_whitelisted`
- `test_perf_lane.py::test_the_perf_channel_is_reachable_from_a_shipped_build`
- `test_windows_paths_single_source.py::test_deploy_keeps_releases_and_writes_the_launcher_set`
- `test_windows_paths_single_source.py::test_archive_keeps_the_newest_three`
- `test_witness_hearth_surface.py::test_running_without_opt_in_refuses_and_posts_nothing`
- `test_witness_surface.py::test_witness_field_physics_battery`
