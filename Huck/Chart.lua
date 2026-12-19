local MAX_DISPLAY = 200
local LINE_POOL = 400
local TICK_POOL = 8
local CASH_THICKNESS = 3
local NET_THICKNESS = 2
local LEFT_AXIS = 48
local RIGHT_LEGEND = 82
local TOP_PAD = 16
local BOTTOM_PAD = 20
local LABEL_GAP = 8
local LEGEND_STEP = 30
local LONG_RANGE_PERIOD = 600
local LONG_RANGE_CAP = 2000
local SEVEN_DAYS = 7 * 86400

local Theme = HuckTheme
local NET_COL = Theme.NET_LINE
local CASH_COL = Theme.GOLD_LINE
local MUTED = Theme.MUTED
local GRID = Theme.CHART_GRID
local BAND_BG = Theme.CHART_BAND
local BORDER_SUBTLE = Theme.BORDER_SUBTLE
local WEEKDAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

local KNOWN_LOGOUT_ZERO = {
	["s1-1"] = true,
	["s1-38"] = true,
}

local Chart = {
	views = nil,
}

local function Floor(value)
	if type(value) ~= "number" then
		return nil
	end
	if value >= 0 then
		return math.floor(value)
	end
	return -math.floor(-value)
end

local function SetText(fs, text)
	Theme.SetText(fs, text)
end

local function SetShown(region, on)
	Theme.SetShown(region, on)
end

local function Comma(n)
	return Theme.Comma(n)
end

local function Label(parent, style, size, rgb)
	return Theme.Label(parent, style, size, rgb)
end

function Chart.ParseStamp(stamp)
	if type(stamp) ~= "string" then
		return nil
	end
	local y, mo, d, H, M, S = string.match(stamp, "^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)")
	if y == nil then
		return nil
	end
	y, mo, d, H, M, S = tonumber(y), tonumber(mo), tonumber(d), tonumber(H), tonumber(M), tonumber(S)
	if y == nil or mo == nil or d == nil or H == nil or M == nil or S == nil then
		return nil
	end
	-- Days from 1970-01-01 to this UTC date, by arithmetic. The game client has no
	-- os library, so this is the only path; it gives real seconds since the epoch,
	-- which the date, the local clock and every time difference depend on.
	local cy = y
	if mo <= 2 then
		cy = cy - 1
	end
	local era = math.floor(cy / 400)
	local yoe = cy - era * 400
	local doy = math.floor((153 * ((mo + 9) % 12) + 2) / 5) + d - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	local days = era * 146097 + doe - 719468
	return days * 86400 + H * 3600 + M * 60 + S
end

local function CivilFromEpoch(t)
	if type(t) ~= "number" then
		return nil
	end
	local z = math.floor(t / 86400) + 719468
	local era
	if z >= 0 then
		era = math.floor(z / 146097)
	else
		era = math.floor((z - 146096) / 146097)
	end
	local doe = z - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local d = doy - math.floor((153 * mp + 2) / 5) + 1
	local m
	if mp < 10 then
		m = mp + 3
	else
		m = mp - 9
	end
	if m <= 2 then
		y = y + 1
	end
	return y, m, d
end

function Chart.LocalParts(t)
	if type(t) ~= "number" or type(date) ~= "function" then
		return nil
	end
	local ok, text = pcall(date, "%a %H %M", t)
	if not ok or type(text) ~= "string" then
		return nil
	end
	local day, h, m = string.match(text, "^(%S+) (%d+) (%d+)$")
	if day == nil then
		return nil
	end
	return day, h, m
end

local function LocalDateParts(stamp, t)
	if type(t) == "number" and type(date) == "function" then
		local ok, text = pcall(date, "%Y %m %d", t)
		if ok and type(text) == "string" then
			local y, mo, d = string.match(text, "^(%d+) (%d+) (%d+)$")
			y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
			if y ~= nil and mo ~= nil and d ~= nil then
				return y, mo, d
			end
		end
	end
	if type(t) == "number" then
		return CivilFromEpoch(t)
	end
	if type(stamp) == "string" then
		local y, mo, d = string.match(stamp, "^(%d+)%-(%d+)%-(%d+)")
		y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
		if y ~= nil and mo ~= nil and d ~= nil then
			return y, mo, d
		end
	end
	return nil
end

function Chart.FormatDate(stamp, t)
	local _, mo, d = LocalDateParts(stamp, t)
	if type(mo) ~= "number" or type(d) ~= "number" or MONTHS[mo] == nil then
		return ""
	end
	return tostring(d) .. " " .. MONTHS[mo]
end

function Chart.IsQuarantinedSummary(row)
	if type(row) ~= "table" then
		return false
	end
	if KNOWN_LOGOUT_ZERO[row.sessionId] ~= true then
		return false
	end
	if row.close ~= "logout" then
		return false
	end
	if row.xpMeaningful ~= false then
		return false
	end
	local rate = row.goldPerHourCopper
	if type(rate) ~= "number" or rate >= 0 then
		return false
	end
	return true
end

local function CopyPoint(point)
	return {
		t = point.t,
		y = point.y,
		gap = point.gap == true,
		sessionId = point.sessionId,
		generation = point.generation,
		sequence = point.sequence,
		observedAt = point.observedAt,
		inventoryAt = point.inventoryAt,
		index = point.index,
	}
end

function Chart.BucketSeries(points, range)
	if type(points) ~= "table" or #points < 2 or range == "session" then
		return points or {}
	end
	local firstT = points[1].t
	local lastT = points[#points].t
	if type(firstT) ~= "number" or type(lastT) ~= "number" then
		return points
	end
	local span = lastT - firstT
	local mode
	local step
	if range == "7d" then
		mode = "step"
		step = 12 * 3600
	elseif span > 3 * 86400 then
		mode = "day"
	else
		mode = "step"
		step = 6 * 3600
	end
	local out = {}
	local lastKey
	local i = 1
	while i <= #points do
		local p = points[i]
		local key
		if mode == "day" then
			local y, mo, d = LocalDateParts(p.observedAt, p.t)
			if type(y) == "number" and type(mo) == "number" and type(d) == "number" then
				key = y * 10000 + mo * 100 + d
			end
		elseif type(p.t) == "number" then
			key = math.floor(p.t / step)
		end
		if key ~= nil and key == lastKey and #out > 0 then
			out[#out] = CopyPoint(p)
		else
			out[#out + 1] = CopyPoint(p)
			lastKey = key
		end
		i = i + 1
	end
	if #out < 2 then
		return points
	end
	return out
end

function Chart.CollapseSubpixel(scaled, minPx)
	if type(scaled) ~= "table" or #scaled <= 2 then
		return scaled or {}
	end
	local threshold = minPx
	if type(threshold) ~= "number" or threshold <= 0 then
		threshold = 2
	end
	local kept = { scaled[1] }
	local i = 2
	while i < #scaled do
		local p = scaled[i]
		local prev = kept[#kept]
		if type(p.x) == "number" and type(prev.x) == "number" then
			if p.x - prev.x >= threshold then
				kept[#kept + 1] = p
			end
		else
			kept[#kept + 1] = p
		end
		i = i + 1
	end
	local last = scaled[#scaled]
	local tail = kept[#kept]
	if #kept > 1 and type(last.x) == "number" and type(tail.x) == "number" and last.x - tail.x < threshold then
		kept[#kept] = last
	else
		kept[#kept + 1] = last
	end
	return kept
end

function Chart.Downsample(points, maxN)
	local cap = Floor(maxN)
	if type(points) ~= "table" then
		return {}
	end
	local n = #points
	if cap == nil or cap < 1 then
		return {}
	end
	if n <= cap then
		local copy = {}
		local i = 1
		while i <= n do
			copy[i] = CopyPoint(points[i])
			i = i + 1
		end
		return copy
	end
	if cap == 1 then
		return { CopyPoint(points[n]) }
	end
	local used = {}
	local kept = {}
	local function keep(i)
		if type(i) ~= "number" or i < 1 or i > n or used[i] then
			return
		end
		used[i] = true
		kept[#kept + 1] = i
	end
	keep(1)
	keep(n)
	local minI
	local maxI
	local minY
	local maxY
	local i = 2
	while i <= n - 1 and #kept < cap do
		local y = points[i].y
		if type(y) == "number" then
			if minY == nil or y < minY then
				minY = y
				minI = i
			end
			if maxY == nil or y > maxY then
				maxY = y
				maxI = i
			end
		end
		i = i + 1
	end
	keep(minI)
	keep(maxI)
	if #kept < cap then
		local step = (n - 1) / (cap - 1)
		local k = 0
		while #kept < cap and k < cap do
			local idx = math.floor(1 + step * k + 0.5)
			keep(idx)
			k = k + 1
		end
		local j = 2
		while #kept < cap and j < n do
			keep(j)
			j = j + 1
		end
	end
	table.sort(kept)
	local out = {}
	local u = 1
	while u <= #kept do
		out[u] = CopyPoint(points[kept[u]])
		u = u + 1
	end
	return out
end

function Chart.Scale(points, width, height, tMin, tMax, yMin, yMax)
	local out = {}
	if type(points) ~= "table" then
		return out
	end
	local w = width
	local h = height
	if type(w) ~= "number" or w <= 0 then
		w = 1
	end
	if type(h) ~= "number" or h <= 0 then
		h = 1
	end
	local spanT = 0
	if type(tMin) == "number" and type(tMax) == "number" then
		spanT = tMax - tMin
	end
	local spanY = 0
	if type(yMin) == "number" and type(yMax) == "number" then
		spanY = yMax - yMin
	end
	local i = 1
	while i <= #points do
		local point = CopyPoint(points[i])
		local t = point.t
		local y = point.y
		if type(t) == "number" then
			if spanT <= 0 then
				point.x = w / 2
			else
				point.x = ((t - tMin) / spanT) * w
			end
			if point.x < 0 then
				point.x = 0
			elseif point.x > w then
				point.x = w
			end
		end
		if type(y) == "number" then
			if spanY == 0 then
				point.px = h / 2
			else
				point.px = ((y - yMin) / spanY) * h
			end
			if point.px < 0 then
				point.px = 0
			elseif point.px > h then
				point.px = h
			end
		end
		out[i] = point
		i = i + 1
	end
	return out
end

local function BreakBefore(prev, point)
	if type(prev) ~= "table" or type(point) ~= "table" then
		return true
	end
	if type(prev.y) ~= "number" or type(point.y) ~= "number" then
		return true
	end
	if type(prev.x) ~= "number" or type(point.x) ~= "number" then
		return true
	end
	return false
end

function Chart.Segments(points)
	local segments = {}
	if type(points) ~= "table" then
		return segments
	end
	local prev
	local i = 1
	while i <= #points do
		local point = points[i]
		if prev ~= nil and not BreakBefore(prev, point) then
			segments[#segments + 1] = { x1 = prev.x, y1 = prev.px, x2 = point.x, y2 = point.px }
		end
		if type(point) == "table" and type(point.y) == "number" and type(point.x) == "number" then
			prev = point
		else
			prev = nil
		end
		i = i + 1
	end
	return segments
end

local function RowTime(row)
	if type(row) ~= "table" then
		return nil
	end
	return Chart.ParseStamp(row.observedAt)
end

local function SortRows(rows)
	table.sort(rows, function(a, b)
		local ta = RowTime(a)
		local tb = RowTime(b)
		if ta ~= nil and tb ~= nil and ta ~= tb then
			return ta < tb
		end
		if ta ~= nil and tb == nil then
			return true
		end
		if ta == nil and tb ~= nil then
			return false
		end
		local sa = a.sequence
		local sb = b.sequence
		if type(sa) == "number" and type(sb) == "number" and sa ~= sb then
			return sa < sb
		end
		return false
	end)
end

local function SessionOrder(active, samples)
	local seen = {}
	local order = {}
	local function push(sid)
		if type(sid) ~= "string" or sid == "" or seen[sid] then
			return
		end
		seen[sid] = true
		order[#order + 1] = sid
	end
	if type(samples) == "table" then
		local i = 1
		while i <= #samples do
			push(samples[i].sessionId)
			i = i + 1
		end
	end
	if type(active) == "table" then
		push(active.sessionId)
	end
	return order
end

function Chart.Select(samples, _, active, range)
	local rows = {}
	if type(samples) ~= "table" then
		return { rows = rows, sessionIds = {}, range = range or "all" }
	end
	local i = 1
	while i <= #samples do
		local row = samples[i]
		if type(row) == "table" then
			rows[#rows + 1] = row
		end
		i = i + 1
	end
	SortRows(rows)
	local order = SessionOrder(active, rows)
	if range == "session" then
		local sid
		if type(active) == "table" and type(active.sessionId) == "string" then
			sid = active.sessionId
		elseif #order > 0 then
			sid = order[#order]
		end
		if type(sid) == "string" then
			local filtered = {}
			local r = 1
			while r <= #rows do
				if rows[r].sessionId == sid then
					filtered[#filtered + 1] = rows[r]
				end
				r = r + 1
			end
			rows = filtered
		end
	elseif range == "7d" then
		local tMax
		local r = 1
		while r <= #rows do
			local t = RowTime(rows[r])
			if type(t) == "number" and (tMax == nil or t > tMax) then
				tMax = t
			end
			r = r + 1
		end
		local activeT = RowTime(active)
		if type(activeT) == "number" and (tMax == nil or activeT > tMax) then
			tMax = activeT
		end
		if type(tMax) == "number" then
			local cutoff = tMax - SEVEN_DAYS
			local filtered = {}
			r = 1
			while r <= #rows do
				local t = RowTime(rows[r])
				if type(t) == "number" and t >= cutoff then
					filtered[#filtered + 1] = rows[r]
				end
				r = r + 1
			end
			rows = filtered
		end
	end
	local ids = {}
	local seen = {}
	local r = 1
	while r <= #rows do
		local sid = rows[r].sessionId
		if type(sid) == "string" and seen[sid] ~= true then
			seen[sid] = true
			ids[#ids + 1] = sid
		end
		r = r + 1
	end
	return { rows = rows, sessionIds = ids, range = range or "all" }
end

function Chart.Series(rows, kind)
	local points = {}
	if type(rows) ~= "table" then
		return points
	end
	local i = 1
	while i <= #rows do
		local row = rows[i]
		if type(row) == "table" then
			local y
			if kind == "cash" then
				if type(row.moneyCopper) == "number" then
					y = row.moneyCopper
				end
			elseif kind == "netWorth" then
				if type(row.netWorthCopper) == "number" then
					y = row.netWorthCopper
				end
			end
			local t = RowTime(row)
			if type(y) == "number" and type(t) == "number" then
				points[#points + 1] = {
					t = t,
					y = y,
					gap = row.gap == true,
					sessionId = row.sessionId,
					generation = row.generation,
					sequence = row.sequence,
					observedAt = row.observedAt,
					inventoryAt = row.inventoryAt or row.valuationAt,
					index = i,
				}
			end
		end
		i = i + 1
	end
	return points
end

function Chart.ThinSamples(samples, period, cap)
	if type(samples) ~= "table" then
		return {}
	end
	local step = Floor(period) or LONG_RANGE_PERIOD
	if step < 1 then
		step = LONG_RANGE_PERIOD
	end
	local limit = Floor(cap) or LONG_RANGE_CAP
	if limit < 1 then
		limit = LONG_RANGE_CAP
	end
	local rows = {}
	local i = 1
	while i <= #samples do
		if type(samples[i]) == "table" then
			rows[#rows + 1] = samples[i]
		end
		i = i + 1
	end
	SortRows(rows)
	local lastOfSession = {}
	local r = 1
	while r <= #rows do
		local sid = rows[r].sessionId
		if type(sid) == "string" then
			lastOfSession[sid] = r
		end
		r = r + 1
	end
	local kept = {}
	local lastBucket = {}
	local lastSid
	r = 1
	while r <= #rows do
		local row = rows[r]
		local sid = row.sessionId
		local keep = lastSid ~= sid or lastOfSession[sid] == r
		if row.gap == true then
			keep = true
		end
		if type(row.netWorthCopper) == "number" and type(row.itemsValue) == "number" then
			keep = true
		end
		local bucket
		if type(row.sessionSeconds) == "number" then
			bucket = math.floor(row.sessionSeconds / step)
		else
			local t = RowTime(row)
			if type(t) == "number" then
				bucket = math.floor(t / step)
			end
		end
		if type(sid) == "string" and type(bucket) == "number" then
			if lastBucket[sid] ~= bucket then
				keep = true
				lastBucket[sid] = bucket
			end
		elseif keep ~= true then
			keep = true
		end
		if keep then
			kept[#kept + 1] = row
		end
		lastSid = sid
		r = r + 1
	end
	if #kept > limit then
		local trimmed = {}
		local start = #kept - limit + 1
		local k = start
		while k <= #kept do
			trimmed[#trimmed + 1] = kept[k]
			k = k + 1
		end
		kept = trimmed
	end
	return kept
end

function Chart.YTicks(yMin, yMax)
	local ticks = {}
	if type(yMin) ~= "number" or type(yMax) ~= "number" then
		return ticks
	end
	local lo = yMin
	local hi = yMax
	if hi < lo then
		lo, hi = hi, lo
	end
	local goldLo = math.floor(lo / 10000)
	local goldHi = math.ceil(hi / 10000)
	if goldHi <= goldLo then
		goldHi = goldLo + 1
	end
	local span = goldHi - goldLo
	local steps = { 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000 }
	local step = 1
	local s = 1
	while s <= #steps do
		step = steps[s]
		if math.ceil(span / step) <= 5 then
			break
		end
		s = s + 1
	end
	local start = math.floor(goldLo / step) * step
	if start > goldLo then
		start = start - step
	end
	local gold = start
	while gold * 10000 < hi or #ticks < 2 do
		ticks[#ticks + 1] = gold * 10000
		gold = gold + step
		if #ticks >= TICK_POOL then
			break
		end
	end
	if #ticks == 0 or ticks[#ticks] < hi then
		ticks[#ticks + 1] = gold * 10000
	end
	if #ticks < 2 then
		ticks = { goldLo * 10000, goldHi * 10000 }
	end
	return ticks
end

function Chart.FormatGoldAxis(copper)
	local split = { Theme.SplitCopper(copper) }
	if split[1] == nil then
		return ""
	end
	local text = Comma(split[1]) .. "g"
	if split[4] then
		return "-" .. text
	end
	return text
end

function Chart.FormatGoldShort(copper)
	local split = { Theme.SplitCopper(copper) }
	if split[1] == nil then
		return ""
	end
	local text = Comma(split[1]) .. "g " .. string.format("%02d", split[2]) .. "s"
	if split[4] then
		return "-" .. text
	end
	return text
end

local function ClockParts(stamp, t)
	local day, h, m = Chart.LocalParts(t)
	if h == nil and type(stamp) == "string" then
		h, m = string.match(stamp, "T(%d+):(%d+)")
	end
	return h, m, day
end

function Chart.FormatClock(stamp, t, withDay)
	local h, m, day = ClockParts(stamp, t)
	if h == nil then
		return ""
	end
	local clock = h .. ":" .. m
	if withDay ~= true then
		return clock
	end
	if type(day) ~= "string" or day == "" then
		local w
		if type(t) == "number" then
			w = math.floor((t / 86400) + 4) % 7
			day = WEEKDAYS[w + 1]
		end
	end
	if type(day) == "string" and day ~= "" then
		return day .. " " .. clock
	end
	return clock
end

function Chart.UseClockAxis(tMin, tMax, range)
	if range == "session" then
		return true
	end
	if type(tMin) ~= "number" or type(tMax) ~= "number" then
		return true
	end
	if tMax - tMin <= 86400 then
		return Chart.FormatDate(nil, tMin) == Chart.FormatDate(nil, tMax)
	end
	return false
end

function Chart.XTicks(tMin, tMax, range)
	local ticks = {}
	if type(tMin) ~= "number" or type(tMax) ~= "number" then
		return ticks
	end
	local useClock = Chart.UseClockAxis(tMin, tMax, range)
	local span = tMax - tMin
	local function fmt(t)
		if useClock then
			return Chart.FormatClock(nil, t, false)
		end
		return Chart.FormatDate(nil, t)
	end
	if span <= 0 then
		ticks[1] = { t = tMin, ratio = 0, label = fmt(tMin) }
		return ticks
	end
	local count = 5
	local k = 0
	while k <= count do
		local ratio = k / count
		local t = tMin + span * ratio
		ticks[#ticks + 1] = { t = t, ratio = ratio, label = fmt(t) }
		k = k + 1
	end
	return ticks
end

function Chart.HoverHit(points, x)
	if type(points) ~= "table" or type(x) ~= "number" then
		return nil
	end
	local best
	local bestDist
	local prev
	local i = 1
	while i <= #points do
		local point = points[i]
		if type(point) == "table" and type(point.x) == "number" then
			local dist = math.abs(point.x - x)
			if bestDist == nil or dist < bestDist then
				bestDist = dist
				best = point
				best.prev = prev
			end
			prev = point
		end
		i = i + 1
	end
	return best
end

local function HideLine(line)
	if line == nil then
		return
	end
	if line.Hide then
		line:Hide()
	end
end

local function ShowLine(line, x1, y1, x2, y2, rgb, thickness)
	if line == nil then
		return
	end
	if line.SetStartPoint then
		line:SetStartPoint("BOTTOMLEFT", line.host, x1, y1)
	end
	if line.SetEndPoint then
		line:SetEndPoint("BOTTOMLEFT", line.host, x2, y2)
	end
	if line.SetThickness then
		line:SetThickness(thickness or 2)
	end
	if line.SetColorTexture then
		line:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
	elseif line.SetVertexColor then
		line:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
	end
	if line.Show then
		line:Show()
	end
end

local function EnsureLayers(views)
	if views.lineLayer ~= nil or views.plot == nil then
		return
	end
	local plot = views.plot
	local base = 0
	if plot.GetFrameLevel then
		base = plot:GetFrameLevel() or 0
	end
	views.lineLayer = CreateFrame("Frame", nil, plot)
	views.lineLayer:SetAllPoints(plot)
	if views.lineLayer.SetFrameLevel then
		views.lineLayer:SetFrameLevel(base + 6)
	end
	if views.lineLayer.EnableMouse then
		views.lineLayer:EnableMouse(false)
	end
end

local function EnsurePool(views)
	if views.lines ~= nil then
		return
	end
	EnsureLayers(views)
	views.lines = {}
	local host = views.lineLayer or views.plot
	if host == nil or host.CreateLine == nil then
		return
	end
	local i = 1
	while i <= LINE_POOL do
		local line = host:CreateLine(nil, "OVERLAY")
		line.host = views.plot
		if line.Hide then
			line:Hide()
		end
		views.lines[i] = line
		i = i + 1
	end
end

function Chart.Build(parent)
	if Chart.views ~= nil then
		return Chart.views
	end
	local views = { parent = parent }
	views.host = CreateFrame("Frame", nil, parent)
	views.host:SetPoint("TOPLEFT", parent, "TOPLEFT", 15, -93)
	views.host:SetSize(688, 200)
	views.plot = CreateFrame("Frame", nil, views.host)
	views.plot:SetPoint("TOPLEFT", views.host, "TOPLEFT", LEFT_AXIS, -TOP_PAD)
	views.plot:SetSize(688 - LEFT_AXIS - RIGHT_LEGEND, 200 - TOP_PAD - BOTTOM_PAD)
	views.plotBg = Theme.Fill(views.plot, BAND_BG, 1)
	Theme.Border(views.plot, BORDER_SUBTLE)
	views.width = 688 - LEFT_AXIS - RIGHT_LEGEND
	views.height = 200 - TOP_PAD - BOTTOM_PAD
	views.grid = {}
	local g = 1
	while g <= 5 do
		local tex = views.plot:CreateTexture(nil, "BORDER")
		tex:SetHeight(1)
		if tex.SetColorTexture then
			tex:SetColorTexture(GRID[1], GRID[2], GRID[3], GRID[4])
		end
		views.grid[g] = tex
		g = g + 1
	end
	views.yTicks = {}
	views.xTicks = {}
	local t = 1
	while t <= TICK_POOL do
		views.yTicks[t] = Label(views.host, "number", 11, MUTED)
		if views.yTicks[t].SetJustifyH then
			views.yTicks[t]:SetJustifyH("RIGHT")
		end
		views.xTicks[t] = Label(views.host, "number", 11, MUTED)
		t = t + 1
	end
	views.netTitle = Label(views.host, "body", 11, NET_COL)
	views.netValue = Label(views.host, "number", 11, NET_COL)
	views.cashTitle = Label(views.host, "body", 11, CASH_COL)
	views.cashValue = Label(views.host, "number", 11, CASH_COL)
	views.empty = Label(views.plot, "body", 12, MUTED)
	views.empty:SetPoint("CENTER", views.plot, "CENTER", 0, 0)
	if views.empty.SetJustifyH then
		views.empty:SetJustifyH("CENTER")
	end
	SetText(views.empty, "Not enough history yet")
	EnsurePool(views)
	if views.plot.EnableMouse then
		views.plot:EnableMouse(true)
	end
	views.plot:SetScript("OnEnter", function(self)
		self.hovering = true
		views.lastHoverX = nil
		views.lastHoverHit = nil
		Chart.PaintHover(true)
	end)
	views.plot:SetScript("OnLeave", function(self)
		self.hovering = false
		views.lastHoverX = nil
		views.lastHoverHit = nil
		if GameTooltip ~= nil and GameTooltip.Hide then
			GameTooltip:Hide()
		end
	end)
	views.plot:SetScript("OnUpdate", function(self)
		if self.hovering == true then
			Chart.PaintHover(false)
		end
	end)
	Chart.views = views
	return views
end

function Chart.Layout(views, x, y, width, height)
	if views == nil or views.host == nil then
		return
	end
	views.host:ClearAllPoints()
	views.host:SetPoint("TOPLEFT", views.parent, "TOPLEFT", x, y)
	views.host:SetSize(width, height)
	local plotW = width - LEFT_AXIS - RIGHT_LEGEND
	local plotH = height - TOP_PAD - BOTTOM_PAD
	if plotW < 40 then
		plotW = 40
	end
	if plotH < 40 then
		plotH = 40
	end
	views.width = plotW
	views.height = plotH
	views.plot:ClearAllPoints()
	views.plot:SetPoint("TOPLEFT", views.host, "TOPLEFT", LEFT_AXIS, -TOP_PAD)
	views.plot:SetSize(plotW, plotH)
end

local function PaintGrid(views, ticks, yMin, yMax, height)
	local i = 1
	while i <= #views.grid do
		SetShown(views.grid[i], false)
		i = i + 1
	end
	if type(yMin) ~= "number" or type(yMax) ~= "number" then
		return
	end
	local span = yMax - yMin
	i = 1
	while i <= #ticks and i <= #views.grid do
		local tex = views.grid[i]
		local gy = 0
		if span ~= 0 then
			gy = math.floor(((ticks[i] - yMin) / span) * height)
		end
		tex:ClearAllPoints()
		tex:SetPoint("BOTTOMLEFT", views.plot, "BOTTOMLEFT", 0, gy)
		tex:SetPoint("BOTTOMRIGHT", views.plot, "BOTTOMRIGHT", 0, gy)
		SetShown(tex, true)
		i = i + 1
	end
end

local function PaintYTicks(views, ticks, yMin, yMax, height)
	local i = 1
	while i <= TICK_POOL do
		SetText(views.yTicks[i], "")
		i = i + 1
	end
	if type(yMin) ~= "number" or type(yMax) ~= "number" then
		return
	end
	local span = yMax - yMin
	i = 1
	while i <= #ticks and i <= TICK_POOL do
		local fs = views.yTicks[i]
		SetText(fs, Chart.FormatGoldAxis(ticks[i]))
		local gy = 0
		if span ~= 0 then
			gy = math.floor(((ticks[i] - yMin) / span) * height)
		end
		fs:ClearAllPoints()
		fs:SetPoint("RIGHT", views.plot, "BOTTOMLEFT", -6, gy)
		i = i + 1
	end
end

local function PaintXTicks(views, tMin, tMax, range, width)
	local i = 1
	while i <= TICK_POOL do
		SetText(views.xTicks[i], "")
		i = i + 1
	end
	if type(tMin) ~= "number" or type(tMax) ~= "number" then
		return
	end
	local ticks = Chart.XTicks(tMin, tMax, range)
	if #ticks == 0 then
		return
	end
	local rightTick = ticks[#ticks]
	local endFs = views.xTicks[1]
	SetText(endFs, rightTick.label)
	endFs:ClearAllPoints()
	endFs:SetPoint("TOPRIGHT", views.plot, "BOTTOMLEFT", width, -4)
	local rightW = Theme.TextWidth(endFs)
	local rightLimit = width - rightW - LABEL_GAP
	if #ticks == 1 then
		return
	end
	local used = 1
	local leftTick = ticks[1]
	local leftFs = views.xTicks[2]
	SetText(leftFs, leftTick.label)
	local leftW = Theme.TextWidth(leftFs)
	local edge
	local lastLabel
	if leftW <= rightLimit and leftTick.label ~= rightTick.label then
		leftFs:ClearAllPoints()
		leftFs:SetPoint("TOPLEFT", views.plot, "BOTTOMLEFT", 0, -4)
		used = 2
		edge = leftW
		lastLabel = leftTick.label
	else
		SetText(leftFs, "")
	end
	local k = 2
	while k < #ticks and used < TICK_POOL do
		local tick = ticks[k]
		local label = tick.label
		if label ~= "" and label ~= lastLabel and label ~= rightTick.label then
			local fs = views.xTicks[used + 1]
			SetText(fs, label)
			local tw = Theme.TextWidth(fs)
			local px = tick.ratio * width
			local leftX = px - (tw / 2)
			if (edge == nil or leftX >= edge + LABEL_GAP) and leftX + tw <= rightLimit then
				fs:ClearAllPoints()
				fs:SetPoint("TOPLEFT", views.plot, "BOTTOMLEFT", leftX, -4)
				used = used + 1
				edge = leftX + tw
				lastLabel = label
			else
				SetText(fs, "")
			end
		end
		k = k + 1
	end
end

local function AssignSegments(views, segments, rgb, used, thickness)
	local i = 1
	while i <= #segments and used < LINE_POOL do
		used = used + 1
		local seg = segments[i]
		local line = views.lines[used]
		ShowLine(line, seg.x1, seg.y1, seg.x2, seg.y2, rgb, thickness or 2)
		i = i + 1
	end
	return used
end

local function DrawSinglePoint(views, point, rgb, used)
	if type(point) ~= "table" or type(point.x) ~= "number" or type(point.px) ~= "number" then
		return used
	end
	if used >= LINE_POOL then
		return used
	end
	used = used + 1
	local x2 = point.x + 4
	if x2 > (views.width or 0) then
		x2 = point.x - 4
	end
	ShowLine(views.lines[used], point.x, point.px, x2, point.px, rgb, 3)
	return used
end

local function Bounds(seriesList)
	local tMin
	local tMax
	local yMin
	local yMax
	local s = 1
	while s <= #seriesList do
		local points = seriesList[s]
		local i = 1
		while i <= #points do
			local p = points[i]
			if type(p.t) == "number" then
				if tMin == nil or p.t < tMin then
					tMin = p.t
				end
				if tMax == nil or p.t > tMax then
					tMax = p.t
				end
			end
			if type(p.y) == "number" then
				if yMin == nil or p.y < yMin then
					yMin = p.y
				end
				if yMax == nil or p.y > yMax then
					yMax = p.y
				end
			end
			i = i + 1
		end
		s = s + 1
	end
	return tMin, tMax, yMin, yMax
end

local function RateText(point)
	local prev = point.prev
	if type(prev) ~= "table" or type(prev.y) ~= "number" or type(point.y) ~= "number" then
		return nil
	end
	if prev.sessionId ~= point.sessionId or prev.generation ~= point.generation then
		return nil
	end
	if type(prev.t) ~= "number" or type(point.t) ~= "number" then
		return nil
	end
	local dt = point.t - prev.t
	if dt <= 0 then
		return nil
	end
	local perHour = ((point.y - prev.y) * 3600) / dt
	local sign = ""
	if perHour > 0 then
		sign = "+"
	end
	return sign .. Chart.FormatGoldAxis(perHour) .. "/hr"
end

local function ChangeText(point)
	local prev = point.prev
	if type(prev) ~= "table" or type(prev.y) ~= "number" or type(point.y) ~= "number" then
		return nil
	end
	local delta = point.y - prev.y
	local sign = ""
	if delta > 0 then
		sign = "+"
	end
	return sign .. Chart.FormatGoldShort(delta)
end

function Chart.PaintHover(force)
	local views = Chart.views
	if views == nil or views.plot == nil then
		return
	end
	local cursorX = 0
	if type(GetCursorPosition) == "function" then
		cursorX = GetCursorPosition()
	end
	local scale = 1
	if views.plot.GetEffectiveScale then
		scale = views.plot:GetEffectiveScale() or 1
	end
	if type(scale) ~= "number" or scale == 0 then
		scale = 1
	end
	local left = 0
	if views.plot.GetLeft then
		left = views.plot:GetLeft() or 0
	end
	local x = (cursorX / scale) - left
	local roundedX = math.floor(x + 0.5)
	if force ~= true and views.lastHoverX == roundedX then
		return
	end
	views.lastHoverX = roundedX
	local net = Chart.HoverHit(views.lastScaledNet, x)
	local cash = Chart.HoverHit(views.lastScaledCash, x)
	local hit = net
	if cash ~= nil and (hit == nil or math.abs(cash.x - x) < math.abs(hit.x - x)) then
		hit = cash
	end
	local tip = GameTooltip
	if hit == nil or tip == nil or tip.SetOwner == nil then
		views.lastHoverHit = nil
		if tip ~= nil and tip.Hide then
			tip:Hide()
		end
		return
	end
	if force ~= true and views.lastHoverHit == hit then
		return
	end
	views.lastHoverHit = hit
	views.hoverRebuildCount = (views.hoverRebuildCount or 0) + 1
	tip:SetOwner(views.plot, "ANCHOR_CURSOR")
	if tip.ClearLines then
		tip:ClearLines()
	end
	local datePart = Chart.FormatDate(hit.observedAt, hit.t)
	local timePart = Chart.FormatClock(hit.observedAt, hit.t, false)
	local heading
	if datePart ~= "" and timePart ~= "" then
		heading = datePart .. " " .. timePart
	elseif datePart ~= "" then
		heading = datePart
	elseif timePart ~= "" then
		heading = timePart
	else
		heading = "Sample"
	end
	Theme.AddLine(tip, heading, Theme.ACCENT)
	Theme.AddLine(tip, Chart.FormatGoldShort(hit.y), Theme.TEXT)
	local change = ChangeText(hit)
	if type(change) == "string" then
		local rgb = Theme.TEXT
		if type(hit.prev) == "table" and type(hit.prev.y) == "number" and type(hit.y) == "number" then
			if hit.y > hit.prev.y then
				rgb = Theme.POSITIVE
			elseif hit.y < hit.prev.y then
				rgb = Theme.NEGATIVE
			end
		end
		Theme.AddLine(tip, change, rgb)
	end
	local rate = RateText(hit)
	if type(rate) == "string" then
		Theme.AddLine(tip, rate, Theme.TEXT)
	end
	if tip.Show then
		tip:Show()
	end
end

function Chart.Paint(model)
	local views = Chart.views
	if views == nil then
		return
	end
	views.lastHoverX = nil
	views.lastHoverHit = nil
	EnsurePool(views)
	local used = 0
	if views.lines ~= nil then
		local i = 1
		while i <= #views.lines do
			HideLine(views.lines[i])
			i = i + 1
		end
	end
	local showNet = model.showNetWorth ~= false
	local showCash = model.showGold ~= false
	local selected = model.selected or {}
	local cash = {}
	local net = {}
	if showCash then
		cash = Chart.Downsample(Chart.BucketSeries(Chart.Series(selected, "cash"), model.range), MAX_DISPLAY)
	end
	if showNet then
		net = Chart.Downsample(Chart.BucketSeries(Chart.Series(selected, "netWorth"), model.range), MAX_DISPLAY)
	end
	local packed = { Bounds({ cash, net }) }
	local tMin = packed[1]
	local tMax = packed[2]
	local yMin = packed[3]
	local yMax = packed[4]
	local width = views.width or 540
	local height = views.height or 164
	local empty = #cash < 2 and #net < 2
	if empty then
		PaintGrid(views, {}, nil, nil, height)
		PaintYTicks(views, {}, nil, nil, height)
		PaintXTicks(views, nil, nil, model.range, width)
		SetText(views.netTitle, "")
		SetText(views.netValue, "")
		SetText(views.cashTitle, "")
		SetText(views.cashValue, "")
		SetText(views.empty, "Not enough history yet")
		SetShown(views.empty, true)
		views.lastCash = cash
		views.lastNet = net
		views.lastScaledCash = {}
		views.lastScaledNet = {}
		views.usedLines = 0
		return views
	end
	SetShown(views.empty, false)
	SetText(views.empty, "")
	local ticks = Chart.YTicks(yMin, yMax)
	if #ticks >= 2 then
		yMin = ticks[1]
		yMax = ticks[#ticks]
	end
	PaintGrid(views, ticks, yMin, yMax, height)
	PaintYTicks(views, ticks, yMin, yMax, height)
	PaintXTicks(views, tMin, tMax, model.range, width)
	local scaledCash = Chart.CollapseSubpixel(Chart.Scale(cash, width, height, tMin, tMax, yMin, yMax), 2)
	local scaledNet = Chart.CollapseSubpixel(Chart.Scale(net, width, height, tMin, tMax, yMin, yMax), 2)
	local netSegs = Chart.Segments(scaledNet)
	local cashSegs = Chart.Segments(scaledCash)
	if views.lines ~= nil and #views.lines > 0 then
		if #scaledNet == 1 then
			used = DrawSinglePoint(views, scaledNet[1], NET_COL, used)
		else
			used = AssignSegments(views, netSegs, NET_COL, used, NET_THICKNESS)
		end
		if #scaledCash == 1 then
			used = DrawSinglePoint(views, scaledCash[1], CASH_COL, used)
		else
			used = AssignSegments(views, cashSegs, CASH_COL, used, CASH_THICKNESS)
		end
	end
	views.usedLines = used
	local maxOffset = (height / 2) - 22
	local minOffset = -(height / 2) + 19
	local function LegendOffset(last)
		local offset = 0
		if type(last) == "table" and type(last.px) == "number" then
			offset = last.px - (height / 2)
		end
		if offset > maxOffset then
			offset = maxOffset
		end
		if offset < minOffset then
			offset = minOffset
		end
		return offset
	end
	local function PlaceLegend(title, value, offset)
		title:ClearAllPoints()
		value:ClearAllPoints()
		title:SetPoint("LEFT", views.plot, "RIGHT", 8, offset)
		value:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -1)
	end
	local netOffset
	local cashOffset
	if #scaledNet > 0 then
		netOffset = LegendOffset(scaledNet[#scaledNet])
	end
	if #scaledCash > 0 then
		cashOffset = LegendOffset(scaledCash[#scaledCash])
	end
	if netOffset ~= nil and cashOffset ~= nil and cashOffset > netOffset - LEGEND_STEP then
		cashOffset = netOffset - LEGEND_STEP
		if cashOffset < minOffset then
			cashOffset = minOffset
			netOffset = cashOffset + LEGEND_STEP
		end
	end
	if netOffset ~= nil then
		SetText(views.netTitle, "Net worth")
		SetText(views.netValue, Chart.FormatGoldShort(scaledNet[#scaledNet].y))
		PlaceLegend(views.netTitle, views.netValue, netOffset)
	else
		SetText(views.netTitle, "")
		SetText(views.netValue, "")
	end
	if cashOffset ~= nil then
		SetText(views.cashTitle, "Gold")
		SetText(views.cashValue, Chart.FormatGoldShort(scaledCash[#scaledCash].y))
		PlaceLegend(views.cashTitle, views.cashValue, cashOffset)
	else
		SetText(views.cashTitle, "")
		SetText(views.cashValue, "")
	end
	views.lastCash = cash
	views.lastNet = net
	views.lastScaledCash = scaledCash
	views.lastScaledNet = scaledNet
	return views
end

Chart.MAX_DISPLAY = MAX_DISPLAY
Chart.LINE_POOL = LINE_POOL
Chart.LEFT_AXIS = LEFT_AXIS
Chart.LONG_RANGE_PERIOD = LONG_RANGE_PERIOD
Chart.LONG_RANGE_CAP = LONG_RANGE_CAP
Chart.SEVEN_DAYS = SEVEN_DAYS
Chart.NET_COL = NET_COL
Chart.CASH_COL = CASH_COL
Chart.CASH_THICKNESS = CASH_THICKNESS

HuckChart = Chart
