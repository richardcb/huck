local MEDIA = "Interface\\AddOns\\Huck\\Media\\Northrend\\"

local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

local SCRIM_TOP = Hex(12, 20, 30, 0.08)
local SCRIM_BOT = Hex(8, 14, 22, 0.16)

local Northrend = {
	id = "northrend",
	name = "Northrend Frost",
	shortName = "Northrend",
	description = "Frosted saronite relief rails, panoramic tundra vista, glacial slate wells, icicle rune-gem corner ornament, aurora shafts, and falling snow.",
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
		label = "Aurora Shafts + Snow",
		tooltip = "Sweeping aurora light shafts, glacial mist shadows, and drifting snow behind Northrend Frost wells.",
		mode = "fall",
		tumble = true,
		pulseAlpha = false,
		speedScale = 0.9,
		sizeScale = 0.95,
		light = {
			shaftColor = Rgb(140, 232, 245),
			shaftAlpha = 0.28,
			shadowColor = Rgb(10, 20, 34),
			shadowAlpha = 0.28,
			driftSpeed = 0.028,
		},
		textures = {
			MEDIA .. "Particle1",
			MEDIA .. "Particle2",
		},
	},
	tokens = {
		WINDOW = Hex(10, 16, 24, 1),
		CARD = Hex(18, 28, 40, 0.48),
		WELL = Hex(14, 22, 32, 0.44),
		CHROME_HEADER = Hex(31, 49, 69, 0.96),
		CHROME_HEADER_BOT = Hex(20, 32, 46, 0.96),
		CHROME_FRAME = Hex(38, 58, 82, 1),
		BORDER_FRAME = Hex(123, 166, 201, 1),
		BORDER = Hex(58, 86, 114, 1),
		BORDER_SUBTLE = Hex(38, 58, 78, 0.92),

		ACCENT = Rgb(203, 233, 250),
		BRASS = Rgb(123, 166, 201),
		LEAF_ACCENT = Rgb(108, 224, 255),
		LEAF_FOCUS = Rgb(108, 224, 255),
		TEXT = Rgb(240, 246, 252),
		TEXT_SECONDARY = Rgb(182, 202, 220),
		MUTED = Rgb(124, 148, 172),

		POSITIVE = Rgb(82, 201, 138),
		NEGATIVE = Rgb(229, 115, 92),
		WARNING = Rgb(230, 174, 69),
		INFO = Rgb(105, 171, 232),

		NET_LINE = Rgb(203, 233, 250),
		GOLD_LINE = Rgb(108, 224, 255),
		CHART_GRID = Hex(38, 58, 78, 0.9),
		CHART_BAND = Hex(14, 22, 34, 0.78),

		CASH_COL = Rgb(230, 188, 90),
		BAGS_COL = Rgb(108, 224, 255),
		BANK_COL = Rgb(82, 201, 138),
		GEAR_COL = Rgb(184, 94, 232),

		IN_BAR = Rgb(82, 201, 138),
		OUT_BAR = Rgb(229, 115, 92),
		UNKNOWN_BAR = Rgb(181, 101, 82),

		XP_FILL = Rgb(108, 224, 255),
		RESTED_FILL = Rgb(123, 166, 201),

		CHIP = Hex(24, 38, 54, 0.95),
		CHIP_HOVER = Hex(35, 55, 78, 1),
		CHIP_ON = Hex(28, 56, 76, 1),
		TRACK = Hex(10, 16, 24, 0.92),
		BAR_TRACK = Hex(22, 34, 48, 0.95),

		INPUT_BG = Hex(10, 16, 24, 0.82),
		INPUT_BORDER = Hex(58, 86, 114, 1),
		INPUT_FOCUS = Hex(108, 224, 255, 1),

		SCROLL_TRACK = Hex(9, 14, 20, 0.94),
		SCROLL_THUMB = Hex(96, 138, 174, 1),
		SCROLL_THUMB_HOVER = Hex(142, 190, 226, 1),

		TAB_ACTIVE = Hex(38, 62, 88, 1),
		TAB_ACTIVE_BOT = Hex(22, 36, 52, 1),
		TAB_HOVER = Hex(30, 48, 68, 1),

		ROW_BG = Hex(14, 22, 32, 0.58),
		ROW_ALT = Hex(18, 28, 40, 0.62),
		ROW_HOVER = Hex(24, 44, 62, 0.72),
		ROW_SELECTED = Hex(30, 56, 78, 0.78),
		ROW_BORDER_HOVER = Hex(108, 224, 255, 1),

		BTN_PRIMARY = Hex(42, 78, 112, 1),
		BTN_PRIMARY_HOVER = Hex(54, 98, 138, 1),
		BTN_PRIMARY_PRESSED = Hex(28, 52, 76, 1),
		BTN_PRIMARY_BORDER = Hex(123, 166, 201, 1),
		BTN_PRIMARY_BORDER_HOVER = Hex(108, 224, 255, 1),
		BTN_PRIMARY_TEXT = Rgb(238, 248, 255),
		BTN_PRIMARY_TEXT_HOVER = Rgb(246, 252, 255),
		BTN_PRIMARY_HILITE = Hex(108, 172, 218, 0.7),

		BTN_SECONDARY = Hex(24, 38, 54, 0.96),
		BTN_SECONDARY_HOVER = Hex(36, 56, 78, 1),
		BTN_SECONDARY_PRESSED = Hex(18, 28, 40, 1),
		BTN_SECONDARY_BORDER = Hex(74, 108, 140, 1),
		BTN_SECONDARY_BORDER_HOVER = Hex(108, 224, 255, 1),
		BTN_SECONDARY_TEXT = Rgb(216, 232, 246),
		BTN_SECONDARY_TEXT_HOVER = Rgb(240, 248, 255),
		BTN_SECONDARY_HILITE = Hex(62, 92, 120, 0.7),

		BTN_DANGER = Hex(66, 32, 34, 1),
		BTN_DANGER_HOVER = Hex(112, 44, 42, 1),
		BTN_DANGER_PRESSED = Hex(76, 26, 26, 1),
		BTN_DANGER_BORDER = Hex(126, 68, 66, 1),
		BTN_DANGER_BORDER_HOVER = Hex(229, 115, 92, 1),
		BTN_DANGER_TEXT = Rgb(238, 214, 210),
		BTN_DANGER_TEXT_HOVER = Rgb(255, 241, 226),
		BTN_DANGER_HILITE = Hex(132, 68, 64, 0.6),

		BTN_DISABLED = Hex(16, 24, 34, 0.72),
		BTN_DISABLED_BORDER = Hex(38, 54, 72, 0.72),
		BTN_DISABLED_TEXT = Rgb(104, 122, 142),

		PILL_LIVE_BG = Hex(20, 42, 34, 0.95),
		PILL_LIVE_TEXT = Rgb(184, 232, 205),
		PILL_CACHED_BG = Hex(38, 34, 22, 0.95),
		PILL_CACHED_TEXT = Rgb(240, 212, 155),
		PILL_STALE_BG = Hex(46, 25, 24, 0.95),
		PILL_STALE_TEXT = Rgb(245, 181, 168),
		PILL_MUTED_BG = Hex(20, 30, 44, 0.92),
		PILL_MUTED_TEXT = Rgb(182, 202, 220),

		TAG_BG = Hex(20, 30, 44, 0.92),
		TAG_TEXT = Rgb(182, 202, 220),
		TAG_BORDER = Hex(50, 74, 98, 1),

		VERDICT_DE_FG = Rgb(184, 94, 232),
		VERDICT_DE_BG = Hex(35, 22, 48, 0.95),
		VERDICT_DE_BORDER = Hex(104, 56, 130, 1),

		VERDICT_AH_FG = Rgb(105, 171, 232),
		VERDICT_AH_BG = Hex(18, 34, 52, 0.95),
		VERDICT_AH_BORDER = Hex(53, 97, 138, 1),

		VERDICT_VENDOR_FG = Rgb(230, 174, 69),
		VERDICT_VENDOR_BG = Hex(40, 33, 20, 0.95),
		VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1),

		VERDICT_KEEP_FG = Rgb(182, 202, 220),
		VERDICT_KEEP_BG = Hex(24, 34, 48, 0.95),
		VERDICT_KEEP_BORDER = Hex(58, 86, 114, 1),

		CONF_HIGH_FG = Rgb(82, 201, 138),
		CONF_HIGH_BG = Hex(20, 38, 30, 0.95),
		CONF_HIGH_BORDER = Hex(45, 89, 62, 1),

		CONF_MED_FG = Rgb(105, 171, 232),
		CONF_MED_BG = Hex(18, 34, 52, 0.95),
		CONF_MED_BORDER = Hex(47, 84, 120, 1),

		CONF_UNKNOWN_FG = Rgb(124, 148, 172),
		CONF_UNKNOWN_BG = Hex(20, 30, 44, 0.95),
		CONF_UNKNOWN_BORDER = Hex(50, 74, 98, 1),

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
	HuckBiomeChrome.Attach(Northrend, {
		chromeKey = "northrendChrome",
		floor = Northrend.TEXTURES.Floor,
		floorTile = MEDIA .. "FloorTile",
		banner = Northrend.TEXTURES.Banner,
		corner = Northrend.TEXTURES.Corner,
		cornerDecor = {
			topLeft = MEDIA .. "CornerTL",
			topRight = MEDIA .. "CornerTR",
			bottomLeft = MEDIA .. "CornerBL",
			bottomRight = MEDIA .. "CornerBR",
		},
		cornerDecorSizeMain = 240,
		cornerDecorSizeLive = 150,
		railH = Northrend.TEXTURES.RailH,
		railBot = Northrend.TEXTURES.RailBot,
		railV = Northrend.TEXTURES.RailV,
		railR = Northrend.TEXTURES.RailR,
		medallion = Northrend.TEXTURES.RowCue,
		rowCue = Northrend.TEXTURES.RowCue,
		railThicknessMain = 14,
		railOutsetMain = 5,
		railThicknessDrawer = 11,
		railOutsetDrawer = 4,
		railThicknessLive = 9,
		railOutsetLive = 3,
		medallionSizeMain = 34,
		medallionSizeDrawer = 28,
		medallionSizeLive = 20,
		cornerSizeMain = { 164, 147 },
		cornerOverhangMain = { 28, 18 },
		cornerSizeLive = { 100, 90 },
		cornerOverhangLive = { 17, 11 },
		scrimTop = SCRIM_TOP,
		scrimBot = SCRIM_BOT,
	})
end

if HuckTheme ~= nil and type(HuckTheme.RegisterTheme) == "function" then
	HuckTheme.RegisterTheme("northrend", Northrend)
end
