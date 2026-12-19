local Shots = {
	STEP_WAIT = 0.4,
	SHOT_TIMEOUT = 6,
}

local running = false
local demo = false
local runMode = "tabs"
local activeSteps
local savedThemeId
local savedSettingsShown
local savedCollapsed
local sample
local startedAt
local startedServerTime
local steps
local stepIndex
local stepToken = 0
local waiting
local savedFormat
local savedQuality
local frame

local STEP_IDS = {
	"overview-levelling",
	"overview-all",
	"overview-session",
	"items-all",
	"items-bank",
	"character",
	"ledger-session",
	"ledger-retained",
	"advice-all",
	"advice-ah",
	"advice-empty",
	"minimap",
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

local function After(seconds, fn)
	if C_Timer ~= nil and type(C_Timer.After) == "function" then
		C_Timer.After(seconds, fn)
		return
	end
	fn()
end

local function EnsureUi()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	if type(HuckDB.ui) ~= "table" then
		HuckDB.ui = {}
	end
	return HuckDB.ui
end

local function NowStamp()
	local serverTime = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	local stamp
	if type(serverTime) == "number" and type(date) == "function" then
		stamp = HuckIdentity.StoreValue(SafeCall(date, "!%Y-%m-%dT%H:%M:%SZ", serverTime))
	end
	local elapsed = HuckIdentity.StoreValue(SafeCall(GetTime))
	return stamp, serverTime, elapsed
end

local function InLockdown()
	if type(InCombatLockdown) ~= "function" then
		return false
	end
	local value = HuckIdentity.StoreValue(SafeCall(InCombatLockdown))
	return value == true
end

function Shots.IsDemo()
	return demo == true
end

function Shots.IsRunning()
	return running == true
end

local THEME_VARIANTS = {
	{ suffix = "", variant = "full" },
	{ suffix = "-settings", variant = "settings" },
	{ suffix = "-collapsed", variant = "collapsed" },
}

local function RegisteredThemes()
	if HuckTheme ~= nil and type(HuckTheme.ListThemes) == "function" then
		local list = HuckTheme.ListThemes()
		if type(list) == "table" and #list > 0 then
			return list
		end
	end
	return { { id = "bronze", name = "WoW-Native Bronze" } }
end

local function BuildTabSteps()
	local out = {}
	local i = 1
	while i <= #STEP_IDS do
		out[i] = { id = STEP_IDS[i], kind = "tab" }
		i = i + 1
	end
	return out
end

local function BuildThemeSteps(onlyThemeId)
	local themes = RegisteredThemes()
	local wanted = type(onlyThemeId) == "string" and string.lower(onlyThemeId) or nil
	local matched = {}
	local i = 1
	while i <= #themes do
		local info = themes[i]
		if type(info) == "table" and type(info.id) == "string" then
			if wanted == nil or string.lower(info.id) == wanted then
				matched[#matched + 1] = info.id
			end
		end
		i = i + 1
	end
	if wanted ~= nil and #matched == 0 then
		return nil, themes
	end
	local out = {}
	local t = 1
	while t <= #matched do
		local tid = matched[t]
		local v = 1
		while v <= #THEME_VARIANTS do
			local spec = THEME_VARIANTS[v]
			out[#out + 1] = {
				id = "theme-" .. tid .. spec.suffix,
				kind = "theme",
				themeId = tid,
				variant = spec.variant,
			}
			v = v + 1
		end
		t = t + 1
	end
	return out, themes
end

function Shots.StepIds()
	return STEP_IDS
end

function Shots.ThemeStepIds(onlyThemeId)
	local built = BuildThemeSteps(onlyThemeId)
	if type(built) ~= "table" then
		return nil
	end
	local ids = {}
	local i = 1
	while i <= #built do
		ids[i] = built[i].id
		i = i + 1
	end
	return ids
end

local function Sample()
	if type(sample) == "table" then
		return sample
	end
	if HuckSampleData ~= nil and HuckSampleData.Build ~= nil then
		sample = HuckSampleData.Build()
	end
	return sample
end

function Shots.ViewSnapshot()
	if demo == true then
		local pack = Sample()
		if type(pack) == "table" then
			return pack.snapshot
		end
		return nil
	end
	if type(HuckDB) == "table" then
		return HuckDB.latest
	end
	return nil
end

function Shots.ViewCharacter()
	if demo ~= true then
		return nil
	end
	local pack = Sample()
	if type(pack) == "table" then
		return pack.character
	end
	return nil
end

function Shots.ViewSession()
	if demo ~= true then
		return nil
	end
	local pack = Sample()
	if type(pack) == "table" then
		return pack.session
	end
	return nil
end

function Shots.ViewSessionId()
	if demo ~= true then
		return nil
	end
	local pack = Sample()
	if type(pack) == "table" and type(pack.sessionId) == "string" then
		return pack.sessionId
	end
	return nil
end

function Shots.ViewSessionCount()
	if demo ~= true then
		return nil
	end
	local pack = Sample()
	if type(pack) == "table" and type(pack.sessionCount) == "number" then
		return pack.sessionCount
	end
	return 30
end

function Shots.ViewHistory()
	if demo ~= true then
		return nil
	end
	local pack = Sample()
	if type(pack) == "table" then
		return pack.history
	end
	return nil
end

function Shots.ViewLedger()
	if demo ~= true then
		return nil
	end
	local pack = Sample()
	if type(pack) == "table" then
		return pack.ledger
	end
	return nil
end

function Shots.ViewTelemetryLedger()
	if demo ~= true then
		return {}
	end
	local pack = Sample()
	if type(pack) == "table" and type(pack.telemetryLedger) == "table" then
		return pack.telemetryLedger
	end
	return {}
end

function Shots.ViewChartBundle()
	if demo ~= true then
		return nil
	end
	local pack = Sample()
	if type(pack) == "table" then
		return pack.chart
	end
	return nil
end

local function GetCVarText(name)
	if type(GetCVar) ~= "function" then
		return nil
	end
	return HuckIdentity.StoreValue(SafeCall(GetCVar, name))
end

local function SetCVarText(name, value)
	if type(SetCVar) ~= "function" or value == nil then
		return
	end
	SafeCall(SetCVar, name, value)
end

local function CaptureCVars()
	savedFormat = GetCVarText("screenshotFormat")
	savedQuality = GetCVarText("screenshotQuality")
	SetCVarText("screenshotFormat", "png")
	SetCVarText("screenshotQuality", "10")
end

local function RestoreCVars()
	if savedFormat ~= nil then
		SetCVarText("screenshotFormat", savedFormat)
	end
	if savedQuality ~= nil then
		SetCVarText("screenshotQuality", savedQuality)
	end
	savedFormat = nil
	savedQuality = nil
end

local function ScreenMetrics()
	local width = HuckIdentity.StoreValue(SafeCall(GetScreenWidth))
	local height = HuckIdentity.StoreValue(SafeCall(GetScreenHeight))
	local physicalWidth, physicalHeight
	if type(GetPhysicalScreenSize) == "function" then
		physicalWidth, physicalHeight = SafeCall(GetPhysicalScreenSize)
		physicalWidth = HuckIdentity.StoreValue(physicalWidth)
		physicalHeight = HuckIdentity.StoreValue(physicalHeight)
	end
	return {
		screenWidth = width,
		screenHeight = height,
		physicalWidth = physicalWidth,
		physicalHeight = physicalHeight,
	}
end

local function WindowRect()
	if HuckDashboard == nil or HuckDashboard.WindowRect == nil then
		return nil
	end
	return HuckDashboard.WindowRect()
end

local function Print(message)
	pcall(print, message)
end

local function ApplyThemeStep(step)
	if HuckTheme ~= nil and type(HuckTheme.SetTheme) == "function" then
		HuckTheme.SetTheme(step.themeId, { persist = false })
	end
	if HuckAdvice ~= nil and HuckAdvice.SetForceEmpty ~= nil then
		HuckAdvice.SetForceEmpty(false)
	end
	if HuckOverview ~= nil and HuckOverview.SetPreviewMaxLevel ~= nil then
		HuckOverview.SetPreviewMaxLevel(false)
	end
	if HuckDashboard ~= nil and HuckDashboard.SetCollapsed ~= nil then
		HuckDashboard.SetCollapsed(step.variant == "collapsed")
	end
	if HuckDashboard ~= nil and HuckDashboard.SelectTab ~= nil then
		HuckDashboard.SelectTab("overview")
	end
	if HuckOverview ~= nil and HuckOverview.SetChartRange ~= nil then
		HuckOverview.SetChartRange("all")
	end
	if HuckSettingsDrawer ~= nil then
		if step.variant == "settings" and HuckSettingsDrawer.Show ~= nil then
			HuckSettingsDrawer.Show()
		elseif HuckSettingsDrawer.Hide ~= nil then
			HuckSettingsDrawer.Hide()
		end
	end
end

local function ApplyStep(step)
	if type(step) == "string" then
		step = { id = step, kind = "tab" }
	end
	if step.kind == "theme" then
		ApplyThemeStep(step)
		return
	end
	local id = step.id
	if HuckSettingsDrawer ~= nil and HuckSettingsDrawer.Hide ~= nil then
		HuckSettingsDrawer.Hide()
	end
	if HuckDashboard ~= nil and HuckDashboard.SetCollapsed ~= nil then
		HuckDashboard.SetCollapsed(id == "minimap")
	end
	if HuckAdvice ~= nil and HuckAdvice.SetForceEmpty ~= nil then
		HuckAdvice.SetForceEmpty(id == "advice-empty")
	end
	if HuckOverview ~= nil and HuckOverview.SetPreviewMaxLevel ~= nil then
		if id == "overview-all" then
			HuckOverview.SetPreviewMaxLevel(true)
		else
			HuckOverview.SetPreviewMaxLevel(false)
		end
	end
	if HuckDashboard ~= nil and HuckDashboard.SelectTab ~= nil then
		if id == "overview-levelling" or id == "overview-all" or id == "overview-session" or id == "minimap" then
			HuckDashboard.SelectTab("overview")
		elseif id == "items-all" or id == "items-bank" then
			HuckDashboard.SelectTab("items")
		elseif id == "character" then
			HuckDashboard.SelectTab("character")
		elseif id == "ledger-session" or id == "ledger-retained" then
			HuckDashboard.SelectTab("ledger")
		elseif id == "advice-all" or id == "advice-ah" or id == "advice-empty" then
			HuckDashboard.SelectTab("advice")
		end
	end
	if id == "overview-levelling" and HuckOverview ~= nil and HuckOverview.Refresh ~= nil then
		HuckOverview.Refresh()
	elseif id == "overview-all" and HuckOverview ~= nil then
		HuckOverview.SetChartRange("all")
	elseif id == "overview-session" and HuckOverview ~= nil then
		HuckOverview.SetChartRange("session")
	elseif id == "items-all" and HuckItems ~= nil then
		HuckItems.SetLocation("all")
	elseif id == "items-bank" and HuckItems ~= nil then
		HuckItems.SetLocation("bank")
	elseif id == "ledger-session" and HuckLedger ~= nil then
		HuckLedger.SetFilter("session")
	elseif id == "ledger-retained" and HuckLedger ~= nil then
		HuckLedger.SetFilter("retained")
	elseif id == "advice-all" and HuckAdvice ~= nil then
		HuckAdvice.SetVerdict("all")
	elseif id == "advice-ah" and HuckAdvice ~= nil then
		HuckAdvice.SetVerdict("ah")
	end
end

local Finish
local Advance
local WriteManifest

local function CheckWindowSelfCheck(win)
	if HuckSelfCheck == nil or win == nil then
		return nil
	end
	local ok, result = pcall(HuckSelfCheck.Check, win)
	if not ok or type(result) ~= "table" then
		return nil
	end
	local detail = {}
	local n = 1
	while n <= #result.rows and n <= 25 do
		detail[n] = result.rows[n]
		n = n + 1
	end
	return {
		leaves = result.leaves,
		overlap = result.counts.overlap,
		outside = result.counts.outside,
		truncated = result.counts.truncated,
		straddle = result.counts.straddle,
		occluded = result.counts.occluded or 0,
		rows = detail,
	}
end

local function RecordStep(step, status)
	local id = type(step) == "table" and step.id or step
	local stamp, serverTime, elapsed = NowStamp()
	local rect = WindowRect()
	local row = {
		id = id,
		status = status,
		at = stamp,
		serverTime = serverTime,
		elapsed = elapsed,
	}
	if type(step) == "table" and type(step.themeId) == "string" then
		row.themeId = step.themeId
		row.variant = step.variant
	elseif HuckTheme ~= nil and type(HuckTheme.ActiveThemeId) == "function" then
		row.themeId = HuckTheme.ActiveThemeId()
	end
	if type(rect) == "table" then
		row.left = rect.left
		row.right = rect.right
		row.top = rect.top
		row.bottom = rect.bottom
		row.width = rect.width
		row.height = rect.height
		row.scale = rect.scale
		row.effectiveScale = rect.effectiveScale
	end
	if HuckDashboard ~= nil and type(HuckDashboard.Window) == "function" then
		row.selfCheck = CheckWindowSelfCheck(HuckDashboard.Window())
	end
	if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.IsShown) == "function" and HuckSettingsDrawer.IsShown() == true then
		if type(HuckSettingsDrawer.Window) == "function" then
			row.drawerSelfCheck = CheckWindowSelfCheck(HuckSettingsDrawer.Window())
		end
	end
	steps[#steps + 1] = row
	WriteManifest()
end

WriteManifest = function()
	if type(steps) ~= "table" then
		return
	end
	local ui = EnsureUi()
	local stamp, serverTime, elapsed = NowStamp()
	local screen = ScreenMetrics()
	local manifest = {
		mode = runMode,
		startedAt = startedAt,
		startedServerTime = startedServerTime,
		endedAt = stamp,
		endedServerTime = serverTime,
		endedElapsed = elapsed,
		demo = demo == true,
		stepCount = #steps,
		steps = steps,
		screenWidth = screen.screenWidth,
		screenHeight = screen.screenHeight,
		physicalWidth = screen.physicalWidth,
		physicalHeight = screen.physicalHeight,
	}
	ui.shots = manifest
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	HuckDB.ui = ui
	HuckDB.shots = manifest
end

local function StopHarness(doReload)
	if running ~= true then
		return
	end
	if HuckOverview ~= nil and HuckOverview.SetPreviewMaxLevel ~= nil then
		HuckOverview.SetPreviewMaxLevel(nil)
	end
	WriteManifest()
	RestoreCVars()
	if type(savedThemeId) == "string" and HuckTheme ~= nil and type(HuckTheme.SetTheme) == "function" then
		if HuckTheme.ActiveThemeId == nil or HuckTheme.ActiveThemeId() ~= savedThemeId then
			HuckTheme.SetTheme(savedThemeId, { persist = false })
		end
	end
	if HuckDashboard ~= nil then
		if HuckDashboard.SetCaptureLock ~= nil then
			HuckDashboard.SetCaptureLock(false)
		end
		if HuckDashboard.SetDemoBadge ~= nil then
			HuckDashboard.SetDemoBadge(false)
		end
		if HuckDashboard.SetCollapsed ~= nil and savedCollapsed ~= nil then
			HuckDashboard.SetCollapsed(savedCollapsed == true)
		end
		if HuckDashboard.RestoreAfterShots ~= nil then
			HuckDashboard.RestoreAfterShots()
		end
	end
	if HuckSettingsDrawer ~= nil then
		local isCollapsed = HuckDashboard ~= nil and type(HuckDashboard.IsCollapsed) == "function" and HuckDashboard.IsCollapsed() == true
		if savedSettingsShown == true and not isCollapsed and HuckSettingsDrawer.Show ~= nil then
			HuckSettingsDrawer.Show()
		elseif HuckSettingsDrawer.Hide ~= nil then
			HuckSettingsDrawer.Hide()
		end
	end
	if HuckLivePanel ~= nil and HuckLivePanel.RestoreAfterShots ~= nil then
		HuckLivePanel.RestoreAfterShots()
	end
	running = false
	demo = false
	runMode = "tabs"
	activeSteps = nil
	steps = nil
	savedThemeId = nil
	savedSettingsShown = nil
	savedCollapsed = nil
	sample = nil
	waiting = nil
	if doReload == true then
		-- The client only reloads on a key press, and this runs from a timer, so
		-- the player is asked to do it. The manifest also saves on logout.
		Print("Huck: shots finished. Type /reload to save the results.")
	end
end

Finish = function()
	StopHarness(true)
end

local function OnShotEvent(event)
	if running ~= true or waiting ~= true then
		return
	end
	waiting = false
	local step = type(activeSteps) == "table" and activeSteps[stepIndex] or nil
	local status = "failed"
	if event == "SCREENSHOT_SUCCEEDED" then
		status = "succeeded"
	end
	RecordStep(step, status)
	Advance()
end

local function TakeScreenshot()
	local token = stepToken
	local step = type(activeSteps) == "table" and activeSteps[stepIndex] or nil
	waiting = true
	if type(Screenshot) ~= "function" then
		waiting = false
		RecordStep(step, "unavailable")
		Advance()
		return
	end
	SafeCall(Screenshot)
	if running ~= true or token ~= stepToken then
		return
	end
	if waiting ~= true then
		return
	end
	After(Shots.SHOT_TIMEOUT, function()
		if running ~= true or token ~= stepToken or waiting ~= true then
			return
		end
		waiting = false
		RecordStep(step, "timeout")
		Advance()
	end)
end

local function RunStep()
	local step = type(activeSteps) == "table" and activeSteps[stepIndex] or nil
	if type(step) ~= "table" or type(step.id) ~= "string" then
		Finish()
		return
	end
	stepToken = stepToken + 1
	local token = stepToken
	ApplyStep(step)
	After(Shots.STEP_WAIT, function()
		if running ~= true or token ~= stepToken then
			return
		end
		TakeScreenshot()
	end)
end

Advance = function()
	stepIndex = stepIndex + 1
	if type(activeSteps) ~= "table" or stepIndex > #activeSteps then
		Finish()
		return
	end
	RunStep()
end

local function ThemeIdList(themes)
	local names = {}
	local i = 1
	while i <= #themes do
		if type(themes[i]) == "table" and type(themes[i].id) == "string" then
			names[#names + 1] = themes[i].id
		end
		i = i + 1
	end
	return table.concat(names, ", ")
end

function Shots.Run(useDemo, opts)
	if running == true then
		Print("Huck: shots already running.")
		return false
	end
	if InLockdown() then
		Print("Huck: /huck shots is blocked in combat.")
		return false
	end
	opts = type(opts) == "table" and opts or {}
	local mode = opts.mode == "themes" and "themes" or "tabs"
	local plan
	if mode == "themes" then
		local themes
		plan, themes = BuildThemeSteps(opts.themeId)
		if plan == nil then
			Print("Huck: unknown theme '" .. tostring(opts.themeId) .. "'. Valid themes: " .. ThemeIdList(themes or {}))
			return false
		end
	else
		plan = BuildTabSteps()
	end
	demo = useDemo == true
	runMode = mode
	activeSteps = plan
	if demo == true then
		sample = nil
		Sample()
	end
	savedThemeId = (HuckTheme ~= nil and type(HuckTheme.ActiveThemeId) == "function") and HuckTheme.ActiveThemeId() or nil
	savedSettingsShown = (HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.IsShown) == "function") and HuckSettingsDrawer.IsShown() == true or false
	savedCollapsed = (HuckDashboard ~= nil and type(HuckDashboard.IsCollapsed) == "function") and HuckDashboard.IsCollapsed() == true or false
	local ui = EnsureUi()
	ui.pendingShots = nil
	running = true
	steps = {}
	stepIndex = 1
	waiting = false
	local stamp, serverTime = NowStamp()
	startedAt = stamp
	startedServerTime = serverTime
	CaptureCVars()
	if HuckLivePanel ~= nil and HuckLivePanel.HideForShots ~= nil then
		HuckLivePanel.HideForShots()
	end
	if HuckDashboard ~= nil then
		if HuckDashboard.SetCaptureLock ~= nil then
			HuckDashboard.SetCaptureLock(true)
		end
		if HuckDashboard.Show ~= nil then
			HuckDashboard.Show()
		end
		if HuckDashboard.CenterForShots ~= nil then
			HuckDashboard.CenterForShots()
		end
		if HuckDashboard.SetDemoBadge ~= nil then
			HuckDashboard.SetDemoBadge(demo)
		end
	end
	if mode == "themes" then
		if demo == true then
			Print("Huck: capturing theme demo shots (" .. tostring(#plan) .. " steps). SAMPLE DATA is never exported or published.")
		else
			Print("Huck: capturing theme shots (" .. tostring(#plan) .. " steps).")
		end
	elseif demo == true then
		Print("Huck: capturing demo shots. SAMPLE DATA is never exported or published.")
	else
		Print("Huck: capturing shots.")
	end
	RunStep()
	return true
end

function Shots.RunThemes(useDemo, onlyThemeId)
	return Shots.Run(useDemo, { mode = "themes", themeId = onlyThemeId })
end

function Shots.Stop()
	if running ~= true then
		return false
	end
	StopHarness(false)
	return true
end

function Shots.Slash(rest)
	local text = type(rest) == "string" and string.gsub(string.gsub(rest, "^%s+", ""), "%s+$", "") or ""
	if text == "" then
		Shots.Run(false)
		return true
	end
	local lower = string.lower(text)
	if lower == "demo" then
		Shots.Run(true)
		return true
	end
	if lower == "themes" then
		Shots.RunThemes(false)
		return true
	end
	if lower == "themes demo" or lower == "demo themes" then
		Shots.RunThemes(true)
		return true
	end
	if lower == "stop" then
		if Shots.Stop() then
			Print("Huck: shots stopped.")
		else
			Print("Huck: shots not running.")
		end
		return true
	end
	local tokens = {}
	for tok in string.gmatch(lower, "%S+") do
		tokens[#tokens + 1] = tok
	end
	if #tokens == 2 and tokens[1] == "theme" then
		Shots.RunThemes(false, tokens[2])
		return true
	end
	if #tokens == 3 and tokens[1] == "theme" and tokens[3] == "demo" then
		Shots.RunThemes(true, tokens[2])
		return true
	end
	if #tokens == 3 and tokens[1] == "demo" and tokens[2] == "theme" then
		Shots.RunThemes(true, tokens[3])
		return true
	end
	return false
end

local function PendingMode(value)
	if value == true or value == "live" then
		return false, "tabs"
	end
	if value == "demo" then
		return true, "tabs"
	end
	if value == "themes" then
		return false, "themes"
	end
	if value == "themes-demo" then
		return true, "themes"
	end
	return nil, nil
end

local function MaybePending()
	if running == true then
		return
	end
	local ui = EnsureUi()
	local useDemo = PendingMode(ui.pendingShots)
	if useDemo == nil then
		return
	end
	After(1.5, function()
		if running == true then
			return
		end
		local again = EnsureUi()
		local pendingDemo, pendingKind = PendingMode(again.pendingShots)
		if pendingDemo == nil then
			return
		end
		Shots.Run(pendingDemo, { mode = pendingKind })
	end)
end

function Shots.OnEvent(event)
	if event == "PLAYER_ENTERING_WORLD" then
		MaybePending()
		return
	end
	if event == "PLAYER_LOGOUT" then
		if running == true then
			WriteManifest()
			RestoreCVars()
		end
		return
	end
	if event == "SCREENSHOT_SUCCEEDED" or event == "SCREENSHOT_FAILED" then
		OnShotEvent(event)
	end
end

function Shots.Init()
	if frame ~= nil then
		return
	end
	if type(CreateFrame) ~= "function" then
		return
	end
	frame = CreateFrame("Frame", "HuckShotsFrame")
	HuckIdentity.RegisterEvent(frame, "SCREENSHOT_SUCCEEDED")
	HuckIdentity.RegisterEvent(frame, "SCREENSHOT_FAILED")
	HuckIdentity.RegisterEvent(frame, "PLAYER_ENTERING_WORLD")
	HuckIdentity.RegisterEvent(frame, "PLAYER_LOGOUT")
	frame:SetScript("OnEvent", function(_, event)
		Shots.OnEvent(event)
	end)
	if type(IsLoggedIn) == "function" and HuckIdentity.StoreValue(SafeCall(IsLoggedIn)) == true then
		MaybePending()
	end
end

HuckShots = Shots
