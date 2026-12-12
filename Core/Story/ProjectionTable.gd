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
	# line is one sentence of the glyph language. Empty on purpose: later PRs register the
	# marks of each menu here, and the same rule holds (a mark names one field of the
	# record, and no two marks read one field on this surface).
	"menus": {
		"file": "UI/Widgets/GlyphPage.gd",
		"gate": "lit",
		"marks": [],
	},
	# The action chips (Q E R F): each verb as a bra-ket operator over the selected plot's
	# poles, its cost as counts with the number above the emoji (Core/Story/VerbGlyph.gd,
	# UI/Widgets/ActionPreviewRow.gd). The gate is `poles`: with no plot selected the
	# operator is written over ❓ and reads dim.
	"action_chips": {
		"file": "UI/Widgets/ActionPreviewRow.gd",
		"gate": "poles",
		"marks": [
			{"name": "key", "field": "",
				"source": "the chip's fixed slot (Q, E, R or F); no data",
				"note": "_create_action_button: the [Q] in the label"},
			{"name": "operator poles", "field": "poles",
				"note": "glyph_tokens: the selected plot's north and south emoji, written into the operator by VerbGlyph.operator_text"},
			{"name": "operator verb", "field": "",
				"source": "VerbGlyph.TABLE: the shape (projector, gather, superposition, edge) of the verb the chip's action names in ToolConfig",
				"note": "VerbGlyph.operator_text; a non-operator verb draws no operator"},
			{"name": "gather yield", "field": "",
				"source": "the selected plot's terminal bank (terminal.banked_totals()): what Gather would credit",
				"note": "UIContextController._chip_bank, written as counts on the result side"},
			{"name": "cost counts", "field": "",
				"source": "the cost the chip projection carries, annotated from ActionCostRuntime (ChipResolverRegistry.annotate_cost): the price the action charges",
				"note": "VerbGlyph.cost_text; number above the emoji"},
		],
	},
	# The wallet (ResourcePanel): each resource one count token, number above its emoji.
	"wallet": {
		"file": "UI/Widgets/ResourcePanel.gd",
		"gate": "lit",
		"marks": [
			{"name": "balance count", "field": "",
				"source": "the economy's emoji_credits balance, via resource_changed (a tally, not a reading of any register)",
				"note": "_update_display: one GlyphLine count token per positive balance"},
		],
	},
}
