extends RefCounted

## Presentation only. A signature identifies a place or faction, independently
## of learned words, current seats, and what the player can measure.
const Glyphs = preload("res://Core/Story/GlyphLanguage.gd")

## Explicit ordered registry IDs. Factions and their identically named home
## graphs share a row. The separate neighborhood graphs have their own rows.
## TwofacedTide and BrittleDawn both run Phases. Solar distinguishes the latter.
const SIGNATURES := {
	"Black Horizon": "🕳|🪐",
	"Bone Merchants": "🦴|💰",
	"Brotherhood of Ash": "⚔|🧯",
	"Carrion Throne": "🦅|🩸",
	"Cartographers": "🧭|📍",
	"Cartographers of the Impossible": "🗺|🧭",
	"Celestial Archons": "🔥|💧",
	"Children of the Ember": "✊|🚩",
	"Chop Docs": "💉|🦴",
	"Chorus of Oblivion": "🎶|🔔",
	"Chronicle Keepers": "🕰|🪦",
	"Clan of the Hidden Root": "🌱|⛏",
	"Cult of the Drowned Star": "⭐|🕳",
	"Debt Wardens": "💸|⛓",
	"Engram Freighters": "📡|📶",
	"Fencebreakers": "🪓|🔥",
	"Flesh Architects": "🫀|🧬",
	"Gearwright Circle": "⚙|🔩",
	"Granary Guilds": "🌱|💰",
	"Hearth Keepers": "🔥|❄",
	"Hearth Witches": "🫖|🥣",
	"Helix Conservatory": "🧬|🧫",
	"House of Thorns": "🍷|🌹",
	"Ink Wardens": "📜|🖋",
	"Iron Confessors": "🧘|📿",
	"Iron Shepherds": "⚔|🛡",
	"Irrigation Jury": "💧|⚖",
	"Keepers of Silence": "🔇|🤫",
	"Kilowatt Collective": "🔋|⚙",
	"Knot-Shriners": "🧵|🪡",
	"Lantern Cant": "🏮|🕯",
	"Laughing Court": "🎭|💃",
	"Ledger Bailiffs": "💰|⚖",
	"Locusts": "🦗|🐜",
	"Loom Priests": "🪢|🪡",
	"Market Spirits": "🐂|🐻",
	"Measure Scribes": "📘|📐",
	"Memory Merchants": "📼|🧩",
	"Memory Weavers": "🫥|🪦",
	"Millwright's Union": "👥|🍞",
	"Monolith Masons": "🧱|🏛",
	"Mossline Brokers": "🌿|🦠",
	"Mycelial Web": "🌙|🍄",
	"Nexus Wardens": "🚪|🗝",
	"Obsidian Will": "⛓|🪨",
	"Order of the Crimson Scale": "⚔|💱",
	"Pack Lords": "🐺|🦌",
	"Plague Vectors": "🦠|🩸",
	"Pollinator Guild": "🐝|🌿",
	"Quarantine Sealwrights": "🩺|🚫",
	"Quay Rooks": "⚓|🪝",
	"Reality Midwives": "🍼|✨",
	"Relay Lattice": "🧩|🗺",
	"Resonance Dancers": "💃|🎼",
	"Rocketwright Institute": "🚀|⚙",
	"Rose Wardens": "🌹|🥀",
	"Sacred Flame Keepers": "🕯|🔥",
	"Salt Scribes": "🐚|🧂",
	"Salt-Runners": "🛶|💧",
	"Scythe Provosts": "🏇|🌱",
	"Seamstress Syndicate": "🧵|🧶",
	"Seedvault Curators": "🧪|🧬",
	"Star-Charter Enclave": "🔭|📡",
	"Starforge Reliquary": "☀|⚙",
	"Station Lords": "🚀|💰",
	"Swift Herd": "🐇|🦌",
	"Symphony Smiths": "🎵|🔊",
	"Syndicate of Glass": "🪞|🔍",
	"Terrarium Collective": "🫙|♻",
	"House Adamant": "💎|💍",
	"The Indelible Precept": "📜|⚖",
	"The Liminal Osmosis": "📻|📶",
	"The Liminal Taper": "🕯|🧵",
	"The Opalescent Hegemon": "🔭|⚫",
	"The Scavenged Psithurism": "🧤|🌾",
	"The Sovereign Ukase": "💊|📦",
	"The Submersed": "🌊|🐠",
	"The Vitreous Scrutiny": "📐|🧮",
	"Tinker Team": "🪛|🧰",
	"Umbra Exchange": "🗝|💰",
	"Veiled Sisters": "🪞|👤",
	"Verdant Pulse": "🌱|🌿",
	"Void Emperors": "⚫|⚜",
	"Void Serfs": "👥|⛓",
	"Void Troubadours": "🎸|🎼",
	"Volcanic Foundry": "🌋|🔥",
	"Vortex Readers": "🌀|🐙",
	"Wildfire": "🔥|🍂",
	"Yeast Prophets": "🍞|💨",
	"Forgewright Union": "🔥|🪨",
	"Lamplighters": "🌉|🔥",
	"Timekeepers": "⌛|⏳",
	"Prismatic Cascade": "🌟|🌈",
	"Phase Keepers": "🌙|🍂",
	"Archivists": "📕|🔑",
	"CycleKeepers": "🐛|🦋",
	"The Demos": "👥|🌾",
	"Salt Runners": "🧂|🛶",
	"Sunlit Canopy": "🟡|🔻",
	"Twilight Recyclers": "🦠|💀",
	"Toxic Abyss": "☠|🧪",

	# Places
	"BioticFlux": "🌾|🍄",
	"CyberDebtMegacity": "👥|💰",
	"EchoingChasm": "🔇|🌑",
	"FungalNetworks": "🍄|💀",
	"HorizonFracture": "🕳|🌠",
	"StarterForest": "🍂|🌿",
	"StellarForges": "🚀|⚡",
	"Village": "⚙|💨",
	"VolcanicWorlds": "🌫|🪨",
	"TidalPools": "🪸|🦀",
	"BureaucraticAbyss": "🗃|♟",
	"GildedRot": "⚜|🩸",
	"BroadcastTower": "🎵|🧩",
	"SatelliteGraveyard": "🛰|⭐",
	"Clinic": "💉|💊",
	"Workshop": "🔧|🔨",
	"ScrapYard": "🧤|🗑",
	"MarketDistrict": "📦|🏷",
	"TradingFloor": "📊|💱",
	"WeaversLoft": "👘|🧷",
	"BindingCircle": "🪢|📿",
	"MeditationGarden": "🧘|🕯",
	"OccultSanctum": "🕯|⚱",
	"ShrineOfAshes": "📿|💀",
	"PastoralCommons": "🐺|🐑",
	"Apiary": "🐝|🫙",
	"Harbor": "🪣|🪨",
	"FreshwaterSpring": "💧|🌊",
	"Battlefield": "💥|🩸",
	"RevolutionSquare": "📜|🗣",
	"OrbitalStrike": "🛸|💥",
	"Archives": "📒|📋",
	"AbandonedQuarter": "🏺|🪨",
	"ForgottenCastle": "🏰|📜",
	"DemolitionSite": "🧨|💥",
	"Woodlot": "🌲|🪵",
	"MirrorChamber": "🕯|🌑",
	"TrappersCamp": "🪤|🪝",
	"EnforcementPost": "🚔|🔓",
	"PowerStation": "🔌|⚡",
	"MagneticAnomaly": "🧲|⚡",
	"AntimatterFoundry": "⚫|✨",
	"ColdLab": "❄|⚙",
	"BloodLedger": "📜|💰",
	"StellarSeed": "🌠|🛰",
	"AshPatch": "🔥|⚫",
	"ThePrecession": "⚫|⭐",
	"WeaversCant": "🧿|🪢",
	"ResonanceHall": "🩰|🎸",
	"NullingChamber": "⚫|📍",
	"Lanternfall": "🌉|🪔",
	"ZenoLatch": "🪔|📯",
	"WheelOfHours": "⏳|🕰",
	"LaserGlint": "✨|🌈",
	"TwofacedTide": "🌕|🌘",
	"BrittleDawn": "☀|🌙",
	"MnemonicHive": "📗|📓",
	"MothGarden": "🦋|🌸",
	"SporeLibrary": "🌰|🫚",
	"HearthKeepers": "🍞|👥",
	"VolcanicFoundry": "🪨|💎",
	"SaltRunners": "🧂|🔓",
	"QuayRooks": "🚢|⚓",
	"IrrigationJury": "⚖|🌱",
	"The Gilded Legacy": "💎|⛏",
	"Wildwood": "🌱|🌲",
	"EukaryoticEucharist": "🌿|🍂",
}


static func signature_id(identity: String) -> String:
	return str(SIGNATURES.get("The Demos" if identity == "TheDemos" else identity, ""))


static func faction_label(faction: String) -> String:
	var poles := signature_id(faction).split("|")
	if poles.size() != 2:
		return faction
	return '%s "%s%s"' % [faction, poles[1], poles[0]]


static func key(north: String, south: String) -> String:
	return Glyphs.canonical(north) + "|" + Glyphs.canonical(south)


## The registry also accepts reversed legacy saves. A display name requires
## the actual ordered word, even when its reverse is the only known word.
static func record(north: String, south: String, registry = null) -> Dictionary:
	var n := Glyphs.canonical(north)
	var s := Glyphs.canonical(south)
	if n == "" or s == "":
		return {}
	if registry == null:
		var tree := Engine.get_main_loop() as SceneTree
		registry = tree.root.get_node_or_null("IconRegistry") if tree and tree.root else null
	if registry == null or not registry.has_method("find_icon_by_pair"):
		return {}
	var word: Dictionary = registry.find_icon_by_pair(n, s)
	if word.get("anonymous", false) or key(str(word.get("pole_0", "")), str(word.get("pole_1", ""))) != n + "|" + s:
		return {}
	return word


static func english(north: String, south: String) -> String:
	return str(record(north, south).get("name", "")).trim_prefix("Axis_").replace("_", " ")


static func label(north: String, south: String, dark := false) -> String:
	var pair := north + south + ("?" if dark else "")
	var word := english(north, south)
	return pair if word.is_empty() else pair + "  " + word
