local SelfCheck = {}
HuckSelfCheck = SelfCheck

local EPS = 1
local MAX_ROWS = 80
local MAX_TEXT = 28
local MAX_DEPTH = 40
local TABS = { "overview", "items", "character", "ledger", "advice" }
local CONTROLS = { Button = true, CheckButton = true, EditBox = true, Slider = true }
local STRATA_ORDER = {
	WORLD = 1,
	BACKGROUND = 2,
	LOW = 3,
	MEDIUM = 4,
	HIGH = 5,
	DIALOG = 6,
	FULLSCREEN = 7,
	FULLSCREEN_DIALOG = 8,
	TOOLTIP = 9,
}
local PROBE_FIRST = 32
local PROBE_LAST = 126
local PROBE_SIZE = 12
local PROBE_SENTENCE = "The quick brown fox 0123456789"

local function Call(obj, method, ...)
	if obj == nil then
		return nil
	end
	local fn = obj[method]
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b, c, d = pcall(fn, obj, ...)
	if not ok then
		return nil
	end
	return a, b, c, d
end

local function List(obj, method)
	if obj == nil then
		return {}
	end
	local fn = obj[method]
	if type(fn) ~= "function" then
		return {}
	end
	local results = { pcall(fn, obj) }
	if results[1] ~= true then
		return {}
	end
	table.remove(results, 1)
	return results
end

local function After(seconds, fn)
	if C_Timer ~= nil and type(C_Timer.After) == "function" then
		C_Timer.After(seconds, fn)
		return
	end
	fn()
end

local function ScaleOf(region)
	local node = region
	local depth = 0
	while node ~= nil and depth < MAX_DEPTH do
		local scale = Call(node, "GetEffectiveScale")
		if type(scale) == "number" and scale > 0 then
			return scale
		end
		node = Call(node, "GetParent")
		depth = depth + 1
	end
	return 1
end

local function ScreenRect(region)
	local l, b, w, h = Call(region, "GetRect")
	if type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number" then
		return nil
	end
	local scale = ScaleOf(region)
	return { l = l * scale, b = b * scale, r = (l + w) * scale, t = (b + h) * scale }
end

local function InkRect(fs)
	local rect = ScreenRect(fs)
	if rect == nil then
		return nil
	end
	local scale = ScaleOf(fs)
	local width = Call(fs, "GetStringWidth")
	if type(width) == "number" then
		width = width * scale
		if width < (rect.r - rect.l) - EPS then
			local justify = Call(fs, "GetJustifyH")
			if justify == "RIGHT" then
				rect.l = rect.r - width
			elseif justify == "LEFT" then
				rect.r = rect.l + width
			else
				local mid = (rect.l + rect.r) / 2
				rect.l = mid - width / 2
				rect.r = mid + width / 2
			end
		end
	end
	local height = Call(fs, "GetStringHeight")
	if type(height) == "number" then
		height = height * scale
		if height < (rect.t - rect.b) - EPS then
			local justify = Call(fs, "GetJustifyV")
			if justify == "TOP" then
				rect.b = rect.t - height
			elseif justify == "BOTTOM" then
				rect.t = rect.b + height
			else
				local mid = (rect.b + rect.t) / 2
				rect.b = mid - height / 2
				rect.t = mid + height / 2
			end
		end
	end
	return rect
end

local function Intersect(a, b)
	local l = math.max(a.l, b.l)
	local r = math.min(a.r, b.r)
	local bottom = math.max(a.b, b.b)
	local top = math.min(a.t, b.t)
	if r <= l or top <= bottom then
		return nil
	end
	return { l = l, b = bottom, r = r, t = top }
end

local function IsVisible(region)
	local visible = Call(region, "IsVisible")
	if visible == nil then
		visible = Call(region, "IsShown")
	end
	return visible == true
end

local function IsWithin(frame, ancestor)
	local node = frame
	local depth = 0
	while node ~= nil and depth < MAX_DEPTH do
		if node == ancestor then
			return true
		end
		node = Call(node, "GetParent")
		depth = depth + 1
	end
	return false
end

local function Plain(text)
	if type(text) ~= "string" then
		return ""
	end
	local out = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
	out = string.gsub(out, "|r", "")
	out = string.gsub(out, "|T[^|]-|t", "")
	out = string.gsub(out, "%s+", " ")
	out = string.match(out, "^%s*(.-)%s*$") or ""
	if #out > MAX_TEXT then
		out = string.sub(out, 1, MAX_TEXT) .. "..."
	end
	return out
end

local function ControlLabel(frame)
	local regions = List(frame, "GetRegions")
	local i = 1
	while i <= #regions do
		if Call(regions[i], "GetObjectType") == "FontString" then
			local text = Plain(Call(regions[i], "GetText"))
			if text ~= "" then
				return text
			end
		end
		i = i + 1
	end
	local typed = Plain(Call(frame, "GetText"))
	if typed ~= "" then
		return typed
	end
	return "(" .. tostring(Call(frame, "GetObjectType") or "control") .. ")"
end

local function HasFill(frame, frameRect)
	local regions = List(frame, "GetRegions")
	local i = 1
	while i <= #regions do
		local region = regions[i]
		if Call(region, "GetObjectType") == "Texture" and IsVisible(region) then
			local rect = ScreenRect(region)
			if
				rect ~= nil
				and math.abs(rect.l - frameRect.l) <= EPS
				and math.abs(rect.r - frameRect.r) <= EPS
				and math.abs(rect.b - frameRect.b) <= EPS
				and math.abs(rect.t - frameRect.t) <= EPS
				and frameRect.r - frameRect.l > EPS
				and frameRect.t - frameRect.b > EPS
			then
				return true
			end
		end
		i = i + 1
	end
	return false
end

local function FrameStrata(frame)
	local strata = Call(frame, "GetFrameStrata")
	if type(strata) == "string" and STRATA_ORDER[strata] ~= nil then
		return STRATA_ORDER[strata]
	end
	return STRATA_ORDER.MEDIUM
end

local function FrameLevel(frame)
	local level = Call(frame, "GetFrameLevel")
	if type(level) == "number" then
		return level
	end
	return 0
end

local function IsMouseActive(frame)
	local enabled = Call(frame, "IsMouseEnabled")
	if enabled ~= nil then
		return enabled == true
	end
	local objectType = Call(frame, "GetObjectType")
	if CONTROLS[objectType] == true then
		return true
	end
	return Call(frame, "GetScript", "OnClick") ~= nil
		or Call(frame, "GetScript", "OnMouseDown") ~= nil
		or Call(frame, "GetScript", "OnMouseUp") ~= nil
end

local function Collect(frame, clip, leaves, depth, panels, mouseFrames)
	if frame == nil or depth > MAX_DEPTH or not IsVisible(frame) then
		return
	end
	local frameRect = ScreenRect(frame)
	local objectType = Call(frame, "GetObjectType")
	if depth > 0 and CONTROLS[objectType] ~= true and frameRect ~= nil and HasFill(frame, frameRect) then
		local seen = frameRect
		if clip ~= nil then
			seen = Intersect(frameRect, clip)
		end
		if seen ~= nil then
			panels[#panels + 1] = { region = frame, rect = seen }
		end
	end
	if mouseFrames ~= nil and frameRect ~= nil and IsMouseActive(frame) then
		local seen = frameRect
		if clip ~= nil then
			seen = Intersect(frameRect, clip)
		end
		if seen ~= nil and seen.r - seen.l > EPS and seen.t - seen.b > EPS then
			mouseFrames[#mouseFrames + 1] = {
				region = frame,
				rect = seen,
				strata = FrameStrata(frame),
				level = FrameLevel(frame),
				label = ControlLabel(frame),
			}
		end
	end
	if CONTROLS[objectType] == true and frameRect ~= nil then
		local seen = frameRect
		if clip ~= nil then
			seen = Intersect(frameRect, clip)
		end
		if seen ~= nil then
			leaves[#leaves + 1] = {
				kind = "control",
				region = frame,
				owner = Call(frame, "GetParent"),
				rect = frameRect,
				seen = seen,
				label = ControlLabel(frame),
			}
		end
	end
	local regions = List(frame, "GetRegions")
	local i = 1
	while i <= #regions do
		local region = regions[i]
		if Call(region, "GetObjectType") == "FontString" and IsVisible(region) then
			local label = Plain(Call(region, "GetText"))
			local rect = label ~= "" and InkRect(region) or nil
			if rect ~= nil then
				local seen = rect
				if clip ~= nil then
					seen = Intersect(rect, clip)
				end
				if seen ~= nil then
					leaves[#leaves + 1] = {
						kind = "text",
						region = region,
						owner = frame,
						rect = rect,
						seen = seen,
						label = label,
					}
				end
			end
		end
		i = i + 1
	end
	local childClip = clip
	if frameRect ~= nil and (objectType == "ScrollFrame" or Call(frame, "DoesClipChildren") == true) then
		if clip ~= nil then
			childClip = Intersect(frameRect, clip)
		else
			childClip = frameRect
		end
		if childClip == nil then
			return
		end
	end
	local children = List(frame, "GetChildren")
	i = 1
	while i <= #children do
		Collect(children[i], childClip, leaves, depth + 1, panels, mouseFrames)
		i = i + 1
	end
end

local function Container(frame, root)
	local node = frame
	local depth = 0
	while node ~= nil and depth < MAX_DEPTH do
		local rect = ScreenRect(node)
		if rect ~= nil and rect.r - rect.l > EPS and rect.t - rect.b > EPS then
			return rect
		end
		if node == root then
			return nil
		end
		node = Call(node, "GetParent")
		depth = depth + 1
	end
	return nil
end

local function Related(a, b)
	if a.kind == "control" and IsWithin(b.owner, a.region) then
		return true
	end
	if b.kind == "control" and IsWithin(a.owner, b.region) then
		return true
	end
	return false
end

local function Round(value)
	return math.floor(value + 0.5)
end

function SelfCheck.Leaves(root)
	local leaves = {}
	local panels = {}
	local mouseFrames = {}
	Collect(root, nil, leaves, 0, panels, mouseFrames)
	return leaves, panels, mouseFrames
end

function SelfCheck.Check(root)
	local result = {
		leaves = 0,
		counts = { truncated = 0, outside = 0, overlap = 0, straddle = 0, occluded = 0 },
		rows = {},
		capped = false,
	}
	local function add(row)
		result.counts[row.kind] = result.counts[row.kind] + 1
		if #result.rows < MAX_ROWS then
			result.rows[#result.rows + 1] = row
		else
			result.capped = true
		end
	end
	local leaves, panels, mouseFrames = SelfCheck.Leaves(root)
	result.leaves = #leaves
	local i = 1
	while i <= #leaves do
		local leaf = leaves[i]
		local p = 1
		while p <= #panels do
			local panel = panels[p]
			local mine = IsWithin(leaf.owner, panel.region) or (leaf.kind == "control" and IsWithin(panel.region, leaf.region))
			local hit = not mine and Intersect(leaf.seen, panel.rect) or nil
			if hit ~= nil and hit.r - hit.l > EPS and hit.t - hit.b > EPS then
				local over = math.max(
					panel.rect.l - leaf.seen.l,
					leaf.seen.r - panel.rect.r,
					panel.rect.b - leaf.seen.b,
					leaf.seen.t - panel.rect.t
				)
				if over > EPS then
					add({ kind = "straddle", a = leaf.label, by = Round(over) })
				end
			end
			p = p + 1
		end
		if leaf.kind == "control" and IsMouseActive(leaf.region) and Call(leaf.region, "IsEnabled") ~= false then
			local leafStrata = FrameStrata(leaf.region)
			local leafLevel = FrameLevel(leaf.region)
			local m = 1
			while m <= #mouseFrames do
				local blocker = mouseFrames[m]
				if blocker.region ~= leaf.region and not IsWithin(blocker.region, leaf.region) then
					local hit = Intersect(leaf.seen, blocker.rect)
					if
						hit ~= nil
						and hit.r - hit.l > EPS
						and hit.t - hit.b > EPS
						and (blocker.strata > leafStrata or (blocker.strata == leafStrata and blocker.level >= leafLevel))
					then
						add({
							kind = "occluded",
							a = leaf.label,
							b = blocker.label,
							w = Round(hit.r - hit.l),
							h = Round(hit.t - hit.b),
						})
						break
					end
				end
				m = m + 1
			end
		end
		if leaf.kind == "text" and Call(leaf.region, "IsTruncated") == true and leaf.region.huckTruncates ~= true then
			add({ kind = "truncated", a = leaf.label })
		end
		local box = Container(leaf.owner, root)
		if box ~= nil then
			local over = math.max(box.l - leaf.rect.l, leaf.rect.r - box.r, box.b - leaf.rect.b, leaf.rect.t - box.t)
			if over > EPS then
				add({ kind = "outside", a = leaf.label, by = Round(over) })
			end
		end
		local j = i + 1
		while j <= #leaves do
			local other = leaves[j]
			local hit = Intersect(leaf.seen, other.seen)
			if hit ~= nil and hit.r - hit.l > EPS and hit.t - hit.b > EPS and not Related(leaf, other) then
				add({
					kind = "overlap",
					a = leaf.label,
					b = other.label,
					w = Round(hit.r - hit.l),
					h = Round(hit.t - hit.b),
				})
			end
			j = j + 1
		end
		i = i + 1
	end
	return result
end

local function Stamp()
	if type(GetServerTime) ~= "function" or type(date) ~= "function" then
		return nil
	end
	local ok, now = pcall(GetServerTime)
	if not ok or type(now) ~= "number" then
		return nil
	end
	local okDate, text = pcall(date, "!%Y-%m-%dT%H:%M:%SZ", now)
	if okDate and type(text) == "string" then
		return text
	end
	return nil
end

local function Store(key, value)
	if type(HuckDB) ~= "table" then
		return
	end
	if type(HuckDB.selfCheck) ~= "table" then
		HuckDB.selfCheck = { version = 1 }
	end
	HuckDB.selfCheck.version = 1
	HuckDB.selfCheck[key] = value
end

local function Say(message)
	pcall(print, message)
end

local function Summary(runs)
	local parts = {}
	local total = 0
	local i = 1
	while i <= #runs do
		local run = runs[i]
		local n = run.counts.overlap
			+ run.counts.outside
			+ run.counts.truncated
			+ run.counts.straddle
			+ (run.counts.occluded or 0)
		total = total + n
		parts[#parts + 1] = run.name .. " " .. tostring(n)
		i = i + 1
	end
	if #runs == 0 then
		return "Huck self-check: no Huck window is open. Type /huck show first."
	end
	return "Huck self-check: " .. tostring(total) .. " layout faults (" .. table.concat(parts, ", ") .. "). Saved on /reload."
end

local function Window()
	if HuckDashboard ~= nil and type(HuckDashboard.Window) == "function" then
		return HuckDashboard.Window()
	end
	return nil
end

local function ActiveThemeInfo()
	local themeId = nil
	local textSize = nil
	if HuckTheme ~= nil then
		if type(HuckTheme.ActiveThemeId) == "function" then
			themeId = HuckTheme.ActiveThemeId()
		end
		if type(HuckTheme.TextSize) == "function" then
			textSize = HuckTheme.TextSize()
		end
	end
	return themeId, textSize
end

local function RunRoot(name, root, runs)
	if root == nil or not IsVisible(root) then
		return
	end
	local result = SelfCheck.Check(root)
	result.name = name
	result.scale = ScaleOf(root)
	local themeId = ActiveThemeInfo()
	if type(themeId) == "string" then
		result.theme = themeId
	end
	runs[#runs + 1] = result
end

local function Finish(runs)
	local at = Stamp()
	local themeId, textSize = ActiveThemeInfo()
	Store("at", at)
	if type(themeId) == "string" then
		Store("theme", themeId)
	end
	if type(textSize) == "string" then
		Store("textSize", textSize)
	end
	Store("runs", runs)
	if type(themeId) == "string" and type(HuckDB) == "table" and type(HuckDB.selfCheck) == "table" then
		if type(HuckDB.selfCheck.byTheme) ~= "table" then
			HuckDB.selfCheck.byTheme = {}
		end
		local total = 0
		local i = 1
		while i <= #runs do
			local c = runs[i].counts
			if type(c) == "table" then
				total = total
					+ (c.overlap or 0)
					+ (c.outside or 0)
					+ (c.truncated or 0)
					+ (c.straddle or 0)
					+ (c.occluded or 0)
			end
			i = i + 1
		end
		HuckDB.selfCheck.byTheme[themeId] = {
			at = at,
			textSize = textSize,
			faults = total,
			tabs = #runs,
		}
	end
	SelfCheck.last = runs
	Say(Summary(runs))
	return runs
end

function SelfCheck.Run()
	local runs = {}
	local tab = "?"
	if HuckDashboard ~= nil and type(HuckDashboard.ActiveTab) == "function" then
		tab = tostring(HuckDashboard.ActiveTab() or "?")
	end
	RunRoot(tab, Window(), runs)
	if HuckLivePanel ~= nil and type(HuckLivePanel.Window) == "function" then
		RunRoot("panel", HuckLivePanel.Window(), runs)
	end
	return Finish(runs)
end

function SelfCheck.RunAll()
	if HuckDashboard == nil or type(HuckDashboard.SelectTab) ~= "function" then
		return SelfCheck.Run()
	end
	if type(HuckDashboard.Show) == "function" and HuckDashboard.IsShown() ~= true then
		HuckDashboard.Show({ persist = false })
	end
	local original = HuckDashboard.ActiveTab()
	local runs = {}
	local index = 0
	local function step()
		index = index + 1
		if index > #TABS then
			if original ~= nil then
				HuckDashboard.SelectTab(original)
			end
			if HuckLivePanel ~= nil and type(HuckLivePanel.Window) == "function" then
				RunRoot("panel", HuckLivePanel.Window(), runs)
			end
			Finish(runs)
			return
		end
		local name = TABS[index]
		HuckDashboard.SelectTab(name)
		After(0.2, function()
			RunRoot(name, Window(), runs)
			step()
		end)
	end
	step()
end

function SelfCheck.ProbeFonts()
	local window = Window()
	if window == nil or HuckTheme == nil or type(window.CreateFontString) ~= "function" then
		Say("Huck self-check: open the dashboard first with /huck show.")
		return nil
	end
	if SelfCheck.probe == nil then
		SelfCheck.probe = window:CreateFontString(nil, "OVERLAY")
		Call(SelfCheck.probe, "Hide")
	end
	local fs = SelfCheck.probe
	local fonts = {}
	local names = { "ARIALN", "FRIZ" }
	local n = 1
	while n <= #names do
		local path = HuckTheme[names[n]]
		if type(path) == "string" then
			Call(fs, "SetFont", path, PROBE_SIZE, "")
			local widths = {}
			local code = PROBE_FIRST
			while code <= PROBE_LAST do
				local ch = string.char(code)
				if ch == "|" then
					ch = "||"
				end
				Call(fs, "SetText", string.rep(ch, 10))
				local width = Call(fs, "GetStringWidth")
				if type(width) == "number" then
					widths[#widths + 1] = math.floor(width * 10 + 0.5) / 100
				else
					widths[#widths + 1] = -1
				end
				code = code + 1
			end
			local samples = {}
			local sizes = { 11, 12, 14, 20 }
			local s = 1
			while s <= #sizes do
				Call(fs, "SetFont", path, sizes[s], "")
				Call(fs, "SetText", PROBE_SENTENCE)
				samples[#samples + 1] = {
					size = sizes[s],
					width = Call(fs, "GetStringWidth"),
					height = Call(fs, "GetStringHeight"),
				}
				s = s + 1
			end
			fonts[names[n]] = { size = PROBE_SIZE, first = PROBE_FIRST, widths = widths, samples = samples }
		end
		n = n + 1
	end
	Call(fs, "SetText", "")
	Store("fonts", fonts)
	Store("fontsAt", Stamp())
	Say("Huck self-check: font widths measured. Saved on /reload.")
	return fonts
end

function SelfCheck.Slash(rest)
	if rest == "all" then
		SelfCheck.RunAll()
		return true
	end
	if rest == "fonts" then
		SelfCheck.ProbeFonts()
		return true
	end
	if rest == "" or rest == nil then
		SelfCheck.Run()
		return true
	end
	return false
end
