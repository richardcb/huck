local MEDIA = "Interface\\AddOns\\Huck\\Media\\Ashenvale\\"

local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

local SCRIM_TOP = Hex(15, 13, 28, 0.08)
local SCRIM_BOT = Hex(10, 9, 20, 0.16)

local Ashenvale = {
	id = "ashenvale",
	name = "Ashenvale Moonlit",
	shortName = "Ashenvale",
	description = "Silver-filigree twilight wood rails, moonlit glade vista, Kaldorei indigo wells, moonstone crescent ornament, moonbeams, and wisps.",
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
		label = "Moonbeams + Wisps",
		tooltip = "Silver-cyan moonbeams, twilight-bough shadows, and luminous Kaldorei wisps behind Ashenvale Moonlit wells.",
		mode = "drift",
		tumble = false,
		pulseAlpha = true,
		speedScale = 0.8,
		sizeScale = 0.95,
		light = {
			shaftColor = Rgb(172, 218, 255),
			shaftAlpha = 0.28,
			shadowColor = Rgb(14, 12, 28),
			shadowAlpha = 0.28,
			driftSpeed = 0.026,
		},
		textures = {
			MEDIA .. "Particle1",
			MEDIA .. "Particle2",
		},
	},
	tokens = {
		WINDOW = Hex(14, 12, 25, 1),
		CARD = Hex(24, 21, 41, 0.48),
		WELL = Hex(19, 17, 33, 0.44),
		CHROME_HEADER = Hex(44, 36, 71, 0.96),
		CHROME_HEADER_BOT = Hex(28, 23, 48, 0.96),
		CHROME_FRAME = Hex(54, 46, 84, 1),
		BORDER_FRAME = Hex(155, 150, 191, 1),
		BORDER = Hex(84, 78, 118, 1),
		BORDER_SUBTLE = Hex(54, 48, 82, 0.92),

		ACCENT = Rgb(220, 212, 250),
		BRASS = Rgb(155, 150, 191),
		LEAF_ACCENT = Rgb(126, 230, 228),
		LEAF_FOCUS = Rgb(126, 230, 228),
		TEXT = Rgb(242, 240, 252),
		TEXT_SECONDARY = Rgb(192, 188, 218),
		MUTED = Rgb(138, 134, 168),

		POSITIVE = Rgb(82, 201, 138),
		NEGATIVE = Rgb(229, 115, 92),
		WARNING = Rgb(230, 174, 69),
		INFO = Rgb(105, 171, 232),

		NET_LINE = Rgb(220, 212, 250),
		GOLD_LINE = Rgb(126, 230, 228),
		CHART_GRID = Hex(54, 48, 82, 0.9),
		CHART_BAND = Hex(18, 16, 32, 0.78),

		CASH_COL = Rgb(230, 188, 90),
		BAGS_COL = Rgb(126, 230, 228),
		BANK_COL = Rgb(82, 201, 138),
		GEAR_COL = Rgb(184, 94, 232),

		IN_BAR = Rgb(82, 201, 138),
		OUT_BAR = Rgb(229, 115, 92),
		UNKNOWN_BAR = Rgb(181, 101, 82),

		XP_FILL = Rgb(126, 230, 228),
		RESTED_FILL = Rgb(155, 150, 191),

		CHIP = Hex(32, 28, 54, 0.95),
		CHIP_HOVER = Hex(46, 40, 76, 1),
		CHIP_ON = Hex(36, 56, 74, 1),
		TRACK = Hex(14, 12, 25, 0.92),
		BAR_TRACK = Hex(28, 24, 48, 0.95),

		INPUT_BG = Hex(14, 12, 25, 0.82),
		INPUT_BORDER = Hex(84, 78, 118, 1),
		INPUT_FOCUS = Hex(126, 230, 228, 1),

		SCROLL_TRACK = Hex(12, 10, 22, 0.94),
		SCROLL_THUMB = Hex(128, 122, 166, 1),
		SCROLL_THUMB_HOVER = Hex(168, 162, 210, 1),

		TAB_ACTIVE = Hex(54, 46, 86, 1),
		TAB_ACTIVE_BOT = Hex(32, 26, 54, 1),
		TAB_HOVER = Hex(42, 36, 68, 1),

		ROW_BG = Hex(19, 17, 33, 0.58),
		ROW_ALT = Hex(24, 21, 41, 0.62),
		ROW_HOVER = Hex(32, 38, 62, 0.72),
		ROW_SELECTED = Hex(38, 48, 76, 0.78),
		ROW_BORDER_HOVER = Hex(126, 230, 228, 1),

		BTN_PRIMARY = Hex(68, 56, 112, 1),
		BTN_PRIMARY_HOVER = Hex(86, 72, 138, 1),
		BTN_PRIMARY_PRESSED = Hex(46, 38, 78, 1),
		BTN_PRIMARY_BORDER = Hex(155, 150, 191, 1),
		BTN_PRIMARY_BORDER_HOVER = Hex(126, 230, 228, 1),
		BTN_PRIMARY_TEXT = Rgb(244, 240, 255),
		BTN_PRIMARY_TEXT_HOVER = Rgb(250, 248, 255),
		BTN_PRIMARY_HILITE = Hex(132, 122, 182, 0.7),

		BTN_SECONDARY = Hex(34, 30, 56, 0.96),
		BTN_SECONDARY_HOVER = Hex(48, 42, 78, 1),
		BTN_SECONDARY_PRESSED = Hex(24, 20, 42, 1),
		BTN_SECONDARY_BORDER = Hex(98, 92, 134, 1),
		BTN_SECONDARY_BORDER_HOVER = Hex(126, 230, 228, 1),
		BTN_SECONDARY_TEXT = Rgb(226, 222, 244),
		BTN_SECONDARY_TEXT_HOVER = Rgb(246, 244, 255),
		BTN_SECONDARY_HILITE = Hex(76, 70, 114, 0.7),

		BTN_DANGER = Hex(72, 32, 42, 1),
		BTN_DANGER_HOVER = Hex(118, 46, 54, 1),
		BTN_DANGER_PRESSED = Hex(82, 26, 34, 1),
		BTN_DANGER_BORDER = Hex(134, 68, 78, 1),
		BTN_DANGER_BORDER_HOVER = Hex(229, 115, 92, 1),
		BTN_DANGER_TEXT = Rgb(242, 214, 218),
		BTN_DANGER_TEXT_HOVER = Rgb(255, 242, 232),
		BTN_DANGER_HILITE = Hex(138, 68, 76, 0.6),

		BTN_DISABLED = Hex(22, 20, 38, 0.72),
		BTN_DISABLED_BORDER = Hex(50, 46, 74, 0.72),
		BTN_DISABLED_TEXT = Rgb(118, 114, 144),

		PILL_LIVE_BG = Hex(20, 40, 34, 0.95),
		PILL_LIVE_TEXT = Rgb(184, 232, 205),
		PILL_CACHED_BG = Hex(42, 34, 26, 0.95),
		PILL_CACHED_TEXT = Rgb(240, 212, 155),
		PILL_STALE_BG = Hex(48, 25, 30, 0.95),
		PILL_STALE_TEXT = Rgb(245, 181, 168),
		PILL_MUTED_BG = Hex(26, 23, 46, 0.92),
		PILL_MUTED_TEXT = Rgb(192, 188, 218),

		TAG_BG = Hex(26, 23, 46, 0.92),
		TAG_TEXT = Rgb(192, 188, 218),
		TAG_BORDER = Hex(66, 60, 96, 1),

		VERDICT_DE_FG = Rgb(184, 94, 232),
		VERDICT_DE_BG = Hex(39, 22, 54, 0.95),
		VERDICT_DE_BORDER = Hex(104, 56, 130, 1),

		VERDICT_AH_FG = Rgb(105, 171, 232),
		VERDICT_AH_BG = Hex(20, 34, 54, 0.95),
		VERDICT_AH_BORDER = Hex(53, 97, 138, 1),

		VERDICT_VENDOR_FG = Rgb(230, 174, 69),
		VERDICT_VENDOR_BG = Hex(42, 33, 24, 0.95),
		VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1),

		VERDICT_KEEP_FG = Rgb(192, 188, 218),
		VERDICT_KEEP_BG = Hex(30, 27, 52, 0.95),
		VERDICT_KEEP_BORDER = Hex(80, 74, 114, 1),

		CONF_HIGH_FG = Rgb(82, 201, 138),
		CONF_HIGH_BG = Hex(20, 38, 32, 0.95),
		CONF_HIGH_BORDER = Hex(45, 89, 62, 1),

		CONF_MED_FG = Rgb(105, 171, 232),
		CONF_MED_BG = Hex(20, 34, 54, 0.95),
		CONF_MED_BORDER = Hex(47, 84, 120, 1),

		CONF_UNKNOWN_FG = Rgb(138, 134, 168),
		CONF_UNKNOWN_BG = Hex(26, 23, 46, 0.95),
		CONF_UNKNOWN_BORDER = Hex(66, 60, 96, 1),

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
	HuckBiomeChrome.Attach(Ashenvale, {
		chromeKey = "ashenvaleChrome",
		floor = Ashenvale.TEXTURES.Floor,
		floorTile = MEDIA .. "FloorTile",
		banner = Ashenvale.TEXTURES.Banner,
		corner = Ashenvale.TEXTURES.Corner,
		cornerDecor = {
			topLeft = MEDIA .. "CornerTL",
			topRight = MEDIA .. "CornerTR",
			bottomLeft = MEDIA .. "CornerBL",
			bottomRight = MEDIA .. "CornerBR",
		},
		cornerDecorSizeMain = 240,
		cornerDecorSizeLive = 150,
		railH = Ashenvale.TEXTURES.RailH,
		railBot = Ashenvale.TEXTURES.RailBot,
		railV = Ashenvale.TEXTURES.RailV,
		railR = Ashenvale.TEXTURES.RailR,
		medallion = Ashenvale.TEXTURES.RowCue,
		rowCue = Ashenvale.TEXTURES.RowCue,
		railThicknessMain = 14,
		railOutsetMain = 5,
		railThicknessDrawer = 11,
		railOutsetDrawer = 4,
		railThicknessLive = 9,
		railOutsetLive = 3,
		medallionSizeMain = 34,
		medallionSizeDrawer = 28,
		medallionSizeLive = 20,
		cornerSizeMain = { 164, 104 },
		cornerOverhangMain = { 30, 21 },
		cornerSizeLive = { 100, 64 },
		cornerOverhangLive = { 18, 13 },
		scrimTop = SCRIM_TOP,
		scrimBot = SCRIM_BOT,
	})
end

if HuckTheme ~= nil and type(HuckTheme.RegisterTheme) == "function" then
	HuckTheme.RegisterTheme("ashenvale", Ashenvale)
end
