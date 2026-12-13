extends RefCounted

## ProjectionTable — which on-screen mark reads which GlyphReading field.
##
## Pure const data. The rule it makes checkable (tests/test_projection_table.py):
## a mark on screen is one field of the GlyphReading record, and each field has
## one mark per surface. Where today's screen breaks the rule the table says so
## with `duplicate_of`, so the duplicates are findings that later work retires,
## not hidden.
##
## This table describes the screen as the code draws it now.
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
			{"name": "ball", "field": "r", "also": ["p"],
				"note": "_smooth_bloch scales the ball to p * r, ONE derived quantity (the leading pole's probability times the Bloch length: monotone in both, clamped to [FieldForceLayout.BODY_FLOOR, 1] so the body never stops being the cage's object); _set_bubble_revealed tints it fog or biome by revealed. The force graph packs bodies at this same size"},
			{"name": "shelf", "field": "lit",
				"note": "_apply_force_layout: a lit register is a node of the graph; a dark (`?`), unattended or empty plot is not, and sits at its own slot on the shelf row (FieldForceLayout.shelf_position), drawn as the fog ball it is with no dot and no cage. The place says only that the plot is not lit"},
			{"name": "centrality", "field": "target",
				"note": "FieldForceLayout: a pull to the middle proportional to the share of the biome's forecast attractor (target~) the register's leading pole carries; no forecast reads as one half. What dominates sits central"},
			{"name": "tie distance", "field": "ties",
				"note": "FieldForceLayout: a spring per tie whose rest length falls as the mutual information (bits) rises, its strength rising with it; a Bell pair sits together, independent registers drift apart"},
			{"name": "agitation", "field": "news",
				"note": "FieldForceLayout: a force of size news, turning with the Bloch phase; a settled register sits still, a certainty breaking moves. _read_bubble keeps the field's own last-shown p0"},
			{"name": "halo", "field": "",
				"source": "vocabulary tier: ProbeActions.vocabulary_tier over the farm's incorporated icons",
				"note": "_apply_known_glow"},
			{"name": "cage rings", "field": "ask",
				"note": "_update_cage: three thin great circles (XY, YZ, ZX) fixed to a LIT bubble; the circles are a constant frame, their alpha is ask (binary entropy, bits): brighter the more uncertain. Not drawn for a dark plot, nor for the focused or checked one (the dial replaces them)"},
			{"name": "cage bars", "field": "theta", "also": ["phi"],
				"note": "_update_cage: one bar per ring, the Bloch vector (from the GlyphReading record) projected onto the ring's plane: bar angle = direction in the plane, bar length = projected radius (r shows through the length; the ball is the mark that reads r). On the focused or checked dial the same bar is the vector projected onto the camera plane (_paint_selection_light)"},
			{"name": "state dot", "field": "",
				"source": "the point the ball's radius r and the cage bars' direction (theta, phi) define together: no field of its own",
				"note": "_tick_field: positioned at _bloch_vector(record) * R. Drawn after its bubble's pole emoji (#302)"},
			{"name": "pole sprites", "field": "poles",
				"note": "north and south emoji sprites (_pole_sprite); both always drawn, dimmed by the terminal's lit flag"},
			{"name": "focus dial", "field": "",
				"source": "the player's focused plot (farm selection), not a register reading",
				"note": "_paint_camera_reticle: the cage collapsed to one gold ring facing the camera, with a pulse; it and its bar glow"},
			{"name": "checked dial", "field": "",
				"source": "the multi-select checkbox set (selected_plot_positions)",
				"note": "_paint_camera_reticle: the same dial in cyan; it and its bar glow while multi-select is live (UIContextController pushes VerbGrammar.is_multi_live)"},
			{"name": "fog circle", "field": "",
				"source": "the plot has no register at all (empty ground), so there is no record to read",
				"note": "_paint_camera_reticle, for plots without a reg"},
			{"name": "slot letter", "field": "lit",
				"duplicate_of": {"lit": "shelf"},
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
