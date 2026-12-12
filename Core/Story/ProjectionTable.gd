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
	# field of the record, and no two marks read one field on this surface). The Deals page
	# (UI/Overlays/QuestBoard.gd, drawn by GlyphPage) registers its marks here.
	"menus": {
		"file": "UI/Widgets/GlyphPage.gd",
		"gate": "lit",
		"marks": [
			{"name": "issuer scope", "field": "",
				"source": "the offering faction and the pole pairs of its stalls (GlyphLanguage.faction_scope): a ledger name, not a register reading",
				"note": "QuestBoard._issuer_scope, one section per issuer"},
			{"name": "operator", "field": "",
				"source": "the deal record's pay and ask (Deal.operator_text): what you hand over and what you receive, not a register reading",
				"note": "QuestBoard._deal_line_text"},
			{"name": "forecast tilde", "field": "",
				"source": "whether the ask is a live quote (MarketLattice.requote moves it) or a settled one (locked, or a table price)",
				"note": "Deal.operator_text(forecast): ~ after the ask digits"},
			{"name": "moved arrow", "field": "news",
				"note": "QuestBoard._news_of: relative entropy of the quote's marginal now from when you last looked, shown as a count with the arrow"},
			{"name": "owed counts", "field": "",
				"source": "the pieces of a held deal still undelivered (Deal.pieces_left)",
				"note": "QuestBoard._deal_line_text: the count clause after the operator"},
			{"name": "wallet light", "field": "",
				"source": "whether the wallet covers a piece of a held deal (GlyphLanguage.light)",
				"note": "QuestBoard._deal_line_text, ContractChip.deal_text"},
			{"name": "lit row tint", "field": "",
				"source": "the row is a held deal; a locked quote is tinted cool (GlyphPage row marks)",
				"note": "GlyphPage._draw"},
		],
	},
}
