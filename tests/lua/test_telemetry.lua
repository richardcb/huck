return function(H)
	local api = H.api
	local check = H.check
	local load_addon = H.load_addon
	local reload_addon = H.reload_addon
	local tel_db = H.tel_db
	local tel_records = H.tel_records
	local tel_role = H.tel_role
	local latest = H.latest

H.register("telemetry", "telemetry_login_baseline", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	check(latest() == nil, "full snapshot still waits for settle")
	local row = tel_role("checkpoint")
	check(row ~= nil, "session baseline exists before zone settle")
	if row == nil then
		return
	end
	check(row.character.kind == "fallback", "published identity matches the snapshot fallback key")
	check(row.character.token == "Everlook-Richard-pvp", "fallback token is realm name ruleset")
	check(row.sessionSeconds == 0, "new session has zero duration")
	check(row.netCashCopper == 0, "baseline net cash is zero")
	check(row.moneyCopper == 12345, "baseline money is live")
	check(row.goldPerHourCopper == nil, "zero-duration omits gold per hour")
	check(row.xpPerHour == nil, "zero-duration omits xp per hour")
	check(row.close == "open", "login checkpoint stays open")
	check(row.xpSequenceComplete == true, "fresh baseline XP sequence is complete")
	check(row.xpGained == 0, "fresh baseline XP gained is zero")
end)

H.register("telemetry", "telemetry_reload_preserves_session", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local before = tel_role("checkpoint")
	check(before ~= nil, "checkpoint exists before reload")
	api.money = 22345
	api.fire("PLAYER_MONEY")
	local sessionId = tel_role("checkpoint").sessionId
	api.now = 90
	api.slash("")
	check(api.reloadCount == 1, "slash reloads")
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "slash", "/huck logout suppression keeps the slash snapshot")
	check(latest().session ~= nil and latest().session.sessionId == sessionId, "slash snapshot carries this character's checkpoint")
	check(latest().session.character.kind == "fallback", "snapshot session uses fallback even when guid exists")
	local mid = tel_role("checkpoint")
	check(mid ~= nil and mid.close == "open", "/huck still writes an open checkpoint")
	check(mid.sessionId == sessionId, "/huck keeps the session id")
	api.now = 0
	reload_addon()
	api.fire("PLAYER_ENTERING_WORLD", false, true)
	local after = tel_role("checkpoint")
	check(after ~= nil, "checkpoint exists after lua reload")
	check(after.sessionId == sessionId, "reload resumes the same session")
	check(after.netCashCopper == 10000, "reload keeps session net cash")
	check(after.close == "open", "resumed session stays open")
end)

H.register("telemetry", "telemetry_fresh_login_abandons", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local first = tel_role("checkpoint")
	reload_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local summary = tel_role("summary")
	local open = tel_role("checkpoint")
	check(summary ~= nil and summary.close == "abandoned", "fresh login marks the predecessor abandoned")
	check(open ~= nil and open.sessionId ~= first.sessionId, "fresh login starts a new session")
end)

H.register("telemetry", "telemetry_zero_money_and_secret", function()
	load_addon()
	api.money = 0
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local row = tel_role("checkpoint")
	check(row ~= nil and row.moneyCopper == 0, "zero money is a valid baseline")
	check(row.cashBaselineValid == true, "zero money is a valid cash baseline")
	load_addon()
	api.secrets[api.money] = true
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local secretRow = tel_role("checkpoint")
	check(secretRow ~= nil, "secret money still starts a session from identity")
	check(secretRow.moneyCopper == nil, "secret money is omitted")
	check(secretRow.cashBaselineValid == false, "secret money is not a cash baseline")
end)

H.register("telemetry", "telemetry_capped_xp", function()
	load_addon()
	api.xpMax = 0
	api.xp = 0
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local row = tel_role("checkpoint")
	check(row ~= nil, "capped xp still starts a session")
	check(row.xpMeaningful == false, "capped xp is not a rate")
	check(row.xpPerHour == nil, "capped xp omits xp per hour")
	api.flush()
	check(latest() ~= nil, "capped character still writes a full snapshot")
	check(latest().character.xpMax == 0, "snapshot keeps xpMax zero")
	check(latest().character.fromCache == false, "capped character is live")
end)

H.register("telemetry", "telemetry_xp_and_multilevel", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.xp = 150
	api.fire("PLAYER_XP_UPDATE")
	local same = tel_role("checkpoint")
	check(same.xpGained == 50, "same-level XP gain is exact")
	check(same.xpSequenceComplete == true, "same-level XP stays complete")
	api.level = 23
	api.xp = 10
	api.xpMax = 21000
	api.fire("PLAYER_LEVEL_UP", 23)
	api.fire("PLAYER_XP_UPDATE")
	local ding = tel_role("checkpoint")
	check(ding.xpSequenceComplete == true, "single-level ding with last bar size is exact")
	check(ding.xpGained == 50 + (20000 - 150) + 10, "ding adds remaining bar plus new xp")
	api.level = 26
	api.xp = 5
	api.xpMax = 24000
	api.fire("PLAYER_XP_UPDATE")
	local jump = tel_role("checkpoint")
	check(jump.xpSequenceComplete == false, "skipped levels flag incomplete XP")
	check(jump.xpGained == nil, "incomplete XP omits xpGained")
end)

H.register("telemetry", "telemetry_rates_after_time", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.now = 3600
	api.money = 12345 + 3600
	api.fire("PLAYER_MONEY")
	local row = tel_role("checkpoint")
	check(row.sessionSeconds == 3600, "session time includes the GetTime delta")
	check(row.netCashCopper == 3600, "net cash follows GetMoney")
	check(row.goldPerHourCopper == 3600, "gold per hour is net cash times 3600 over seconds")
	check(row.xpPerHour == 0, "xp per hour is exported with gold when both exist")
	check(row.character.kind == "fallback", "a guid-backed session still publishes the fallback key")
	api.slash("")
	local session = latest().session
	check(session ~= nil, "slash snapshot carries the compact session")
	check(session.character.kind == "fallback", "snapshot session key matches the watcher fallback lookup")
	check(session.goldPerHourCopper == 3600, "snapshot session keeps the lua gold per hour")
	check(session.xpPerHour == 0, "snapshot session keeps the lua xp per hour")
end)

H.register("telemetry", "telemetry_degraded_logout_cache_flag", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local GetMoneySaved = GetMoney
	GetMoney = nil
	api.fire("PLAYER_LOGOUT")
	GetMoney = GetMoneySaved
	local summary = tel_role("summary")
	check(summary ~= nil and summary.close == "logout", "logout closes the compact session")
	check(summary.cached == true, "missing money at logout keeps last-good with cached")
	check(summary.moneyCopper == 12345, "last-good money is retained")
	check(summary.netCashCopper == 0, "missing money does not invent a spend")
	check(latest().session ~= nil and latest().session.close == "logout", "logout snapshot carries the closed session")
	check(latest().session.moneyCopper == 12345, "logout snapshot session keeps last-good money")
end)

H.register("telemetry", "telemetry_logout_zero_after_nonzero", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.now = 3600
	api.money = 12345
	api.xp = 210
	api.fire("PLAYER_XP_UPDATE")
	api.money = 0
	api.xp = 0
	api.xpMax = 0
	api.fire("PLAYER_LOGOUT")
	local summary = tel_role("summary")
	check(summary ~= nil and summary.close == "logout", "logout still closes")
	check(summary.moneyCopper == 12345, "untrusted logout zero money keeps last-good")
	check(summary.netCashCopper == 0, "untrusted logout zero does not spend the whole balance")
	check(summary.cached == true, "untrusted logout zero is cached")
	check(summary.xpGained == 110, "logout keeps the xp gained before the zero read")
	check(summary.xpSequenceComplete == true, "logout does not break the xp sequence")
	check(summary.xpMeaningful ~= false, "logout xpMax zero does not mark xp not meaningful")
	check(latest().character.money == 12345, "snapshot money overlays last-good")
	check(latest().session.netCashCopper == 0, "snapshot session has no fake gold loss")
end)

H.register("telemetry", "telemetry_logout_trusts_confirmed_zero", function()
	load_addon()
	api.money = 0
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.fire("PLAYER_LOGOUT")
	local summary = tel_role("summary")
	check(summary ~= nil and summary.moneyCopper == 0, "baseline zero money stays zero at logout")
	check(summary.netCashCopper == 0, "baseline zero money has no cash change")
	load_addon()
	api.money = 5000
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.money = 0
	api.fire("PLAYER_MONEY")
	api.fire("PLAYER_LOGOUT")
	local spent = tel_role("summary")
	check(spent.moneyCopper == 0, "a money event of zero is trusted at logout")
	check(spent.netCashCopper == -5000, "confirmed zero money is a real spend")
end)

H.register("telemetry", "telemetry_logout_zero_after_broke_then_earn", function()
	load_addon()
	api.money = 0
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.now = 3600
	api.money = 5000
	api.fire("PLAYER_MONEY")
	api.money = 0
	api.fire("PLAYER_LOGOUT")
	local summary = tel_role("summary")
	check(summary ~= nil and summary.close == "logout", "logout still closes after broke then earn")
	check(summary.moneyCopper == 5000, "broke then earn keeps last-good money at logout")
	check(summary.netCashCopper == 5000, "logout zero does not drop earned gold")
	check(summary.cached == true, "untrusted logout zero after earn is cached")
	check(latest().character.money == 5000, "snapshot money overlays last-good after broke then earn")
	check(latest().session.netCashCopper == 5000, "snapshot session keeps the earned gold")
end)

H.register("telemetry", "telemetry_logout_zero_xp", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.xp = 210
	api.fire("PLAYER_XP_UPDATE")
	api.xp = 0
	api.xpMax = 0
	api.fire("PLAYER_LOGOUT")
	local summary = tel_role("summary")
	check(summary.xp == 210, "untrusted logout zero xp keeps last-good")
	check(summary.xpMax == 20000, "untrusted logout zero xpMax keeps last-good")
	check(summary.xpGained == 110, "logout zero xp does not drop gained xp")
	check(summary.xpMeaningful ~= false, "logout zero xpMax does not disable xp rates")
end)

H.register("telemetry", "telemetry_missing_guid_fallback", function()
	load_addon()
	local saved = UnitGUID
	UnitGUID = nil
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local row = tel_role("checkpoint")
	UnitGUID = saved
	check(row ~= nil and row.character.kind == "fallback", "missing guid uses fallback identity")
	check(row ~= nil and row.character.token == "Everlook-Richard-pvp", "fallback token is realm name ruleset")
end)

H.register("telemetry", "telemetry_over_cap_and_size", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	local i = 1
	while i <= 420 do
		api.serverTime = 1700000000 + i * 60
		api.now = i * 60
		api.money = 12345 + i
		api.fire("PLAYER_MONEY")
		i = i + 1
	end
	local telemetry = tel_db()
	check(type(telemetry) == "table", "telemetry exists after over-cap")
	local samples = 0
	local records = tel_records()
	local s = 1
	while s <= #records do
		if records[s].role == "sample" then
			samples = samples + 1
		end
		s = s + 1
	end
	check(samples <= 400, "per-character samples stay at the 400 cap")
	local bytes = 0
	local dump
	dump = function(value)
		local t = type(value)
		if t == "string" then
			bytes = bytes + #value + 16
		elseif t == "table" then
			bytes = bytes + 32
			for k, v in pairs(value) do
				dump(k)
				dump(v)
			end
		else
			bytes = bytes + 16
		end
	end
	dump(telemetry)
	check(bytes <= 1024 * 1024, "serialized telemetry stays inside the 1 MiB budget")
end)

H.register("telemetry", "chart_scaling_gaps_and_quarantine", function()
	load_addon()
	local Chart = HuckChart
	check(type(Chart) == "table", "chart module loaded")
	local scaled = Chart.Scale({ { t = 0, y = 0 }, { t = 10, y = 100 } }, 100, 50, 0, 10, 0, 100)
	check(scaled[1].x == 0, "left endpoint maps to x 0")
	check(scaled[2].x == 100, "right endpoint maps to width")
	check(scaled[1].px == 0, "min copper maps to the bottom")
	check(scaled[2].px == 50, "max copper maps to the top")
	local sameT = Chart.Scale({ { t = 5, y = 10 }, { t = 5, y = 90 } }, 100, 40, 5, 5, 10, 90)
	check(sameT[1].x == 50 and sameT[2].x == 50, "equal timestamps share x")
	check(sameT[1].px == 0, "lower of two same-t points is at the bottom")
	check(sameT[2].px == 40, "higher of two same-t points is at the top")
	local flat = Chart.Scale({ { t = 1, y = 7 }, { t = 4, y = 7 } }, 80, 20, 1, 4, 7, 7)
	check(flat[1].px == 10 and flat[2].px == 10, "flat series sits on the mid copper axis")
	local huge = Chart.Scale({ { t = 0, y = 0 }, { t = 1, y = 2147483647 } }, 10, 10, 0, 1, 0, 2147483647)
	check(type(huge[2].px) == "number" and huge[2].px == 10, "large copper values scale without inventing extra points")

	local ordered = Chart.Select({
		{ observedAt = "2026-11-15T12:02:00Z", sequence = 2, sessionId = "s1-2", moneyCopper = 2 },
		{ observedAt = "2026-11-15T12:00:00Z", sequence = 9, sessionId = "s1-2", moneyCopper = 1 },
		{ observedAt = "2026-11-15T12:00:00Z", sequence = 1, sessionId = "s1-2", moneyCopper = 0 },
	}, {}, nil, "all")
	check(ordered.rows[1].sequence == 1, "same timestamp orders by sequence")
	check(ordered.rows[2].sequence == 9, "later sequence at the same stamp stays second")
	check(ordered.rows[3].sequence == 2, "later stamp stays last")

	local samples = {}
	local i = 1
	while i <= 5 do
		samples[i] = {
			observedAt = string.format("2026-11-15T12:%02d:00Z", i),
			sequence = i,
			sessionId = "sess-a",
			generation = 1,
			moneyCopper = i * 100,
			netWorthCopper = i * 200,
		}
		i = i + 1
	end
	samples[3].gap = true
	samples[4].sessionId = "sess-b"
	samples[5].sessionId = "sess-b"
	local cash = Chart.Scale(Chart.Series(samples, "cash"), 100, 10, Chart.ParseStamp(samples[1].observedAt), Chart.ParseStamp(samples[5].observedAt), 100, 500)
	local segs = Chart.Segments(cash)
	check(#segs == 4, "cash line stays continuous across gaps and session changes")
	local sessionOnly = Chart.Select(samples, {}, { sessionId = "sess-b" }, "session")
	check(#sessionOnly.rows == 2, "session range keeps the current session")
	check(sessionOnly.rows[1].sessionId == "sess-b", "session range does not include an older session")
	local multiDay = {
		{ observedAt = "2026-11-01T12:00:00Z", sequence = 1, sessionId = "s-old", moneyCopper = 100 },
		{ observedAt = "2026-11-10T12:00:00Z", sequence = 2, sessionId = "s-mid", moneyCopper = 200 },
		{ observedAt = "2026-11-15T12:00:00Z", sequence = 3, sessionId = "s-now", moneyCopper = 300 },
	}
	local sevenDay = Chart.Select(multiDay, {}, { sessionId = "s-now", observedAt = "2026-11-15T12:00:00Z" }, "7d")
	check(#sevenDay.rows == 2, "7d range keeps only rows within 7 days of newest sample")
	check(sevenDay.rows[1].sessionId == "s-mid", "7d range drops rows older than 7 days")
	local allRows = Chart.Select(samples, {}, nil, "all")
	check(#allRows.rows == 5, "all range keeps retained samples")

	local recent = {
		{ observedAt = "2026-11-15T13:00:00Z", sequence = 1, sessionId = "s-keep-1", moneyCopper = 1 },
		{ observedAt = "2026-11-15T13:01:00Z", sequence = 2, sessionId = "s-keep-2", moneyCopper = 2 },
		{ observedAt = "2026-11-15T13:02:00Z", sequence = 3, sessionId = "s-keep-3", moneyCopper = 3 },
	}
	local leftovers = {
		{ sessionId = "s-old-1" },
		{ sessionId = "s-old-2" },
		{ sessionId = "s-old-3" },
	}
	local noActive = Chart.Select(recent, leftovers, nil, "session")
	check(#noActive.rows == 1, "session fallback keeps one sampled session")
	check(noActive.rows[1].sessionId == "s-keep-3", "session fallback uses the newest sampled session")

	local sticky = {}
	local g = 1
	while g <= 5 do
		sticky[g] = {
			observedAt = string.format("2026-11-15T14:%02d:00Z", g),
			sequence = g,
			sessionId = "sticky",
			generation = 1,
			moneyCopper = g * 100,
			gap = g >= 3,
		}
		g = g + 1
	end
	local stickySegs = Chart.Segments(Chart.Scale(
		Chart.Series(sticky, "cash"),
		100,
		10,
		Chart.ParseStamp(sticky[1].observedAt),
		Chart.ParseStamp(sticky[5].observedAt),
		100,
		500
	))
	check(#stickySegs == 4, "gap flags do not break the continuous line")

	local Overview = HuckOverview
	local retained = {
		{ sessionId = "older", netWorthCopper = 100000 },
		{ sessionId = "older", netWorthCopper = 140000 },
		{ sessionId = "now", netWorthCopper = 200000 },
	}
	check(Overview.SessionNetDelta(retained, "older") == 40000, "session table net delta uses retained samples, not the chart range")
	local sessionRange = Chart.Select(retained, {}, { sessionId = "now" }, "session")
	check(Overview.SessionNetDelta(sessionRange.rows, "older") == nil, "range-filtered rows omit older session net worth")

	local cashOnly = {
		{ observedAt = "2026-11-15T12:00:00Z", sequence = 1, sessionId = "s", moneyCopper = 50 },
		{ observedAt = "2026-11-15T12:01:00Z", sequence = 2, sessionId = "s", moneyCopper = 80, netWorthCopper = 180 },
		{ observedAt = "2026-11-15T12:02:00Z", sequence = 3, sessionId = "s", moneyCopper = 90 },
	}
	check(#Chart.Series(cashOnly, "cash") == 3, "cash series uses money observations")
	check(#Chart.Series(cashOnly, "netWorth") == 1, "net worth uses valuation observations only")

	local stored = {}
	local p = 1
	while p <= 40 do
		stored[p] = { t = p, y = p, sequence = p }
		p = p + 1
	end
	stored[10].y = -50
	stored[25].y = 900
	local down = Chart.Downsample(stored, 8)
	check(#down <= 8, "downsample stays inside the display cap")
	check(down[1].t == 1, "downsample keeps the first point")
	check(down[#down].t == 40, "downsample keeps the last point")
	local sawMin = false
	local sawMax = false
	local d = 1
	while d <= #down do
		if down[d].y == -50 then
			sawMin = true
		end
		if down[d].y == 900 then
			sawMax = true
		end
		d = d + 1
	end
	check(sawMin, "downsample keeps the visible minimum")
	check(sawMax, "downsample keeps the visible maximum")
	check(stored[10].y == -50 and #stored == 40, "downsample does not mutate stored points")

	local over = {}
	local n = 1
	while n <= 250 do
		over[n] = { t = n, y = n }
		n = n + 1
	end
	check(#Chart.Downsample(over, Chart.MAX_DISPLAY) == Chart.MAX_DISPLAY, "display cap is 200")

	check(Chart.IsQuarantinedSummary({
		sessionId = "s1-1",
		close = "logout",
		xpMeaningful = false,
		goldPerHourCopper = -5000000,
	}) == true, "named bogus logout s1-1 is quarantined")
	check(Chart.IsQuarantinedSummary({
		sessionId = "s1-38",
		close = "logout",
		xpMeaningful = false,
		goldPerHourCopper = -8000000,
	}) == true, "named bogus logout s1-38 is quarantined")
	check(Chart.IsQuarantinedSummary({
		sessionId = "s1-1",
		close = "logout",
		xpMeaningful = true,
		goldPerHourCopper = 340,
	}) ~= true, "a healthy s1-1 summary is not quarantined")

	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local valued = tel_role("sample")
	check(type(valued) == "table", "login snapshot writes a sample")
	check(type(valued.netWorthCopper) == "number", "valuation sample exports net worth")
	check(type(valued.itemsValue) == "number", "valuation sample exports itemsValue")
	check(valued.netWorthCopper == valued.moneyCopper + valued.itemsValue, "net worth is cash plus items, computed once")
	local beforeCount = 0
	local recs = tel_records()
	local r = 1
	while r <= #recs do
		if recs[r].role == "sample" then
			beforeCount = beforeCount + 1
		end
		r = r + 1
	end
	api.serverTime = (api.serverTime or 0) + 90
	api.now = (api.now or 0) + 90
	api.money = (api.money or 0) + 500
	api.fire("PLAYER_MONEY")
	local cashSample = tel_role("sample")
	check(cashSample.moneyCopper == api.money, "cash sample stores the live money observation")
	check(cashSample.netWorthCopper == nil, "cash-only sample does not invent a net-worth observation")
	local bundle = HuckTelemetry.ChartBundle()
	check(type(bundle) == "table", "chart bundle exists")
	local netSeries = Chart.Series(bundle.samples, "netWorth")
	local cashSeries = Chart.Series(bundle.samples, "cash")
	check(#netSeries < #cashSeries or #cashSeries >= 1, "cash updates can outnumber valuation points")
	local sawInvented = false
	local s = 1
	while s <= #bundle.samples do
		if bundle.samples[s].netWorthCopper ~= nil and bundle.samples[s].itemsValue == nil then
			sawInvented = true
		end
		s = s + 1
	end
	check(sawInvented == false, "net worth points always carry the valuation itemsValue")

	local tel = HuckDB.telemetry
	local stream = tel.streams[1]
	stream.summaries[#stream.summaries + 1] = {
		sessionId = "s1-1",
		close = "logout",
		xpMeaningful = false,
		goldPerHourCopper = -999999,
		netCashCopper = -400000,
		role = "summary",
	}
	local live = HuckTelemetry.ChartBundle()
	local q = 1
	local leaked = false
	while q <= #live.summaries do
		if Chart.IsQuarantinedSummary(live.summaries[q]) then
			leaked = true
		end
		q = q + 1
	end
	check(leaked == false, "quarantined summaries are not published to the chart bundle")

	api.slash("show")
	check(HuckChart.views ~= nil, "chart views exist after show")
	local plot = HuckChart.views.plot
	check(plot ~= nil, "chart plot exists")
	local pool = #HuckChart.views.lines
	check(pool == Chart.LINE_POOL, "chart allocates a fixed line pool")
	local used = HuckChart.views.usedLines
	check(type(used) == "number" and used <= pool, "painted lines stay inside the pool")
	HuckOverview.SetChartRange("all")
	HuckOverview.ToggleChartLine("gold")
	HuckOverview.SetDetail(true)
	check(#HuckChart.views.lines == pool, "refresh reuses the line pool")
	HuckOverview.SetDetail(false)
	HuckOverview.ToggleChartLine("gold")
	api.slash("show")
	check(#HuckChart.views.lines == pool, "repeated open cycles reuse the line pool")
	check(HuckOverview.detail ~= true, "fresh open is the compact Overview chart")
	check(HuckDashboard.ActiveTab() == "overview", "chart lives on Overview, not a new tab")

	check(Chart.FormatGoldShort(-15000) == "-1g 50s", "negative gold short uses SplitCopper")
	check(Chart.FormatGoldAxis(-15000) == "-1g", "negative gold axis uses SplitCopper")
	check(Chart.FormatGoldShort(15000) == "1g 50s", "positive gold short keeps gold and silver")
	check(Chart.LEFT_AXIS == 48, "Y-axis inset is 48px")
	local plotPoint = plot.points and plot.points[1]
	check(type(plotPoint) == "table" and plotPoint[4] == Chart.LEFT_AXIS, "plot is inset so Y labels sit inside the card")
	check(HuckChart.views.caption == nil, "chart has no footer caption under the plot")
	check(HuckChart.views.empty ~= nil, "empty-state label exists")

	check(Chart.FormatDate("2026-12-03T10:00:00Z", Chart.ParseStamp("2026-12-03T10:00:00Z")) == "3 Dec", "FormatDate drops leading zero on single-digit day")
	check(Chart.FormatDate("2026-12-17T21:08:00Z", Chart.ParseStamp("2026-12-17T21:08:00Z")) == "17 Dec", "FormatDate formats two-digit day and month")
	HuckDB.ui.chartRange = "last3"
	HuckOverview.ResetView()
	check(HuckOverview.chartRange == "7d", "legacy last3 preference migrates to 7d")
	HuckOverview.SetChartRange("all")

	local overnight = {
		{ sessionId = "fri", generation = 1, observedAt = "2026-11-13T18:00:00Z", sequence = 1, moneyCopper = 15000000, netWorthCopper = 41000000 },
		{ sessionId = "fri", generation = 1, observedAt = "2026-11-13T22:00:00Z", sequence = 2, moneyCopper = 15800000, netWorthCopper = 42400000 },
		{ sessionId = "sat", generation = 1, observedAt = "2026-11-14T09:10:00Z", sequence = 3, moneyCopper = 16200000, netWorthCopper = 43000000 },
		{ sessionId = "sat", generation = 1, observedAt = "2026-11-14T16:00:00Z", sequence = 4, moneyCopper = 17400000, netWorthCopper = 44600000 },
		{ sessionId = "now", generation = 1, observedAt = "2026-11-14T19:26:00Z", sequence = 5, moneyCopper = 17780000, netWorthCopper = 46000000 },
		{ sessionId = "now", generation = 1, observedAt = "2026-11-14T21:40:00Z", sequence = 6, moneyCopper = 19642200, netWorthCopper = 48123705 },
	}
	Chart.Paint({ selected = {}, range = "all", showNetWorth = true, showGold = true })
	check(HuckChart.views.empty:GetText() == "Not enough history yet", "empty state copy is Not enough history yet")
	check(HuckChart.views.empty.shown ~= false, "empty state is shown when history is missing")
	Chart.Paint({ selected = { overnight[1] }, range = "all", showNetWorth = true, showGold = true })
	check(HuckChart.views.empty:GetText() == "Not enough history yet", "a single point is still the empty state")
	local axisTicks = Chart.YTicks(15000000, 48123705)
	check(#axisTicks >= 2, "Y ticks cover the overnight range")
	check(axisTicks[#axisTicks] >= 48123705, "top Y tick is at or above 4,812g")
	check(Chart.FormatGoldAxis(axisTicks[#axisTicks]) == "5,000g", "top Y tick is the 5,000g nice number")
	Chart.Paint({ selected = overnight, range = "all", showNetWorth = true, showGold = true, active = { sessionId = "now" } })
	check(HuckChart.views.empty.shown == false, "enough history hides the empty state")
	check(HuckChart.views.yTicks[1]:GetText() ~= "", "min Y-axis gold label is painted")
	local lastTick = HuckChart.views.yTicks[1]:GetText()
	local t = 2
	while t <= 8 do
		local label = HuckChart.views.yTicks[t]:GetText()
		if type(label) == "string" and label ~= "" then
			lastTick = label
		end
		t = t + 1
	end
	check(lastTick == "5,000g", "painted top Y tick is 5,000g")
	local scaledOvernight = HuckChart.views.lastScaledNet
	check(type(scaledOvernight) == "table" and #scaledOvernight >= 2, "overnight net series is scaled")
	check(scaledOvernight[#scaledOvernight].px <= HuckChart.views.height + 0.01, "net series stays inside the plot")
	local cashOvernight = HuckChart.views.lastScaledCash
	check(type(cashOvernight) == "table" and #cashOvernight >= 2, "overnight cash series is scaled")
	check(cashOvernight[#cashOvernight].px <= HuckChart.views.height + 0.01, "cash series stays inside the plot")
	check(HuckChart.views.fills == nil, "continuous chart has no stair-step area fills")
	check(HuckChart.views.bands == nil, "continuous chart has no session band boxes")
	check(HuckChart.views.gapLabels == nil, "continuous chart has no offline gap labels")
	local cashLine
	local li = 1
	while li <= #HuckChart.views.lines do
		local line = HuckChart.views.lines[li]
		if line ~= nil and line.shown ~= false and type(line.vertexColor) == "table" then
			local dr = math.abs((line.vertexColor[1] or 0) - Chart.CASH_COL[1])
			local dg = math.abs((line.vertexColor[2] or 0) - Chart.CASH_COL[2])
			if dr < 0.02 and dg < 0.02 then
				cashLine = line
			end
		elseif line ~= nil and line.shown ~= false and type(line.color) == "table" then
			local dr = math.abs((line.color[1] or 0) - Chart.CASH_COL[1])
			local dg = math.abs((line.color[2] or 0) - Chart.CASH_COL[2])
			if dr < 0.02 and dg < 0.02 then
				cashLine = line
			end
		end
		li = li + 1
	end
	check(cashLine ~= nil, "Gold cash series is drawn")
	check((cashLine.thickness or 0) >= Chart.CASH_THICKNESS, "Gold cash line is thick enough to read")
	check(cashLine.drawLayer == "OVERLAY", "Gold cash line is drawn on overlay")

	local scaledNet = HuckChart.views.lastScaledNet
	check(type(scaledNet) == "table" and #scaledNet >= 2, "painted net-worth series has hoverable points")
	local firstSat
	local si = 1
	while si <= #scaledNet do
		if scaledNet[si].sessionId == "sat" then
			firstSat = Chart.HoverHit(scaledNet, scaledNet[si].x)
			break
		end
		si = si + 1
	end
	check(firstSat ~= nil, "hover can hit the first sample of a later session")
	local left = plot:GetLeft() or 0
	api.cursorX = (left + firstSat.x) * (plot:GetEffectiveScale() or 1)
	Chart.PaintHover(true)
	local crossTip = ""
	local cli = 1
	while cli <= #GameTooltip.lines do
		crossTip = crossTip .. tostring(GameTooltip.lines[cli].left) .. "\n"
		cli = cli + 1
	end
	check(string.find(crossTip, "/hr", 1, true) == nil, "hover rate does not cross session gaps")
	local hit = Chart.HoverHit(scaledNet, scaledNet[#scaledNet].x)
	check(hit ~= nil and hit.y == overnight[6].netWorthCopper, "hover hit-test returns the nearest net-worth point")
	check(type(hit.prev) == "table", "hover hit-test keeps the previous point for change and rate")
	api.cursorX = (left + scaledNet[#scaledNet].x) * (plot:GetEffectiveScale() or 1)
	Chart.PaintHover(true)
	check(GameTooltip.owner == plot, "hover tooltip anchors to the plot")
	check(type(GameTooltip.lines) == "table" and #GameTooltip.lines >= 2, "hover tooltip has time and value")
	local tipText = ""
	local li = 1
	while li <= #GameTooltip.lines do
		tipText = tipText .. tostring(GameTooltip.lines[li].left) .. "\n"
		li = li + 1
	end
	check(string.find(tipText, "g", 1, true) ~= nil, "hover tooltip shows a gold value")
	check(string.find(tipText, "+", 1, true) ~= nil, "hover tooltip shows signed change")
	Chart.Paint({ selected = { overnight[5], overnight[6] }, range = "session", showNetWorth = true, showGold = true, active = { sessionId = "now" } })
	local scaledSess = HuckChart.views.lastScaledNet
	api.cursorX = (left + scaledSess[#scaledSess].x) * (plot:GetEffectiveScale() or 1)
	Chart.PaintHover(true)
	local sessTip = ""
	li = 1
	while li <= #GameTooltip.lines do
		sessTip = sessTip .. tostring(GameTooltip.lines[li].left) .. "\n"
		li = li + 1
	end
	check(string.find(sessTip, "/hr", 1, true) ~= nil, "hover tooltip shows a gold per hour rate in session view")
	local down = {
		{ sessionId = "loss", observedAt = "2026-11-15T12:00:00Z", sequence = 1, moneyCopper = 20000, netWorthCopper = 30000 },
		{ sessionId = "loss", observedAt = "2026-11-15T12:10:00Z", sequence = 2, moneyCopper = 5000, netWorthCopper = 15000 },
	}
	Chart.Paint({ selected = down, showNetWorth = true, showGold = false })
	local scaledLoss = HuckChart.views.lastScaledNet
	check(type(scaledLoss) == "table" and #scaledLoss == 2, "loss fixture paints two net-worth points")
	api.cursorX = ((plot:GetLeft() or 0) + scaledLoss[2].x) * (plot:GetEffectiveScale() or 1)
	Chart.PaintHover()
	check(type(GameTooltip.lines) == "table" and #GameTooltip.lines >= 3, "loss hover has a change line")
	local changeLine = GameTooltip.lines[3]
	check(string.find(changeLine.left or "", "-", 1, true) ~= nil, "loss hover change is signed negative")
	check(math.abs((changeLine.r or 0) - HuckTheme.NEGATIVE[1]) < 0.01, "loss hover uses negative colour")

	local dense = {}
	local m = 1
	while m <= 30 do
		dense[m] = {
			observedAt = string.format("2026-11-15T12:%02d:00Z", m - 1),
			sessionId = "thin",
			sessionSeconds = (m - 1) * 60,
			moneyCopper = 100 + m,
			sequence = m,
		}
		m = m + 1
	end
	dense[1].netWorthCopper = 500
	dense[1].itemsValue = 400
	dense[20].netWorthCopper = 600
	dense[20].itemsValue = 480
	local thinned = Chart.ThinSamples(dense, 600, 2000)
	check(#thinned < 10, "10-minute thinning does not keep every 1-minute sample")
	check(#thinned >= 3, "thinning keeps first, last, buckets, and valuations")
	local manySessions = {}
	m = 1
	while m <= 2500 do
		manySessions[m] = {
			observedAt = string.format("2026-01-01T00:00:%02dZ", m % 60),
			sessionId = "cap-" .. tostring(m),
			moneyCopper = 1,
			sequence = m,
		}
		m = m + 1
	end
	check(#Chart.ThinSamples(manySessions, 600, 2000) == 2000, "long-range display seed caps at 2000")

	local liveBundle = HuckTelemetry.ChartBundle()
	check(type(liveBundle.longRange) == "table", "chart bundle publishes longRange")
	check(#liveBundle.longRange <= #liveBundle.samples, "long-range is not denser than 1-minute samples")
	check(#liveBundle.longRange <= 2000, "long-range stays at the 2000 cap")
	local rangeMinutes = 0
	if #liveBundle.longRange >= 2 then
		local first = liveBundle.longRange[1]
		local last = liveBundle.longRange[#liveBundle.longRange]
		if type(first.sessionSeconds) == "number" and type(last.sessionSeconds) == "number" then
			rangeMinutes = (last.sessionSeconds - first.sessionSeconds) / 60
		end
	end
	if rangeMinutes >= 20 then
		check(#liveBundle.longRange <= math.floor(rangeMinutes / 8) + 4, "long-range cadence is about 10 minutes")
	end
	local lastBefore = liveBundle.longRange[#liveBundle.longRange]
	api.serverTime = (api.serverTime or 0) + 180
	api.now = (api.now or 0) + 180
	api.fire("PLAYER_LOGOUT")
	local afterClose = HuckTelemetry.ChartBundle()
	local lastAfter = afterClose.longRange[#afterClose.longRange]
	check(type(lastAfter) == "table", "logout writes a compact session-tail point")
	if type(lastBefore) == "table" then
		check(lastAfter.sequence ~= lastBefore.sequence, "session tail is not the previous 10-minute bucket")
	end
	check(type(lastAfter.sessionSeconds) == "number", "session tail carries final session time")
	check(type(lastAfter.moneyCopper) == "number", "session tail has live gold")
	check(type(lastAfter.itemsValue) == "number", "session tail keeps the last completed items value")
	check(lastAfter.netWorthCopper == lastAfter.moneyCopper + lastAfter.itemsValue, "session tail net worth is live gold plus last items value")

	stream.longRange = stream.longRange or {}
	local stuffed = 1
	while stuffed <= 2100 do
		stream.longRange[stuffed] = {
			observedAt = string.format("2025-01-01T00:%02d:00Z", stuffed % 60),
			sessionId = "lr",
			moneyCopper = 1,
			netWorthCopper = 1,
			sequence = stuffed,
			role = "sample",
		}
		stuffed = stuffed + 1
	end
	api.serverTime = (api.serverTime or 0) + 90
	api.now = (api.now or 0) + 90
	api.fire("PLAYER_MONEY")
	check(#stream.longRange <= 2000, "persist caps compact long-range at 2000")
end)

local function tel_role_count(role)
	local records = tel_records()
	local count = 0
	local i = 1
	while i <= #records do
		if records[i].role == role then
			count = count + 1
		end
		i = i + 1
	end
	return count
end

H.register("telemetry", "telemetry_xp_keeps_recorded_rows", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.now = 600
	api.money = 12345 + 500
	api.fire("PLAYER_MONEY")
	api.flush()
	local samples = tel_role_count("sample")
	local snapshots = tel_role_count("snapshot")
	local ledger = tel_role_count("ledger")
	check(samples > 0, "a session has sample rows before the XP gain")
	check(snapshots > 0, "a session has a snapshot row before the XP gain")
	check(ledger > 0, "a money change wrote a ledger row before the XP gain")
	api.xp = 150
	api.fire("PLAYER_XP_UPDATE")
	check(tel_role_count("sample") >= samples, "an XP gain keeps the sample rows")
	check(tel_role_count("snapshot") == snapshots, "an XP gain keeps the snapshot rows")
	check(tel_role_count("ledger") == ledger, "an XP gain keeps the ledger rows")
	api.level = 23
	api.xp = 10
	api.xpMax = 21000
	api.fire("PLAYER_LEVEL_UP", 23)
	api.fire("PLAYER_XP_UPDATE")
	check(tel_role_count("sample") >= samples, "a level-up keeps the sample rows")
	check(tel_role_count("snapshot") == snapshots, "a level-up keeps the snapshot rows")
	check(tel_role_count("ledger") == ledger, "a level-up keeps the ledger rows")
	check(tel_role("checkpoint").xpGained == 50 + (20000 - 150) + 10, "XP is still counted after the rows are kept")
end)

do
local function test_chart_times_are_real_and_local()
	load_addon()
	local Chart = HuckChart
	check(Chart.ParseStamp("1970-01-01T00:00:00Z") == 0, "the epoch parses to zero seconds")
	check(Chart.ParseStamp("1970-01-02T00:00:01Z") == 86401, "one day and one second parse to 86401")
	check(Chart.ParseStamp("2026-11-30T10:57:00Z") == 1796036220, "a real stamp parses to real epoch seconds")
	local nov = Chart.ParseStamp("2026-11-30T23:00:00Z")
	local dec = Chart.ParseStamp("2026-12-01T01:00:00Z")
	check(dec - nov == 7200, "a 30-day month end is two hours apart, not a day and two hours")
	local feb = Chart.ParseStamp("2028-02-29T12:00:00Z")
	local mar = Chart.ParseStamp("2028-03-01T12:00:00Z")
	check(mar - feb == 86400, "a leap day is one day long")

	local stamp = "2026-11-30T10:57:00Z"
	local t = Chart.ParseStamp(stamp)
	check(Chart.FormatClock(stamp, t, true) == "Mon 10:57", "with no offset the label is the UTC weekday and time")
	api.utcOffsetSeconds = 11 * 3600
	check(Chart.FormatClock(stamp, t, true) == "Mon 21:57", "the label shows the player's local time")
	check(Chart.FormatClock(stamp, t, false) == "21:57", "the short label is local too")
	check(Chart.FormatDate(stamp, t) == "30 Nov", "an evening timestamp formats as its local date")
	local late = "2026-11-30T14:30:00Z"
	check(Chart.FormatClock(late, Chart.ParseStamp(late), true) == "Tue 01:30", "local time can fall on the next day")
	check(Chart.FormatDate(late, Chart.ParseStamp(late)) == "1 Dec", "a timestamp after local midnight rolls over to the next date")
	api.utcOffsetSeconds = 0

	local realDate = date
	date = nil
	check(Chart.FormatClock(stamp, t, true) == "Mon 10:57", "without date() the label falls back to the UTC weekday and time")
	check(Chart.FormatDate(stamp, t) == "30 Nov", "without date() FormatDate falls back to UTC civil date arithmetic")
	date = realDate
end

H.register("telemetry", "chart_times_are_real_and_local", test_chart_times_are_real_and_local)
end

H.register("telemetry", "chart_labels_stay_clear_with_many_short_sessions", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckOverview.Refresh()
	local rows = {}
	local function add(id, stamp, money, net)
		rows[#rows + 1] = {
			sessionId = id,
			observedAt = stamp,
			sequence = #rows + 1,
			moneyCopper = money,
			netWorthCopper = net,
		}
	end
	add("sat", "2026-11-28T10:29:00Z", 90000, 125000)
	add("sat", "2026-11-28T12:40:00Z", 92000, 138000)
	add("sun", "2026-11-29T09:55:00Z", 92000, 139000)
	add("sun", "2026-11-29T12:41:00Z", 110000, 243000)
	add("mon1", "2026-11-30T10:30:00Z", 110000, 170000)
	add("mon1", "2026-11-30T10:51:00Z", 172000, 237000)
	add("mon2", "2026-11-30T10:52:00Z", 172000, 237000)
	add("mon2", "2026-11-30T10:56:00Z", 172000, 237000)
	add("mon3", "2026-11-30T10:57:00Z", 172000, 237000)
	add("mon3", "2026-11-30T11:13:00Z", 172000, 237000)
	add("mon4", "2026-11-30T11:15:00Z", 172000, 238000)
	add("mon4", "2026-11-30T11:40:00Z", 172300, 239000)
	add("now", "2026-11-30T20:00:00Z", 172300, 250000)
	add("now", "2026-11-30T20:03:00Z", 177500, 257300)
	HuckChart.Paint({ selected = rows, range = "all", showNetWorth = true, showGold = true, active = { sessionId = "now" } })
	local views = HuckChart.views
	check(views.xTicks[1]:IsVisible() == true, "the chart is on screen for the label check")
	check(views.xTicks[1]:GetText() == "30 Nov", "multi-day All view shows short end date")
	check(views.xTicks[2]:GetText() == "28 Nov", "multi-day All view shows short start date")

	local result = HuckSelfCheck.Check(HuckDashboard.Window())
	local faults = result.counts.overlap + result.counts.outside + result.counts.truncated + result.counts.straddle
	check(faults == 0, "multi-day chart leaves no label on top of another or outside its place; found " .. faults)
	local r = 1
	while faults > 0 and r <= #result.rows do
		io.write("  chart: ", tostring(result.rows[r].kind), " '", tostring(result.rows[r].a), "'\n")
		r = r + 1
	end

	local seen = {}
	local i = 1
	while i <= #views.xTicks do
		local text = views.xTicks[i]:GetText()
		if type(text) == "string" and text ~= "" then
			check(seen[text] ~= true, "date label '" .. text .. "' is not duplicated on the X-axis")
			seen[text] = true
		end
		i = i + 1
	end
	check(seen["28 Nov"] == true and seen["30 Nov"] == true, "start and end dates are shown on the X-axis")
end)

H.register("telemetry", "chart_end_labels_do_not_stack", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckOverview.Refresh()
	local rows = {
		{ sessionId = "now", observedAt = "2026-11-30T20:00:00Z", sequence = 1, moneyCopper = 12000, netWorthCopper = 12000 },
		{ sessionId = "now", observedAt = "2026-11-30T20:30:00Z", sequence = 2, moneyCopper = 12300, netWorthCopper = 12300 },
	}
	HuckChart.Paint({ selected = rows, showNetWorth = true, showGold = true, active = { sessionId = "now" } })
	local views = HuckChart.views
	local netBottom = select(2, views.netValue:GetRect())
	local cashLeft, cashBottom, cashWidth, cashHeight = views.cashTitle:GetRect()
	check(type(netBottom) == "number" and type(cashBottom) == "number", "both end labels are placed")
	check(cashLeft ~= nil and cashWidth > 0, "the gold end label has a size")
	check(cashBottom + cashHeight <= netBottom, "the gold end label sits below the net worth one")

	-- Both lines ending on the floor of the plot: the pair moves up, not out.
	rows = {
		{ sessionId = "now", observedAt = "2026-11-30T20:00:00Z", sequence = 1, moneyCopper = 90000, netWorthCopper = 90000 },
		{ sessionId = "now", observedAt = "2026-11-30T20:30:00Z", sequence = 2, moneyCopper = 100, netWorthCopper = 100 },
	}
	HuckChart.Paint({ selected = rows, showNetWorth = true, showGold = true, active = { sessionId = "now" } })
	local _, plotBottom = views.plot:GetRect()
	local _, valueBottom = views.cashValue:GetRect()
	netBottom = select(2, views.netValue:GetRect())
	cashLeft, cashBottom, cashWidth, cashHeight = views.cashTitle:GetRect()
	check(valueBottom >= plotBottom, "at the floor of the plot the gold end label stays inside the chart")
	check(cashBottom + cashHeight <= netBottom, "and the net worth end label has stepped up clear of it")
	local floorCheck = HuckSelfCheck.Check(HuckDashboard.Window())
	check(
		floorCheck.counts.overlap + floorCheck.counts.outside + floorCheck.counts.straddle == 0,
		"end labels at the floor leave no layout fault"
	)

	-- Collapsed to the ticker: the change sits beside whatever the total ends
	-- with, which is not a silver coin when the total is under one silver.
	HuckDashboard.SetCollapsed(true)
	local anchor = HuckFrame.tickerDelta.leftAnchor[1]
	check(anchor == HuckFrame.tickerMoney.tail, "the ticker change follows the last shown part of the total")
	check(anchor:IsShown() == true, "that part is on screen")
	HuckDashboard.SetCollapsed(false)
end)

H.register("telemetry", "chart_ends_at_the_live_total", function()
	local saved = {
		{ sessionId = "s1", generation = 2, observedAt = "2026-12-02T09:37:51Z", sequence = 3, moneyCopper = 100, itemsValue = 200, netWorthCopper = 300 },
	}
	local open = { sessionId = "s1", generation = 2, observedAt = "2026-12-02T09:40:00Z", sequence = 7 }
	local rows = HuckOverview.WithLiveTail(saved, open, {
		sessionId = "s1",
		moneyCopper = 150,
		itemsValue = 250,
		total = 400,
		totalIncomplete = false,
	})
	check(#rows == 2 and #saved == 1, "one point is added, on a copy")
	check(rows[2].moneyCopper == 150 and rows[2].netWorthCopper == 400, "the added point is the live gold and net worth")
	check(rows[2].observedAt == "2026-12-02T09:40:00Z" and rows[2].sessionId == "s1", "at the open session's latest time")
	check(rows[2].generation == 2, "live tail preserves the open session generation")
	local picked = HuckChart.Select(rows, {}, open, "all")
	check(picked.rows[#picked.rows].netWorthCopper == 400, "and it sorts last")

	rows = HuckOverview.WithLiveTail(saved, open, { sessionId = "s1", moneyCopper = 150, total = 150, totalIncomplete = true })
	check(#rows == 2 and rows[2].netWorthCopper == nil and rows[2].moneyCopper == 150, "an incomplete total adds gold only")
	rows = HuckOverview.WithLiveTail(saved, open, { sessionId = "other", moneyCopper = 150, total = 400 })
	check(rows == saved, "a model from another session adds nothing")
	check(HuckOverview.WithLiveTail(saved, nil, { sessionId = "s1", moneyCopper = 1 }) == saved, "no open session adds nothing")

	load_addon()
	api.install_auctionator()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.money = api.money + 4321
	api.fire("PLAYER_MONEY")
	api.flush()
	api.slash("show")
	HuckOverview.SetChartRange("all")
	HuckOverview.Refresh()
	local model = HuckOverview.lastModel
	check(type(model.total) == "number" and model.totalIncomplete == false, "the headline has a total")
	check(
		HuckChart.views.netValue:GetText() == HuckChart.FormatGoldShort(model.total),
		"the net worth end label reads the headline total"
	)
	check(
		HuckChart.views.cashValue:GetText() == HuckChart.FormatGoldShort(model.moneyCopper),
		"the gold end label reads the live gold"
	)
end)

H.register("telemetry", "chart_end_time_names_a_new_day", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckOverview.Refresh()
	local rows = {
		{ sessionId = "mon", observedAt = "2026-11-30T10:30:00Z", sequence = 1, moneyCopper = 110000, netWorthCopper = 170000 },
		{ sessionId = "mon", observedAt = "2026-11-30T12:40:00Z", sequence = 2, moneyCopper = 172000, netWorthCopper = 237000 },
		{ sessionId = "now", observedAt = "2026-12-02T09:37:00Z", sequence = 3, moneyCopper = 172000, netWorthCopper = 237000 },
		{ sessionId = "now", observedAt = "2026-12-02T09:40:00Z", sequence = 4, moneyCopper = 172300, netWorthCopper = 239000 },
	}
	HuckChart.Paint({ selected = rows, range = "all", showNetWorth = true, showGold = true, active = { sessionId = "now" } })
	local views = HuckChart.views
	check(views.xTicks[2]:GetText() == "30 Nov", "multi-day view starts with short date")
	check(views.xTicks[1]:GetText() == "2 Dec", "multi-day view ends with short date")
	local result = HuckSelfCheck.Check(HuckDashboard.Window())
	check(
		result.counts.overlap + result.counts.outside + result.counts.truncated + result.counts.straddle == 0,
		"multi-day date labels leave no layout fault"
	)

	-- Session view uses clock times (HH:MM).
	rows = {
		{ sessionId = "now", observedAt = "2026-11-30T20:00:00Z", sequence = 1, moneyCopper = 172000, netWorthCopper = 237000 },
		{ sessionId = "now", observedAt = "2026-11-30T20:30:00Z", sequence = 2, moneyCopper = 172300, netWorthCopper = 239000 },
	}
	HuckChart.Paint({ selected = rows, range = "session", showNetWorth = true, showGold = true, active = { sessionId = "now" } })
	check(string.match(views.xTicks[1]:GetText(), "^%d%d:%d%d$") ~= nil, "session view end tick uses HH:MM clock time")
	check(string.match(views.xTicks[2]:GetText(), "^%d%d:%d%d$") ~= nil, "session view start tick uses HH:MM clock time")
end)

H.register("telemetry", "chart_bucketing_subpixel_and_clock_dedup", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.slash("show")
	HuckOverview.Refresh()
	local Chart = HuckChart

	-- Multi-week All series: daily close absorbs intra-day spikes.
	local multi = {
		{ observedAt = "2026-12-01T10:00:00Z", sequence = 1, sessionId = "s1", moneyCopper = 100000, netWorthCopper = 200000 },
		{ observedAt = "2026-12-01T10:05:00Z", sequence = 2, sessionId = "s1", moneyCopper = 100000, netWorthCopper = 350000 },
		{ observedAt = "2026-12-01T10:15:00Z", sequence = 3, sessionId = "s1", moneyCopper = 110000, netWorthCopper = 220000 },
		{ observedAt = "2026-12-03T18:00:00Z", sequence = 4, sessionId = "s2", moneyCopper = 150000, netWorthCopper = 260000 },
		{ observedAt = "2026-12-05T19:00:00Z", sequence = 5, sessionId = "s3", moneyCopper = 180000, netWorthCopper = 300000 },
		{ observedAt = "2026-12-06T20:00:00Z", sequence = 6, sessionId = "s4", moneyCopper = 210000, netWorthCopper = 340000 },
	}
	local daily = Chart.BucketSeries(Chart.Series(multi, "netWorth"), "all")
	check(#daily == 4, "multi-week All buckets to one closing point per calendar day")
	check(daily[1].y == 220000, "daily close keeps the end-of-day value, absorbing intra-day spike")
	check(daily[#daily].y == 340000, "daily close keeps the latest value")

	-- 7d series uses 12-hour buckets.
	local week = {
		{ observedAt = "2026-12-10T01:00:00Z", sequence = 1, sessionId = "w1", moneyCopper = 100000, netWorthCopper = 150000 },
		{ observedAt = "2026-12-10T02:00:00Z", sequence = 2, sessionId = "w1", moneyCopper = 120000, netWorthCopper = 170000 },
		{ observedAt = "2026-12-10T18:00:00Z", sequence = 3, sessionId = "w2", moneyCopper = 140000, netWorthCopper = 190000 },
		{ observedAt = "2026-12-12T18:00:00Z", sequence = 4, sessionId = "w3", moneyCopper = 180000, netWorthCopper = 240000 },
	}
	local bucketed7d = Chart.BucketSeries(Chart.Series(week, "netWorth"), "7d")
	check(#bucketed7d == 3, "7d buckets intra-12h points into one closing point per 12h window")
	check(bucketed7d[1].y == 170000, "7d 12h bucket keeps latest point in first window")

	-- Session range keeps live points without coarse bucketing.
	local sessSeries = Chart.Series(week, "netWorth")
	check(#Chart.BucketSeries(sessSeries, "session") == #sessSeries, "session range does not coarse-bucket points")

	-- Sub-pixel collapse preserves first and last points and drops <2px interior clusters.
	local clustered = {
		{ x = 0, px = 10, y = 1 },
		{ x = 0.5, px = 50, y = 2 },
		{ x = 1.2, px = 20, y = 3 },
		{ x = 10, px = 30, y = 4 },
		{ x = 99.5, px = 40, y = 5 },
		{ x = 100, px = 45, y = 6 },
	}
	local collapsed = Chart.CollapseSubpixel(clustered, 2)
	check(#collapsed == 3, "sub-pixel collapse drops interior points closer than 2px")
	check(collapsed[1].y == 1 and collapsed[#collapsed].y == 6, "sub-pixel collapse preserves first and last points")

	-- Fresh sub-minute session does not repeat identical HH:MM labels across the X-axis.
	local fresh = {
		{ sessionId = "fresh", generation = 1, observedAt = "2026-12-18T06:47:05Z", sequence = 1, moneyCopper = 890000, netWorthCopper = 1020000 },
		{ sessionId = "fresh", generation = 1, observedAt = "2026-12-18T06:47:25Z", sequence = 2, moneyCopper = 891600, netWorthCopper = 1025059 },
	}
	HuckChart.Paint({ selected = fresh, range = "session", showNetWorth = true, showGold = true, active = { sessionId = "fresh" } })
	local nonEmpty = 0
	local ti = 1
	while ti <= #HuckChart.views.xTicks do
		local txt = HuckChart.views.xTicks[ti]:GetText()
		if type(txt) == "string" and txt ~= "" then
			nonEmpty = nonEmpty + 1
		end
		ti = ti + 1
	end
	check(nonEmpty == 1, "sub-minute session shows the single HH:MM label once instead of repeating it")
end)
end
