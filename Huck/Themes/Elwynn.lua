local MEDIA = "Interface\\AddOns\\Huck\\Media\\Elwynn\\"

local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

local SCRIM_TOP = Hex(18, 14, 9, 0.06)
local SCRIM_BOT = Hex(12, 10, 6, 0.14)

local Elwynn = {
	id = "elwynn",
	name = "Elwynn Woodland",
	shortName = "Elwynn Woods",
	description = "Carved oak framing, sunlit Elwynn clearing vista, luminous mossy oak floor, brass oak-leaf crests, sunbeams, and drifting leaves.",
	MEDIA = MEDIA,
	TEXTURES = {
		Floor = MEDIA .. "Floor",
		Banner = MEDIA .. "Banner",
		LeafHover = MEDIA .. "LeafHover",
		VineCorner = MEDIA .. "VineCorner",
		RailH = MEDIA .. "RailH",
		RailBot = MEDIA .. "RailBot",
		RailV = MEDIA .. "RailV",
		RailR = MEDIA .. "RailR",
		Medallion = MEDIA .. "Medallion",
	},
	motion = {
		label = "Light Shafts + Leaves",
		tooltip = "Sweeping sunlit rays, oak-canopy shadows, and drifting leaves behind Elwynn Woodland wells.",
		mode = "fall",
		tumble = true,
		pulseAlpha = false,
		light = {
			shaftColor = Rgb(255, 224, 140),
			shaftAlpha = 0.28,
			shadowColor = Rgb(18, 28, 12),
			shadowAlpha = 0.26,
			driftSpeed = 0.032,
		},
		textures = {
			MEDIA .. "Leaf1",
			MEDIA .. "Leaf2",
		},
	},
	tokens = {
		WINDOW = Hex(20, 17, 11, 1),
		CARD = Hex(26, 22, 14, 0.48),
		WELL = Hex(16, 14, 9, 0.44),
		CHROME_HEADER = Hex(64, 43, 23, 0.96),
		CHROME_HEADER_BOT = Hex(42, 28, 15, 0.96),
		CHROME_FRAME = Hex(92, 60, 32, 1),
		BORDER_FRAME = Hex(150, 111, 59, 1),
		BORDER = Hex(89, 74, 45, 1),
		BORDER_SUBTLE = Hex(61, 51, 31, 0.92),

		ACCENT = Rgb(230, 188, 90),
		BRASS = Rgb(184, 141, 62),
		LEAF_ACCENT = Rgb(122, 194, 83),
		LEAF_FOCUS = Rgb(157, 212, 90),
		TEXT = Rgb(244, 237, 226),
		TEXT_SECONDARY = Rgb(198, 184, 162),
		MUTED = Rgb(142, 127, 105),

		POSITIVE = Rgb(82, 201, 138),
		NEGATIVE = Rgb(229, 115, 92),
		WARNING = Rgb(230, 174, 69),
		INFO = Rgb(105, 171, 232),

		NET_LINE = Rgb(230, 188, 90),
		GOLD_LINE = Rgb(105, 171, 232),
		CHART_GRID = Hex(61, 51, 31, 0.9),
		CHART_BAND = Hex(22, 18, 11, 0.78),

		CASH_COL = Rgb(230, 188, 90),
		BAGS_COL = Rgb(105, 171, 232),
		BANK_COL = Rgb(82, 201, 138),
		GEAR_COL = Rgb(184, 94, 232),

		IN_BAR = Rgb(82, 201, 138),
		OUT_BAR = Rgb(229, 115, 92),
		UNKNOWN_BAR = Rgb(181, 101, 82),

		XP_FILL = Rgb(122, 194, 83),
		RESTED_FILL = Rgb(105, 171, 232),

		CHIP = Hex(46, 36, 22, 0.95),
		CHIP_HOVER = Hex(64, 51, 30, 1),
		CHIP_ON = Hex(46, 56, 28, 1),
		TRACK = Hex(16, 14, 9, 0.92),
		BAR_TRACK = Hex(34, 27, 17, 0.95),

		INPUT_BG = Hex(16, 14, 9, 0.82),
		INPUT_BORDER = Hex(89, 74, 45, 1),
		INPUT_FOCUS = Hex(157, 212, 90, 1),

		SCROLL_TRACK = Hex(13, 11, 7, 0.94),
		SCROLL_THUMB = Hex(184, 145, 67, 1),
		SCROLL_THUMB_HOVER = Hex(217, 174, 82, 1),

		TAB_ACTIVE = Hex(71, 59, 28, 1),
		TAB_ACTIVE_BOT = Hex(43, 36, 18, 1),
		TAB_HOVER = Hex(58, 45, 25, 1),

		ROW_BG = Hex(20, 17, 11, 0.58),
		ROW_ALT = Hex(24, 20, 13, 0.62),
		ROW_HOVER = Hex(36, 38, 22, 0.72),
		ROW_SELECTED = Hex(44, 48, 26, 0.78),
		ROW_BORDER_HOVER = Hex(157, 212, 90, 1),

		BTN_PRIMARY = Hex(102, 72, 29, 1),
		BTN_PRIMARY_HOVER = Hex(126, 90, 36, 1),
		BTN_PRIMARY_PRESSED = Hex(68, 46, 18, 1),
		BTN_PRIMARY_BORDER = Hex(217, 174, 82, 1),
		BTN_PRIMARY_BORDER_HOVER = Hex(242, 203, 107, 1),
		BTN_PRIMARY_TEXT = Rgb(255, 241, 206),
		BTN_PRIMARY_TEXT_HOVER = Rgb(255, 245, 220),
		BTN_PRIMARY_HILITE = Hex(150, 111, 52, 0.75),

		BTN_SECONDARY = Hex(49, 38, 24, 0.96),
		BTN_SECONDARY_HOVER = Hex(66, 52, 32, 1),
		BTN_SECONDARY_PRESSED = Hex(34, 26, 17, 1),
		BTN_SECONDARY_BORDER = Hex(112, 89, 54, 1),
		BTN_SECONDARY_BORDER_HOVER = Hex(157, 212, 90, 1),
		BTN_SECONDARY_TEXT = Rgb(232, 222, 201),
		BTN_SECONDARY_TEXT_HOVER = Rgb(247, 239, 226),
		BTN_SECONDARY_HILITE = Hex(82, 65, 42, 0.7),

		BTN_DANGER = Hex(66, 34, 26, 1),
		BTN_DANGER_HOVER = Hex(112, 46, 34, 1),
		BTN_DANGER_PRESSED = Hex(76, 28, 20, 1),
		BTN_DANGER_BORDER = Hex(126, 72, 56, 1),
		BTN_DANGER_BORDER_HOVER = Hex(229, 115, 92, 1),
		BTN_DANGER_TEXT = Rgb(232, 210, 198),
		BTN_DANGER_TEXT_HOVER = Rgb(255, 241, 206),
		BTN_DANGER_HILITE = Hex(132, 68, 54, 0.6),

		BTN_DISABLED = Hex(26, 22, 15, 0.72),
		BTN_DISABLED_BORDER = Hex(58, 48, 31, 0.72),
		BTN_DISABLED_TEXT = Rgb(126, 114, 94),

		PILL_LIVE_BG = Hex(22, 40, 26, 0.95),
		PILL_LIVE_TEXT = Rgb(184, 232, 205),
		PILL_CACHED_BG = Hex(40, 33, 18, 0.95),
		PILL_CACHED_TEXT = Rgb(240, 212, 155),
		PILL_STALE_BG = Hex(46, 25, 20, 0.95),
		PILL_STALE_TEXT = Rgb(245, 181, 168),
		PILL_MUTED_BG = Hex(28, 23, 16, 0.92),
		PILL_MUTED_TEXT = Rgb(198, 184, 162),

		TAG_BG = Hex(28, 23, 16, 0.92),
		TAG_TEXT = Rgb(198, 184, 162),
		TAG_BORDER = Hex(66, 54, 34, 1),

		VERDICT_DE_FG = Rgb(184, 94, 232),
		VERDICT_DE_BG = Hex(37, 22, 46, 0.95),
		VERDICT_DE_BORDER = Hex(104, 56, 130, 1),

		VERDICT_AH_FG = Rgb(105, 171, 232),
		VERDICT_AH_BG = Hex(20, 34, 48, 0.95),
		VERDICT_AH_BORDER = Hex(53, 97, 138, 1),

		VERDICT_VENDOR_FG = Rgb(230, 174, 69),
		VERDICT_VENDOR_BG = Hex(42, 33, 18, 0.95),
		VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1),

		VERDICT_KEEP_FG = Rgb(198, 184, 162),
		VERDICT_KEEP_BG = Hex(36, 30, 21, 0.95),
		VERDICT_KEEP_BORDER = Hex(89, 74, 45, 1),

		CONF_HIGH_FG = Rgb(82, 201, 138),
		CONF_HIGH_BG = Hex(22, 38, 27, 0.95),
		CONF_HIGH_BORDER = Hex(45, 89, 62, 1),

		CONF_MED_FG = Rgb(105, 171, 232),
		CONF_MED_BG = Hex(20, 34, 48, 0.95),
		CONF_MED_BORDER = Hex(47, 84, 120, 1),

		CONF_UNKNOWN_FG = Rgb(142, 127, 105),
		CONF_UNKNOWN_BG = Hex(28, 23, 16, 0.95),
		CONF_UNKNOWN_BORDER = Hex(66, 54, 36, 1),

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
	HuckBiomeChrome.Attach(Elwynn, {
		chromeKey = "elwynnChrome",
		floor = Elwynn.TEXTURES.Floor,
		floorTile = MEDIA .. "FloorTile",
		banner = Elwynn.TEXTURES.Banner,
		corner = Elwynn.TEXTURES.VineCorner,
		railH = Elwynn.TEXTURES.RailH,
		railBot = Elwynn.TEXTURES.RailBot,
		railV = Elwynn.TEXTURES.RailV,
		railR = Elwynn.TEXTURES.RailR,
		medallion = Elwynn.TEXTURES.Medallion,
		rowCue = Elwynn.TEXTURES.LeafHover,
		railThicknessMain = 14,
		railOutsetMain = 5,
		railThicknessDrawer = 11,
		railOutsetDrawer = 4,
		railThicknessLive = 9,
		railOutsetLive = 3,
		medallionSizeMain = 34,
		medallionSizeDrawer = 28,
		medallionSizeLive = 20,
		cornerSizeMain = { 164, 72 },
		cornerOverhangMain = { 14, 11 },
		cornerSizeLive = { 96, 42 },
		cornerOverhangLive = { 8, 6 },
		scrimTop = SCRIM_TOP,
		scrimBot = SCRIM_BOT,
	})
end

if HuckTheme ~= nil and type(HuckTheme.RegisterTheme) == "function" then
	HuckTheme.RegisterTheme("elwynn", Elwynn)
end
