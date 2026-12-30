# Menu presses after paged menus (2026-12-24)

The opening drive (`🍄/🧪/honest_opening.py`, run by `tests/test_honest_opening.py`) counts every
key it sends as a menu, farm or navigation press. This records Act 0 before and after the letter
openers and tab rows gave way to one page list per hat, stepped with `,` and `.`.

## Act 0

| | menu | farm | navigation | total |
|---|---:|---:|---:|---:|
| before (stage 0 onward) | 62 | 48 | 7 | 117 |
| after | 52 | 48 | 7 | 107 |

The "after" row is from three headless runs on 2026-12-24, the last on the tree whose bottom
strip reads the record in the past. All three reached `new_voices` and read the same Act 0
figures. The "before" row is what the drive read on the same Windows host before the change. At
stage 0 itself the navigation and farm split was different; the menu figure was 62, and one
later run read 65.

The plan had projected 51. The measured figure is 52, and the one press between them has not
been traced. `tests/test_honest_opening.py` now fails a drive whose Act 0 menu count is not
below 62.

## Captain pages that may be redundant

Read from the code. No screenshots were taken: every run here was headless, which draws nothing.
No page has been removed. Which to retire is the owner's or the lead's choice.

| Page | What it does that nothing else does | What repeats elsewhere | Reading |
|---|---|---|---|
| Selector (`inspector/map`) | the one list of every charted place | moves nothing and has no verb; its name says it selects | keep or retire as a list; rename if kept |
| Map graph (`map_meta/graph`) | draws the federation of charted places at once | `E` in a place's cluster stands you in it, a second way to travel beside the rings, Up and Chart | the travel is redundant; the drawing is not |
| Map atlas (`map_meta/atlas`) | the alignment cluster, and a faction node's affinity | `E` on a place stands you in it, the same second way to travel | the travel is redundant; the drawing is not |
| Network (`inspector/network`) | the tensor edges between places, and the one door that hands a pair of places to Deals | nothing | keep |
| Neighborhood graph (`neighborhood_graph`) | opens on the place you stand in without choosing it | the same view as the Map graph's drill-in | redundant if the Map graph stays |

Only the graph you stand in is drawn on the field, so no view of the field replaces the Map
graph or the Network page.

One page outside this list also travels: Live (`inspector/live`, on The Demos) stands you in the
chosen place with `R`. It is not a Captain page, but it counts if travel from pages is retired.
