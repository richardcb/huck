local function Hex(r, g, b, a)
	return { r / 255, g / 255, b / 255, a or 1 }
end

local function Rgb(r, g, b)
	return { r / 255, g / 255, b / 255 }
end

local Bronze = {
	id = "bronze",
	name = "WoW-Native Bronze",
	shortName = "Native Bronze",
	description = "Warm umber wells and burnished brass chrome matching Blizzard's native windows.",
	tokens = {
		WINDOW = Hex(23, 18, 13, 1),
		CARD = Hex(34, 27, 20, 1),
		WELL = Hex(19, 15, 10, 1),
		CHROME_HEADER = Hex(44, 34, 23, 1),
		CHROME_HEADER_BOT = Hex(32, 24, 16, 1),
		CHROME_FRAME = Hex(61, 46, 31, 1),
		BORDER_FRAME = Hex(117, 91, 56, 1),
		BORDER = Hex(79, 62, 42, 1),
		BORDER_SUBTLE = Hex(52, 40, 28, 1),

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
		CHART_GRID = Hex(52, 40, 28, 1),
		CHART_BAND = Hex(29, 23, 16, 1),

		CASH_COL = Rgb(230, 188, 90),
		BAGS_COL = Rgb(105, 171, 232),
		BANK_COL = Rgb(82, 201, 138),
		GEAR_COL = Rgb(184, 94, 232),

		IN_BAR = Rgb(82, 201, 138),
		OUT_BAR = Rgb(229, 115, 92),
		UNKNOWN_BAR = Rgb(181, 101, 82),

		XP_FILL = Rgb(184, 141, 62),
		RESTED_FILL = Rgb(105, 171, 232),

		CHIP = Hex(45, 36, 27, 1),
		CHIP_HOVER = Hex(61, 49, 36, 1),
		CHIP_ON = Hex(61, 47, 30, 1),
		TRACK = Hex(16, 13, 9, 1),
		BAR_TRACK = Hex(36, 28, 20, 1),

		INPUT_BG = Hex(16, 13, 9, 1),
		INPUT_BORDER = Hex(79, 62, 42, 1),
		INPUT_FOCUS = Hex(230, 188, 90, 1),

		SCROLL_TRACK = Hex(13, 11, 7, 1),
		SCROLL_THUMB = Hex(184, 145, 67, 1),
		SCROLL_THUMB_HOVER = Hex(217, 174, 82, 1),

		TAB_ACTIVE = Hex(61, 47, 30, 1),
		TAB_ACTIVE_BOT = Hex(38, 29, 18, 1),
		TAB_HOVER = Hex(54, 42, 29, 1),

		ROW_BG = Hex(27, 21, 15, 1),
		ROW_ALT = Hex(31, 24, 18, 1),
		ROW_HOVER = Hex(45, 35, 25, 1),
		ROW_SELECTED = Hex(54, 42, 27, 1),
		ROW_BORDER_HOVER = Hex(217, 174, 82, 1),

		BTN_PRIMARY = Hex(94, 66, 27, 1),
		BTN_PRIMARY_HOVER = Hex(117, 83, 34, 1),
		BTN_PRIMARY_PRESSED = Hex(65, 44, 17, 1),
		BTN_PRIMARY_BORDER = Hex(217, 174, 82, 1),
		BTN_PRIMARY_BORDER_HOVER = Hex(242, 203, 107, 1),
		BTN_PRIMARY_TEXT = Rgb(255, 241, 206),
		BTN_PRIMARY_TEXT_HOVER = Rgb(255, 245, 220),
		BTN_PRIMARY_HILITE = Hex(138, 101, 46, 0.75),

		BTN_SECONDARY = Hex(45, 36, 27, 1),
		BTN_SECONDARY_HOVER = Hex(61, 49, 36, 1),
		BTN_SECONDARY_PRESSED = Hex(34, 26, 19, 1),
		BTN_SECONDARY_BORDER = Hex(106, 84, 56, 1),
		BTN_SECONDARY_BORDER_HOVER = Hex(166, 131, 72, 1),
		BTN_SECONDARY_TEXT = Rgb(232, 222, 201),
		BTN_SECONDARY_TEXT_HOVER = Rgb(247, 239, 226),
		BTN_SECONDARY_HILITE = Hex(74, 59, 43, 0.7),

		BTN_DANGER = Hex(61, 33, 27, 1),
		BTN_DANGER_HOVER = Hex(110, 44, 34, 1),
		BTN_DANGER_PRESSED = Hex(74, 27, 20, 1),
		BTN_DANGER_BORDER = Hex(117, 68, 56, 1),
		BTN_DANGER_BORDER_HOVER = Hex(229, 115, 92, 1),
		BTN_DANGER_TEXT = Rgb(232, 210, 198),
		BTN_DANGER_TEXT_HOVER = Rgb(255, 241, 206),
		BTN_DANGER_HILITE = Hex(128, 66, 54, 0.6),

		BTN_DISABLED = Hex(28, 22, 16, 0.7),
		BTN_DISABLED_BORDER = Hex(52, 40, 28, 0.7),
		BTN_DISABLED_TEXT = Rgb(117, 104, 87),

		PILL_LIVE_BG = Hex(22, 38, 27, 1),
		PILL_LIVE_TEXT = Rgb(184, 232, 205),
		PILL_CACHED_BG = Hex(38, 32, 19, 1),
		PILL_CACHED_TEXT = Rgb(240, 212, 155),
		PILL_STALE_BG = Hex(43, 24, 21, 1),
		PILL_STALE_TEXT = Rgb(245, 181, 168),
		PILL_MUTED_BG = Hex(30, 24, 18, 1),
		PILL_MUTED_TEXT = Rgb(198, 184, 162),

		TAG_BG = Hex(30, 24, 18, 1),
		TAG_TEXT = Rgb(198, 184, 162),
		TAG_BORDER = Hex(61, 48, 34, 1),

		VERDICT_DE_FG = Rgb(184, 94, 232),
		VERDICT_DE_BG = Hex(37, 22, 46, 1),
		VERDICT_DE_BORDER = Hex(104, 56, 130, 1),

		VERDICT_AH_FG = Rgb(105, 171, 232),
		VERDICT_AH_BG = Hex(20, 34, 48, 1),
		VERDICT_AH_BORDER = Hex(53, 97, 138, 1),

		VERDICT_VENDOR_FG = Rgb(230, 174, 69),
		VERDICT_VENDOR_BG = Hex(42, 33, 18, 1),
		VERDICT_VENDOR_BORDER = Hex(122, 92, 34, 1),

		VERDICT_KEEP_FG = Rgb(198, 184, 162),
		VERDICT_KEEP_BG = Hex(36, 30, 23, 1),
		VERDICT_KEEP_BORDER = Hex(79, 62, 42, 1),

		CONF_HIGH_FG = Rgb(82, 201, 138),
		CONF_HIGH_BG = Hex(22, 38, 27, 1),
		CONF_HIGH_BORDER = Hex(45, 89, 62, 1),

		CONF_MED_FG = Rgb(105, 171, 232),
		CONF_MED_BG = Hex(20, 34, 48, 1),
		CONF_MED_BORDER = Hex(47, 84, 120, 1),

		CONF_UNKNOWN_FG = Rgb(142, 127, 105),
		CONF_UNKNOWN_BG = Hex(30, 24, 18, 1),
		CONF_UNKNOWN_BORDER = Hex(66, 53, 38, 1),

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

function Bronze.PaintRowCue(cue, active)
	if cue == nil then
		return
	end
	if cue.SetSize then
		cue:SetSize(5, 5)
	end
	local parent = cue.GetParent and cue:GetParent() or nil
	if parent ~= nil and cue.ClearAllPoints and cue.SetPoint then
		cue:ClearAllPoints()
		cue:SetPoint("LEFT", parent, "LEFT", 5, 0)
	end
	if cue.SetTexture then
		cue:SetTexture(nil)
	end
	if cue.SetVertexColor then
		cue:SetVertexColor(1, 1, 1, 1)
	end
	if active then
		if cue.SetColorTexture then
			local c = Bronze.tokens.ACCENT
			cue:SetColorTexture(c[1], c[2], c[3], 1)
		end
		if cue.Show then
			cue:Show()
		end
	else
		if cue.Hide then
			cue:Hide()
		end
	end
end

if HuckTheme ~= nil and type(HuckTheme.RegisterTheme) == "function" then
	HuckTheme.RegisterTheme("bronze", Bronze)
end
