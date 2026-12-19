local Theme = HuckTheme
local DRAWER_W = 296
local DRAWER_H = Theme.WINDOW_H
local HEADER_H = 38
local FOOTER_H = 44
local PAD = 12
local INNER_W = DRAWER_W - (PAD * 2)
local SCALE_STEPS = { 0.8, 0.9, 1.0, 1.1, 1.2 }

local SettingsDrawer = {
	views = nil,
}

local S = {
	anchor = nil,
	dockSide = "left",
	open = {
		display = true,
		live = true,
		advice = false,
	},
}

local function EnsureUi()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	if type(HuckDB.ui) ~= "table" then
		HuckDB.ui = {}
	end
	return HuckDB.ui
end

local function ScaleKey(val)
	return tostring(math.floor((val or 1) * 100 + 0.5))
end

local function ScaleOptions()
	local opts = {}
	local i = 1
	while i <= #SCALE_STEPS do
		local pct = ScaleKey(SCALE_STEPS[i])
		opts[i] = { id = pct, label = pct .. "%", width = 50 }
		i = i + 1
	end
	return opts
end

local function MakeSection(parent, key, title, bodyHeight)
	local sec = CreateFrame("Frame", nil, parent)
	sec:SetWidth(INNER_W)
	sec.key = key
	sec.bodyHeight = bodyHeight

	local header = CreateFrame("Button", nil, sec)
	header:SetPoint("TOPLEFT", sec, "TOPLEFT", 0, 0)
	header:SetSize(INNER_W, 28)
	header.fill = Theme.Fill(header, Theme.CHROME_HEADER, 1)
	header.edges = Theme.Border(header, Theme.BORDER)
	header.label = Theme.Label(header, "title", 11, Theme.ACCENT)
	header.label:SetPoint("LEFT", header, "LEFT", 10, 0)
	Theme.SetText(header.label, title)
	header.chevron = Theme.Label(header, "body", 11, Theme.TEXT_SECONDARY)
	header.chevron:SetPoint("RIGHT", header, "RIGHT", -10, 0)
	Theme.SetText(header.chevron, "v")
	header:SetScript("OnClick", function()
		S.open[key] = not S.open[key]
		SettingsDrawer.LayoutSections()
	end)
	sec.header = header

	local body = CreateFrame("Frame", nil, sec)
	body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
	body:SetSize(INNER_W, bodyHeight)
	body.fill = Theme.Fill(body, Theme.CARD)
	body.edges = Theme.Border(body, Theme.BORDER_SUBTLE)
	sec.body = body

	return sec
end

function SettingsDrawer.LayoutSections()
	local views = SettingsDrawer.views
	if views == nil or type(views.sections) ~= "table" then
		return
	end
	local y = -(HEADER_H + 6)
	local i = 1
	while i <= #views.sections do
		local sec = views.sections[i]
		local expanded = S.open[sec.key] == true
		sec:ClearAllPoints()
		sec:SetPoint("TOPLEFT", views.frame, "TOPLEFT", PAD, y)
		if sec.body ~= nil and sec.body.SetHeight then
			sec.body:SetHeight(sec.bodyHeight)
		end
		Theme.SetShown(sec.body, expanded)
		Theme.SetText(sec.header.chevron, expanded and "^" or "v")
		local h = 28
		if expanded then
			h = 28 + 2 + sec.bodyHeight
		end
		sec:SetHeight(h)
		y = y - h - 6
		i = i + 1
	end
end

local function SyncThemeButtons(views)
	if views == nil or views.themeHost == nil then
		return
	end
	local list = Theme.ListThemes()
	local active = Theme.ActiveThemeId()
	if views.themeButtons == nil then
		views.themeButtons = {}
	end
	local twoCol = #list > 2
	local fullW = INNER_W - 20
	local colGap = 6
	local btnW = twoCol and math.floor((fullW - colGap) / 2) or fullW
	local btnH = twoCol and 20 or 26
	local rowStep = twoCol and 23 or 30
	local i = 1
	while i <= #list do
		local info = list[i]
		local btn = views.themeButtons[i]
		local labelText = twoCol and (info.shortName or info.name) or info.name
		if btn == nil then
			btn = Theme.Button(views.themeHost, labelText, {
				variant = "secondary",
				width = btnW,
				height = btnH,
				fontSize = 11,
			})
			views.themeButtons[i] = btn
		end
		btn:SetSize(btnW, btnH)
		btn:ClearAllPoints()
		if twoCol then
			local col = (i - 1) % 2
			local row = math.floor((i - 1) / 2)
			btn:SetPoint("TOPLEFT", views.themeHost, "TOPLEFT", col * (btnW + colGap), -(row * rowStep))
		else
			btn:SetPoint("TOPLEFT", views.themeHost, "TOPLEFT", 0, -((i - 1) * rowStep))
		end
		btn.themeId = info.id
		btn:SetButtonText(labelText)
		btn:SetActive(info.id == active)
		btn:SetScript("OnClick", function()
			Theme.SetTheme(info.id)
			SettingsDrawer.Refresh()
		end)
		Theme.SetShown(btn, true)
		i = i + 1
	end
	while i <= #views.themeButtons do
		Theme.SetShown(views.themeButtons[i], false)
		i = i + 1
	end
	local rowCount = twoCol and math.ceil(#list / 2) or math.max(1, #list)
	local hostH = math.max(btnH, rowCount * rowStep - (rowStep - btnH))
	views.themeHost:SetHeight(hostH)
	if views.ambientToggle ~= nil then
		views.ambientToggle:ClearAllPoints()
		views.ambientToggle:SetPoint("TOPLEFT", views.themeHost, "BOTTOMLEFT", 0, -6)
	end
	if views.scaleLabel ~= nil then
		views.scaleLabel:ClearAllPoints()
		views.scaleLabel:SetPoint("TOPLEFT", views.ambientToggle or views.themeHost, "BOTTOMLEFT", 0, -8)
	end
	if views.secDisplay ~= nil then
		views.secDisplay.bodyHeight = 156 + hostH
	end
end

local function ParentDockMetrics(parent)
	local parentLeft = parent.GetLeft and parent:GetLeft()
	local parentRight = parent.GetRight and parent:GetRight()
	local parentW = parent.GetWidth and parent:GetWidth()
	local scale = parent.GetScale and parent:GetScale() or 1
	if type(scale) ~= "number" or scale <= 0 then
		scale = 1
	end
	local screenW = type(GetScreenWidth) == "function" and GetScreenWidth() or nil
	local totalW = type(screenW) == "number" and (screenW / scale) or nil
	local rightSpace = (type(totalW) == "number" and type(parentRight) == "number") and (totalW - parentRight) or nil
	return parentLeft, rightSpace, totalW, parentW
end

function SettingsDrawer.SyncDock()
	local views = SettingsDrawer.views
	if views == nil or views.frame == nil then
		return nil
	end
	local parent = S.anchor or (HuckDashboard and HuckDashboard.Window and HuckDashboard.Window()) or UIParent
	S.anchor = parent
	local frame = views.frame
	frame:ClearAllPoints()
	if parent == nil or parent == UIParent then
		S.dockSide = "left"
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		return S.dockSide
	end
	local needed = DRAWER_W + 12
	local leftSpace, rightSpace, totalW, parentW = ParentDockMetrics(parent)
	if type(leftSpace) ~= "number" or leftSpace >= needed then
		S.dockSide = "left"
		frame:SetPoint("TOPRIGHT", parent, "TOPLEFT", -8, 0)
		return S.dockSide
	end
	if rightSpace == nil or rightSpace >= needed then
		S.dockSide = "right"
		frame:SetPoint("TOPLEFT", parent, "TOPRIGHT", 8, 0)
		return S.dockSide
	end
	-- Both sides are tighter than needed: if screen fits both windows side-by-side and Settings is shown, nudge parent cleanly
	if
		SettingsDrawer.IsShown()
		and type(totalW) == "number"
		and type(parentW) == "number"
		and totalW >= (parentW + DRAWER_W + 16)
		and parent.GetTop
	then
		local parentTop = parent:GetTop()
		if type(parentTop) == "number" then
			if rightSpace > leftSpace then
				local newLeft = math.max(4, totalW - parentW - needed)
				parent:ClearAllPoints()
				parent:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", newLeft, parentTop)
				S.dockSide = "right"
				frame:SetPoint("TOPLEFT", parent, "TOPRIGHT", 8, 0)
				return S.dockSide
			end
			local newLeft = math.min(needed, math.max(4, totalW - parentW - 4))
			parent:ClearAllPoints()
			parent:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", newLeft, parentTop)
			S.dockSide = "left"
			frame:SetPoint("TOPRIGHT", parent, "TOPLEFT", -8, 0)
			return S.dockSide
		end
	end
	-- Ultra-narrow screen fallback: dock on whichever side has more space
	if rightSpace > leftSpace then
		S.dockSide = "right"
		frame:SetPoint("TOPLEFT", parent, "TOPRIGHT", 8, 0)
	else
		S.dockSide = "left"
		frame:SetPoint("TOPRIGHT", parent, "TOPLEFT", -8, 0)
	end
	return S.dockSide
end

function SettingsDrawer.DockSide()
	return S.dockSide
end

local function PaintDrawerChrome(views)
	local cfg = HuckBiomeChrome ~= nil and type(HuckBiomeChrome.GetConfig) == "function" and HuckBiomeChrome.GetConfig() or nil
	local hasBiome = type(cfg) == "table"
	Theme.SetFill(views.frameFill, Theme.WINDOW)
	Theme.PaintBorder(views.frameEdges, Theme.BORDER_FRAME)
	Theme.SyncBackdrop(views.frame, "drawer")
	if HuckBiomeChrome ~= nil and type(HuckBiomeChrome.ApplyMaterialBar) == "function" then
		HuckBiomeChrome.ApplyMaterialBar(
			views.headerMatTex,
			views.headerFill,
			hasBiome and cfg.railH or nil,
			Theme.CHROME_HEADER,
			Theme.CHROME_HEADER_BOT
		)
		HuckBiomeChrome.ApplyMaterialBar(
			views.footerMatTex,
			views.footerFill,
			hasBiome and (cfg.railBot or cfg.railH) or nil,
			Theme.CHROME_HEADER,
			Theme.CHROME_HEADER_BOT
		)
	else
		Theme.SetVerticalGradient(views.headerFill, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
		Theme.SetVerticalGradient(views.footerFill, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
	end
	return hasBiome
end

function SettingsDrawer.Refresh()
	local views = SettingsDrawer.views
	if views == nil then
		return
	end
	local hasBiome = PaintDrawerChrome(views)

	SyncThemeButtons(views)

	local mspec = type(Theme.ActiveMotionSpec) == "function" and Theme.ActiveMotionSpec() or nil
	local hasMotion = type(mspec) == "table"
	local motionOn = type(Theme.AmbientMotion) == "function" and Theme.AmbientMotion() == true
	if views.ambientToggle ~= nil then
		views.ambientToggle:SetEnabled(hasMotion)
		if hasMotion then
			local mLabel = type(mspec.label) == "string" and mspec.label ~= "" and mspec.label or "Ambient Theme Motion"
			views.ambientToggle:SetButtonText(motionOn and (mLabel .. ": On") or (mLabel .. ": Off"))
			views.ambientToggle:SetActive(motionOn)
		else
			views.ambientToggle:SetButtonText("Ambient Motion (illustrated themes)")
			views.ambientToggle:SetActive(false)
		end
	end

	local winScale = 1
	if HuckDashboard ~= nil and type(HuckDashboard.WindowScale) == "function" then
		winScale = HuckDashboard.WindowScale()
	end
	if views.windowScaleSeg ~= nil then
		views.windowScaleSeg:SetSelected(ScaleKey(winScale), true)
	end
	if views.textSizeSeg ~= nil then
		views.textSizeSeg:SetSelected(Theme.TextSize(), true)
	end

	local liveShown = HuckLivePanel ~= nil and type(HuckLivePanel.IsShown) == "function" and HuckLivePanel.IsShown() == true
	if views.liveToggle ~= nil then
		views.liveToggle:SetButtonText(liveShown and "Hide Live HUD" or "Show Live HUD")
		views.liveToggle:SetActive(liveShown)
	end
	local ui = EnsureUi()
	local liveScale = type(ui.livePanelScale) == "number" and ui.livePanelScale or 1
	if views.liveScaleSeg ~= nil then
		views.liveScaleSeg:SetSelected(ScaleKey(liveScale), true)
	end

	local remindOn = type(HuckDB) == "table" and HuckDB.remindAfterScan == true
	if views.remindToggle ~= nil then
		views.remindToggle:SetButtonText(remindOn and "Scan Reminder: On" or "Scan Reminder: Off")
		views.remindToggle:SetActive(remindOn)
	end

	local miniShown = HuckDashboard ~= nil and type(HuckDashboard.MinimapShown) == "function" and HuckDashboard.MinimapShown() == true
	if views.minimapToggle ~= nil then
		views.minimapToggle:SetButtonText(miniShown and "Minimap Button: Shown" or "Minimap Button: Hidden")
		views.minimapToggle:SetActive(miniShown)
	end

	local i = 1
	while i <= #views.sections do
		local sec = views.sections[i]
		Theme.SetVerticalGradient(sec.header.fill, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
		Theme.PaintBorder(sec.header.edges, Theme.BORDER)
		Theme.SetColor(sec.header.label, Theme.ACCENT)
		Theme.SetFill(sec.body.fill, Theme.CARD, hasBiome and 0.55 or Theme.CARD[4])
		Theme.PaintBorder(sec.body.edges, Theme.BORDER_SUBTLE)
		i = i + 1
	end
	SettingsDrawer.LayoutSections()
end

function SettingsDrawer.ResetPosition()
	local ui = EnsureUi()
	ui.windowPoint = nil
	ui.windowRelative = nil
	ui.windowX = nil
	ui.windowY = nil
	if HuckDashboard ~= nil and type(HuckDashboard.RestorePosition) == "function" then
		HuckDashboard.RestorePosition()
	end
	if HuckLivePanel ~= nil and type(HuckLivePanel.Reset) == "function" then
		HuckLivePanel.Reset()
	end
	SettingsDrawer.SyncDock()
	SettingsDrawer.Refresh()
end

function SettingsDrawer.ResetDefaults()
	Theme.SetTheme("bronze")
	Theme.SetTextSize("normal")
	if type(Theme.SetAmbientMotion) == "function" then
		Theme.SetAmbientMotion(true)
	end
	if HuckDashboard ~= nil and type(HuckDashboard.SetWindowScale) == "function" then
		HuckDashboard.SetWindowScale(1)
	end
	if HuckLivePanel ~= nil and type(HuckLivePanel.SetScale) == "function" then
		HuckLivePanel.SetScale(1)
	end
	SettingsDrawer.ResetPosition()
end

function SettingsDrawer.Build(anchorFrame)
	if SettingsDrawer.views ~= nil then
		if anchorFrame ~= nil then
			S.anchor = anchorFrame
			SettingsDrawer.SyncDock()
		end
		return SettingsDrawer.views
	end
	if type(CreateFrame) ~= "function" then
		return nil
	end
	S.anchor = anchorFrame or UIParent
	local parent = S.anchor
	local frame = CreateFrame("Frame", "HuckSettingsDrawerFrame", parent)
	frame:SetSize(DRAWER_W, DRAWER_H)
	frame:SetFrameStrata("FULLSCREEN_DIALOG")
	if frame.SetFrameLevel and parent.GetFrameLevel then
		frame:SetFrameLevel((parent:GetFrameLevel() or 0) + 20)
	end
	if frame.EnableMouse then
		frame:EnableMouse(true)
	end
	if frame.SetClampedToScreen then
		frame:SetClampedToScreen(true)
	end

	local views = { frame = frame, sections = {} }
	views.frameFill = Theme.Fill(frame, Theme.WINDOW, 1)
	views.frameEdges = Theme.Border(frame, Theme.BORDER_FRAME, 2)

	local header = CreateFrame("Frame", nil, frame)
	header:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
	header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
	header:SetHeight(HEADER_H)
	local headerMatTex = header:CreateTexture(nil, "BACKGROUND")
	if headerMatTex.SetDrawLayer then
		headerMatTex:SetDrawLayer("BACKGROUND", 0)
	end
	headerMatTex:SetAllPoints(header)
	Theme.SetShown(headerMatTex, false)
	views.headerMatTex = headerMatTex
	views.headerFill = Theme.Fill(header, Theme.CHROME_HEADER, 1)
	if views.headerFill.SetDrawLayer then
		views.headerFill:SetDrawLayer("BACKGROUND", 1)
	end
	views.title = Theme.Label(header, "title", 13, Theme.ACCENT)
	views.title:SetPoint("LEFT", header, "LEFT", PAD, 0)
	Theme.SetText(views.title, "SETTINGS")
	views.closeBtn = Theme.Button(header, "x", {
		variant = "danger",
		width = 24,
		height = 24,
		fontSize = 12,
		style = "title",
		onClick = function()
			SettingsDrawer.Hide()
		end,
	})
	views.closeBtn:SetPoint("RIGHT", header, "RIGHT", -8, 0)

	-- Section 1: Display & Theme
	local secDisplay = MakeSection(frame, "display", "DISPLAY & THEME", 182)
	views.secDisplay = secDisplay
	views.sections[#views.sections + 1] = secDisplay
	local themeLbl = Theme.Label(secDisplay.body, "body", 11, Theme.MUTED)
	themeLbl:SetPoint("TOPLEFT", secDisplay.body, "TOPLEFT", 10, -6)
	Theme.SetText(themeLbl, "Theme")
	views.themeHost = CreateFrame("Frame", nil, secDisplay.body)
	views.themeHost:SetPoint("TOPLEFT", themeLbl, "BOTTOMLEFT", 0, -3)
	views.themeHost:SetSize(INNER_W - 20, 26)

	views.ambientToggle = Theme.Button(secDisplay.body, "Ambient Motion: On", {
		variant = "secondary",
		width = INNER_W - 20,
		height = 24,
		fontSize = 11,
		tooltipTitle = "Ambient Theme Motion",
		tooltipLines = {
			"Subtle atmospheric particles behind illustrated biome wells.",
			"Pauses automatically in combat or when hidden.",
		},
		onClick = function()
			if type(Theme.SetAmbientMotion) == "function" then
				Theme.SetAmbientMotion(not Theme.AmbientMotion())
			end
			SettingsDrawer.Refresh()
		end,
	})
	views.ambientToggle:SetPoint("TOPLEFT", views.themeHost, "BOTTOMLEFT", 0, -6)

	views.scaleLabel = Theme.Label(secDisplay.body, "body", 11, Theme.MUTED)
	views.scaleLabel:SetPoint("TOPLEFT", views.ambientToggle, "BOTTOMLEFT", 0, -8)
	Theme.SetText(views.scaleLabel, "Window scale")
	views.windowScaleSeg = Theme.SegmentedControl(secDisplay.body, ScaleOptions(), {
		height = 24,
		selected = "100",
		onChange = function(id)
			local pct = tonumber(id)
			if type(pct) == "number" and HuckDashboard ~= nil and type(HuckDashboard.SetWindowScale) == "function" then
				HuckDashboard.SetWindowScale(pct / 100)
			end
		end,
	})
	views.windowScaleSeg:SetPoint("TOPLEFT", views.scaleLabel, "BOTTOMLEFT", 0, -3)

	local sizeLabel = Theme.Label(secDisplay.body, "body", 11, Theme.MUTED)
	sizeLabel:SetPoint("TOPLEFT", views.windowScaleSeg, "BOTTOMLEFT", 0, -8)
	Theme.SetText(sizeLabel, "Text size")
	views.textSizeSeg = Theme.SegmentedControl(secDisplay.body, {
		{ id = "compact", label = "Compact", width = 82 },
		{ id = "normal", label = "Normal", width = 82 },
		{ id = "large", label = "Large", width = 82 },
	}, {
		height = 24,
		selected = "normal",
		onChange = function(id)
			Theme.SetTextSize(id)
		end,
	})
	views.textSizeSeg:SetPoint("TOPLEFT", sizeLabel, "BOTTOMLEFT", 0, -3)

	-- Section 2: Live HUD Options
	local secLive = MakeSection(frame, "live", "LIVE HUD OPTIONS", 84)
	views.secLive = secLive
	views.sections[#views.sections + 1] = secLive
	views.liveToggle = Theme.Button(secLive.body, "Hide Live HUD", {
		variant = "secondary",
		width = INNER_W - 20,
		height = 24,
		fontSize = 11,
		onClick = function()
			if HuckLivePanel ~= nil and type(HuckLivePanel.Toggle) == "function" then
				HuckLivePanel.Toggle()
			end
			SettingsDrawer.Refresh()
		end,
	})
	views.liveToggle:SetPoint("TOPLEFT", secLive.body, "TOPLEFT", 10, -8)

	local liveScaleLbl = Theme.Label(secLive.body, "body", 11, Theme.MUTED)
	liveScaleLbl:SetPoint("TOPLEFT", views.liveToggle, "BOTTOMLEFT", 0, -8)
	Theme.SetText(liveScaleLbl, "Live HUD scale")
	views.liveScaleSeg = Theme.SegmentedControl(secLive.body, ScaleOptions(), {
		height = 24,
		selected = "100",
		onChange = function(id)
			local pct = tonumber(id)
			if type(pct) == "number" and HuckLivePanel ~= nil and type(HuckLivePanel.SetScale) == "function" then
				HuckLivePanel.SetScale(pct / 100)
			end
		end,
	})
	views.liveScaleSeg:SetPoint("TOPLEFT", liveScaleLbl, "BOTTOMLEFT", 0, -3)

	-- Section 3: Advice & Protections
	local secAdvice = MakeSection(frame, "advice", "ADVICE & PROTECTIONS", 108)
	views.secAdvice = secAdvice
	views.sections[#views.sections + 1] = secAdvice
	views.remindToggle = Theme.Button(secAdvice.body, "Scan Reminder: Off", {
		variant = "secondary",
		width = INNER_W - 20,
		height = 26,
		fontSize = 11,
		onClick = function()
			if type(HuckDB) ~= "table" then
				HuckDB = {}
			end
			HuckDB.remindAfterScan = HuckDB.remindAfterScan ~= true
			SettingsDrawer.Refresh()
		end,
	})
	views.remindToggle:SetPoint("TOPLEFT", secAdvice.body, "TOPLEFT", 10, -10)
	views.minimapToggle = Theme.Button(secAdvice.body, "Minimap Button: Shown", {
		variant = "secondary",
		width = INNER_W - 20,
		height = 26,
		fontSize = 11,
		onClick = function()
			if HuckDashboard ~= nil and type(HuckDashboard.ToggleMinimap) == "function" then
				HuckDashboard.ToggleMinimap()
			end
			SettingsDrawer.Refresh()
		end,
	})
	views.minimapToggle:SetPoint("TOPLEFT", views.remindToggle, "BOTTOMLEFT", 0, -6)
	local protectNote = Theme.Text(secAdvice.body, "body", 11, Theme.MUTED, INNER_W - 20, "wrap")
	protectNote:SetPoint("TOPLEFT", views.minimapToggle, "BOTTOMLEFT", 0, -6)
	Theme.SetText(protectNote, "Read-only: Huck never sells, posts, or disenchants.")

	-- Footer with Reset Position & Reset Defaults
	local footer = CreateFrame("Frame", nil, frame)
	footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 2, 2)
	footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
	footer:SetHeight(FOOTER_H)
	local footerMatTex = footer:CreateTexture(nil, "BACKGROUND")
	if footerMatTex.SetDrawLayer then
		footerMatTex:SetDrawLayer("BACKGROUND", 0)
	end
	footerMatTex:SetAllPoints(footer)
	Theme.SetShown(footerMatTex, false)
	views.footerMatTex = footerMatTex
	views.footerFill = Theme.Fill(footer, Theme.CHROME_HEADER, 1)
	if views.footerFill.SetDrawLayer then
		views.footerFill:SetDrawLayer("BACKGROUND", 1)
	end
	views.resetPosBtn = Theme.Button(footer, "Reset Position", {
		variant = "secondary",
		width = 130,
		height = 26,
		fontSize = 11,
		onClick = function()
			SettingsDrawer.ResetPosition()
		end,
	})
	views.resetPosBtn:SetPoint("LEFT", footer, "LEFT", 12, 0)
	views.resetDefBtn = Theme.Button(footer, "Reset Defaults", {
		variant = "primary",
		width = 130,
		height = 26,
		fontSize = 11,
		onClick = function()
			SettingsDrawer.ResetDefaults()
		end,
	})
	views.resetDefBtn:SetPoint("RIGHT", footer, "RIGHT", -12, 0)

	frame:Hide()
	SettingsDrawer.views = views
	SettingsDrawer.SyncDock()
	Theme.OnThemeChanged(function()
		if SettingsDrawer.views ~= nil then
			SettingsDrawer.Refresh()
		end
	end)
	SettingsDrawer.Refresh()
	return views
end

function SettingsDrawer.Show()
	if SettingsDrawer.views == nil then
		SettingsDrawer.Build(S.anchor or (HuckDashboard and HuckDashboard.Window and HuckDashboard.Window()))
	end
	if SettingsDrawer.views ~= nil then
		SettingsDrawer.views.frame:Show()
		SettingsDrawer.SyncDock()
		SettingsDrawer.Refresh()
		if SettingsDrawer.views.frame.Raise then
			SettingsDrawer.views.frame:Raise()
		end
	end
end

function SettingsDrawer.Hide()
	if SettingsDrawer.views ~= nil and SettingsDrawer.views.frame ~= nil then
		SettingsDrawer.views.frame:Hide()
	end
end

function SettingsDrawer.Toggle()
	if SettingsDrawer.IsShown() then
		SettingsDrawer.Hide()
	else
		SettingsDrawer.Show()
	end
end

function SettingsDrawer.IsShown()
	return SettingsDrawer.views ~= nil
		and SettingsDrawer.views.frame ~= nil
		and SettingsDrawer.views.frame:IsShown() == true
end

function SettingsDrawer.Window()
	return SettingsDrawer.views and SettingsDrawer.views.frame or nil
end

function SettingsDrawer.ScaleButtons()
	if SettingsDrawer.views ~= nil and SettingsDrawer.views.windowScaleSeg ~= nil then
		return SettingsDrawer.views.windowScaleSeg.buttons
	end
	return {}
end

SettingsDrawer.DRAWER_W = DRAWER_W
SettingsDrawer.DRAWER_H = DRAWER_H
HuckSettingsDrawer = SettingsDrawer
