-- Dumps resolved Huck UI draw lists from the real Lua add-on and tests/wow_api.lua.
-- Used by tests/render_ui.py to composite offline visual evaluation PNGs.

local source = debug.getinfo(1, "S").source
if source:sub(1, 1) == "@" then
	source = source:sub(2)
end
local tests_dir = source:match("^(.*)/") or "."
local root = tests_dir .. "/.."

local opts = {
	mode = "themes",
	theme = nil,
	scale = nil,
	out = nil,
	live = false,
}

do
	local i = 1
	while arg and i <= #arg do
		local a = arg[i]
		if a == "--mode" and arg[i + 1] then
			opts.mode = arg[i + 1]
			i = i + 2
		elseif a == "--theme" and arg[i + 1] then
			opts.theme = arg[i + 1]
			i = i + 2
		elseif a == "--scale" and arg[i + 1] then
			opts.scale = tonumber(arg[i + 1])
			i = i + 2
		elseif a == "--out" and arg[i + 1] then
			opts.out = arg[i + 1]
			i = i + 2
		elseif a == "--root" and arg[i + 1] then
			root = arg[i + 1]
			i = i + 2
		else
			i = i + 1
		end
	end
end

local api = dofile(tests_dir .. "/wow_api.lua")

local function read_file(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local s = f:read("*a")
	f:close()
	return s
end

local function toc_lua_files(toc_path)
	local text = read_file(toc_path)
	if type(text) ~= "string" then
		error("missing toc: " .. tostring(toc_path))
	end
	local files = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		if not string.match(line, "^%s*#") and not string.match(line, "^%s*$") then
			local name = string.match(line, "^%s*(%S+)")
			if name and string.match(name, "%.lua$") then
				files[#files + 1] = name
			end
		end
	end
	return files
end

-- Minimal JSON encoder (Lua 5.1, no external deps).
local function json_escape(s)
	s = tostring(s)
	s = string.gsub(s, "\\", "\\\\")
	s = string.gsub(s, '"', '\\"')
	s = string.gsub(s, "\b", "\\b")
	s = string.gsub(s, "\f", "\\f")
	s = string.gsub(s, "\n", "\\n")
	s = string.gsub(s, "\r", "\\r")
	s = string.gsub(s, "\t", "\\t")
	s = string.gsub(s, "[%z\1-\31]", function(c)
		return string.format("\\u%04x", string.byte(c))
	end)
	return '"' .. s .. '"'
end

local function is_array(t)
	local max_k = 0
	local count = 0
	for k, _ in pairs(t) do
		if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
			return false
		end
		if k > max_k then
			max_k = k
		end
		count = count + 1
	end
	return count == max_k
end

local function json_encode(v)
	local tv = type(v)
	if v == nil then
		return "null"
	elseif tv == "boolean" then
		return v and "true" or "false"
	elseif tv == "number" then
		if v ~= v or v == math.huge or v == -math.huge then
			return "null"
		end
		return tostring(v)
	elseif tv == "string" then
		return json_escape(v)
	elseif tv == "table" then
		local parts = {}
		if is_array(v) then
			for i = 1, #v do
				parts[i] = json_encode(v[i])
			end
			return "[" .. table.concat(parts, ",") .. "]"
		else
			local keys = {}
			for k, _ in pairs(v) do
				if type(k) == "string" then
					keys[#keys + 1] = k
				end
			end
			table.sort(keys)
			for i = 1, #keys do
				local k = keys[i]
				parts[i] = json_escape(k) .. ":" .. json_encode(v[k])
			end
			return "{" .. table.concat(parts, ",") .. "}"
		end
	end
	return "null"
end

local STRATA_ORDER = {
	BACKGROUND = 1,
	LOW = 2,
	MEDIUM = 3,
	HIGH = 4,
	DIALOG = 5,
	FULLSCREEN = 6,
	FULLSCREEN_DIALOG = 7,
	TOOLTIP = 8,
}

local LAYER_ORDER = {
	BACKGROUND = 1,
	BORDER = 2,
	ARTWORK = 3,
	OVERLAY = 4,
	HIGHLIGHT = 5,
}

local function effective_strata(frame)
	local node = frame
	local guard = 0
	while type(node) == "table" and guard < 64 do
		if type(node.frameStrata) == "string" and STRATA_ORDER[node.frameStrata] then
			return STRATA_ORDER[node.frameStrata], node.frameStrata
		end
		node = node.parent
		guard = guard + 1
	end
	return STRATA_ORDER.MEDIUM, "MEDIUM"
end

local function effective_frame_level(frame)
	if type(frame.frameLevel) == "number" then
		return frame.frameLevel
	end
	local chain = {}
	local node = frame.parent
	local guard = 0
	while type(node) == "table" and guard < 64 do
		if type(node.frameLevel) == "number" then
			return node.frameLevel + #chain + 1
		end
		chain[#chain + 1] = node
		node = node.parent
		guard = guard + 1
	end
	return #chain
end

local function effective_alpha(obj)
	local a = 1
	local node = obj
	local guard = 0
	while type(node) == "table" and guard < 64 do
		if type(node.alpha) == "number" then
			a = a * node.alpha
		end
		node = node.parent
		guard = guard + 1
	end
	if a < 0 then
		a = 0
	elseif a > 1 then
		a = 1
	end
	return a
end

local function rect_intersect(a, b)
	if a == nil then
		return b
	end
	if b == nil then
		return a
	end
	local l = math.max(a.l, b.l)
	local btm = math.max(a.b, b.b)
	local r = math.min(a.r, b.r)
	local t = math.min(a.t, b.t)
	if r <= l or t <= btm then
		return { l = l, b = btm, r = l, t = btm, empty = true }
	end
	return { l = l, b = btm, r = r, t = t }
end

local function effective_clip(frame)
	local clip = nil
	local node = frame
	local guard = 0
	while type(node) == "table" and guard < 64 do
		if node.clipsChildren == true or node.frameType == "ScrollFrame" then
			local r = api.geom.rect(node)
			if r ~= nil then
				clip = rect_intersect(clip, r)
			end
		end
		node = node.parent
		guard = guard + 1
	end
	return clip
end

local function resolve_point(ptSpec, fallbackParent)
	if type(ptSpec) ~= "table" then
		return nil
	end
	local point = ptSpec[1] or "CENTER"
	local relTo = ptSpec[2]
	local x, y
	if type(relTo) == "number" then
		x = relTo
		y = ptSpec[3] or 0
		relTo = fallbackParent
	else
		x = ptSpec[3] or 0
		y = ptSpec[4] or 0
	end
	if relTo == nil then
		relTo = fallbackParent
	end
	local r = api.geom.rect(relTo)
	if r == nil then
		return nil
	end
	local s = api.geom.scale(relTo)
	local px, py
	if string.find(point, "LEFT", 1, true) then
		px = r.l
	elseif string.find(point, "RIGHT", 1, true) then
		px = r.r
	else
		px = (r.l + r.r) / 2
	end
	if string.find(point, "TOP", 1, true) then
		py = r.t
	elseif string.find(point, "BOTTOM", 1, true) then
		py = r.b
	else
		py = (r.b + r.t) / 2
	end
	return { x = px + x * s, y = py + y * s }
end

local function copy_rgba(t)
	if type(t) ~= "table" then
		return nil
	end
	return { t[1] or 1, t[2] or 1, t[3] or 1, t[4] ~= nil and t[4] or 1 }
end

local function collect_visible_frames()
	local frames = {}
	local order_by_frame = {}
	local idx = 1
	local all_frames = api.frames or {}
	while idx <= #all_frames do
		order_by_frame[all_frames[idx]] = idx
		idx = idx + 1
	end

	local seen = {}
	local function visit(node)
		if type(node) ~= "table" or seen[node] then
			return
		end
		seen[node] = true
		if node.shown == false then
			return
		end
		if type(node.IsVisible) == "function" and node:IsVisible() ~= true then
			return
		end
		frames[#frames + 1] = node
		local children = node.children or {}
		local ci = 1
		while ci <= #children do
			visit(children[ci])
			ci = ci + 1
		end
	end

	local roots = {}
	if HuckDashboard ~= nil and type(HuckDashboard.Window) == "function" then
		local win = HuckDashboard.Window()
		if win ~= nil then
			roots[#roots + 1] = win
		end
	end
	if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.Window) == "function" then
		local dwin = HuckSettingsDrawer.Window()
		if dwin ~= nil then
			roots[#roots + 1] = dwin
		end
	end
	if HuckLivePanel ~= nil and type(HuckLivePanel.Window) == "function" then
		local lwin = HuckLivePanel.Window()
		if lwin ~= nil then
			roots[#roots + 1] = lwin
		end
	end
	for ri = 1, #roots do
		visit(roots[ri])
	end

	-- Sort frames in exact WoW painter order: strata, frameLevel, creation order.
	table.sort(frames, function(a, b)
		local sa = effective_strata(a)
		local sb = effective_strata(b)
		if sa ~= sb then
			return sa < sb
		end
		local la = effective_frame_level(a)
		local lb = effective_frame_level(b)
		if la ~= lb then
			return la < lb
		end
		return (order_by_frame[a] or 0) < (order_by_frame[b] or 0)
	end)
	return frames
end

local function append_frame_items(frame, items, expand_bounds)
	local clip = effective_clip(frame)
	if clip ~= nil and clip.empty == true then
		return
	end
	local regions = {}
	local seq = 0
	local function add_regions(list, kind)
		if type(list) ~= "table" then
			return
		end
		for ri = 1, #list do
			local reg = list[ri]
			if type(reg) == "table" and reg.shown ~= false then
				seq = seq + 1
				regions[#regions + 1] = {
					reg = reg,
					kind = kind,
					layer = LAYER_ORDER[reg.drawLayer or "ARTWORK"] or LAYER_ORDER.ARTWORK,
					subLevel = type(reg.subLevel) == "number" and reg.subLevel or 0,
					seq = seq,
				}
			end
		end
	end
	add_regions(frame.textures, "Texture")
	add_regions(frame.lines, "Line")
	add_regions(frame.fontStrings, "FontString")

	table.sort(regions, function(a, b)
		if a.layer ~= b.layer then
			return a.layer < b.layer
		end
		if a.subLevel ~= b.subLevel then
			return a.subLevel < b.subLevel
		end
		return a.seq < b.seq
	end)

	for ri = 1, #regions do
		local entry = regions[ri]
		local reg = entry.reg
		local alpha = effective_alpha(reg)
		if alpha > 0.001 then
			if entry.kind == "Line" then
				local p1 = resolve_point(reg.startPoint, frame)
				local p2 = resolve_point(reg.endPoint, frame)
				if p1 ~= nil and p2 ~= nil then
					items[#items + 1] = {
						kind = "Line",
						x1 = p1.x,
						y1 = p1.y,
						x2 = p2.x,
						y2 = p2.y,
						thickness = (reg.thickness or 1) * api.geom.scale(reg),
						color = copy_rgba(reg.color or reg.vertexColor or { 1, 1, 1, 1 }),
						alpha = alpha,
						clip = clip,
					}
				end
			elseif entry.kind == "Texture" then
				local r = api.geom.rect(reg)
				if r ~= nil and r.r > r.l and r.t > r.b then
					local has_visual = reg.texture ~= nil or reg.color ~= nil or reg.gradient ~= nil
					if has_visual then
						expand_bounds(clip and rect_intersect(r, clip) or r)
						items[#items + 1] = {
							kind = "Texture",
							rect = r,
							texture = reg.texture,
							wrapH = reg.wrapH,
							wrapV = reg.wrapV,
							horizTile = reg.horizTile == true,
							vertTile = reg.vertTile == true,
							texCoord = reg.texCoord,
							color = copy_rgba(reg.color),
							vertexColor = copy_rgba(reg.vertexColor),
							gradient = reg.gradient,
							blendMode = reg.blendMode or "BLEND",
							rotation = reg.rotation or 0,
							mask = reg.mask,
							alpha = alpha,
							clip = clip,
							drawLayer = reg.drawLayer or "ARTWORK",
							subLevel = reg.subLevel or 0,
						}
					end
				end
			elseif entry.kind == "FontString" then
				local text = reg.text
				if type(text) == "string" and text ~= "" then
					local r = api.geom.rect(reg)
					if r ~= nil and r.r > r.l and r.t > r.b then
						expand_bounds(clip and rect_intersect(r, clip) or r)
						local scale = api.geom.scale(reg)
						items[#items + 1] = {
							kind = "FontString",
							rect = r,
							text = text,
							fontPath = reg.fontPath,
							fontSize = (reg.fontSize or 12) * scale,
							fontFlags = reg.fontFlags,
							textColor = copy_rgba(reg.textColor or { 1, 1, 1, 1 }),
							justifyH = reg.justifyH or "CENTER",
							justifyV = reg.justifyV or "MIDDLE",
							wordWrap = reg.wordWrap == true,
							maxLines = reg.maxLines,
							shadowOffset = reg.shadowOffset,
							shadowColor = copy_rgba(reg.shadowColor),
							alpha = alpha,
							clip = clip,
						}
					end
				end
			end
		end
	end
end

local function run_self_check(win)
	if HuckSelfCheck == nil or win == nil then
		return nil
	end
	local ok, res = pcall(HuckSelfCheck.Check, win)
	if not ok or type(res) ~= "table" then
		return nil
	end
	return {
		leaves = res.leaves,
		overlap = res.counts.overlap,
		outside = res.counts.outside,
		truncated = res.counts.truncated,
		straddle = res.counts.straddle,
		occluded = res.counts.occluded or 0,
	}
end

local function collect_self_checks()
	local selfCheck = nil
	if HuckDashboard ~= nil and type(HuckDashboard.IsShown) == "function" and HuckDashboard.IsShown() == true then
		if type(HuckDashboard.Window) == "function" then
			selfCheck = run_self_check(HuckDashboard.Window())
		end
	end
	local drawerSelfCheck = nil
	if HuckSettingsDrawer ~= nil and type(HuckSettingsDrawer.IsShown) == "function" and HuckSettingsDrawer.IsShown() == true then
		if type(HuckSettingsDrawer.Window) == "function" then
			drawerSelfCheck = run_self_check(HuckSettingsDrawer.Window())
		end
	end
	local livePanelSelfCheck = nil
	if HuckLivePanel ~= nil and type(HuckLivePanel.IsShown) == "function" and HuckLivePanel.IsShown() == true then
		if type(HuckLivePanel.Window) == "function" then
			livePanelSelfCheck = run_self_check(HuckLivePanel.Window())
			if selfCheck == nil then
				selfCheck = livePanelSelfCheck
			end
		end
	end
	return selfCheck, drawerSelfCheck, livePanelSelfCheck
end

local function collect_scene(step_id, meta)
	local frames = collect_visible_frames()
	local items = {}
	local bounds = nil

	local function expand_bounds(r)
		if r == nil or r.r <= r.l or r.t <= r.b then
			return
		end
		if bounds == nil then
			bounds = { l = r.l, b = r.b, r = r.r, t = r.t }
		else
			if r.l < bounds.l then
				bounds.l = r.l
			end
			if r.b < bounds.b then
				bounds.b = r.b
			end
			if r.r > bounds.r then
				bounds.r = r.r
			end
			if r.t > bounds.t then
				bounds.t = r.t
			end
		end
	end

	for fi = 1, #frames do
		append_frame_items(frames[fi], items, expand_bounds)
	end

	local selfCheck, drawerSelfCheck, livePanelSelfCheck = collect_self_checks()

	local activeScale = meta.scale
	if activeScale == nil then
		activeScale = (HuckDashboard and HuckDashboard.WindowScale and HuckDashboard.WindowScale()) or 1
	end

	return {
		id = step_id,
		themeId = (HuckTheme and HuckTheme.ActiveThemeId and HuckTheme.ActiveThemeId()) or "bronze",
		mode = meta.mode,
		scale = activeScale,
		screenWidth = api.screenWidth,
		screenHeight = api.screenHeight,
		bounds = bounds,
		selfCheck = selfCheck,
		drawerSelfCheck = drawerSelfCheck,
		livePanelSelfCheck = livePanelSelfCheck,
		items = items,
	}
end

-- Load Huck cleanly with retail-style CreateColor + SetGradient enabled for accurate visual gradients.
api.reset()

local orig_create_frame = CreateFrame
_G.CreateFrame = function(...)
	local frame = orig_create_frame(...)
	function frame:GetFrameLevel()
		return effective_frame_level(self)
	end
	local orig_ct = frame.CreateTexture
	function frame:CreateTexture(regionName, layer, template, subLevel)
		local tex = orig_ct(self, regionName, layer, template, subLevel)
		tex.SetGradient = function(target, orient, minCol, maxCol)
			local function unpack_c(c)
				if type(c) == "table" then
					if type(c.GetRGBA) == "function" then
						local r, g, b, a = c:GetRGBA()
						return { r or 1, g or 1, b or 1, a ~= nil and a or 1 }
					end
					return { c.r or 1, c.g or 1, c.b or 1, c.a ~= nil and c.a or 1 }
				end
				return { 1, 1, 1, 1 }
			end
			target.gradient = {
				orient = orient or "VERTICAL",
				min = unpack_c(minCol),
				max = unpack_c(maxCol),
			}
		end
		return tex
	end
	return frame
end

_G.CreateColor = function(r, g, b, a)
	local c = { r = r or 1, g = g or 1, b = b or 1, a = a ~= nil and a or 1 }
	function c:GetRGBA()
		return self.r, self.g, self.b, self.a
	end
	return c
end

local files = toc_lua_files(root .. "/Huck/Huck.toc")
for i = 1, #files do
	local ok, err = pcall(dofile, root .. "/Huck/" .. files[i])
	if not ok then
		error("failed to load " .. files[i] .. ": " .. tostring(err))
	end
end

api.fire("PLAYER_ENTERING_WORLD", true, false)
api.flush()

if opts.scale ~= nil and HuckDashboard ~= nil and HuckDashboard.SetWindowScale ~= nil then
	HuckDashboard.SetWindowScale(opts.scale)
end

local scenes = {}
local current_mode = opts.mode
local step_ids_queue = {}
local step_cursor = 0

local function list_target_themes(only_theme)
	local registered = (HuckTheme and HuckTheme.ListThemes and HuckTheme.ListThemes()) or { { id = "bronze" } }
	local wanted = type(only_theme) == "string" and string.lower(only_theme) or nil
	local matched = {}
	for i = 1, #registered do
		local tid = registered[i] and registered[i].id
		if type(tid) == "string" and (wanted == nil or string.lower(tid) == wanted) then
			matched[#matched + 1] = tid
		end
	end
	if wanted ~= nil and #matched == 0 then
		error("unknown theme: " .. tostring(only_theme))
	end
	return matched
end

local function apply_window_scale(sc)
	if sc == nil or HuckDashboard == nil or HuckDashboard.SetWindowScale == nil then
		return
	end
	if HuckDashboard.SetCaptureLock ~= nil then
		HuckDashboard.SetCaptureLock(false)
	end
	HuckDashboard.SetWindowScale(sc)
	if HuckDashboard.SetCaptureLock ~= nil then
		HuckDashboard.SetCaptureLock(true)
	end
end

local function run_capture_batch(mode, only_theme)
	current_mode = mode
	if mode == "themes" then
		step_ids_queue = HuckShots.ThemeStepIds(only_theme)
		if step_ids_queue == nil then
			error("unknown theme: " .. tostring(only_theme))
		end
	else
		step_ids_queue = HuckShots.StepIds()
	end
	step_cursor = 0

	_G.Screenshot = function()
		step_cursor = step_cursor + 1
		local sid = step_ids_queue[step_cursor] or ("step-" .. tostring(step_cursor))
		apply_window_scale(opts.scale)
		scenes[#scenes + 1] = collect_scene(sid, { mode = current_mode, scale = opts.scale })
		api.fire("SCREENSHOT_SUCCEEDED")
	end

	if mode == "themes" then
		local ok = HuckShots.RunThemes(true, only_theme)
		if ok ~= true then
			error("HuckShots.RunThemes failed")
		end
	else
		if only_theme ~= nil and HuckTheme ~= nil and HuckTheme.SetTheme ~= nil then
			HuckTheme.SetTheme(only_theme, { persist = false })
		end
		local ok = HuckShots.Run(true)
		if ok ~= true then
			error("HuckShots.Run failed")
		end
	end

	local guard = 0
	while HuckShots.IsRunning() == true and guard < 400 do
		guard = guard + 1
		if not api.step() then
			break
		end
	end
	if HuckShots.IsRunning() == true then
		error("shots did not finish within step budget")
	end
end

local function run_livepanel_batch(only_theme)
	local themes = list_target_themes(only_theme)
	local targetScale = opts.scale or 1.0
	if HuckSettingsDrawer ~= nil and HuckSettingsDrawer.Hide ~= nil then
		HuckSettingsDrawer.Hide()
	end
	if HuckDashboard ~= nil and HuckDashboard.Hide ~= nil then
		HuckDashboard.Hide()
	end
	if HuckLivePanel ~= nil then
		if HuckLivePanel.Show ~= nil then
			HuckLivePanel.Show()
		end
		if HuckLivePanel.SetScale ~= nil then
			HuckLivePanel.SetScale(targetScale)
		end
	end
	for i = 1, #themes do
		local tid = themes[i]
		if HuckTheme ~= nil and HuckTheme.SetTheme ~= nil then
			HuckTheme.SetTheme(tid, { persist = false })
		end
		if HuckLivePanel ~= nil and HuckLivePanel.RefreshNow ~= nil then
			HuckLivePanel.RefreshNow()
		end
		scenes[#scenes + 1] = collect_scene("livepanel-" .. tid, { mode = "livepanel", scale = targetScale })
	end
	if HuckLivePanel ~= nil and HuckLivePanel.SetScale ~= nil then
		HuckLivePanel.SetScale(1.0)
	end
end

local function run_scales_batch(only_theme)
	local themes = list_target_themes(only_theme)
	local scales = { 0.8, 1.0, 1.2 }
	for i = 1, #themes do
		local tid = themes[i]
		if HuckTheme ~= nil and HuckTheme.SetTheme ~= nil then
			HuckTheme.SetTheme(tid, { persist = false })
		end
		for si = 1, #scales do
			local sc = scales[si]
			local pct = math.floor(sc * 100 + 0.5)
			local savedScale = opts.scale
			opts.scale = sc
			_G.Screenshot = function()
				apply_window_scale(sc)
				scenes[#scenes + 1] = collect_scene(
					"scale-" .. tid .. "-" .. tostring(pct),
					{ mode = "scales", scale = sc }
				)
				HuckShots.Stop()
			end
			local ok = HuckShots.RunThemes(true, tid)
			if ok ~= true then
				error("HuckShots.RunThemes failed for scale " .. tostring(sc))
			end
			local guard = 0
			while HuckShots.IsRunning() == true and guard < 40 do
				guard = guard + 1
				if not api.step() then
					break
				end
			end
			opts.scale = savedScale
		end
	end
end

if opts.mode == "all" then
	run_capture_batch("themes", opts.theme)
	run_capture_batch("tabs", opts.theme)
	run_livepanel_batch(opts.theme)
elseif opts.mode == "tabs" then
	run_capture_batch("tabs", opts.theme)
elseif opts.mode == "livepanel" then
	run_livepanel_batch(opts.theme)
elseif opts.mode == "scales" then
	run_scales_batch(opts.theme)
else
	run_capture_batch("themes", opts.theme)
end

local payload = json_encode({
	root = root,
	mode = opts.mode,
	sceneCount = #scenes,
	scenes = scenes,
})

if opts.out ~= nil then
	local f = assert(io.open(opts.out, "wb"))
	f:write(payload)
	f:close()
else
	io.stdout:write(payload)
end
