extends RefCounted

## ProjectionTable — which on-screen mark reads which GlyphReading field.
##
## Pure const data. The rule it makes checkable (tests/test_projection_table.py):
## a mark on screen is one field of the GlyphReading record, and each field has
## one mark per surface. Where today's screen breaks the rule the table says so
## with `duplicate_of`, so the duplicates are findings that later work retires,
## not hidden.
##
## This table describes the screen AS IT IS ON MAIN, not as it should be.
##
## Mark entry:
##   name          unique within the surface
##   field         the GlyphReading field the mark mainly reads, or "" when it
##                 reads something that is not in the record
##   source        what a field-less mark reads instead (required when field == "")
##   also          other record fields the same mark reads (optional)
##   duplicate_of  {field: mark name} for every field this mark reads that an
##                 EARLIER mark on the surface already reads (optional)
##   note          where the code reads it (optional)
##
## Surface entry:
##   gate    the one field that decides whether the register's marks draw at all
##   marks   the marks, in code order

const SURFACES := {
	"field3d": {
		"file": "Core/Visualization/QuantumField3D.gd",
		"gate": "lit",
		"marks": [
			{"name": "ball", "field": "r", "also": ["lit"],
				"note": "_tick_field scales the ball to r_bloch; _set_bubble_revealed tints it fog or biome by revealed"},
			{"name": "halo", "field": "",
				"source": "vocabulary tier: ProbeActions.vocabulary_tier over the farm's incorporated icons",
				"note": "_apply_known_glow"},
			{"name": "equator torus", "field": "",
				"source": "constant reference circle (|r| = 1); no data. Dims with the terminal's lit flag, not the record's",
				"note": "_spawn, _update_attention_visual"},
			{"name": "axis line", "field": "",
				"source": "constant measurement axis; no data. Dims with the terminal's lit flag",
				"note": "_spawn"},
			{"name": "ripeness torus", "field": "ask",
				"note": "scale = VisualizationConstants.ripeness(p0, p1), which is the binary entropy of p0/(p0+p1) in bits: GlyphLanguage.ask_probability by another name"},
			{"name": "phase light", "field": "phi", "also": ["r", "theta"],
				"duplicate_of": {"r": "ball"},
				"note": "_update_bloch_lights: rides the equator at phi, alpha = r * |sin theta|"},
			{"name": "state dot", "field": "theta", "also": ["r", "phi"],
				"duplicate_of": {"theta": "phase light", "r": "ball", "phi": "phase light"},
				"note": "_tick_field: positioned at the Bloch vector (theta, phi) * r"},
			{"name": "pole sprites", "field": "poles",
				"note": "north and south emoji sprites (_pole_sprite); both always drawn, dimmed by the terminal's lit flag"},
			{"name": "focus reticle", "field": "",
				"source": "the player's focused plot (farm selection), not a register reading",
				"note": "_paint_camera_reticle, gold circle with a pulse"},
			{"name": "checked circle", "field": "",
				"source": "the multi-select checkbox set (selected_plot_positions)",
				"note": "_paint_camera_reticle, cyan circle"},
			{"name": "fog circle", "field": "",
				"source": "the plot has no register at all (empty ground), so there is no record to read",
				"note": "_paint_camera_reticle, for plots without a reg"},
			{"name": "selection light", "field": "phi", "also": ["r", "theta"],
				"duplicate_of": {"phi": "phase light", "r": "ball", "theta": "phase light"},
				"note": "_paint_selection_light: the Bloch vector projected onto the camera plane"},
			{"name": "slot letter", "field": "lit",
				"duplicate_of": {"lit": "ball"},
				"note": "_spawn_slot_label: the select key, drawn only on a register that is not lit (the letter itself is the slot key, not data)"},
			{"name": "bank badge", "field": "",
				"source": "the terminal's banked inventory (terminal_pool.get_terminal_for_register(...).banked_totals())",
				"note": "_update_bank_badge: up to three emoji with counts"},
		],
	},
	# The menus surface (docs/GLYPH_LANGUAGE.md §12 to §16, UI/Widgets/GlyphLine.gd): a menu
	# line is one sentence of the glyph language, and the same rule holds (a mark names one
	# field of the record, and no two marks read one field on this surface). Registered so
	# far: the Arc page (Core/Story/ArcPage.gd, Core/Story/ChargeGlyph.gd) and the standings
	# lines on Self.
	"menus": {
		"file": "UI/Widgets/GlyphPage.gd",
		"gate": "lit",
		"marks": [
			{"name": "arc scope", "field": "",
				"source": "the arc's title and the glyphs its charges name (CampaignRuntime.arc), as a ledger scope line",
				"note": "ArcPage.build: the section header; indented with a bracket for each parent arc"},
			{"name": "step position", "field": "",
				"source": "the open step over the arc's steps (CampaignRuntime.arc_of / arc), written n/N",
				"note": "ArcPage.build: the note beside the section header"},
			{"name": "predicate bra", "field": "ask",
				"note": "ChargeGlyph.line: the threshold a quantum predicate asks of a biome, as a bra clause"},
			{"name": "predicate reading", "field": "p",
				"note": "ChargeGlyph.line: the live population the bra is read against, a forecast when the predicate asks for one"},
			{"name": "dark reading", "field": "lit",
				"note": "ChargeGlyph.line: an unmeasured reading is a dark ? in the number's place, never a zero"},
			{"name": "ledger count", "field": "",
				"source": "the quest manager's own tallies (berries, atoms, gates, standing, ...) in hundredths where fractional",
				"note": "ChargeGlyph.line: a scalar the world keeps as a count, one glyph x n against the count asked"},
			{"name": "charge light", "field": "",
				"source": "the predicate's verdict (met / not met / unread) and the quest's status (held, ready)",
				"note": "the traffic light closing a line; a click on it accepts, claims or goes to the work"},
			{"name": "standing count", "field": "",
				"source": "farm.faction_standings: the six channels of a faction's FactionStanding, in hundredths",
				"note": "ChargeGlyph.standing_line: the Self tab's ledger lines"},
		],
	},
}
