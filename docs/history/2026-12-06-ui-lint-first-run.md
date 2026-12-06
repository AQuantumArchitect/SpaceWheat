# First `ui_lint` run on main (2026-12-06)

Captured with `nice xvfb-run -a -s "-screen 0 1280x720x24" python3 tools/ui_lint_capture.py DIR`
(Godot opengl3 on llvmpipe, 16 states, desktop 1280x720), then `python3 tools/ui_lint.py lint DIR`.
Full list: [lint.json](2026-12-06-ui-lint-first-run.lint.json). 40 findings, none baselined, none fixed here.

| Rule | n | What | Follow-up |
|---|---|---|---|
| tofu | 37 | U+25BE `▾` (E-verb "inspect ▾", pause menu), U+2316 `⌖` (Track), U+2591 `░` (Controls overlay bar), U+25AE/25AF `▮▯` (map_meta bars), U+2297 `⊗` and U+2605 `★` and U+27E8/27E9 `⟨⟩` (inspector, map_meta), U+2080/2081 `₀₁` (biome detail, map_meta) | U+2591 and U+2192 are #252; the rest are new, same fix class (bundled fallback font) |
| overlap | 3 | `NotificationColumn/CriticalSupplyWarning` label intersects a Controls/atlas overlay label (6-8 px, surf_x, surf_v) | needs its own issue |
| tiny_text, offscreen, touch_target, empty_chip | 0 | none on desktop states | phone layout not captured yet (see below) |

Caveats, stated plainly:
- The "bundled fonts" check is Twemoji's cmap plus an approximation of Godot's built-in
  font (`fonts.builtin_ranges` in the config). A flagged codepoint the built-in font really
  has is a false positive: fix the range, or baseline it with a reason.
- U+2192 (`→`) did not appear: the toast that uses it was not on screen in these states.
- No phone state: `set_window_size` leaves the logical viewport at 1280x720 under xvfb, so
  the phone profile (12 px text, 44 px touch) is implemented and unit-tested on a canned
  snapshot but not exercised on a real touch layout. DARK until a touch capture exists.
- Golden noise between two captures on this box was 0.05-0.35% of pixels (live-ticking values), so
  `max_diff_percent` is 1.0 with a per-channel fuzz of 8.

`2026-12-06-ui-lint-golden-diff-example.png` is the diff image from a deliberately perturbed
`hat_icon` shot (a magenta box painted over the action bar): 2.60% differing, MISMATCH.
