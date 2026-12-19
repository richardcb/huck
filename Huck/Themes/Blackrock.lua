local MEDIA = "Interface\\AddOns\\Huck\\Media\\Blackrock\\"

local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

local SCRIM_TOP = Hex(20, 14, 13, 0.08)
local SCRIM_BOT = Hex(14, 10, 9, 0.16)

local Blackrock = {
	id = "blackrock",
	name = "Blackrock Forge",
	shortName = "Blackrock",
	description = "Hammered Dark Iron magma-seamed rails, molten foundry vista, soot-basalt wells, riveted anvil ornament, furnace glow, and rising embers.",
	MEDIA = MEDIA,
	TEXTURES = {
		Floor = MEDIA .. "Floor",
		Banner = MEDIA .. "Banner",
		Corner = MEDIA .. "Corner",
		RailH = MEDIA .. "RailH",
		RailBot = MEDIA .. "RailBot",
		RailV = MEDIA .. "RailV",
		RailR = MEDIA .. "RailR",
		RowCue = MEDIA .. "RowCue",
	},
	motion = {
		label = "Furnace Glow + Embers",
		tooltip = "Molten furnace light sweeps, forge-smoke shadows, and rising embers behind Blackrock Forge wells.",
		mode = "rise",
		tumble = false,
		pulseAlpha = true,
		speedScale = 1.1,
		sizeScale = 0.95,
		light = {
			shaftColor = Rgb(255, 146, 62),
			shaftAlpha = 0.30,
			shadowColor = Rgb(20, 10, 8),
			shadowAlpha = 0.30,
			driftSpeed = 0.040,
		},
		textures = {
			MEDIA .. "Particle1",
			MEDIA .. "Particle2",
		},
	},
	tokens = {
		WINDOW = Hex(18, 13, 12, 1),
		CARD = Hex(30, 23, 21, 0.48),
		WELL = Hex(24, 19, 18, 0.44),
		CHROME_HEADER = Hex(59, 40, 34, 0.96),
		CHROME_HEADER_BOT = Hex(38, 25, 21, 0.96),
		CHROME_FRAME = Hex(74, 46, 36, 1),
		BORDER_FRAME = Hex(184, 107, 59, 1),
		BORDER = Hex(98, 66, 52, 1),
		BORDER_SUBTLE = Hex(64, 44, 38, 0.92),

		ACCENT = Rgb(255, 184, 77),
		BRASS = Rgb(184, 107, 59),
		LEAF_ACCENT = Rgb(255, 138, 48),
		LEAF_FOCUS = Rgb(255, 138, 48),
		TEXT = Rgb(246, 236, 226),
		TEXT_SECONDARY = Rgb(206, 184, 170),
		MUTED = Rgb(150, 128, 118),

		POSITIVE = Rgb(82, 201, 138),
		NEGATIVE = Rgb(229, 115, 92),
		WARNING = Rgb(230, 174, 69),
		INFO = Rgb(105, 171, 232),

		NET_LINE = Rgb(255, 184, 77),
		GOLD_LINE = Rgb(255, 138, 48),
		CHART_GRID = Hex(64, 44, 38, 0.9),
		CHART_BAND = Hex(22, 16, 15, 0.78),

		CASH_COL = Rgb(255, 184, 77),
		BAGS_COL = Rgb(105, 171, 232),
		BANK_COL = Rgb(82, 201, 138),
		GEAR_COL = Rgb(184, 94, 232),

		IN_BAR = Rgb(82, 201, 138),
		OUT_BAR = Rgb(229, 115, 92),
		UNKNOWN_BAR = Rgb(181, 101, 82),

		XP_FILL = Rgb(255, 138, 48),
		RESTED_FILL = Rgb(105, 171, 232),

		CHIP = Hex(46, 31, 26, 0.95),
		CHIP_HOVER = Hex(66, 44, 36, 1),
		CHIP_ON = Hex(76, 42, 24, 1),
		TRACK = Hex(18, 13, 12, 0.92),
		BAR_TRACK = Hex(36, 25, 22, 0.95),

		INPUT_BG = Hex(18, 13, 12, 0.82),
		INPUT_BORDER = Hex(98, 66, 52, 1),
		INPUT_FOCUS = Hex(255, 138, 48, 1),

		SCROLL_TRACK = Hex(14, 10, 9, 0.94),
		SCROLL_THUMB = Hex(184, 107, 59, 1),
		SCROLL_THUMB_HOVER = Hex(232, 144, 74, 1),

		TAB_ACTIVE = Hex(76, 46, 30, 1),
		TAB_ACTIVE_BOT = Hex(44, 26, 18, 1),
		TAB_HOVER = Hex(58, 38, 30, 1),

		ROW_BG = Hex(24, 19, 18, 0.58),
		ROW_ALT = Hex(29, 22, 20, 0.62),
		ROW_HOVER = Hex(52, 32, 24, 0.72),
		ROW_SELECTED = Hex(64, 38, 26, 0.78),
		ROW_BORDER_HOVER = Hex(255, 138, 48, 1),

		BTN_PRIMARY = Hex(116, 58, 24, 1),
		BTN_PRIMARY_HOVER = Hex(146, 74, 30, 1),
		BTN_PRIMARY_PRESSED = Hex(80, 38, 16, 1),
		BTN_PRIMARY_BORDER = Hex(214, 126, 58, 1),
		BTN_PRIMARY_BORDER_HOVER = Hex(255, 184, 77, 1),
		BTN_PRIMARY_TEXT = Rgb(255, 240, 212),
		BTN_PRIMARY_TEXT_HOVER = Rgb(255, 248, 228),
		BTN_PRIMARY_HILITE = Hex(172, 96, 44, 0.72),

		BTN_SECONDARY = Hex(48, 33, 28, 0.96),
		BTN_SECONDARY_HOVER = Hex(66, 46, 38, 1),
		BTN_SECONDARY_PRESSED = Hex(34, 23, 20, 1),
		BTN_SECONDARY_BORDER = Hex(116, 78, 60, 1),
		BTN_SECONDARY_BORDER_HOVER = Hex(255, 138, 48, 1),
		BTN_SECONDARY_TEXT = Rgb(236, 220, 208),
		BTN_SECONDARY_TEXT_HOVER = Rgb(252, 242, 232),
		BTN_SECONDARY_HILITE = Hex(88, 60, 48, 0.7),

		BTN_DANGER = Hex(76, 30, 24, 1),
		BTN_DANGER_HOVER = Hex(124, 44, 32, 1),
		BTN_DANGER_PRESSED = Hex(86, 24, 18, 1),
		BTN_DANGER_BORDER = Hex(142, 68, 52, 1),
		BTN_DANGER_BORDER_HOVER = Hex(242, 118, 92, 1),
		BTN_DANGER_TEXT = Rgb(242, 214, 202),
		BTN_DANGER_TEXT_HOVER = Rgb(255, 241, 212),
		BTN_DANGER_HILITE = Hex(144, 68, 52, 0.6),

		BTN_DISABLED = Hex(28, 21, 19, 0.72),
		BTN_DISABLED_BORDER = Hex(58, 44, 38, 0.72),
		BTN_DISABLED_TEXT = Rgb(128, 112, 104),

		PILL_LIVE_BG = Hex(22, 40, 28, 0.95),
		PILL_LIVE_TEXT = Rgb(184, 232, 205),
		PILL_CACHED_BG = Hex(46, 34, 18, 0.95),
		PILL_CACHED_TEXT = Rgb(244, 214, 152),
		PILL_STALE_BG = Hex(52, 24, 20, 0.95),
		PILL_STALE_TEXT = Rgb(248, 182, 168),
		PILL_MUTED_BG = Hex(32, 24, 22, 0.92),
		PILL_MUTED_TEXT = Rgb(206, 184, 170),

		TAG_BG = Hex(32, 24, 22, 0.92),
		TAG_TEXT = Rgb(206, 184, 170),
		TAG_BORDER = Hex(76, 54, 44, 1),

		VERDICT_DE_FG = Rgb(184, 94, 232),
		VERDICT_DE_BG = Hex(37, 22, 46, 0.95),
		VERDICT_DE_BORDER = Hex(104, 56, 130, 1),

		VERDICT_AH_FG = Rgb(105, 171, 232),
		VERDICT_AH_BG = Hex(20, 34, 48, 0.95),
		VERDICT_AH_BORDER = Hex(53, 97, 138, 1),

		VERDICT_VENDOR_FG = Rgb(230, 174, 69),
		VERDICT_VENDOR_BG = Hex(46, 33, 18, 0.95),
		VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1),

		VERDICT_KEEP_FG = Rgb(206, 184, 170),
		VERDICT_KEEP_BG = Hex(38, 28, 25, 0.95),
		VERDICT_KEEP_BORDER = Hex(92, 64, 52, 1),

		CONF_HIGH_FG = Rgb(82, 201, 138),
		CONF_HIGH_BG = Hex(22, 38, 27, 0.95),
		CONF_HIGH_BORDER = Hex(45, 89, 62, 1),

		CONF_MED_FG = Rgb(105, 171, 232),
		CONF_MED_BG = Hex(20, 34, 48, 0.95),
		CONF_MED_BORDER = Hex(47, 84, 120, 1),

		CONF_UNKNOWN_FG = Rgb(150, 128, 118),
		CONF_UNKNOWN_BG = Hex(32, 24, 22, 0.95),
		CONF_UNKNOWN_BORDER = Hex(76, 54, 44, 1),

		QUALITY = {
			[0] = Rgb(157, 157, 157),
			[1] = Rgb(244, 237, 226),
			[2] = Rgb(46, 230, 64),
			[3] = Rgb(51, 145, 235),
			[4] = Rgb(184, 94, 232),
			[5] = Rgb(255, 138, 31),
		},

		STANDING_COLOR = {
			[1] = Rgb(229, 82, 72),
			[2] = Rgb(229, 115, 92),
			[3] = Rgb(230, 148, 82),
			[4] = Rgb(230, 188, 90),
			[5] = Rgb(140, 206, 86),
			[6] = Rgb(105, 171, 232),
			[7] = Rgb(82, 190, 210),
			[8] = Rgb(82, 201, 138),
		},
	},
}

if HuckBiomeChrome ~= nil and type(HuckBiomeChrome.Attach) == "function" then
	HuckBiomeChrome.Attach(Blackrock, {
		chromeKey = "blackrockChrome",
		floor = Blackrock.TEXTURES.Floor,
		floorTile = MEDIA .. "FloorTile",
		banner = Blackrock.TEXTURES.Banner,
		corner = Blackrock.TEXTURES.Corner,
		cornerDecor = {
			topLeft = MEDIA .. "CornerTL",
			topRight = MEDIA .. "CornerTR",
			bottomLeft = MEDIA .. "CornerBL",
			bottomRight = MEDIA .. "CornerBR",
		},
		cornerDecorSizeMain = 240,
		cornerDecorSizeLive = 150,
		railH = Blackrock.TEXTURES.RailH,
		railBot = Blackrock.TEXTURES.RailBot,
		railV = Blackrock.TEXTURES.RailV,
		railR = Blackrock.TEXTURES.RailR,
		medallion = Blackrock.TEXTURES.RowCue,
		rowCue = Blackrock.TEXTURES.RowCue,
		railThicknessMain = 14,
		railOutsetMain = 5,
		railThicknessDrawer = 11,
		railOutsetDrawer = 4,
		railThicknessLive = 9,
		railOutsetLive = 3,
		medallionSizeMain = 34,
		medallionSizeDrawer = 28,
		medallionSizeLive = 20,
		cornerSizeMain = { 164, 141 },
		cornerOverhangMain = { 27, 17 },
		cornerSizeLive = { 100, 86 },
		cornerOverhangLive = { 16, 10 },
		scrimTop = SCRIM_TOP,
		scrimBot = SCRIM_BOT,
	})
end

if HuckTheme ~= nil and type(HuckTheme.RegisterTheme) == "function" then
	HuckTheme.RegisterTheme("blackrock", Blackrock)
end
