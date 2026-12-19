local MEDIA = "Interface\\AddOns\\Huck\\Media\\Stranglethorn\\"

local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

local SCRIM_TOP = Hex(11, 22, 17, 0.08)
local SCRIM_BOT = Hex(8, 16, 12, 0.16)

local Stranglethorn = {
	id = "stranglethorn",
	name = "Stranglethorn Canopy",
	shortName = "Stranglethorn",
	description = "Mossy Gurubashi sandstone and teak rails, tropical canopy vista, jungle peat wells, palm-frond ornament, sunbeams, and fireflies.",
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
		label = "Canopy Beams + Fireflies",
		tooltip = "Tropical canopy sunbeams, palm shadows, and pulsing golden fireflies behind Stranglethorn Canopy wells.",
		mode = "drift",
		tumble = false,
		pulseAlpha = true,
		speedScale = 0.8,
		sizeScale = 0.95,
		light = {
			shaftColor = Rgb(218, 236, 134),
			shaftAlpha = 0.28,
			shadowColor = Rgb(10, 24, 16),
			shadowAlpha = 0.28,
			driftSpeed = 0.030,
		},
		textures = {
			MEDIA .. "Particle1",
			MEDIA .. "Particle2",
		},
	},
	tokens = {
		WINDOW = Hex(10, 19, 15, 1),
		CARD = Hex(18, 31, 25, 0.48),
		WELL = Hex(14, 25, 20, 0.44),
		CHROME_HEADER = Hex(36, 59, 46, 0.96),
		CHROME_HEADER_BOT = Hex(23, 38, 30, 0.96),
		CHROME_FRAME = Hex(46, 72, 54, 1),
		BORDER_FRAME = Hex(199, 160, 74, 1),
		BORDER = Hex(72, 98, 72, 1),
		BORDER_SUBTLE = Hex(44, 66, 50, 0.92),

		ACCENT = Rgb(232, 195, 100),
		BRASS = Rgb(199, 160, 74),
		LEAF_ACCENT = Rgb(70, 209, 190),
		LEAF_FOCUS = Rgb(70, 209, 190),
		TEXT = Rgb(242, 242, 232),
		TEXT_SECONDARY = Rgb(188, 204, 188),
		MUTED = Rgb(132, 154, 138),

		POSITIVE = Rgb(82, 201, 138),
		NEGATIVE = Rgb(229, 115, 92),
		WARNING = Rgb(230, 174, 69),
		INFO = Rgb(105, 171, 232),

		NET_LINE = Rgb(232, 195, 100),
		GOLD_LINE = Rgb(70, 209, 190),
		CHART_GRID = Hex(44, 66, 50, 0.9),
		CHART_BAND = Hex(14, 24, 19, 0.78),

		CASH_COL = Rgb(232, 195, 100),
		BAGS_COL = Rgb(70, 209, 190),
		BANK_COL = Rgb(82, 201, 138),
		GEAR_COL = Rgb(184, 94, 232),

		IN_BAR = Rgb(82, 201, 138),
		OUT_BAR = Rgb(229, 115, 92),
		UNKNOWN_BAR = Rgb(181, 101, 82),

		XP_FILL = Rgb(70, 209, 190),
		RESTED_FILL = Rgb(105, 171, 232),

		CHIP = Hex(24, 42, 33, 0.95),
		CHIP_HOVER = Hex(36, 62, 48, 1),
		CHIP_ON = Hex(26, 64, 56, 1),
		TRACK = Hex(10, 19, 15, 0.92),
		BAR_TRACK = Hex(22, 38, 30, 0.95),

		INPUT_BG = Hex(10, 19, 15, 0.82),
		INPUT_BORDER = Hex(72, 98, 72, 1),
		INPUT_FOCUS = Hex(70, 209, 190, 1),

		SCROLL_TRACK = Hex(9, 16, 12, 0.94),
		SCROLL_THUMB = Hex(176, 142, 66, 1),
		SCROLL_THUMB_HOVER = Hex(216, 178, 86, 1),

		TAB_ACTIVE = Hex(44, 70, 52, 1),
		TAB_ACTIVE_BOT = Hex(24, 42, 32, 1),
		TAB_HOVER = Hex(34, 56, 42, 1),

		ROW_BG = Hex(14, 25, 20, 0.58),
		ROW_ALT = Hex(18, 31, 25, 0.62),
		ROW_HOVER = Hex(24, 48, 40, 0.72),
		ROW_SELECTED = Hex(28, 58, 48, 0.78),
		ROW_BORDER_HOVER = Hex(70, 209, 190, 1),

		BTN_PRIMARY = Hex(96, 74, 30, 1),
		BTN_PRIMARY_HOVER = Hex(122, 94, 38, 1),
		BTN_PRIMARY_PRESSED = Hex(64, 48, 20, 1),
		BTN_PRIMARY_BORDER = Hex(199, 160, 74, 1),
		BTN_PRIMARY_BORDER_HOVER = Hex(232, 195, 100, 1),
		BTN_PRIMARY_TEXT = Rgb(255, 244, 210),
		BTN_PRIMARY_TEXT_HOVER = Rgb(255, 248, 224),
		BTN_PRIMARY_HILITE = Hex(148, 118, 52, 0.72),

		BTN_SECONDARY = Hex(26, 44, 34, 0.96),
		BTN_SECONDARY_HOVER = Hex(38, 64, 50, 1),
		BTN_SECONDARY_PRESSED = Hex(18, 32, 24, 1),
		BTN_SECONDARY_BORDER = Hex(86, 114, 82, 1),
		BTN_SECONDARY_BORDER_HOVER = Hex(70, 209, 190, 1),
		BTN_SECONDARY_TEXT = Rgb(224, 232, 218),
		BTN_SECONDARY_TEXT_HOVER = Rgb(244, 248, 238),
		BTN_SECONDARY_HILITE = Hex(62, 92, 72, 0.7),

		BTN_DANGER = Hex(66, 32, 26, 1),
		BTN_DANGER_HOVER = Hex(112, 46, 34, 1),
		BTN_DANGER_PRESSED = Hex(76, 28, 20, 1),
		BTN_DANGER_BORDER = Hex(126, 72, 56, 1),
		BTN_DANGER_BORDER_HOVER = Hex(229, 115, 92, 1),
		BTN_DANGER_TEXT = Rgb(232, 210, 198),
		BTN_DANGER_TEXT_HOVER = Rgb(255, 241, 206),
		BTN_DANGER_HILITE = Hex(132, 68, 54, 0.6),

		BTN_DISABLED = Hex(18, 28, 22, 0.72),
		BTN_DISABLED_BORDER = Hex(42, 58, 46, 0.72),
		BTN_DISABLED_TEXT = Rgb(108, 126, 114),

		PILL_LIVE_BG = Hex(20, 44, 30, 0.95),
		PILL_LIVE_TEXT = Rgb(184, 232, 205),
		PILL_CACHED_BG = Hex(40, 34, 18, 0.95),
		PILL_CACHED_TEXT = Rgb(240, 212, 155),
		PILL_STALE_BG = Hex(46, 25, 20, 0.95),
		PILL_STALE_TEXT = Rgb(245, 181, 168),
		PILL_MUTED_BG = Hex(20, 34, 26, 0.92),
		PILL_MUTED_TEXT = Rgb(188, 204, 188),

		TAG_BG = Hex(20, 34, 26, 0.92),
		TAG_TEXT = Rgb(188, 204, 188),
		TAG_BORDER = Hex(54, 78, 58, 1),

		VERDICT_DE_FG = Rgb(184, 94, 232),
		VERDICT_DE_BG = Hex(35, 22, 46, 0.95),
		VERDICT_DE_BORDER = Hex(104, 56, 130, 1),

		VERDICT_AH_FG = Rgb(105, 171, 232),
		VERDICT_AH_BG = Hex(18, 34, 48, 0.95),
		VERDICT_AH_BORDER = Hex(53, 97, 138, 1),

		VERDICT_VENDOR_FG = Rgb(230, 174, 69),
		VERDICT_VENDOR_BG = Hex(42, 34, 18, 0.95),
		VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1),

		VERDICT_KEEP_FG = Rgb(188, 204, 188),
		VERDICT_KEEP_BG = Hex(24, 38, 30, 0.95),
		VERDICT_KEEP_BORDER = Hex(68, 92, 68, 1),

		CONF_HIGH_FG = Rgb(82, 201, 138),
		CONF_HIGH_BG = Hex(20, 40, 28, 0.95),
		CONF_HIGH_BORDER = Hex(45, 89, 62, 1),

		CONF_MED_FG = Rgb(105, 171, 232),
		CONF_MED_BG = Hex(18, 34, 48, 0.95),
		CONF_MED_BORDER = Hex(47, 84, 120, 1),

		CONF_UNKNOWN_FG = Rgb(132, 154, 138),
		CONF_UNKNOWN_BG = Hex(20, 34, 26, 0.95),
		CONF_UNKNOWN_BORDER = Hex(54, 78, 58, 1),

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
	HuckBiomeChrome.Attach(Stranglethorn, {
		chromeKey = "stranglethornChrome",
		floor = Stranglethorn.TEXTURES.Floor,
		floorTile = MEDIA .. "FloorTile",
		banner = Stranglethorn.TEXTURES.Banner,
		corner = Stranglethorn.TEXTURES.Corner,
		cornerDecor = {
			topLeft = MEDIA .. "CornerTL",
			topRight = MEDIA .. "CornerTR",
			bottomLeft = MEDIA .. "CornerBL",
			bottomRight = MEDIA .. "CornerBR",
		},
		cornerDecorSizeMain = 240,
		cornerDecorSizeLive = 150,
		railH = Stranglethorn.TEXTURES.RailH,
		railBot = Stranglethorn.TEXTURES.RailBot,
		railV = Stranglethorn.TEXTURES.RailV,
		railR = Stranglethorn.TEXTURES.RailR,
		medallion = Stranglethorn.TEXTURES.RowCue,
		rowCue = Stranglethorn.TEXTURES.RowCue,
		railThicknessMain = 14,
		railOutsetMain = 5,
		railThicknessDrawer = 11,
		railOutsetDrawer = 4,
		railThicknessLive = 9,
		railOutsetLive = 3,
		medallionSizeMain = 34,
		medallionSizeDrawer = 28,
		medallionSizeLive = 20,
		cornerSizeMain = { 164, 121 },
		cornerOverhangMain = { 31, 23 },
		cornerSizeLive = { 100, 74 },
		cornerOverhangLive = { 19, 14 },
		scrimTop = SCRIM_TOP,
		scrimBot = SCRIM_BOT,
	})
end

if HuckTheme ~= nil and type(HuckTheme.RegisterTheme) == "function" then
	HuckTheme.RegisterTheme("stranglethorn", Stranglethorn)
end
