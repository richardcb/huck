local Theme = HuckTheme
local WINDOW_W = Theme.WINDOW_W
local WINDOW_H = Theme.WINDOW_H
local COLLAPSED_W = 640
local COLLAPSED_H = 44
local TITLE_H = Theme.TITLE_H
local TAB_H = Theme.TAB_H
local FOOTER_H = Theme.FOOTER_H
local CONTENT_BOTTOM = Theme.CONTENT_BOTTOM
local MINIMAP_SIZE = 32
local COLLAPSE_EXPANDED = "^"
local COLLAPSE_COLLAPSED = "v"
local CLOSE_LABEL = "x"
local MINIMAP_DEFAULT_ANGLE = 225
local SCALE_STEPS = { 0.8, 0.9, 1.0, 1.1, 1.2 }

local Dashboard = {
	created = false,
}

local S = {
	window = nil,
	content = nil,
	panes = {},
	minimapButton = nil,
	ticker = nil,
	collapsed = false,
	lastTitleClick = 0,
	activeTab = "overview",
	captureLock = false,
	themeBound = false,
}

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return
	end
	local packed = { pcall(fn, ...) }
	if not packed[1] then
		return
	end
	return packed[2], packed[3], packed[4], packed[5]
end

local function EnsureDB()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	if type(HuckDB.ui) ~= "table" then
		HuckDB.ui = {}
	end
	return HuckDB.ui
end

local function UiAngle()
	local ui = EnsureDB()
	if type(ui.minimapAngle) == "number" then
		return ui.minimapAngle
	end
	return MINIMAP_DEFAULT_ANGLE
end

local function ApplyMinimapAngle()
	if S.minimapButton == nil or Minimap == nil then
		return
	end
	local rad = UiAngle() * math.pi / 180
	local w = 140
	if Minimap.GetWidth then
		w = Minimap:GetWidth()
		if type(w) ~= "number" or w <= 0 then
			w = 140
		end
	end
	local radius = (w / 2) + 2
	local x = math.cos(rad) * radius
	local y = math.sin(rad) * radius
	S.minimapButton:ClearAllPoints()
	S.minimapButton:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function VisibleTopLeft()
	if S.window == nil then
		return nil, nil
	end
	local left = S.window.GetLeft and S.window:GetLeft()
	local top = S.window.GetTop and S.window:GetTop()
	if type(left) == "number" and type(top) == "number" then
		return left, top
	end
	return nil, nil
end

local function PlaceVisibleTopLeft(left, top)
	if S.window == nil or type(left) ~= "number" or type(top) ~= "number" then
		return
	end
	S.window:ClearAllPoints()
	S.window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
end

local function SaveWindowPoint()
	if S.captureLock or S.window == nil then
		return
	end
	local left, top = VisibleTopLeft()
	if left == nil then
		return
	end
	local ui = EnsureDB()
	ui.windowPoint = "TOPLEFT"
	ui.windowRelative = "BOTTOMLEFT"
	ui.windowX = left
	ui.windowY = top
	PlaceVisibleTopLeft(left, top)
end

local function RestoreWindowPoint()
	if S.window == nil then
		return
	end
	local ui = EnsureDB()
	local point = ui.windowPoint
	local relative = ui.windowRelative
	local x = ui.windowX
	local y = ui.windowY
	S.window:ClearAllPoints()
	if type(x) ~= "number" or type(y) ~= "number" then
		S.window:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.SyncDock) == "function" then
			HuckSettingsDrawer.SyncDock()
		end
		return
	end
	if point == "TOPLEFT" or point == nil then
		S.window:SetPoint("TOPLEFT", UIParent, relative or "BOTTOMLEFT", x, y)
		if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.SyncDock) == "function" then
			HuckSettingsDrawer.SyncDock()
		end
		return
	end
	if type(point) == "string" then
		S.window:SetPoint(point, UIParent, relative or point, x, y)
		if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.SyncDock) == "function" then
			HuckSettingsDrawer.SyncDock()
		end
		return
	end
	S.window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
	if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.SyncDock) == "function" then
		HuckSettingsDrawer.SyncDock()
	end
end

local function EffectiveScaleOf(frame)
	if frame ~= nil and frame.GetEffectiveScale then
		local scale = frame:GetEffectiveScale()
		if type(scale) == "number" and scale ~= 0 then
			return scale
		end
	end
	return 1
end

local function NormalizeWindowScale(raw)
	if type(raw) ~= "number" then
		return 1
	end
	local i = 1
	while i <= #SCALE_STEPS do
		if math.abs(raw - SCALE_STEPS[i]) < 0.001 then
			return SCALE_STEPS[i]
		end
		i = i + 1
	end
	return 1
end

local function SavedWindowScale()
	local ui = EnsureDB()
	return NormalizeWindowScale(ui.windowScale)
end

local function RelayoutWindowChrome()
	if HuckBiomeChrome ~= nil and type(HuckBiomeChrome.Relayout) == "function" and S.window ~= nil then
		HuckBiomeChrome.Relayout(S.window, "main")
	end
end

local function ApplySavedScale()
	if S.window == nil or S.window.SetScale == nil then
		return
	end
	S.window:SetScale(SavedWindowScale())
	RelayoutWindowChrome()
end

local function PaintFooterControls()
	local frame = S.window
	if frame == nil then
		return
	end
	local pct = math.floor(SavedWindowScale() * 100 + 0.5)
	if frame.footerScale ~= nil then
		Theme.SetText(frame.footerScale, "Scale " .. tostring(pct) .. "%")
	end
	if frame.footerThemeBtn ~= nil then
		local spec = Theme.GetTheme()
		local name = (type(spec) == "table" and spec.name) or "WoW-Native Bronze"
		frame.footerThemeBtn:SetButtonText("Theme: " .. name)
		local bw = Theme.TextWidth(frame.footerThemeBtn.label) + 18
		if bw < 120 then
			bw = 120
		end
		frame.footerThemeBtn:SetWidth(bw)
	end
	if HuckSettingsDrawer ~= nil and HuckSettingsDrawer.views ~= nil then
		HuckSettingsDrawer.Refresh()
	end
end

local function PinTopLeftAtScale(newScale)
	if S.window == nil then
		return
	end
	local oldEff = EffectiveScaleOf(S.window)
	local left = S.window.GetLeft and S.window:GetLeft()
	local top = S.window.GetTop and S.window:GetTop()
	if S.window.SetScale then
		S.window:SetScale(newScale)
	end
	local newEff = EffectiveScaleOf(S.window)
	if type(left) == "number" and type(top) == "number" and oldEff ~= 0 and newEff ~= 0 then
		S.window:ClearAllPoints()
		S.window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (left * oldEff) / newEff, (top * oldEff) / newEff)
	end
	SaveWindowPoint()
	if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.SyncDock) == "function" then
		HuckSettingsDrawer.SyncDock()
	end
	RelayoutWindowChrome()
end

local function SetWindowScale(raw)
	if S.captureLock then
		return
	end
	local scale = NormalizeWindowScale(raw)
	local ui = EnsureDB()
	ui.windowScale = scale
	if S.window == nil then
		PaintFooterControls()
		return
	end
	local current = 1
	if S.window.GetScale then
		local existing = S.window:GetScale()
		if type(existing) == "number" and existing ~= 0 then
			current = existing
		end
	end
	if math.abs(current - scale) < 0.001 then
		PaintFooterControls()
		return
	end
	PinTopLeftAtScale(scale)
	PaintFooterControls()
end

local function StopTicker()
	if S.ticker ~= nil and S.ticker.Cancel then
		SafeCall(S.ticker.Cancel, S.ticker)
	end
	S.ticker = nil
end

local function PaintTabPlate(tab, isActive)
	if tab == nil then
		return
	end
	tab.isActive = isActive == true
	if isActive then
		Theme.SetVerticalGradient(tab.fill, Theme.TAB_ACTIVE, Theme.TAB_ACTIVE_BOT)
		Theme.PaintBorder(tab.edges, Theme.ACCENT)
		Theme.SetColor(tab.label, Theme.ACCENT)
	elseif tab.hovering then
		Theme.SetFill(tab.fill, Theme.TAB_HOVER)
		Theme.PaintBorder(tab.edges, Theme.BORDER)
		Theme.SetColor(tab.label, Theme.TEXT)
	else
		Theme.SetFill(tab.fill, { 0, 0, 0, 0 }, 0)
		Theme.PaintBorder(tab.edges, { 0, 0, 0, 0 })
		Theme.SetColor(tab.label, Theme.TEXT_SECONDARY)
	end
end

local function UpdateAdviceBadge()
	local frame = S.window
	if frame == nil or frame.adviceBadge == nil then
		return
	end
	local count = 0
	if HuckAdvice ~= nil and type(HuckAdvice.lastModel) == "table" and type(HuckAdvice.lastModel.actionCount) == "number" then
		count = HuckAdvice.lastModel.actionCount
	end
	if count > 0 then
		Theme.PaintTag(frame.adviceBadge, tostring(count), Theme.BTN_PRIMARY_TEXT, Theme.BTN_PRIMARY)
		Theme.SetShown(frame.adviceBadge, true)
		frame.adviceTab:SetWidth(94)
	else
		Theme.SetShown(frame.adviceBadge, false)
		frame.adviceTab:SetWidth(72)
	end
end

local function PaintTicker()
	local frame = S.window
	if not S.collapsed or frame == nil or HuckOverview == nil then
		return
	end
	local model = HuckOverview.lastModel
	if type(model) ~= "table" then
		return
	end
	if frame.tickerMoney then
		Theme.PaintMoney(frame.tickerMoney, model.totalIncomplete and nil or model.total, {
			missing = "incomplete",
			hideCopper = true,
		})
	end
	if frame.tickerDelta and frame.tickerMoney then
		Theme.PlaceMoney(frame.tickerDelta, frame.tickerMoney.tail or frame.tickerMoney.gold, "RIGHT", 10, 0)
	end
	if frame.tickerDelta then
		Theme.PaintMoney(frame.tickerDelta, model.netWorthChange, {
			signed = true,
			hideCopper = true,
			missing = "",
		})
	end
	if frame.tickerTimeChip then
		Theme.PaintStatusChip(frame.tickerTimeChip, "live", model.sessionLabel or "0m")
	end
	if frame.tickerRatePill then
		local rateText
		if model.resolved == "levelling" and type(model.etaSeconds) == "number" and HuckOverview.FormatDuration then
			rateText = "ETA " .. HuckOverview.FormatDuration(model.etaSeconds)
		elseif type(model.goldPerHourCopper) == "number" then
			rateText = tostring(math.floor(model.goldPerHourCopper / 10000)) .. "g/hr"
		else
			rateText = "-/hr"
		end
		Theme.PaintTag(frame.tickerRatePill, rateText, Theme.TEXT_SECONDARY, Theme.WELL)
	end
end

local function RefreshActive()
	if S.collapsed then
		if HuckOverview ~= nil then
			HuckOverview.Refresh()
		end
		PaintTicker()
		return
	end
	local tab = S.activeTab
	if tab == "overview" and HuckOverview ~= nil then
		HuckOverview.Refresh()
	elseif tab == "items" and HuckItems ~= nil then
		HuckItems.Refresh()
	elseif tab == "character" and HuckCharacter ~= nil then
		HuckCharacter.Refresh()
	elseif tab == "ledger" and HuckLedger ~= nil then
		HuckLedger.Refresh()
	elseif tab == "advice" and HuckAdvice ~= nil then
		HuckAdvice.Refresh()
	end
	if tab ~= "overview" and HuckOverview ~= nil and type(HuckOverview.RefreshChrome) == "function" then
		HuckOverview.RefreshChrome()
	end
	UpdateAdviceBadge()
end

local function RefreshAll()
	if HuckOverview ~= nil then
		HuckOverview.Refresh()
	end
	if HuckItems ~= nil then
		HuckItems.Refresh()
	end
	if HuckCharacter ~= nil then
		HuckCharacter.Refresh()
	end
	if HuckLedger ~= nil then
		HuckLedger.Refresh()
	end
	if HuckAdvice ~= nil then
		HuckAdvice.Refresh()
	end
	UpdateAdviceBadge()
	PaintTicker()
	PaintFooterControls()
end

local function ActiveBiomeConfig()
	if HuckBiomeChrome ~= nil and type(HuckBiomeChrome.GetConfig) == "function" then
		return HuckBiomeChrome.GetConfig()
	end
	return nil
end

local function SyncTitleControlsInset()
	local frame = S.window
	if frame == nil or frame.closeBtn == nil or frame.titleBar == nil then
		return
	end
	local rightInset = -10
	local cfg = ActiveBiomeConfig()
	if S.collapsed ~= true and type(cfg) == "table" and type(cfg.corner) == "string" then
		local cw = type(cfg.cornerSizeMain) == "table" and cfg.cornerSizeMain[1] or 96
		local ox = type(cfg.cornerOverhangMain) == "table" and cfg.cornerOverhangMain[1] or 2
		rightInset = -math.max(10, cw - ox + 4)
	end
	frame.closeBtn:ClearAllPoints()
	frame.closeBtn:SetPoint("RIGHT", frame.titleBar, "RIGHT", rightInset, 0)
end

local function PaintShellTheme()
	local frame = S.window
	if frame == nil then
		return
	end
	local cfg = ActiveBiomeConfig()
	local hasBiome = type(cfg) == "table"
	Theme.SetFill(frame.bgFill, Theme.WINDOW)
	Theme.PaintBorder(frame.outerEdges, Theme.BORDER_FRAME)
	Theme.SyncBackdrop(frame, "main")
	if HuckBiomeChrome ~= nil and type(HuckBiomeChrome.ApplyMaterialBar) == "function" then
		HuckBiomeChrome.ApplyMaterialBar(frame.titleMatTex, frame.titleFill, hasBiome and cfg.railH or nil, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
		HuckBiomeChrome.ApplyMaterialBar(
			frame.footerMatTex,
			frame.footerFill,
			hasBiome and (cfg.railBot or cfg.railH) or nil,
			Theme.CHROME_HEADER,
			Theme.CHROME_HEADER_BOT
		)
	else
		Theme.SetVerticalGradient(frame.titleFill, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
		Theme.SetVerticalGradient(frame.footerFill, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
	end
	if HuckBiomeChrome ~= nil and type(HuckBiomeChrome.ApplyBannerBar) == "function" then
		HuckBiomeChrome.ApplyBannerBar(
			frame.tabBannerTex,
			frame.tabBarFill,
			hasBiome and cfg.banner or nil,
			Theme.WINDOW,
			Theme.CHROME_HEADER,
			Theme.CHROME_HEADER_BOT
		)
	else
		Theme.SetVerticalGradient(frame.tabBarFill, Theme.CHROME_HEADER, Theme.CHROME_HEADER_BOT)
	end
	if frame.tabRule ~= nil and frame.tabBar ~= nil then
		if hasBiome and type(cfg.railH) == "string" then
			frame.tabRule:ClearAllPoints()
			frame.tabRule:SetPoint("BOTTOMLEFT", frame.tabBar, "BOTTOMLEFT", 0, -4)
			frame.tabRule:SetPoint("BOTTOMRIGHT", frame.tabBar, "BOTTOMRIGHT", 0, -4)
			frame.tabRule:SetHeight(8)
			if frame.tabRule.SetTexture then
				frame.tabRule:SetTexture(cfg.railH)
			end
			if frame.tabRule.SetVertexColor then
				frame.tabRule:SetVertexColor(1, 1, 1, 1)
			end
			if frame.tabRule.SetAlpha then
				frame.tabRule:SetAlpha(1)
			end
		else
			frame.tabRule:ClearAllPoints()
			frame.tabRule:SetPoint("BOTTOMLEFT", frame.tabBar, "BOTTOMLEFT", 0, 0)
			frame.tabRule:SetPoint("BOTTOMRIGHT", frame.tabBar, "BOTTOMRIGHT", 0, 0)
			frame.tabRule:SetHeight(1)
			if frame.tabRule.SetTexture then
				frame.tabRule:SetTexture(nil)
			end
			Theme.SetFill(frame.tabRule, Theme.BORDER)
		end
	end
	Theme.SetFill(frame.footerRule, Theme.BORDER_SUBTLE)
	SyncTitleControlsInset()
	Theme.SetColor(frame.titleName, Theme.ACCENT)
	Theme.SetColor(frame.charChip, Theme.TEXT_SECONDARY)
	Theme.SetColor(frame.footerScale, Theme.MUTED)
	Theme.SetColor(frame.sampleBadge, Theme.ACCENT)
	if frame.tickerTitle ~= nil then
		Theme.SetColor(frame.tickerTitle, Theme.ACCENT)
	end
	local names = { "overview", "items", "character", "ledger", "advice" }
	local i = 1
	while i <= #names do
		local t = frame[names[i] .. "Tab"]
		PaintTabPlate(t, S.activeTab == names[i])
		i = i + 1
	end
	PaintTicker()
	PaintFooterControls()
	RelayoutWindowChrome()
end

local function SelectTab(name)
	if name ~= "items" and name ~= "character" and name ~= "ledger" and name ~= "advice" then
		name = "overview"
	end
	local previous = S.activeTab
	S.activeTab = name
	local names = { "overview", "items", "character", "ledger", "advice" }
	local i = 1
	while i <= #names do
		local k = names[i]
		local pane = S.panes[k]
		if pane ~= nil then
			Theme.SetShown(pane, k == name)
		end
		if S.window ~= nil then
			PaintTabPlate(S.window[k .. "Tab"], k == name)
		end
		i = i + 1
	end
	if name == "advice" and previous ~= "advice" and HuckAdvice ~= nil then
		HuckAdvice.OnSelect()
	elseif name == "overview" and HuckOverview ~= nil then
		HuckOverview.Refresh()
	elseif name == "items" and HuckItems ~= nil then
		HuckItems.Refresh()
	elseif name == "character" and HuckCharacter ~= nil then
		HuckCharacter.Refresh()
	elseif name == "ledger" and HuckLedger ~= nil then
		HuckLedger.Refresh()
	elseif name == "advice" and HuckAdvice ~= nil then
		HuckAdvice.Refresh()
	end
	UpdateAdviceBadge()
end

local function StartTicker()
	StopTicker()
	if C_Timer == nil or C_Timer.NewTicker == nil then
		return
	end
	S.ticker = C_Timer.NewTicker(1, RefreshActive)
end

local function ApplyCollapsed()
	local frame = S.window
	if frame == nil then
		return
	end
	if S.collapsed then
		if HuckSettingsDrawer ~= nil then
			HuckSettingsDrawer.Hide()
		end
		frame:SetSize(COLLAPSED_W, COLLAPSED_H)
		Theme.SetShown(S.content, false)
		Theme.SetShown(frame.tabBar, false)
		Theme.SetShown(frame.footer, false)
		Theme.SetShown(frame.footerBg, false)
		Theme.SetShown(frame.tickerBar, true)
		Theme.SetShown(frame.titleName, false)
		Theme.SetShown(frame.charChip, false)
		Theme.SetShown(frame.sessionChipFrame, false)
		Theme.SetShown(frame.settingsBtn, false)
		Theme.SetShown(frame.titleCollapseBtn, false)
		if frame.collapseBtnText then
			Theme.SetText(frame.collapseBtnText, COLLAPSE_COLLAPSED)
		end
	else
		frame:SetSize(WINDOW_W, WINDOW_H)
		Theme.SetShown(S.content, true)
		Theme.SetShown(frame.tabBar, true)
		Theme.SetShown(frame.footer, true)
		Theme.SetShown(frame.footerBg, true)
		Theme.SetShown(frame.tickerBar, false)
		Theme.SetShown(frame.titleName, true)
		Theme.SetShown(frame.charChip, true)
		Theme.SetShown(frame.sessionChipFrame, true)
		Theme.SetShown(frame.settingsBtn, true)
		Theme.SetShown(frame.titleCollapseBtn, true)
		if frame.titleCollapseBtn ~= nil then
			frame.titleCollapseBtn:SetButtonText(COLLAPSE_EXPANDED)
		end
		if frame.tickerCollapse ~= nil then
			frame.tickerCollapse:SetButtonText(COLLAPSE_COLLAPSED)
		end
	end
	Theme.SyncBackdrop(frame, "main")
	SyncTitleControlsInset()
	local motion = HuckThemeMotion
	if motion ~= nil and type(motion.SetCollapsed) == "function" then
		motion.SetCollapsed(S.collapsed)
	end
	RefreshActive()
end

local function SetCollapsed(on)
	S.collapsed = on == true
	ApplyCollapsed()
	if S.captureLock then
		return
	end
	EnsureDB().windowCollapsed = S.collapsed
end

local function ToggleCollapsed()
	SetCollapsed(not S.collapsed)
end

local function TooltipShow(owner)
	local tip = GameTooltip
	if tip == nil or tip.SetOwner == nil then
		return
	end
	tip:SetOwner(owner, "ANCHOR_LEFT")
	if tip.ClearLines then
		tip:ClearLines()
	end
	if tip.AddLine then
		local gold = Theme.ACCENT
		local text = Theme.TEXT
		local muted = Theme.MUTED
		Theme.AddLine(tip, "Huck", gold)
		tip:AddDoubleLine("Click", "Open / close dashboard", gold[1], gold[2], gold[3], text[1], text[2], text[3])
		tip:AddDoubleLine("Drag", "Move around the minimap", gold[1], gold[2], gold[3], text[1], text[2], text[3])
		tip:AddDoubleLine("/huck show", "Open without a snapshot or reload", gold[1], gold[2], gold[3], text[1], text[2], text[3])
		tip:AddDoubleLine("/huck minimap", "Hide or restore this button", gold[1], gold[2], gold[3], text[1], text[2], text[3])
		if HuckOverview ~= nil then
			local model = HuckOverview.Model()
			if type(model) == "table" and tip.AddDoubleLine then
				local worth = "incomplete"
				local worthRgb = muted
				if model.totalIncomplete then
					worth = "incomplete"
				elseif type(model.total) == "number" then
					worth = Theme.MoneyMarkup(model.total)
					worthRgb = text
					if type(model.netWorthChange) == "number" then
						worth = worth .. "  " .. Theme.MoneyMarkup(model.netWorthChange, { signed = true })
					end
				end
				tip:AddDoubleLine("Net worth", worth, muted[1], muted[2], muted[3], worthRgb[1], worthRgb[2], worthRgb[3])
			end
		end
	end
	if tip.Show then
		tip:Show()
	end
end

local function TooltipHide()
	if GameTooltip ~= nil and GameTooltip.Hide then
		GameTooltip:Hide()
	end
end

local function BuildMinimap()
	if S.minimapButton ~= nil or Minimap == nil or type(CreateFrame) ~= "function" then
		return
	end
	local btn = CreateFrame("Button", "HuckMinimapButton", Minimap)
	btn:SetSize(MINIMAP_SIZE, MINIMAP_SIZE)
	btn:SetFrameStrata("MEDIUM")
	if btn.EnableMouse then
		btn:EnableMouse(true)
	end
	if btn.RegisterForClicks then
		btn:RegisterForClicks("LeftButtonUp")
	end
	if btn.RegisterForDrag then
		btn:RegisterForDrag("LeftButton")
	end
	if btn.SetMovable then
		btn:SetMovable(true)
	end
	Theme.DressMinimapButton(btn)
	btn:SetScript("OnClick", function(self)
		if self.dragging then
			self.dragging = false
			return
		end
		Dashboard.Toggle()
	end)
	btn:SetScript("OnEnter", function(self)
		TooltipShow(self)
	end)
	btn:SetScript("OnLeave", function()
		TooltipHide()
	end)
	btn:SetScript("OnDragStart", function(self)
		self.dragging = true
		self:SetScript("OnUpdate", function()
			local mx, my = 0, 0
			if Minimap.GetCenter then
				mx, my = Minimap:GetCenter()
			end
			local cx, cy = SafeCall(GetCursorPosition)
			local scale = 1
			if Minimap.GetEffectiveScale then
				scale = Minimap:GetEffectiveScale() or 1
			end
			if type(scale) ~= "number" or scale == 0 then
				scale = 1
			end
			if type(cx) == "number" and type(cy) == "number" then
				cx = cx / scale
				cy = cy / scale
				local ui = EnsureDB()
				ui.minimapAngle = math.atan2(cy - (my or 0), cx - (mx or 0)) * 180 / math.pi
				ApplyMinimapAngle()
			end
		end)
	end)
	btn:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self.dragging = true
	end)
	S.minimapButton = btn
	ApplyMinimapAngle()
	local ui = EnsureDB()
	Theme.SetShown(btn, ui.minimapHidden ~= true)
end

local function BuildWindow()
	if S.window ~= nil or type(CreateFrame) ~= "function" then
		return
	end
	Theme.LoadPreferences()

	local frame = CreateFrame("Frame", "HuckFrame", UIParent)
	frame:SetSize(WINDOW_W, WINDOW_H)
	frame:SetFrameStrata("DIALOG")
	if frame.SetToplevel then
		frame:SetToplevel(true)
	end
	if frame.SetClampedToScreen then
		frame:SetClampedToScreen(true)
	end
	if frame.EnableMouse then
		frame:EnableMouse(true)
	end
	if frame.SetMovable then
		frame:SetMovable(true)
	end
	frame.bgFill = Theme.Fill(frame, Theme.WINDOW, 1)
	frame.outerEdges = Theme.Border(frame, Theme.BORDER_FRAME, 2)
	frame:Hide()

	-- Title bar (44px)
	local baseLevel = frame.GetFrameLevel and frame:GetFrameLevel() or 0
	local bgLevel = baseLevel + 1
	local interactiveLevel = baseLevel + 4
	local title = CreateFrame("Frame", nil, frame)
	title:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
	title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
	title:SetHeight(TITLE_H - 2)
	if title.SetFrameLevel then
		title:SetFrameLevel(interactiveLevel)
	end
	if title.EnableMouse then
		title:EnableMouse(true)
	end
	if title.RegisterForDrag then
		title:RegisterForDrag("LeftButton")
	end
	frame.titleBar = title
	local titleBg = CreateFrame("Frame", nil, frame)
	titleBg:SetAllPoints(title)
	if titleBg.EnableMouse then
		titleBg:EnableMouse(false)
	end
	if titleBg.SetFrameLevel then
		titleBg:SetFrameLevel(bgLevel)
	end
	local titleMatTex = titleBg:CreateTexture(nil, "BACKGROUND")
	if titleMatTex.SetDrawLayer then
		titleMatTex:SetDrawLayer("BACKGROUND", 0)
	end
	titleMatTex:SetAllPoints(titleBg)
	Theme.SetShown(titleMatTex, false)
	frame.titleMatTex = titleMatTex
	frame.titleFill = Theme.Fill(titleBg, Theme.CHROME_HEADER, 1)
	if frame.titleFill.SetDrawLayer then
		frame.titleFill:SetDrawLayer("BACKGROUND", 1)
	end

	local icon = Theme.CoinBadge(title, 24)
	icon:SetPoint("LEFT", title, "LEFT", 14, 0)
	if icon.SetFrameLevel then
		icon:SetFrameLevel(interactiveLevel)
	end
	frame.titleIcon = icon

	local name = Theme.Label(title, "title", 16, Theme.ACCENT)
	name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
	Theme.SetText(name, "HUCK")
	frame.titleName = name

	local charChip = Theme.Label(title, "body", 12, Theme.TEXT_SECONDARY)
	charChip:SetPoint("LEFT", name, "RIGHT", 14, 0)
	Theme.SetText(charChip, "")
	frame.charChip = charChip

	local close = Theme.Button(title, CLOSE_LABEL, {
		variant = "danger",
		width = 26,
		height = 24,
		fontSize = 12,
		style = "title",
		tooltipTitle = "Close",
		tooltipLines = { "Close Huck." },
		onClick = function()
			Dashboard.Hide()
		end,
	})
	close:SetPoint("RIGHT", title, "RIGHT", -10, 0)
	if close.SetFrameLevel then
		close:SetFrameLevel(interactiveLevel + 1)
	end
	frame.closeBtn = close
	frame.closeBtnText = close.label

	local titleCollapseBtn = Theme.Button(title, COLLAPSE_EXPANDED, {
		variant = "secondary",
		width = 26,
		height = 24,
		fontSize = 12,
		style = "title",
		tooltipTitle = "Collapse to ticker",
		tooltipLines = { "Collapse to a compact 640x44 ticker bar." },
		onClick = function()
			ToggleCollapsed()
		end,
	})
	titleCollapseBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
	if titleCollapseBtn.SetFrameLevel then
		titleCollapseBtn:SetFrameLevel(interactiveLevel + 1)
	end
	frame.titleCollapseBtn = titleCollapseBtn

	local settingsBtn = Theme.Button(title, "Settings", {
		variant = "secondary",
		width = 68,
		height = 24,
		fontSize = 11,
		tooltipTitle = "Settings",
		tooltipLines = { "Theme, window scale, text size, and Live HUD options." },
		onClick = function()
			if HuckSettingsDrawer ~= nil then
				HuckSettingsDrawer.Toggle()
			end
		end,
	})
	settingsBtn:SetPoint("RIGHT", titleCollapseBtn, "LEFT", -6, 0)
	if settingsBtn.SetFrameLevel then
		settingsBtn:SetFrameLevel(interactiveLevel + 1)
	end
	frame.settingsBtn = settingsBtn

	local sessionChipFrame = Theme.StatusPill(title, "Session 0m")
	sessionChipFrame:SetPoint("RIGHT", settingsBtn, "LEFT", -10, 0)
	if sessionChipFrame.SetFrameLevel then
		sessionChipFrame:SetFrameLevel(interactiveLevel)
	end
	frame.sessionChipFrame = sessionChipFrame
	frame.sessionDot = sessionChipFrame.dot
	local sessionChip = sessionChipFrame.label

	title:SetScript("OnMouseUp", function()
		local now = HuckIdentity.StoreValue(SafeCall(GetTime))
		if type(now) == "number" and type(S.lastTitleClick) == "number" and now - S.lastTitleClick < 0.4 then
			ToggleCollapsed()
		end
		if type(now) == "number" then
			S.lastTitleClick = now
		end
	end)
	local function BeginMove()
		if frame.StartMoving then
			frame:StartMoving()
		end
	end
	local function EndMove()
		if frame.StopMovingOrSizing then
			frame:StopMovingOrSizing()
		end
		SaveWindowPoint()
		if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.SyncDock) == "function" then
			HuckSettingsDrawer.SyncDock()
		end
	end
	title:SetScript("OnDragStart", BeginMove)
	title:SetScript("OnDragStop", EndMove)
	frame:SetScript("OnDragStop", EndMove)
	frame:SetScript("OnShow", function()
		if S.captureLock then
			return
		end
		EnsureDB().windowShown = true
	end)
	frame:SetScript("OnHide", function()
		StopTicker()
		if HuckSettingsDrawer ~= nil then
			HuckSettingsDrawer.Hide()
		end
		SaveWindowPoint()
	end)
	local motion = HuckThemeMotion
	if motion ~= nil and type(motion.Attach) == "function" then
		motion.Attach(frame)
	end

	-- Tab bar (36px)
	local tabBar = CreateFrame("Frame", nil, frame)
	tabBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -TITLE_H)
	tabBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -TITLE_H)
	tabBar:SetHeight(TAB_H)
	local tabBannerTex = tabBar:CreateTexture(nil, "BACKGROUND")
	if tabBannerTex.SetDrawLayer then
		tabBannerTex:SetDrawLayer("BACKGROUND", 0)
	end
	tabBannerTex:SetAllPoints(tabBar)
	Theme.SetShown(tabBannerTex, false)
	frame.tabBannerTex = tabBannerTex
	frame.tabBarFill = Theme.Fill(tabBar, Theme.CHROME_HEADER, 1)
	if frame.tabBarFill.SetDrawLayer then
		frame.tabBarFill:SetDrawLayer("BACKGROUND", 1)
	end
	frame.tabBar = tabBar
	local tabRule = Theme.Hairline(tabBar, Theme.BORDER)
	tabRule:SetPoint("BOTTOMLEFT", tabBar, "BOTTOMLEFT", 0, 0)
	tabRule:SetPoint("BOTTOMRIGHT", tabBar, "BOTTOMRIGHT", 0, 0)
	tabRule:SetHeight(1)
	frame.tabRule = tabRule

	local function MakeTab(id, text, width)
		local tab = CreateFrame("Button", nil, tabBar)
		if tab.SetFrameLevel then
			tab:SetFrameLevel(interactiveLevel)
		end
		tab:SetSize(width, 28)
		tab.tabId = id
		tab.hovering = false
		tab.isActive = false
		tab.fill = Theme.Fill(tab, { 0, 0, 0, 0 }, 0)
		tab.edges = Theme.Border(tab, { 0, 0, 0, 0 })
		local label = Theme.Label(tab, "tab", 12, Theme.TEXT_SECONDARY)
		label:SetPoint("CENTER", tab, "CENTER", 0, 0)
		if label.SetJustifyH then
			label:SetJustifyH("CENTER")
		end
		Theme.SetText(label, text)
		tab.label = label
		tab:SetScript("OnEnter", function(self)
			self.hovering = true
			PaintTabPlate(self, self.isActive)
		end)
		tab:SetScript("OnLeave", function(self)
			self.hovering = false
			PaintTabPlate(self, self.isActive)
		end)
		tab:SetScript("OnClick", function()
			SelectTab(id)
		end)
		return tab, label
	end

	local overviewTab, overviewTabLabel = MakeTab("overview", "Overview", 88)
	overviewTab:SetPoint("LEFT", tabBar, "LEFT", 12, 0)
	frame.overviewTab = overviewTab
	frame.overviewTabLabel = overviewTabLabel

	local itemsTab, itemsTabLabel = MakeTab("items", "Items", 66)
	itemsTab:SetPoint("LEFT", overviewTab, "RIGHT", 4, 0)
	frame.itemsTab = itemsTab
	frame.itemsTabLabel = itemsTabLabel

	local characterTab, characterTabLabel = MakeTab("character", "Character", 92)
	characterTab:SetPoint("LEFT", itemsTab, "RIGHT", 4, 0)
	frame.characterTab = characterTab
	frame.characterTabLabel = characterTabLabel

	local ledgerTab, ledgerTabLabel = MakeTab("ledger", "Ledger", 72)
	ledgerTab:SetPoint("LEFT", characterTab, "RIGHT", 4, 0)
	frame.ledgerTab = ledgerTab
	frame.ledgerTabLabel = ledgerTabLabel

	local adviceTab, adviceTabLabel = MakeTab("advice", "Advice", 72)
	adviceTab:SetPoint("LEFT", ledgerTab, "RIGHT", 4, 0)
	adviceTabLabel:ClearAllPoints()
	adviceTabLabel:SetPoint("LEFT", adviceTab, "LEFT", 12, 0)
	frame.adviceTab = adviceTab
	frame.adviceTabLabel = adviceTabLabel

	local adviceBadge = Theme.Tag(adviceTab, "0", { width = 22, height = 16, fontSize = 10 })
	adviceBadge:SetPoint("RIGHT", adviceTab, "RIGHT", -6, 0)
	Theme.SetShown(adviceBadge, false)
	frame.adviceBadge = adviceBadge

	-- Content area (956 x 510)
	local content = CreateFrame("Frame", nil, frame)
	if content.SetFrameLevel then
		content:SetFrameLevel(interactiveLevel)
	end
	content:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -(TITLE_H + TAB_H))
	content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, CONTENT_BOTTOM)
	frame.content = content
	S.content = content

	local paneNames = { "overview", "items", "character", "ledger", "advice" }
	local pi = 1
	while pi <= #paneNames do
		local pname = paneNames[pi]
		local p = CreateFrame("Frame", nil, content)
		p:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
		p:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
		if pname ~= "overview" then
			p:Hide()
		end
		S.panes[pname] = p
		pi = pi + 1
	end

	-- Footer (30px): Data Age pills on left; Scale & clickable Theme trigger on right
	local footer = CreateFrame("Frame", nil, frame)
	footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 2, 2)
	footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
	footer:SetHeight(FOOTER_H - 2)
	if footer.SetFrameLevel then
		footer:SetFrameLevel(interactiveLevel)
	end
	local footerBg = CreateFrame("Frame", nil, frame)
	footerBg:SetAllPoints(footer)
	if footerBg.EnableMouse then
		footerBg:EnableMouse(false)
	end
	if footerBg.SetFrameLevel then
		footerBg:SetFrameLevel(bgLevel)
	end
	local footerMatTex = footerBg:CreateTexture(nil, "BACKGROUND")
	if footerMatTex.SetDrawLayer then
		footerMatTex:SetDrawLayer("BACKGROUND", 0)
	end
	footerMatTex:SetAllPoints(footerBg)
	Theme.SetShown(footerMatTex, false)
	frame.footerMatTex = footerMatTex
	frame.footerFill = Theme.Fill(footerBg, Theme.CHROME_HEADER, 1)
	if frame.footerFill.SetDrawLayer then
		frame.footerFill:SetDrawLayer("BACKGROUND", 1)
	end
	local footerRule = Theme.Hairline(footerBg, Theme.BORDER_SUBTLE)
	footerRule:SetPoint("TOPLEFT", footerBg, "TOPLEFT", 0, 0)
	footerRule:SetPoint("TOPRIGHT", footerBg, "TOPRIGHT", 0, 0)
	footerRule:SetHeight(1)
	frame.footerRule = footerRule
	frame.footerBg = footerBg
	frame.footer = footer

	local footerAges = Theme.Row(footer, 6)
	footerAges:SetPoint("LEFT", footer, "LEFT", 12, 0)
	if footerAges.SetFrameLevel then
		footerAges:SetFrameLevel(interactiveLevel)
	end
	frame.footerAges = footerAges
	frame.ageMoney = footerAges:Add(Theme.StatusPill(footer, "Money live"))
	frame.ageInv = footerAges:Add(Theme.StatusPill(footer, "Bags live"))
	frame.ageBank = footerAges:Add(Theme.StatusPill(footer, "Bank cached"))
	frame.agePrices = footerAges:Add(Theme.StatusPill(footer, "Prices live"))
	local agePills = { frame.ageMoney, frame.ageInv, frame.ageBank, frame.agePrices }
	local apiIdx = 1
	while apiIdx <= #agePills do
		if agePills[apiIdx] ~= nil and agePills[apiIdx].SetFrameLevel then
			agePills[apiIdx]:SetFrameLevel(interactiveLevel)
		end
		apiIdx = apiIdx + 1
	end
	footerAges:Layout()

	local footerThemeBtn = Theme.Button(footer, "Theme: WoW-Native Bronze", {
		variant = "secondary",
		width = 166,
		height = 22,
		fontSize = 11,
		tooltipTitle = "Display & Theme",
		tooltipLines = { "Open Settings to change theme, window scale, or text size." },
		onClick = function()
			if HuckSettingsDrawer ~= nil then
				HuckSettingsDrawer.Toggle()
			end
		end,
	})
	footerThemeBtn:SetPoint("RIGHT", footer, "RIGHT", -10, 0)
	if footerThemeBtn.SetFrameLevel then
		footerThemeBtn:SetFrameLevel(interactiveLevel)
	end
	frame.footerThemeBtn = footerThemeBtn

	local footerScale = Theme.Label(footer, "body", 11, Theme.MUTED)
	footerScale:SetPoint("RIGHT", footerThemeBtn, "LEFT", -10, 0)
	Theme.SetText(footerScale, "Scale 100%")
	frame.footerScale = footerScale

	local sampleBadge = Theme.Label(footer, "body", 11, Theme.ACCENT)
	sampleBadge:SetPoint("RIGHT", footerScale, "LEFT", -10, 0)
	Theme.SetText(sampleBadge, "SAMPLE DATA")
	sampleBadge:Hide()
	frame.sampleBadge = sampleBadge

	-- Collapsed Ticker bar (640 x 44)
	local tickerBar = CreateFrame("Frame", nil, frame)
	if tickerBar.SetFrameLevel then
		tickerBar:SetFrameLevel(interactiveLevel)
	end
	tickerBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 44, -8)
	tickerBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -44, -8)
	tickerBar:SetHeight(28)
	tickerBar:Hide()
	frame.tickerBar = tickerBar

	local tickerTitle = Theme.Label(tickerBar, "title", 13, Theme.ACCENT)
	tickerTitle:SetPoint("LEFT", tickerBar, "LEFT", 0, 0)
	Theme.SetText(tickerTitle, "HUCK")
	frame.tickerTitle = tickerTitle

	local tickerCollapse = Theme.Button(tickerBar, COLLAPSE_COLLAPSED, {
		variant = "secondary",
		width = 24,
		height = 24,
		fontSize = 12,
		style = "title",
		tooltipTitle = "Expand dashboard",
		tooltipLines = { "Expand to the full 960x620 Huck window." },
		onClick = function()
			ToggleCollapsed()
		end,
	})
	tickerCollapse:SetPoint("RIGHT", tickerBar, "RIGHT", 0, 0)
	frame.tickerCollapse = tickerCollapse
	frame.collapseBtnText = tickerCollapse.label

	frame.tickerMoney = Theme.Money(tickerBar, { size = 10, fontSize = 13, withCopper = false })
	Theme.PlaceMoney(frame.tickerMoney, tickerTitle, "RIGHT", 10, 0)
	frame.tickerDelta = Theme.Money(tickerBar, { size = 9, fontSize = 11, withCopper = false })
	Theme.PlaceMoney(frame.tickerDelta, frame.tickerMoney.silverCoin, "RIGHT", 10, 0)

	frame.tickerRatePill = Theme.Tag(tickerBar, "-/hr", { width = 76, height = 22, fontSize = 11 })
	frame.tickerRatePill:SetPoint("RIGHT", tickerCollapse, "LEFT", -8, 0)
	frame.tickerRateChip = frame.tickerRatePill
	frame.tickerRate = frame.tickerRatePill.label

	frame.tickerTimeChip = Theme.StatusPill(tickerBar, "0m")
	frame.tickerTimeChip:SetPoint("RIGHT", frame.tickerRatePill, "LEFT", -8, 0)
	frame.tickerTime = frame.tickerTimeChip.label

	S.window = frame

	if HuckSettingsDrawer ~= nil then
		HuckSettingsDrawer.Build(frame)
		frame.scaleChips = HuckSettingsDrawer.ScaleButtons()
	end
	if HuckOverview ~= nil then
		HuckOverview.Build(S.panes.overview)
		HuckOverview.AttachChrome(charChip, sessionChip, nil, {
			sessionChipFrame = sessionChipFrame,
			footerAges = footerAges,
			ageMoney = frame.ageMoney,
			ageInv = frame.ageInv,
			ageBank = frame.ageBank,
			agePrices = frame.agePrices,
		})
	end
	if HuckItems ~= nil then
		HuckItems.Build(S.panes.items)
	end
	if HuckCharacter ~= nil then
		HuckCharacter.Build(S.panes.character)
	end
	if HuckLedger ~= nil then
		HuckLedger.Build(S.panes.ledger)
	end
	if HuckAdvice ~= nil then
		HuckAdvice.Build(S.panes.advice)
	end
	if S.themeBound ~= true then
		S.themeBound = true
		Theme.OnThemeChanged(function()
			PaintShellTheme()
			if S.window ~= nil and S.window:IsShown() == true then
				RefreshActive()
			end
		end)
	end
	SelectTab("overview")
	ApplySavedScale()
	RestoreWindowPoint()
	PaintShellTheme()
end

local function PresentWindow()
	if S.window ~= nil then
		S.window:Show()
		if S.window.Raise then
			S.window:Raise()
		end
	end
	local motion = HuckThemeMotion
	if motion ~= nil and type(motion.Sync) == "function" then
		motion.Sync()
	end
	RefreshAll()
	StartTicker()
end

function Dashboard.Init()
	if Dashboard.created then
		BuildMinimap()
		return
	end
	EnsureDB()
	BuildMinimap()
	BuildWindow()
	Dashboard.created = true
end

function Dashboard.IsShown()
	return S.window ~= nil and S.window:IsShown() == true
end

function Dashboard.Hide()
	if not S.captureLock then
		EnsureDB().windowShown = false
	end
	StopTicker()
	if HuckSettingsDrawer ~= nil then
		HuckSettingsDrawer.Hide()
	end
	if S.window ~= nil then
		S.window:Hide()
	end
	local motion = HuckThemeMotion
	if motion ~= nil and type(motion.Sync) == "function" then
		motion.Sync()
	end
end

function Dashboard.Show(opts)
	opts = opts or {}
	Dashboard.Init()
	if HuckOverview ~= nil then
		HuckOverview.ResetView()
	end
	if HuckItems ~= nil then
		HuckItems.ResetView()
	end
	if HuckCharacter ~= nil then
		HuckCharacter.ResetView()
	end
	if HuckLedger ~= nil then
		HuckLedger.ResetView()
	end
	if HuckAdvice ~= nil then
		HuckAdvice.ResetView()
	end
	SelectTab("overview")
	local savedLock = S.captureLock
	if opts.persist == false then
		S.captureLock = true
	end
	SetCollapsed(false)
	PresentWindow()
	S.captureLock = savedLock
end

function Dashboard.OnEntering(_isInitialLogin, _isReloadingUi)
	if S.captureLock then
		return
	end
	Dashboard.Init()
	local ui = EnsureDB()
	ApplySavedScale()
	RestoreWindowPoint()
	S.collapsed = ui.windowCollapsed == true
	ApplyCollapsed()
	if ui.windowShown == true then
		if Dashboard.IsShown() ~= true then
			PresentWindow()
		end
		return
	end
	if Dashboard.IsShown() then
		Dashboard.Hide()
	end
end

function Dashboard.Toggle()
	Dashboard.Init()
	if Dashboard.IsShown() then
		Dashboard.Hide()
		return
	end
	Dashboard.Show()
end

function Dashboard.ToggleMinimap()
	local ui = EnsureDB()
	BuildMinimap()
	if ui.minimapHidden == true then
		ui.minimapHidden = false
		if S.minimapButton ~= nil then
			S.minimapButton:Show()
			ApplyMinimapAngle()
			pcall(print, "Huck: minimap button restored.")
		else
			pcall(print, "Huck: minimap button will show when a minimap is available. Type /huck show to open the dashboard.")
		end
		return
	end
	ui.minimapHidden = true
	if S.minimapButton ~= nil then
		S.minimapButton:Hide()
	end
	pcall(print, "Huck: minimap button hidden. Type /huck minimap to restore it.")
end

function Dashboard.MinimapShown()
	return S.minimapButton ~= nil and S.minimapButton:IsShown() == true
end

function Dashboard.Window()
	return S.window
end

function Dashboard.ActiveTab()
	return S.activeTab
end

function Dashboard.SelectTab(name)
	SelectTab(name)
end

function Dashboard.Refresh()
	RefreshAll()
end

function Dashboard.RefreshActive()
	RefreshActive()
end

function Dashboard.SetCollapsed(on)
	SetCollapsed(on == true)
end

function Dashboard.IsCollapsed()
	return S.collapsed == true
end

function Dashboard.MinimapButton()
	return S.minimapButton
end

function Dashboard.SetCaptureLock(on)
	S.captureLock = on == true
end

function Dashboard.SetDemoBadge(on)
	if S.window == nil or S.window.sampleBadge == nil then
		return
	end
	Theme.SetShown(S.window.sampleBadge, on == true)
end

function Dashboard.CenterForShots()
	Dashboard.Init()
	if S.window == nil then
		return
	end
	if S.window.SetScale then
		S.window:SetScale(1)
	end
	S.window:ClearAllPoints()
	S.window:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	S.collapsed = false
	ApplyCollapsed()
	if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.SyncDock) == "function" then
		HuckSettingsDrawer.SyncDock()
	end
	if S.window.Show then
		S.window:Show()
	end
	if S.window.Raise then
		S.window:Raise()
	end
end

function Dashboard.RestoreAfterShots()
	if S.window == nil then
		return
	end
	ApplySavedScale()
	RestoreWindowPoint()
	PaintFooterControls()
end

function Dashboard.RestorePosition()
	RestoreWindowPoint()
end

function Dashboard.SetWindowScale(raw)
	SetWindowScale(raw)
end

function Dashboard.WindowScale()
	return SavedWindowScale()
end

function Dashboard.WindowRect()
	if S.window == nil then
		return nil
	end
	local scale = EffectiveScaleOf(S.window)
	local left = S.window.GetLeft and S.window:GetLeft()
	local right = S.window.GetRight and S.window:GetRight()
	local top = S.window.GetTop and S.window:GetTop()
	local bottom = S.window.GetBottom and S.window:GetBottom()
	local width = S.window.GetWidth and S.window:GetWidth()
	local height = S.window.GetHeight and S.window:GetHeight()
	local windowScale = 1
	if S.window.GetScale then
		local raw = S.window:GetScale()
		if type(raw) == "number" and raw ~= 0 then
			windowScale = raw
		end
	end
	local function Scaled(value)
		if type(value) ~= "number" then
			return nil
		end
		return value * scale
	end
	return {
		left = Scaled(left),
		right = Scaled(right),
		top = Scaled(top),
		bottom = Scaled(bottom),
		width = Scaled(width),
		height = Scaled(height),
		scale = windowScale,
		effectiveScale = scale,
		uiLeft = left,
		uiRight = right,
		uiTop = top,
		uiBottom = bottom,
		uiWidth = width,
		uiHeight = height,
	}
end

HuckDashboard = Dashboard

_G.HEADER_HUCK = "Huck"
_G.BINDING_HEADER_HUCK = "Huck"
_G.BINDING_NAME_TOGGLEHUCKDASHBOARD = "Toggle Huck dashboard"

_G.Huck_ToggleDashboard = function()
	if HuckDashboard ~= nil then
		HuckDashboard.Toggle()
	end
end
