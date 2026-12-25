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
				"note": "_apply_force_layout: a lit register (attended, struck or not) is a node of the graph; an unattended (`?`) or empty plot is not, and sits at its own slot on the shelf row (FieldForceLayout.shelf_position), drawn as the fog ball it is with no dot and no cage. The place says only that the plot is not attended"},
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
				"note": "_update_cage: three thin great circles (XY, YZ, ZX) fixed to a LIT bubble; the circles are a constant frame, their alpha is ask (binary entropy, bits): brighter the more uncertain. Not drawn for an unattended plot, nor for the focused or checked one (the dial replaces them)"},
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
	# field of the record, and no two marks read one field on this surface). Registered so
	# far: the Arc page (Core/Story/ArcPage.gd, Core/Story/ChargeGlyph.gd), the standings
	# lines on Self, and the Deals page (UI/Overlays/QuestBoard.gd, drawn by GlyphPage).
	"menus": {
		"file": "UI/Widgets/GlyphPage.gd",
		"gate": "lit",
		"marks": [
			{"name": "arc scope", "field": "",
				"source": "the arc's title and the glyphs its charges name (CampaignRuntime.arc), as a ledger scope line",
				"note": "ArcPage.build: the section header; indented one › for each place below the graph you stand in"},
			{"name": "step position", "field": "",
				"source": "the open step over the arc's steps (CampaignRuntime.arc_of / arc), written n/N",
				"note": "ArcPage.build: the note beside the section header: the arc's place as a path, then n/N"},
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
				"source": "the predicate's verdict (met / not met / unread) and the quest's status (offered, held)",
				"note": "the traffic light closing a line; a click on it accepts an offer or goes to the work"},
			{"name": "standing count", "field": "",
				"source": "farm.faction_standings: the six channels of a faction's FactionStanding, in hundredths",
				"note": "ChargeGlyph.standing_line: the Self tab's ledger lines"},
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
