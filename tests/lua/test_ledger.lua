return function(H)
	local api = H.api
	local check = H.check
	local load_addon = H.load_addon
	local reload_addon = H.reload_addon
	local tel_role = H.tel_role
	local latest = H.latest
	local history_count = H.history_count
	local click = H.click
	local find_ledger_source = H.find_ledger_source
	local install_ledger_contract = H.install_ledger_contract
	local find_named_row = H.find_named_row
	local drive_shots = H.drive_shots
	local ledger_contains = H.ledger_contains
	local ledger_gain = H.ledger_gain
	local ledger_enter = H.ledger_enter

local function companion_ledger()
	if HuckLedgerCapture == nil then
		return nil
	end
	return HuckLedgerCapture.Export()
end

local function companion_ledger_records()
	local section = companion_ledger()
	if type(section) ~= "table" or type(section.records) ~= "table" then
		return {}
	end
	return section.records
end

local function last_companion_ledger()
	local records = companion_ledger_records()
	return records[#records]
end

local function ledger_identity(slice, label)
	check(type(slice) == "table", label .. " slice exists")
	if type(slice) ~= "table" then
		return
	end
	check(slice.incomeCopper >= 0, label .. " income is zero or positive")
	check(slice.spendCopper <= 0, label .. " spend is zero or negative")
	check(slice.incomeCopper + slice.spendCopper == slice.netCopper, label .. " income plus spend equals net")
	check(slice.attributedCopper + slice.unknownCopper == slice.netCopper, label .. " attributed plus unknown equals net")
	check(type(slice.sources) == "table", label .. " sources is an array")
	check(type(slice.details) == "table", label .. " details is an array")
end

H.register("ledger", "ledger_view", function()
	load_addon()
	check(HuckLedger.SourceGroup("vendor_sale") == "vendor", "vendor sales group with purchases")
	check(HuckLedger.SourceGroup("purchase") == "vendor", "purchases group with vendor sales")
	check(HuckLedger.SourceGroup("transfer_refund") == "mail", "refunds display as mail")
	check(HuckLedger.SourceGroup("nope") == "unknown", "unrecognized sources stay unknown")
	check(HuckLedger.ConfidenceLabel("high") == "Verified", "high confidence is Verified")
	check(HuckLedger.ConfidenceLabel("medium") == "Likely", "medium confidence is Likely")
	check(HuckLedger.ConfidenceLabel("unknown") == "Unknown", "unknown confidence stays Unknown")

	install_ledger_contract({
		{
			sequence = 1,
			observedAt = "2026-11-16T21:42:00Z",
			copper = 114,
			source = "loot",
			confidence = "high",
			evidenceKinds = { "chat_money" },
		},
		{
			sequence = 2,
			observedAt = "2026-11-16T21:38:00Z",
			copper = -400,
			source = "repair",
			confidence = "high",
			evidenceKinds = { "repair_cost", "merchant_open" },
		},
		{
			sequence = 3,
			observedAt = "2026-11-16T21:20:00Z",
			copper = 620000,
			source = "auction",
			confidence = "medium",
			evidenceKinds = { "auction_invoice", "mail_inbox" },
		},
		{
			sequence = 4,
			observedAt = "2026-11-16T21:05:00Z",
			copper = -550000,
			source = "unknown",
			confidence = "unknown",
		},
		{
			sequence = 5,
			observedAt = "2026-11-16T20:51:00Z",
			copper = 1240,
			source = "vendor_sale",
			confidence = "high",
			evidenceKinds = { "merchant_open" },
		},
		{
			sequence = 6,
			observedAt = "2026-11-16T20:50:00Z",
			copper = -2600,
			source = "purchase",
			confidence = "medium",
			evidenceKinds = { "merchant_open" },
		},
		{
			sequence = 7,
			observedAt = "2026-11-16T20:33:00Z",
			copper = 950,
			source = "quest",
			confidence = "high",
			evidenceKinds = { "quest_turned_in" },
		},
		{
			sequence = 8,
			observedAt = "2026-11-16T20:10:00Z",
			copper = 1470,
			source = "transfer_refund",
			confidence = "medium",
			evidenceKinds = { "mail_inbox" },
		},
	})
	local session = HuckLedger.Summarize({ filter = "session" })
	check(session.incomeCopper == 114 + 620000 + 1240 + 950 + 1470, "income is the sum of gains")
	check(session.spendCopper == -400 + -550000 + -2600, "spend is the signed sum of losses")
	check(session.netCopper == session.incomeCopper + session.spendCopper, "net is income plus spend")
	check(session.totalsFromContract ~= true, "a row slice does not copy character-wide totals")
	check(session.reconciled ~= true, "rows without a cash checkpoint are not reconciled")
	check(session.partial == true, "rows without session membership are partial")
	check(session.sourceCount == 7, "all display groups with movement are counted")
	local vendor = find_ledger_source(session.sources, "vendor")
	check(vendor ~= nil, "vendor group exists")
	check(vendor.inCopper == 1240, "vendor income is sales")
	check(vendor.outCopper == -2600, "vendor spend is purchases")
	check(vendor.netCopper == -1360, "vendor net is sales plus purchases")
	local mail = find_ledger_source(session.sources, "mail")
	check(mail ~= nil and mail.netCopper == 1470, "mail is transfer_refund")
	local unknown = find_ledger_source(session.sources, "unknown")
	check(unknown ~= nil and unknown.netCopper == -550000, "unknown residual stays unknown")
	check(session.details[1].clock == "21:42", "detail clock is HH:MM from observedAt")
	api.utcOffsetSeconds = 11 * 3600
	check(
		HuckLedger.Summarize({ filter = "session" }).details[1].clock == "08:42",
		"detail clock is the player's local time, like the chart"
	)
	api.utcOffsetSeconds = 0
	check(session.details[1].sourceLabel == "Loot", "newest detail is loot")
	check(string.find(session.details[1].evidence, "Looted gold", 1, true) ~= nil, "loot evidence uses kind labels")

	install_ledger_contract({
		{ sequence = 1, copper = 500, source = "unknown", confidence = "unknown", observedAt = "2026-11-16T10:00:00Z" },
		{ sequence = 1, copper = 500, source = "quest", confidence = "high", observedAt = "2026-11-16T10:00:01Z" },
	})
	local corrected = HuckLedger.Summarize({ filter = "session" })
	check(corrected.detailCount == 1, "source correction replaces the same sequence")
	check(corrected.details[1].source == "quest", "later attribution wins")
	check(corrected.unknownCopper == 0, "corrected row leaves no unknown residual")
	check(find_ledger_source(corrected.sources, "quest") ~= nil, "corrected source is quest")
	check(find_ledger_source(corrected.sources, "unknown") == nil, "corrected unknown is gone")

	install_ledger_contract({
		{ sequence = 1, copper = 2000, source = "vendor_sale", confidence = "high" },
		{ sequence = 2, copper = -500, source = "purchase", confidence = "medium" },
		{ sequence = 3, copper = 800, source = "transfer_refund", confidence = "high" },
	})
	local refunds = HuckLedger.Summarize({ filter = "session" })
	check(refunds.incomeCopper == 2800, "refunds count as income")
	check(refunds.spendCopper == -500, "purchases count as spend")
	check(find_ledger_source(refunds.sources, "vendor").netCopper == 1500, "negative purchase stays in vendor")
	check(find_ledger_source(refunds.sources, "mail").netCopper == 800, "positive refund is mail")

	install_ledger_contract({}, { gap = true, complete = false })
	HuckDB.latest.ledger.observedDeltaCopper = nil
	HuckDB.latest.ledger.attributedCopper = nil
	HuckDB.latest.ledger.unknownCopper = nil
	local missing = HuckLedger.Summarize({ filter = "session" })
	check(missing.missingBaseline == true, "gap without a delta is a missing baseline")
	check(missing.reconciled ~= true, "missing baseline is not reconciled")
	check(missing.detailCount == 0, "missing baseline has no invented rows")

	install_ledger_contract({
		{ sequence = 1, copper = 100, source = "loot", confidence = "high" },
		{ sequence = 2, copper = -40, source = "unknown", confidence = "unknown" },
	}, { complete = false, observedDeltaCopper = 80, attributedCopper = 100, unknownCopper = -40 })
	local incomplete = HuckLedger.Summarize({ filter = "session" })
	check(incomplete.complete == false, "incomplete interval keeps Lua complete=false")
	check(incomplete.reconciled ~= true, "incomplete interval is not reconciled")
	check(incomplete.netCopper == 60, "incomplete net is the row sum, not the character-wide residual")

	install_ledger_contract({
		{ sequence = 9, copper = 100, source = "loot", confidence = "high" },
		{ sequence = 10, copper = 50, source = "quest", confidence = "high" },
	}, { truncated = true, observedDeltaCopper = 900, attributedCopper = 900, unknownCopper = 0 })
	local truncated = HuckLedger.Summarize({ filter = "session" })
	check(truncated.truncated == true, "truncated flag survives")
	check(truncated.netCopper == 150, "truncated net stays the remaining row sum")
	check(truncated.incomeCopper == 150, "income from remaining detail is not invented")
	check(truncated.detailCount == 2, "truncated detail is the remaining rows")
	check(truncated.totalsFromContract ~= true, "truncated totals do not copy the character-wide contract")
	check(truncated.partial == true, "truncated evidence without a period aggregate is partial")
	check(truncated.reconciled ~= true, "partial truncated evidence is not reconciled")

	install_ledger_contract({
		{ sequence = 9, copper = 100, source = "loot", confidence = "high" },
		{ sequence = 10, copper = 50, source = "quest", confidence = "high" },
	}, { truncated = true, observedDeltaCopper = 60, attributedCopper = 150, unknownCopper = -90 })
	local truncatedUnknown = HuckLedger.Summarize({ filter = "session" })
	check(truncatedUnknown.unknownCopper == 0, "a signed residual does not invent unknown copper")
	check(truncatedUnknown.netCopper == 150, "partial net ignores the character-wide residual")
	check(find_ledger_source(truncatedUnknown.sources, "unknown") == nil, "pruned unknown is not invented from the contract residual")
	check(truncatedUnknown.reconciled ~= true, "a residual without rows is not reconciled")

	install_ledger_contract({
		{ sequence = 9, copper = 100, source = "loot", confidence = "high" },
		{ sequence = 10, copper = 50, source = "quest", confidence = "high" },
	}, { truncated = true, observedDeltaCopper = 900, attributedCopper = 900, unknownCopper = 0 })

	if type(HuckDB.telemetry) ~= "table" then
		HuckDB.telemetry = { schemaVersion = 1, records = {} }
	end
	HuckDB.telemetry.records = {
		{
			role = "ledger",
			character = { kind = "fallback", token = "Everlook-Richard-pvp" },
			sequence = 40,
			generation = 1,
			sessionId = "other-session",
			ledgerCopper = 300,
			source = "loot",
			confidence = "high",
			observedAt = "2026-11-15T12:00:00Z",
		},
		{
			role = "ledger",
			character = { kind = "fallback", token = "Everlook-Other-pvp" },
			sequence = 41,
			generation = 1,
			sessionId = "alt-session",
			ledgerCopper = 9999,
			source = "loot",
			confidence = "high",
			observedAt = "2026-11-15T13:00:00Z",
		},
		{
			role = "ledger",
			sequence = 42,
			generation = 1,
			sessionId = "no-character",
			ledgerCopper = 1111,
			source = "quest",
			confidence = "high",
			observedAt = "2026-11-15T14:00:00Z",
		},
	}
	local retained = HuckLedger.Summarize({ filter = "retained" })
	local sessionOnly = HuckLedger.Summarize({ filter = "session" })
	check(retained.detailCount == sessionOnly.detailCount, "rows outside the retained session set are excluded")
	check(retained.incomeCopper == sessionOnly.incomeCopper, "another character's rows are not added")
	check(retained.reconciled ~= true, "retained slice does not claim cash reconciliation")
	check(retained.filter == "retained", "retained slice is labelled")
	check(retained.status == "Retained period", "retained status is neutral")

	local savedRealm = api.realm
	local savedNormalized = api.normalizedRealm
	api.realm = "Area 52"
	api.normalizedRealm = "Area52"
	HuckDB.telemetry.records = {
		{
			role = "ledger",
			character = { kind = "fallback", token = "Area-52-Richard-pvp" },
			sequence = 50,
			generation = 1,
			sessionId = "spaced-realm",
			ledgerCopper = 400,
			source = "loot",
			confidence = "high",
			observedAt = "2026-11-15T15:00:00Z",
		},
		{
			role = "ledger",
			character = { kind = "fallback", token = "Area52-Other-pvp" },
			sequence = 51,
			generation = 1,
			sessionId = "alt-normalized",
			ledgerCopper = 8888,
			source = "loot",
			confidence = "high",
			observedAt = "2026-11-15T16:00:00Z",
		},
	}
	local spaced = HuckLedger.Summarize({ filter = "retained" })
	local spacedSession = HuckLedger.Summarize({ filter = "session" })
	check(spaced.detailCount == spacedSession.detailCount, "a session outside the retained set is excluded when realms differ")
	check(spaced.incomeCopper == spacedSession.incomeCopper, "another character is not treated as live")
	api.realm = savedRealm
	api.normalizedRealm = savedNormalized

	local beforeHistory = history_count()
	local beforeReload = api.reloadCount
	api.slash("show")
	check(HuckDashboard.ActiveTab() == "overview", "show still opens Overview")
	click(HuckFrame.ledgerTab)
	check(HuckDashboard.ActiveTab() == "ledger", "ledger tab selects Ledger")
	check(history_count() == beforeHistory, "ledger tab does not snapshot")
	check(api.reloadCount == beforeReload, "ledger tab does not reload")
	check(type(HuckLedger.lastModel) == "table", "ledger tab built a model")
	check(#HuckLedger.views.detailRows == HuckLedger.DETAIL_VIEW_ROWS, "detail rows are a fixed pool")
	check(#HuckLedger.views.sourceRows == #HuckLedger.SOURCE_ORDER, "source rows are a fixed pool")
	local pooled = #HuckLedger.views.detailRows
	HuckLedger.Refresh()
	check(#HuckLedger.views.detailRows == pooled, "refresh reuses the detail row pool")
	check(HuckLedger.lastModel.truncated == true, "on-screen model keeps the truncated flag")
	check(HuckLedger.lastModel.netCopper == 150, "on-screen net is the remaining row sum")
	check(HuckLedger.lastModel.reconciled ~= true, "on-screen partial rows are not reconciled")
	HuckLedger.SetFilter("retained")
	check(HuckLedger.filter == "retained", "retained chip selects retained")
	HuckDashboard.SelectTab("ledger")
	local emptyLedger = {
		filter = "retained",
		detailCount = 0,
		sessionCount = 30,
		incomeCopper = 0,
		spendCopper = 0,
		netCopper = 0,
		sourceCount = 0,
		sources = {},
		details = {},
	}
	HuckLedger.lastModel = emptyLedger
	local savedModel = HuckLedger.Model
	HuckLedger.Model = function()
		return emptyLedger
	end
	HuckLedger.Refresh()
	check(HuckLedger.views.empty:IsShown() == true, "retained empty overlay shows")
	check(HuckLedger.views.empty:GetText() == "No gold detail", "retained empty state does not say this session")
	HuckLedger.Model = savedModel
	emptyLedger.filter = "session"
	HuckLedger.Model = function()
		return emptyLedger
	end
	HuckLedger.Refresh()
	check(HuckLedger.views.empty:GetText() == "No gold moved this session", "session empty state names the session")
	HuckLedger.Model = savedModel
	HuckLedger.Refresh()
	api.slash("show")
	check(HuckDashboard.ActiveTab() == "overview", "fresh open resets to Overview")
	check(HuckLedger.filter == "session", "fresh open resets ledger filter")

	install_ledger_contract({
		{ sequence = 1, copper = 250, source = "loot", confidence = "high", evidenceKinds = { "chat_money" } },
		{ sequence = 2, copper = -75, source = "repair", confidence = "high", evidenceKinds = { "repair_cost" } },
	})
	api.slash()
	check(type(latest().ledgerView) == "table", "snapshot exports ledgerView")
	check(latest().ledgerView.schemaVersion == 1, "ledgerView schemaVersion is 1")
	check(latest().ledgerView.session.incomeCopper ~= 250, "a seeded prior ledger does not supply the new session")
	check(type(latest().ledger) == "table", "snapshot exports production ledger capture")
	check(latest().ledger.schemaVersion == 1, "production ledger schemaVersion is 1")
	check(latest().ledger.observedDeltaCopper ~= 250, "production capture does not keep the seeded contract")
	HuckDB.latest.ledger = nil
	HuckLedger.filter = "session"
	HuckLedger.Refresh()
	check(HuckLedger.lastModel.netCopper ~= 175, "clearing the contract does not revive the seeded net")

	load_addon()
	api.slash("show")
	click(HuckFrame.ledgerTab)
	check(HuckLedger.lastModel.present ~= true or HuckLedger.lastModel.detailCount == 0, "empty ledger has no invented detail")
end)

H.register("ledger", "ledger_consistency", function()
	load_addon()
	HuckDB.latest = nil
	ledger_enter(true, false)
	ledger_gain(40)
	check(history_count() == 0, "pending money does not snapshot by itself")
	api.slash()
	check(history_count() == 1, "first save writes one snapshot")
	check(latest().ledger.observedDeltaCopper == 40, "first save ledger total is the pending movement")
	check(latest().ledgerView.schemaVersion == 1, "ledgerView schemaVersion stays 1")
	check(latest().ledger.schemaVersion == 1, "ledger schemaVersion stays 1")
	ledger_identity(latest().ledgerView.session, "first session")
	ledger_identity(latest().ledgerView.retained, "first retained")
	check(latest().ledgerView.session.incomeCopper == 40, "first session income includes the movement")
	check(latest().ledgerView.retained.incomeCopper == 40, "first retained income includes the movement")
	check(HuckDB.history[1].ledgerView.session.incomeCopper == 40, "history stores the same session income")
	check(HuckDB.history[1].ledger.observedDeltaCopper == 40, "history stores the same ledger total")
	local recorded = #latest().ledger.records
	api.flush()
	check(#latest().ledger.records == recorded, "the scheduled flush does not add a duplicate")

	ledger_gain(-15)
	api.slash()
	check(latest().ledger.observedDeltaCopper == 25, "second save ledger total includes both movements")
	check(latest().ledgerView.session.incomeCopper == 40, "second session income keeps the gain")
	check(latest().ledgerView.session.spendCopper == -15, "second session spend is the new loss")
	check(latest().ledgerView.session.netCopper == 25, "second session net is gain plus loss")
	check(latest().ledgerView.retained.netCopper == 25, "second retained net matches the session")
	check(HuckDB.history[#HuckDB.history].ledgerView.session.netCopper == 25, "history entry includes the second movement")
	check(HuckDB.history[1].ledgerView.session.incomeCopper == 40, "the first history entry keeps its own movement")

	load_addon()
	ledger_enter(true, false)
	HuckDB.latest = {
		schemaVersion = 1,
		ledger = {
			schemaVersion = 1,
			observedDeltaCopper = 99999,
			attributedCopper = 99999,
			unknownCopper = 0,
			complete = true,
			records = { { sequence = 1, copper = 99999, source = "loot", confidence = "high" } },
		},
	}
	ledger_gain(8)
	api.slash()
	check(latest().ledger.observedDeltaCopper == 8, "a seeded prior ledger cannot supply the new total")
	check(latest().ledgerView.session.incomeCopper == 8, "a seeded prior ledger cannot supply the new income")

	load_addon()
	ledger_enter(true, false)
	api.slash("shots demo")
	check(HuckShots.IsDemo() == true, "demo mode is on")
	ledger_gain(11)
	local beforeLogout = history_count()
	api.fire("PLAYER_LOGOUT")
	check(history_count() == beforeLogout + 1, "logout during demo still saves")
	check(latest().trigger == "logout", "demo logout save is a logout snapshot")
	check(latest().ledger.observedDeltaCopper == 11, "demo logout exports the production movement")
	check(latest().ledgerView.session.incomeCopper == 11, "demo logout view uses the production movement")
	local sampleLeak = false
	local i = 1
	while i <= #latest().ledger.records do
		if latest().ledger.records[i].copper == 620000 then
			sampleLeak = true
		end
		i = i + 1
	end
	check(sampleLeak ~= true, "demo sample copper is not exported")

	load_addon()
	ledger_enter(true, false)
	local openSession = HuckTelemetry.Peek(nil, nil)
	check(type(openSession) == "table", "login opens a session")
	local openId = openSession.sessionId
	ledger_gain(20)
	api.fire("PLAYER_LOGOUT")
	check(latest().trigger == "logout", "pending money on logout is saved")
	check(history_count() == 1, "logout writes one snapshot")
	check(latest().ledgerView.session.sessionId == openId, "logout view uses the closing session")
	check(latest().ledgerView.session.incomeCopper == 20, "logout counts the pending movement once")
	check(latest().ledgerView.session.netCopper == latest().session.netCashCopper, "logout net matches observed cash")
	check(latest().ledgerView.session.reconciled == true, "a matching logout session reconciles")
	ledger_identity(latest().ledgerView.session, "logout session")

	load_addon()
	ledger_enter(true, false)
	ledger_gain(5)
	api.slash()
	local keptId = latest().ledgerView.session.sessionId
	local afterSlash = history_count()
	ledger_gain(7)
	api.fire("PLAYER_LOGOUT")
	check(history_count() == afterSlash, "suppressed logout does not add a snapshot")
	reload_addon()
	ledger_enter(false, true)
	api.slash()
	check(latest().ledgerView.session.sessionId == keptId, "reload keeps the same session")
	check(latest().ledgerView.session.incomeCopper == 12, "reload keeps both movements in that session")
	check(latest().ledgerView.session.reconciled == true, "the resumed session still matches cash")
	ledger_enter(true, false)
	api.slash()
	check(latest().ledgerView.session.sessionId ~= keptId, "a fresh login starts a new session")
	check(latest().ledgerView.session.incomeCopper == 0, "the new session does not keep the earlier income")
	check(latest().ledgerView.retained.incomeCopper == 12, "retained still includes the earlier session")
	check(latest().ledgerView.retained.reconciled ~= true, "retained does not claim one session's cash")
	check(latest().ledgerView.retained.status == "Retained period", "retained status stays neutral")

	load_addon()
	ledger_enter(true, false)
	api.slash()
	check(latest().ledgerView.session.netCopper == 0, "a quiet session net is zero")
	check(latest().ledgerView.session.reconciled == true, "a quiet matching session reconciles")
	check(#latest().ledgerView.session.sources == 0, "a quiet session has an empty sources array")
	check(#latest().ledgerView.session.details == 0, "a quiet session has an empty details array")

	load_addon()
	ledger_enter(true, false)
	ledger_gain(9)
	api.slash()
	check(latest().ledgerView.session.unknownCopper == 9, "unexplained cash stays unknown")
	check(latest().ledgerView.session.reconciled == true, "unknown attribution can still reconcile")

	load_addon()
	ledger_enter(true, false)
	api.money = api.money + 50
	api.slash()
	check(latest().ledgerView.session.netCopper == 0, "skipped money does not invent a ledger row")
	check(latest().session.netCashCopper == 50, "the checkpoint still observes the cash change")
	check(latest().ledgerView.session.reconciled ~= true, "a cash mismatch is not reconciled")
	check(latest().ledgerView.session.status == "not reconciled", "a mismatch is labelled as a mismatch")

	load_addon()
	api.secrets[api.money] = true
	ledger_enter(true, false)
	api.secrets[api.money] = nil
	api.slash()
	check(latest().ledgerView.session.missingBaseline == true, "a secret login has no cash baseline")
	check(latest().ledgerView.session.reconciled ~= true, "a missing baseline is not reconciled")
	check(latest().ledgerView.session.status == "missing baseline", "missing baseline is named")

	load_addon()
	ledger_enter(true, false)
	api.money = 0
	api.fire("PLAYER_LOGOUT")
	check(latest().session.cached == true, "an untrusted zero logout is cached")
	check(latest().ledgerView.session.cashEndpoint == "unusable", "a cached end observation is unusable")
	check(latest().ledgerView.session.reconciled ~= true, "an unusable endpoint is not reconciled")
	check(latest().ledgerView.session.status == "incomplete interval", "an unusable endpoint is an incomplete interval")

	load_addon()
	ledger_enter(true, false)
	local secretMoney = api.money
	api.secrets[secretMoney] = true
	api.fire("PLAYER_MONEY")
	api.secrets[secretMoney] = nil
	api.money = secretMoney + 30
	api.fire("PLAYER_MONEY")
	api.slash()
	check(latest().ledger.gap == true, "a secret read keeps the character-wide gap")
	check(latest().ledger.complete == false, "character-wide complete stays false after a gap")
	check(latest().ledgerView.session.gap == true, "the gapped session records the money gap")
	check(latest().ledgerView.session.reconciled ~= true, "a money gap without a later delta is not reconciled")
	ledger_gain(4)
	api.fire("CHAT_MSG_MONEY", "You loot 4 Copper.")
	api.slash()
	check(latest().ledgerView.session.gap == true, "a later delta does not clear the session gap")
	check(latest().ledgerView.session.incomeCopper >= 4, "the later delta is still counted")
	check(latest().ledgerView.session.reconciled ~= true, "a money gap with a later delta is not reconciled")

	load_addon()
	ledger_enter(true, false)
	secretMoney = api.money
	api.secrets[secretMoney] = true
	api.fire("PLAYER_MONEY")
	api.secrets[secretMoney] = nil
	api.money = secretMoney + 25
	api.fire("PLAYER_MONEY")
	ledger_enter(true, false)
	ledger_gain(8)
	api.fire("CHAT_MSG_MONEY", "You loot 8 Copper.")
	api.slash()
	check(latest().ledger.complete == false, "an older gap stays on the character-wide flag")
	check(latest().ledgerView.session.gap ~= true, "an older session gap stays off the new session")
	check(latest().ledgerView.session.incomeCopper == 8, "the new session counts only its own movement")
	check(latest().ledgerView.session.reconciled == true, "a new complete session reconciles after an older gap")

	local unrelated = HuckLedger.BuildView({
		checkpoint = {
			sessionId = "checkpoint-b",
			cashBaselineValid = true,
			netCashCopper = 100,
			moneyCopper = 100,
			valid = true,
			close = "open",
		},
		sessionIds = { "checkpoint-b" },
		periods = {
			{
				sessionId = "session-a",
				covered = true,
				incomeCopper = 100,
				spendCopper = 0,
				netCopper = 100,
				attributedCopper = 100,
				unknownCopper = 0,
				unknownSpendCopper = 0,
				gap = false,
				sources = {},
			},
		},
		captureRows = {},
		telemetryRows = {},
	})
	check(unrelated.session.sessionId == "checkpoint-b", "the session slice follows the checkpoint")
	check(unrelated.session.netCopper == 0, "another session's period is not the checkpoint total")
	check(unrelated.session.reconciled ~= true, "an unrelated checkpoint does not reconcile")

	load_addon()
	ledger_enter(true, false)
	ledger_gain(12)
	api.flush()
	api.fire("CHAT_MSG_MONEY", "You loot 12 Copper.")
	api.slash()
	check(latest().ledger.records[#latest().ledger.records].source == "loot", "a correction updates the capture row")
	check(latest().ledger.observedDeltaCopper == 12, "a correction does not change the character total")
	check(latest().ledgerView.session.incomeCopper == 12, "a correction leaves income unchanged")
	check(latest().ledgerView.session.netCopper == 12, "a correction leaves net unchanged")
	check(latest().ledgerView.session.attributedCopper == 12, "a correction moves the row into attributed")
	check(latest().ledgerView.session.unknownCopper == 0, "a correction leaves no unknown residual")

	load_addon()
	ledger_enter(true, false)
	ledger_gain(5000)
	ledger_gain(-5000)
	local n = 1
	while n <= 200 do
		ledger_gain(1)
		n = n + 1
	end
	api.slash()
	local capped = latest().ledgerView.session
	ledger_identity(capped, "capped session")
	check(#latest().ledger.records == 200, "capture detail stays capped at 200")
	check(capped.detailCount == 200, "the session detail list stays capped at 200")
	check(capped.truncated == true, "dropped detail marks the slice truncated")
	check(capped.incomeCopper == 5200, "income keeps the evicted gain")
	check(capped.spendCopper == -5000, "spend keeps the evicted loss")
	check(capped.netCopper == 200, "net keeps both evicted movements")
	check(capped.unknownSpendCopper == -5000, "unknown spend keeps the evicted loss")
	check(capped.reconciled == true, "a covered session reconciles after detail pruning")
	check(capped.details[1].copper == 1, "newest detail is first")
	local evictedSeen = false
	n = 1
	while n <= #capped.details do
		if capped.details[n].copper == 5000 or capped.details[n].copper == -5000 then
			evictedSeen = true
		end
		n = n + 1
	end
	check(evictedSeen ~= true, "evicted offsetting rows are not in the detail list")
	local unknownSource = find_ledger_source(capped.sources, "unknown")
	check(unknownSource ~= nil, "unknown source survives pruning")
	check(unknownSource.inCopper == 5200, "unknown income includes the evicted gain")
	check(unknownSource.outCopper == -5000, "unknown spend includes the evicted loss")

	load_addon()
	ledger_enter(true, false)
	local originalName = api.name
	ledger_gain(6)
	ledger_gain(1)
	HuckLedgerCapture.Flush()
	local altNames = { "Other", "Second", "Third", "Fourth" }
	local a = 1
	while a <= #altNames do
		api.name = altNames[a]
		ledger_enter(true, false)
		local k = 1
		while k <= 200 do
			ledger_gain(1)
			k = k + 1
		end
		HuckLedgerCapture.Flush()
		a = a + 1
	end
	api.name = originalName
	ledger_enter(true, false)
	api.fire("PLAYER_MONEY")
	api.fire("CHAT_MSG_MONEY", "You loot 6 Copper.")
	api.slash()
	check(latest().ledger.observedDeltaCopper == 7, "correcting a pruned telemetry row does not add copper")
	check(latest().ledgerView.retained.incomeCopper == 7, "the corrected period keeps its income")
	check(latest().ledgerView.retained.netCopper == 7, "the corrected period keeps its net")
	check(latest().ledgerView.retained.attributedCopper == 6, "the correction moves attribution once")
	check(latest().ledgerView.retained.unknownCopper == 1, "only the uncorrected row stays unknown")
	local correctedOnce = 0
	n = 1
	local exported = latest().ledger.records
	while n <= #exported do
		if exported[n].copper == 6 then
			correctedOnce = correctedOnce + 1
			check(exported[n].source == "loot", "the capture row source is corrected once")
		end
		n = n + 1
	end
	check(correctedOnce == 1, "the corrected movement is still one capture row")

	load_addon()
	local sessionMarks = 1
	while sessionMarks <= 31 do
		ledger_enter(true, false)
		ledger_gain(10)
		sessionMarks = sessionMarks + 1
	end
	api.slash()
	check(latest().ledgerView.session.incomeCopper == 10, "the open session counts its own movement")
	check(latest().ledgerView.retained.sessionCount == 30, "retained keeps the newest 30 sessions")
	check(latest().ledgerView.retained.incomeCopper == 300, "retained omits the session outside the 30")
	check(latest().ledgerView.retained.detailCount == 30, "overlapping capture and telemetry rows count once")
	check(latest().ledgerView.retained.reconciled ~= true, "no retained slice claims cash reconciliation")
	check(latest().ledgerView.retained.status == "Retained period", "retained status stays neutral after many sessions")

	load_addon()
	ledger_enter(true, false)
	local homeName = api.name
	ledger_gain(15)
	HuckLedgerCapture.Flush()
	api.name = "Other"
	ledger_enter(true, false)
	ledger_gain(15)
	HuckLedgerCapture.Flush()
	api.name = homeName
	ledger_enter(true, false)
	api.slash()
	check(latest().ledgerView.session.incomeCopper == 0, "a fresh return has no movement yet")
	check(latest().ledgerView.retained.incomeCopper == 15, "another character's cash stays out of retained")
	check(latest().ledgerView.retained.incomeCopper ~= 30, "the other character is not added to this character")
	check(latest().ledgerView.retained.sessionCount == 2, "retained counts only this character's sessions")

	local legacy = HuckLedger.BuildView({
		ledger = {
			schemaVersion = 1,
			truncated = true,
			observedDeltaCopper = 900,
			attributedCopper = 900,
			unknownCopper = 0,
			complete = true,
			records = {
				{ sequence = 1, sessionId = "old", copper = 100, source = "loot", confidence = "high" },
				{ sequence = 2, sessionId = "old", copper = 50, source = "quest", confidence = "high" },
			},
		},
		checkpoint = {
			sessionId = "old",
			cashBaselineValid = true,
			netCashCopper = 150,
			moneyCopper = 150,
			valid = true,
			close = "logout",
		},
		sessionIds = { "old" },
		captureRows = {
			{ sequence = 1, sessionId = "old", copper = 100, source = "loot", confidence = "high" },
			{ sequence = 2, sessionId = "old", copper = 50, source = "quest", confidence = "high" },
		},
		periods = {},
	})
	check(legacy.session.incomeCopper == 150, "legacy partial income is the remaining rows")
	check(legacy.session.netCopper == 150, "legacy partial net is not the character-wide residual")
	check(legacy.session.netCopper ~= 900, "legacy partial net does not copy the old contract total")
	check(legacy.session.partial == true, "missing period aggregates on truncated evidence are partial")
	check(legacy.session.reconciled ~= true, "legacy partial evidence does not reconcile")
	ledger_identity(legacy.session, "legacy session")

	local overlapLegacy = HuckLedger.BuildView({
		checkpoint = {
			sessionId = "s1-1",
			cashBaselineValid = true,
			netCashCopper = 10,
			moneyCopper = 10,
			valid = true,
			close = "open",
		},
		sessionIds = { "s1-1" },
		periods = {},
		captureRows = {
			{ sequence = 12, sessionId = "s1-1", copper = 10, source = "loot", confidence = "high" },
		},
		telemetryRows = {
			{
				sequence = 12,
				generation = 1,
				sessionId = "s1-1",
				ledgerCopper = 10,
				source = "loot",
				confidence = "high",
			},
		},
	})
	check(overlapLegacy.session.detailCount == 1, "a capture row without generation still matches telemetry")
	check(overlapLegacy.session.incomeCopper == 10, "legacy overlap does not double income")
	check(overlapLegacy.session.netCopper == 10, "legacy overlap does not double net")
	check(#overlapLegacy.session.details == 1, "legacy overlap keeps one detail row")

	load_addon()
	ledger_enter(true, false)
	ledger_gain(21)
	api.fire("CHAT_MSG_MONEY", "You loot 21 Copper.")
	api.slash()
	api.slash("show")
	click(HuckFrame.ledgerTab)
	check(HuckLedger.lastModel.incomeCopper == latest().ledgerView.session.incomeCopper, "the tab reads the saved income")
	check(HuckLedger.lastModel.spendCopper == latest().ledgerView.session.spendCopper, "the tab reads the saved spend")
	check(HuckLedger.lastModel.reconciled == latest().ledgerView.session.reconciled, "the tab reads the saved reconciliation flag")
	check(HuckLedger.lastModel.reconciled == true, "the saved matching session shows reconciled")
	api.money = api.money + 3
	HuckLedger.Refresh()
	check(HuckLedger.lastModel.savedData == true, "live cash ahead of the save is marked saved")
	check(string.find(HuckLedger.views.detailNote:GetText() or "", "Saved", 1, true) == nil, "count footer does not include the saved-time label")
	check(HuckLedger.views.detailSaved:IsShown() == true, "the tab labels saved data")
	check(string.find(HuckLedger.views.detailSaved:GetText() or "", "Saved", 1, true) ~= nil, "saved-time label names saved data")
	check(HuckLedger.lastModel.incomeCopper == 21, "saved figures stay put when live cash moves")
	HuckLedger.SetFilter("retained")
	check(HuckLedger.lastModel.filter == "retained", "the retained filter reads the retained slice")
	check(HuckLedger.lastModel.reconciled ~= true, "the retained tab does not claim reconciliation")
	check(HuckLedger.views.netSub:GetText() == "Retained period", "the retained tab uses neutral status")
	HuckLedger.SetFilter("session")
	local savedId = latest().ledgerView.session.sessionId
	ledger_enter(true, false)
	HuckLedger.Refresh()
	check(HuckTelemetry.Peek(nil, nil).sessionId ~= savedId, "a fresh login is a different session")
	check(HuckLedger.lastModel.unavailable == true, "a saved session from another login is unavailable")
	check(HuckLedger.views.netSub:GetText() == "Unavailable", "the tab says the session slice is unavailable")
	local currentId = HuckTelemetry.Peek(nil, nil).sessionId
	latest().ledgerView.session.sessionId = currentId
	latest().ledgerView.session.partial = true
	latest().ledgerView.session.reconciled = false
	latest().ledgerView.session.missingBaseline = false
	latest().ledgerView.session.gap = false
	latest().ledgerView.session.status = "partial"
	latest().ledgerView.session.cashEndpoint = "ok"
	HuckLedger.Refresh()
	check(HuckLedger.views.netSub:GetText() == "partial", "partial saved data is labelled partial")
	check(HuckLedger.lastModel.reconciled ~= true, "partial saved data is not reconciled")

	load_addon()
	api.slash("shots demo")
	api.slash("show")
	click(HuckFrame.ledgerTab)
	check(HuckShots.IsDemo() == true, "demo display stays available")
	check(HuckLedger.lastModel.unavailable ~= true, "demo ledger is not unavailable")
	check(HuckLedger.lastModel.detailCount > 0, "demo ledger still shows sample detail")

	load_addon()
	ForeverProbeLedger = {
		IsOptIn = function()
			return true
		end,
		Snapshot = function()
			return {
				schemaVersion = 1,
				optedIn = true,
				complete = true,
				observedDeltaCopper = 10,
				attributedCopper = 10,
				unknownCopper = 0,
				gap = false,
				records = {
					{ sequence = 1, copper = 10, source = "loot", confidence = "high" },
				},
			}
		end,
	}
	api.slash("show")
	click(HuckFrame.ledgerTab)
	check(HuckLedger.lastModel.incomeCopper == 10, "probe fallback shows the probe rows")
	check(HuckLedger.lastModel.reconciled ~= true, "probe rows without coverage are not reconciled")
end)

H.register("ledger", "ledger_a4_grid", function()
	load_addon()
	check(HuckLedger.ConfidenceMark("high") == "Verified", "high confidence mark is Verified")
	check(HuckLedger.ConfidenceMark("medium") == "~ Likely", "medium confidence mark is Likely")
	check(HuckLedger.ConfidenceMark("unknown") == "? Unknown", "unknown confidence mark is Unknown")
	install_ledger_contract({
		{
			sequence = 1,
			observedAt = "2026-11-16T21:42:00Z",
			copper = 114,
			source = "loot",
			confidence = "high",
			evidenceKinds = { "chat_money" },
		},
		{
			sequence = 2,
			observedAt = "2026-11-16T21:38:00Z",
			copper = -400,
			source = "repair",
			confidence = "high",
			evidenceKinds = { "repair_cost", "merchant_open" },
		},
		{
			sequence = 3,
			observedAt = "2026-11-16T21:20:00Z",
			copper = 620000,
			source = "auction",
			confidence = "medium",
			evidenceKinds = { "auction_invoice", "mail_inbox" },
		},
		{
			sequence = 4,
			observedAt = "2026-11-16T21:05:00Z",
			copper = -550000,
			source = "unknown",
			confidence = "unknown",
		},
		{
			sequence = 5,
			observedAt = "2026-11-16T20:51:00Z",
			copper = 1240,
			source = "vendor_sale",
			confidence = "high",
			evidenceKinds = { "merchant_open" },
		},
		{
			sequence = 6,
			observedAt = "2026-11-16T20:33:00Z",
			copper = 950,
			source = "quest",
			confidence = "high",
			evidenceKinds = { "quest_turned_in" },
		},
	})
	local session = HuckLedger.Summarize({ filter = "session" })
	local repair = nil
	local quest = nil
	local d = 1
	while d <= #session.details do
		if session.details[d].source == "repair" then
			repair = session.details[d]
		end
		if session.details[d].source == "quest" then
			quest = session.details[d]
		end
		d = d + 1
	end
	check(repair ~= nil and string.find(repair.evidence, "Repaired all  merchant open", 1, true) ~= nil, "repair evidence joins with spaces")
	check(quest ~= nil and string.find(quest.evidence, "Quest reward  turn-in", 1, true) ~= nil, "quest evidence has no middle-dot")
	check(string.find(repair.evidence, "\194\183", 1, true) == nil, "evidence has no middle-dot")
	api.slash("show")
	click(HuckFrame.ledgerTab)
	HuckLedger.SetFilter("session")
	HuckLedger.Refresh()
	local views = HuckLedger.views
	local grid = HuckLedger.GRID
	check(HuckLedger.SOURCE_ROW_H == 36, "source rows are 36px")
	check(HuckLedger.BAR_FILL_H == 12, "source bars are a consistent 12px")
	check(grid.source == 0 and grid.sourceW == 84, "source column is x0 w84")
	check(grid.conf == 88 and grid.confW == 24, "confidence column is x88 w24")
	check(grid.bars == 118 and grid.barsW == 200, "bar column is x118 w200")
	check(grid.net == 322 and grid.netW == 100, "net column is x322 w100")
	check(grid.source + grid.sourceW <= grid.conf, "source and confidence columns do not overlap")
	check(grid.conf + grid.confW <= grid.bars, "confidence and bar columns do not overlap")
	check(grid.bars + grid.barsW <= grid.net, "bar and net columns do not overlap")
	check(grid.net + grid.netW <= grid.width, "net stays inside the split-pane grid")
	check(views.outHead:GetText() == "<- OUT", "out header is labelled left of centre")
	check(views.inHead:GetText() == "IN ->", "in header is labelled right of centre")
	check(views.netSub:GetText() == "missing baseline", "rows without a cash checkpoint do not claim reconciliation")
	check(string.find(views.retainedChip.label:GetText() or "", "\194\183", 1, true) == nil, "Retained chip has no middle-dot")
	check(string.find(views.retainedChip.label:GetText() or "", "Retained ", 1, true) == 1, "Retained chip uses a space before the count")
	check(string.find(views.detailNote:GetText() or "", "this session", 1, true) ~= nil, "detail footer names this session")
	check(string.find(views.detailNote:GetText() or "", "Saved", 1, true) == nil, "count footer does not include the saved-time label")
	check(string.find(views.detailNote:GetText() or "", "T", 1, true) == nil, "count footer has no ISO timestamp")
	check(string.find(views.detailNote:GetText() or "", "\194\183", 1, true) == nil, "detail footer has no middle-dot")
	local auction = find_named_row(views.sourceRows, function(row)
		return row.name
	end, "Auction House")
	local unknown = find_named_row(views.sourceRows, function(row)
		return row.name
	end, "Unknown")
	local loot = find_named_row(views.sourceRows, function(row)
		return row.name
	end, "Loot")
	check(auction ~= nil and unknown ~= nil and loot ~= nil, "source rows include auction, loot, and unknown")
	check(auction.frame:GetHeight() == 36, "source row height is 36")
	check(auction.outBar:GetHeight() == 12, "out bar height is consistent")
	check(auction.inBar:GetHeight() == 12, "in bar height is consistent")
	local outPoint = auction.outBar.points[1]
	local inPoint = auction.inBar.points[1]
	check(outPoint[1] == "RIGHT" and outPoint[2] == auction.axis and outPoint[3] == "LEFT", "out bar grows left from the centre axis")
	check(inPoint[1] == "LEFT" and inPoint[2] == auction.axis and inPoint[3] == "RIGHT", "in bar grows right from the centre axis")
	check(auction.inBar:IsShown() ~= false, "auction income paints a solid in bar")
	check(auction.outBox:IsShown() ~= true, "known sources do not use the unknown outline")
	check(auction.confidence:GetText() == "~", "auction confidence is a compact Likely badge")
	check(loot.chip.tick ~= nil and loot.chip.tick.texture == HuckTheme.TICK_TEXTURE, "Verified uses a tick texture")
	check(loot.chip.tick:IsShown() == true, "Verified tick is shown")
	check(auction.chip.tick:IsShown() ~= true, "Likely hides the tick texture")
	check(unknown.chip.tick:IsShown() ~= true, "Unknown hides the tick texture")
	check(unknown.confidence:GetText() == "?", "unknown confidence is a compact Unknown badge")
	check(unknown.outBar:IsShown() ~= true, "Unknown does not paint a solid out block")
	check(unknown.inBar:IsShown() ~= true, "Unknown does not paint a solid in block")
	check(unknown.outBox:IsShown() ~= false, "Unknown out is a hollow outline")
	check(unknown.outBox:GetHeight() == 12, "Unknown outline height matches other bars")
	local emptyLedger = {
		filter = "session",
		detailCount = 0,
		sessionCount = 30,
		incomeCopper = 0,
		spendCopper = 0,
		netCopper = 0,
		sourceCount = 0,
		sources = {},
		details = {},
	}
	local savedModel = HuckLedger.Model
	HuckLedger.Model = function()
		return emptyLedger
	end
	HuckLedger.Refresh()
	check(views.empty:IsShown() == true, "session empty overlay shows")
	check(views.empty:GetText() == "No gold moved this session", "empty session copy is one line")
	HuckLedger.Model = savedModel
	HuckLedger.Refresh()
end)

H.register("ledger", "ledger_saved_label_always", function()
	load_addon()
	ledger_enter(true, false)
	ledger_gain(21)
	api.fire("CHAT_MSG_MONEY", "You loot 21 Copper.")
	api.slash()
	api.slash("show")
	click(HuckFrame.ledgerTab)
	local model = HuckLedger.lastModel
	check(model.savedData == true, "equal current cash still labels the saved view")
	check(string.find(model.savedLabel or "", "Saved ", 1, true) == 1, "saved label is an age, not a raw timestamp")
	check(string.find(model.savedLabel or "", "T", 1, true) == nil, "saved label has no ISO timestamp")
	check(string.find(HuckLedger.views.detailNote:GetText() or "", "Saved", 1, true) == nil, "Session count is separate from the saved-time label")
	check(HuckLedger.views.detailSaved:IsShown() == true, "Session saved-time sits in its own label")
	check(HuckLedger.views.detailSaved:GetText() == model.savedLabel, "Session saved-time label matches the model")
	check(model.incomeCopper == 21, "saved totals stay on the saved contract")
	HuckLedger.SetFilter("retained")
	check(HuckLedger.lastModel.savedData == true, "Retained also labels the saved view")
	check(string.find(HuckLedger.views.detailNote:GetText() or "", "Saved", 1, true) == nil, "Retained count is separate from the saved-time label")
	check(HuckLedger.views.detailSaved:GetText() == HuckLedger.lastModel.savedLabel, "Retained saved-time sits in its own label")
	HuckLedger.SetFilter("session")

	api.money = api.money + 9
	HuckLedger.Refresh()
	check(HuckLedger.lastModel.savedData == true, "changed current cash still labels the saved view")
	check(HuckLedger.lastModel.incomeCopper == 21, "changed cash does not rewrite saved totals")

	api.secrets[api.money] = true
	HuckLedger.Refresh()
	check(HuckLedger.lastModel.savedData == true, "unreadable current cash still labels the saved view")
	check(HuckLedger.lastModel.reconciled == latest().ledgerView.session.reconciled, "saved reconciliation is unchanged")
	api.secrets[api.money] = nil

	latest().ledgerView.capturedAt = nil
	HuckLedger.Refresh()
	check(string.find(HuckLedger.lastModel.savedLabel or "", "Saved ", 1, true) == 1, "older saves fall back to snapshot capturedAt")
	check(string.find(HuckLedger.lastModel.savedLabel or "", "T", 1, true) == nil, "fallback saved label is still an age")

	local snapStamp = latest().capturedAt
	latest().capturedAt = nil
	HuckLedger.Refresh()
	check(HuckLedger.lastModel.savedLabel == "Saved, time unknown", "missing view and snapshot times are unknown")
	latest().capturedAt = snapStamp

	latest().serverTime = api.serverTime - 3600
	HuckLedger.Refresh()
	check(HuckLedger.lastModel.savedLabel == "Saved 1h", "saved time uses the same short age as other labels")
	latest().serverTime = api.serverTime

	local savedId = latest().ledgerView.session.sessionId
	ledger_enter(true, false)
	HuckLedger.Refresh()
	check(HuckTelemetry.Peek(nil, nil).sessionId ~= savedId, "a later login is a different session")
	check(HuckLedger.lastModel.unavailable == true, "saved session from another login stays unavailable")
	check(HuckLedger.views.netSub:GetText() == "Unavailable", "unavailable stays a distinct presentation")

	load_addon()
	api.slash("shots demo")
	api.slash("show")
	click(HuckFrame.ledgerTab)
	check(type(HuckLedger.lastModel) == "table", "demo Ledger still renders a model")
	check(HuckLedger.lastModel.unavailable ~= true, "demo Ledger is not unavailable")
	drive_shots()
end)

H.register("ledger", "companion_ledger_capture", function()
	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	check(type(HuckLedgerCapture) == "table", "ledger capture module loaded")
	local empty = companion_ledger()
	check(type(empty) == "table", "login export is a ledger section")
	check(empty.schemaVersion == 1, "production ledger schemaVersion is 1")
	check(#empty.records == 0, "no money yet means no ledger rows")
	check(empty.complete == true, "empty interval is complete")

	api.money = 12350
	api.fire("PLAYER_MONEY")
	api.fire("CHAT_MSG_MONEY", "|cffffffff5|r|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t")
	api.flush()
	local loot = last_companion_ledger()
	check(loot ~= nil and loot.source == "loot", "texture chat money matching a gain is loot")
	check(loot.copper == 5, "loot copper is the signed GetMoney delta")
	check(loot.confidence == "high", "matching chat money is high confidence")
	check(ledger_contains(loot, "CopperIcon") == false, "money texture is not stored")
	check(ledger_contains(companion_ledger(), "You loot") == false, "chat text is not stored on production ledger")

	local beforeCorrection = #companion_ledger_records()
	api.money = 12362
	api.fire("PLAYER_MONEY")
	api.flush()
	local pending = last_companion_ledger()
	check(pending.source == "unknown", "money without evidence starts unknown")
	check(pending.copper == 12, "unknown residual keeps the signed delta")
	api.fire("CHAT_MSG_MONEY", "You loot 12 Copper.")
	api.flush()
	check(#companion_ledger_records() == beforeCorrection + 1, "late chat money does not add a second row")
	local corrected = last_companion_ledger()
	check(corrected.source == "loot", "source correction replaces earlier unknown attribution")
	check(corrected.copper == 12, "corrected row keeps the original delta")
	check(corrected.sequence == pending.sequence, "correction keeps the stable record id")

	api.money = 12369
	api.fire("PLAYER_MONEY")
	api.fire("CHAT_MSG_MONEY", "You loot 7 Copper.")
	api.fire("QUEST_TURNED_IN", 88, 10, 7)
	api.flush()
	local mixedEvidence = last_companion_ledger()
	check(mixedEvidence.source == "unknown", "chat plus quest for the same delta stays unknown")
	check(mixedEvidence.copper == 7, "mixed evidence still records one signed delta")

	api.inbox = {
		{
			sender = "Auction House",
			subject = "Auction successful",
			money = 400,
			invoiceType = "seller",
			itemName = "Linen Cloth",
			playerName = "Buyer",
		},
	}
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.fire("MAIL_CLOSED")
	api.money = 12769
	api.fire("PLAYER_MONEY")
	api.flush()
	local ahMail = last_companion_ledger()
	check(ahMail.source == "auction", "seller invoice after mailbox close is auction")
	check(ahMail.copper == 400, "auction copper matches the invoice")
	local invoiceCount = 0
	if type(ahMail.evidenceKinds) == "table" then
		local k = 1
		while k <= #ahMail.evidenceKinds do
			if ahMail.evidenceKinds[k] == "auction_invoice" then
				invoiceCount = invoiceCount + 1
			end
			k = k + 1
		end
	end
	check(invoiceCount <= 1, "duplicate invoice samples are deduped")
	check(ledger_contains(companion_ledger(), "Linen Cloth") == false, "invoice item name is not stored")
	check(ledger_contains(companion_ledger(), "Buyer") == false, "invoice player name is not stored")

	api.inbox = { { sender = "Bob", subject = "hello there", money = 90 } }
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.fire("MAIL_CLOSED")
	api.money = 12859
	api.fire("PLAYER_MONEY")
	api.flush()
	local mailTake = last_companion_ledger()
	check(mailTake.source == "transfer_refund", "inbox gold after mailbox close is mail income")
	check(mailTake.copper == 90, "mail copper matches the inbox amount")
	check(ledger_contains(companion_ledger(), "Bob") == false, "mail sender is not stored")
	check(ledger_contains(companion_ledger(), "hello there") == false, "mail subject is not stored")

	api.questRewardMoney = 85
	api.fire("QUEST_COMPLETE")
	api.fire("QUEST_TURNED_IN", 70, 100, 0)
	api.inbox = {
		{
			sender = "Auction House",
			money = 200,
			invoiceType = "seller",
			itemName = "Wool Cloth",
			playerName = "Other",
		},
	}
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.repairCost = 50
	api.canRepair = true
	api.fire("MERCHANT_SHOW")
	api.now = api.now + 1.0
	local beforeBurst = #companion_ledger_records()
	api.money = 12944
	api.fire("PLAYER_MONEY")
	api.money = 13144
	api.fire("PLAYER_MONEY")
	api.money = 13094
	api.fire("PLAYER_MONEY")
	api.flush()
	check(#companion_ledger_records() == beforeBurst + 3, "mixed burst keeps one row per GetMoney delta")
	local records = companion_ledger_records()
	check(records[beforeBurst + 1].source == "quest", "quest reward amount is read when the event copper is 0")
	check(records[beforeBurst + 1].copper == 85, "quest copper matches GetRewardMoney")
	check(records[beforeBurst + 2].source == "auction", "delayed auction invoice still pairs")
	check(records[beforeBurst + 2].copper == 200, "delayed auction copper matches the invoice")
	check(records[beforeBurst + 3].source == "repair", "delayed repair still pairs")
	check(records[beforeBurst + 3].copper == -50, "delayed repair copper is negative")
	api.fire("MERCHANT_CLOSED")

	api.repairCost = 0
	api.canRepair = false
	api.fire("MERCHANT_SHOW")
	api.money = 13044
	api.fire("PLAYER_MONEY")
	api.flush()
	check(last_companion_ledger().source == "purchase", "merchant spend without repair is purchase")
	api.buyback = { { name = "Short Sword", price = 80, quantity = 1 } }
	api.fire("MERCHANT_SHOW")
	api.money = 13124
	api.fire("PLAYER_MONEY")
	api.flush()
	check(last_companion_ledger().source == "vendor_sale", "buyback matching a gain is vendor_sale")
	api.fire("MERCHANT_CLOSED")

	local section = companion_ledger()
	check(section.attributedCopper + section.unknownCopper == section.observedDeltaCopper, "attributed plus unknown equals observed")
	check(section.complete == true, "no gap means complete reconciliation")

	local beforeSecret = #companion_ledger_records()
	local observedBefore = section.observedDeltaCopper
	local secretValue = api.money
	api.secrets[secretValue] = true
	api.fire("PLAYER_MONEY")
	api.flush()
	check(#companion_ledger_records() == beforeSecret, "secret money does not invent a row")
	api.secrets[secretValue] = nil
	api.money = 14124
	api.fire("PLAYER_MONEY")
	api.flush()
	local gapRow = last_companion_ledger()
	check(gapRow.source == "unknown", "a jump after a secret read is unknown")
	check(gapRow.copper == 1000, "gap residual is the net cash change")
	local gapped = companion_ledger()
	check(gapped.gap == true, "secret money marks a gap")
	check(gapped.complete == false, "a gap is not a complete interval")
	check(gapped.observedDeltaCopper == observedBefore + 1000, "gap residual is included in lua totals")
	local gapSequence = gapRow.sequence
	api.fire("CHAT_MSG_MONEY", "You loot 1000 Copper.")
	api.flush()
	local stillGap = last_companion_ledger()
	check(stillGap.source == "unknown", "a gap residual is not rewritten by later chat money")
	check(stillGap.sequence == gapSequence, "gap correction does not replace the residual row")
	check(companion_ledger().gap == true, "rewriting a gap residual is refused")
	api.now = api.now + 3.0

	api.fire("CHAT_MSG_MONEY", "You loot 8 Copper.")
	api.fire("CHAT_MSG_MONEY", "You loot 8 Copper.")
	api.money = 14140
	api.fire("PLAYER_MONEY")
	api.flush()
	local equalLoot = last_companion_ledger()
	check(equalLoot.source == "loot", "two equal chat money amounts still attribute the coalesced loot")
	check(equalLoot.copper == 16, "coalesced equal loots keep the summed GetMoney delta")
	check(equalLoot.evidenceCount >= 3, "both chat money events stay attached")

	api.inbox = {
		{ sender = "Auction House", money = 150, invoiceType = "seller" },
		{ sender = "Pat", money = 60 },
	}
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.money = 14290
	api.fire("PLAYER_MONEY")
	api.flush()
	local oneInvoice = last_companion_ledger()
	check(oneInvoice.source == "auction", "taking one seller invoice from a mixed mailbox is auction")
	check(oneInvoice.copper == 150, "single invoice take matches that mail not the mailbox total")
	api.money = 14350
	api.fire("PLAYER_MONEY")
	api.flush()
	local oneMail = last_companion_ledger()
	check(oneMail.source == "transfer_refund", "taking the other paid mail is mail income")
	check(oneMail.copper == 60, "second mail take matches the remaining inbox item")
	check(ledger_contains(companion_ledger(), "Pat") == false, "mixed mailbox sender is not stored")
	api.fire("MAIL_CLOSED")

	api.questRewardMoney = 40
	api.questLogRewardMoney = 40
	api.fire("QUEST_COMPLETE")
	api.questRewardMoney = 0
	api.questLogRewardMoney = 0
	api.fire("QUEST_COMPLETE")
	api.fire("QUEST_TURNED_IN", 91, 50, 0)
	api.money = 14390
	api.fire("PLAYER_MONEY")
	api.flush()
	local staleQuest = last_companion_ledger()
	check(staleQuest.source ~= "quest", "a later 0-copper quest does not reuse the previous reward")
	check(staleQuest.source == "unknown", "unrelated cash after a 0-copper quest stays unknown")
	check(staleQuest.copper == 40, "stale quest copper is still the signed GetMoney delta")

	api.inbox = { { sender = "Pat", money = 45 } }
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.fire("MAIL_CLOSED")
	api.now = api.now + 3.0
	api.inbox = {
		{ sender = "Pat", money = 45 },
		{ sender = "Other", money = 70 },
	}
	api.fire("MAIL_INBOX_UPDATE")
	api.money = 14460
	api.fire("PLAYER_MONEY")
	api.flush()
	local closedUpdate = last_companion_ledger()
	check(closedUpdate.source == "unknown", "inbox update with the mailbox shut does not attribute later cash as mail")
	check(closedUpdate.copper == 70, "closed-mailbox cash still records the signed delta")
	check(ledger_contains(companion_ledger(), "Other") == false, "closed mailbox sender is not stored")

	api.questRewardMoney = 120
	api.fire("QUEST_COMPLETE")
	api.fire("QUEST_TURNED_IN", 92, 10, 0)
	api.inbox = {
		{
			sender = "Auction House",
			money = 120,
			invoiceType = "seller",
			itemName = "Silk Cloth",
			playerName = "Buyer",
		},
	}
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	local beforeEqual = #companion_ledger_records()
	api.money = 14580
	api.fire("PLAYER_MONEY")
	api.money = 14700
	api.fire("PLAYER_MONEY")
	api.flush()
	check(#companion_ledger_records() == beforeEqual + 2, "equal-amount mixed burst keeps one row per GetMoney delta")
	local equalQuest = companion_ledger_records()[beforeEqual + 1]
	local equalAuction = companion_ledger_records()[beforeEqual + 2]
	check(equalQuest.source == "quest", "equal quest copper pairs the first unused quest evidence")
	check(equalQuest.copper == 120, "equal quest copper is the signed delta")
	check(equalAuction.source == "auction", "equal invoice copper stays for the later delta")
	check(equalAuction.copper == 120, "equal invoice copper is the signed delta")
	check(ledger_contains(companion_ledger(), "Silk Cloth") == false, "equal-burst invoice item name is not stored")
	api.fire("MAIL_CLOSED")

	api.inbox = {
		{
			sender = "Auction House",
			money = 33,
			invoiceType = "seller",
			itemName = "Mageweave Cloth",
			playerName = "Other",
		},
	}
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.fire("MAIL_CLOSED")
	api.now = api.now + 3.0
	api.money = 14733
	api.fire("PLAYER_MONEY")
	api.fire("CHAT_MSG_MONEY", "You loot 33 Copper.")
	api.flush()
	local staleLoot = last_companion_ledger()
	check(staleLoot.source == "loot", "stale leftover invoice does not poison a later loot window")
	check(staleLoot.copper == 33, "loot after a stale mailbox still records the signed delta")
	check(ledger_contains(companion_ledger(), "Mageweave Cloth") == false, "stale invoice item name is not stored")

	local beforeRapid = #companion_ledger_records()
	api.money = 14738
	api.fire("PLAYER_MONEY")
	api.money = 14743
	api.fire("PLAYER_MONEY")
	api.fire("CHAT_MSG_MONEY", "You loot 5 Copper.")
	api.fire("CHAT_MSG_MONEY", "You loot 5 Copper.")
	api.flush()
	check(#companion_ledger_records() == beforeRapid + 2, "rapid loots keep one row per GetMoney delta")
	local rapidFirst = companion_ledger_records()[beforeRapid + 1]
	local rapidSecond = companion_ledger_records()[beforeRapid + 2]
	check(rapidFirst.source == "loot", "late chat money corrects the flushed rapid loot")
	check(rapidFirst.copper == 5, "first rapid loot keeps its signed delta")
	check(rapidSecond.source == "loot", "the second rapid loot still attributes from its own chat money")
	check(rapidSecond.copper == 5, "second rapid loot keeps its signed delta")

	api.inbox = {
		{
			sender = "Auction House",
			money = 16,
			invoiceType = "seller",
			itemName = "Runecloth",
			playerName = "Buyer",
		},
	}
	api.fire("MAIL_SHOW")
	api.fire("MAIL_INBOX_UPDATE")
	api.fire("CHAT_MSG_MONEY", "You loot 8 Copper.")
	api.fire("CHAT_MSG_MONEY", "You loot 8 Copper.")
	api.money = 14759
	api.fire("PLAYER_MONEY")
	api.flush()
	local coalescedLoot = last_companion_ledger()
	check(coalescedLoot.source == "loot", "coalesced chat money beats a leftover invoice of the same total")
	check(coalescedLoot.copper == 16, "coalesced loot copper is the summed chat money")
	check(ledger_contains(companion_ledger(), "Runecloth") == false, "unused invoice item name is not stored")
	api.money = 14775
	api.fire("PLAYER_MONEY")
	api.flush()
	local leftoverInvoice = last_companion_ledger()
	check(leftoverInvoice.source == "auction", "the leftover invoice still pairs a later equal delta")
	check(leftoverInvoice.copper == 16, "later invoice copper is the leftover mail amount")
	api.fire("MAIL_CLOSED")

	local beforeStolen = #companion_ledger_records()
	api.money = 14815
	api.fire("PLAYER_MONEY")
	api.flush()
	local priorUnknown = last_companion_ledger()
	check(priorUnknown.source == "unknown", "unrelated cash before a quest stays unknown")
	check(priorUnknown.copper == 40, "prior unknown keeps the signed delta")
	local priorSequence = priorUnknown.sequence
	api.questRewardMoney = 40
	api.fire("QUEST_COMPLETE")
	api.money = 14855
	api.fire("PLAYER_MONEY")
	api.fire("QUEST_TURNED_IN", 93, 10, 0)
	api.flush()
	check(#companion_ledger_records() == beforeStolen + 2, "quest turn-in does not rewrite a prior unknown of the same copper")
	local stillUnknown = companion_ledger_records()[beforeStolen + 1]
	local actualQuest = companion_ledger_records()[beforeStolen + 2]
	check(stillUnknown.sequence == priorSequence, "the prior unknown keeps its record id")
	check(stillUnknown.source == "unknown", "an open quest window does not steal the prior unknown")
	check(actualQuest.source == "quest", "quest evidence stays on the current money window")
	check(actualQuest.copper == 40, "quest copper is the current signed delta")

	local beforeBlocked = #companion_ledger_records()
	api.questRewardMoney = 40
	api.questLogRewardMoney = 40
	api.money = 14895
	api.fire("PLAYER_MONEY")
	api.money = 14907
	api.fire("PLAYER_MONEY")
	api.fire("QUEST_COMPLETE")
	api.fire("QUEST_TURNED_IN", 94, 10, 0)
	api.flush()
	check(#companion_ledger_records() == beforeBlocked + 2, "quest after a second money event keeps one row per GetMoney delta")
	local flushedQuest = companion_ledger_records()[beforeBlocked + 1]
	local laterWindow = companion_ledger_records()[beforeBlocked + 2]
	check(flushedQuest.source == "quest", "quest turn-in corrects the flushed matching delta")
	check(flushedQuest.copper == 40, "corrected quest copper is the first signed delta")
	check(laterWindow.source == "unknown", "a mismatched open window does not take the quest turn-in")
	check(laterWindow.copper == 12, "the later interval keeps its own signed delta")

	local beforePooled = #companion_ledger_records()
	api.questRewardMoney = 25
	api.questLogRewardMoney = 25
	api.money = 14919
	api.fire("PLAYER_MONEY")
	api.fire("QUEST_COMPLETE")
	api.fire("QUEST_TURNED_IN", 95, 10, 0)
	api.money = 14944
	api.fire("PLAYER_MONEY")
	api.flush()
	check(#companion_ledger_records() == beforePooled + 2, "quest evidence parked off a mismatched window still pairs later")
	local leftoverUnknown = companion_ledger_records()[beforePooled + 1]
	local pooledQuest = companion_ledger_records()[beforePooled + 2]
	check(leftoverUnknown.source == "unknown", "unrelated cash under an open window stays unknown")
	check(leftoverUnknown.copper == 12, "unrelated cash keeps its signed delta")
	check(pooledQuest.source == "quest", "pooled quest evidence attributes the later matching delta")
	check(pooledQuest.copper == 25, "later quest copper is the signed delta")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	local n = 1
	while n <= 201 do
		api.money = 12345 + n
		api.fire("PLAYER_MONEY")
		api.flush()
		n = n + 1
	end
	local pruned = companion_ledger()
	check(#pruned.records == 200, "detail cap keeps 200 records")
	check(pruned.truncated == true, "eviction sets truncated")
	check(pruned.observedDeltaCopper == 201, "lua totals survive detail eviction")
	check(pruned.attributedCopper + pruned.unknownCopper == pruned.observedDeltaCopper, "pruned totals still reconcile")

	load_addon()
	api.fire("PLAYER_ENTERING_WORLD", true, false)
	api.flush()
	api.money = 12445
	api.fire("PLAYER_MONEY")
	api.fire("CHAT_MSG_MONEY", "You loot 1 Silver.")
	api.flush()
	api.fire("PLAYER_LOGOUT")
	local snap = latest()
	check(type(snap.ledger) == "table", "snapshot carries the ledger section")
	check(snap.ledger.schemaVersion == 1, "snapshot ledger schemaVersion is 1")
	check(snap.ledger.records[1].source == "loot", "snapshot ledger uses lua attribution")
	check(snap.ledger.observedDeltaCopper == 100, "snapshot totals are lua-authored")
	check(snap.ledger.attributedCopper == 100, "snapshot attributed copper is lua-authored")
	check(snap.ledger.unknownCopper == 0, "snapshot unknown copper is lua-authored")
	check(snap.ledger.complete == true, "snapshot complete is lua-authored")
	local telRow = tel_role("ledger")
	check(telRow ~= nil, "telemetry keeps a ledger row")
	check(telRow.ledgerCopper == 100, "telemetry ledgerCopper is the signed delta")
	check(telRow.source == "loot", "telemetry source matches lua")
	check(telRow.moneyAfterCopper == 12445, "telemetry moneyAfterCopper is cash on hand")
	check(telRow.evidence == nil, "telemetry ledger row has no nested evidence table")
	check(ledger_contains(snap.ledger, "Richard") == false, "snapshot ledger has no character name field")
	check(ledger_contains(snap.ledger, "Player-") == false, "snapshot ledger has no guid")
end)

do
	(function()
	local FORBIDDEN_KEYS = {
		text = true,
		message = true,
		body = true,
		sender = true,
		subject = true,
		player = true,
		playerName = true,
		name = true,
		whisper = true,
		guid = true,
		unitGuid = true,
		token = true,
		account = true,
		from = true,
		to = true,
	}

	local function has_kind(row, expected)
		if type(row) ~= "table" or type(row.evidenceKinds) ~= "table" then
			return false
		end
		local i = 1
		while i <= #row.evidenceKinds do
			if row.evidenceKinds[i] == expected then
				return true
			end
			i = i + 1
		end
		return false
	end

	local function find_source_group(sources, key)
		if type(sources) ~= "table" then
			return nil
		end
		local i = 1
		while i <= #sources do
			if sources[i].key == key then
				return sources[i]
			end
			i = i + 1
		end
		return nil
	end

	local function contains_forbidden_or_string(tbl, bannedStrings, seen)
		if type(tbl) ~= "table" then
			return nil
		end
		seen = seen or {}
		if seen[tbl] then
			return nil
		end
		seen[tbl] = true
		for k, v in pairs(tbl) do
			if type(k) == "string" and FORBIDDEN_KEYS[k] == true then
				return "forbidden key: " .. k
			end
			if type(v) == "string" then
				local b = 1
				while b <= #bannedStrings do
					if string.find(v, bannedStrings[b], 1, true) ~= nil then
						return "leaked string: " .. bannedStrings[b]
					end
					b = b + 1
				end
			elseif type(v) == "table" then
				local sub = contains_forbidden_or_string(v, bannedStrings, seen)
				if sub ~= nil then
					return sub
				end
			end
		end
		return nil
	end

	local function start_session(money)
		load_addon()
		api.name = "Hero"
		api.realm = "Test Realm"
		api.normalizedRealm = "TestRealm"
		api.unitRealm = "Test Realm"
		api.money = money or 50000
		api.serverTime = 1700001000
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
	end

	local function spend_or_gain(delta, dt)
		api.serverTime = api.serverTime + (dt or 0)
		api.money = api.money + delta
		api.fire("PLAYER_MONEY")
		api.flush()
	end

	H.register("ledger", "prd_14b_graceful_absence_and_fault_tolerance", function()
		start_session(20000)
		check(Journalator == nil, "Journalator starts nil for 14b absence test")
		check(HuckJournalator.LogsAvailable() == false, "LogsAvailable is false when Journalator is nil")
		local id = { name = "Hero", realm = "Test Realm" }
		check(HuckJournalator.MatchLedgerDelta(-500, api.serverTime, id, {}) == nil, "MatchLedgerDelta returns nil when Journalator is absent")

		spend_or_gain(-500, 10)
		api.slash()
		local snap = latest()
		check(snap.ledger.observedDeltaCopper == -500, "observedDeltaCopper intact without Journalator")
		check(snap.ledger.unknownCopper == -500, "unknownCopper stays -500 without Journalator")
		check(snap.ledger.attributedCopper == 0, "attributedCopper stays 0 without Journalator")
		check(snap.ledgerView.session.reconciled == true, "session stays reconciled without Journalator")

		-- Throwing State.Logs and throwing Archiving.GetRange are caught cleanly via pcall.
		local boomLogs = setmetatable({}, {
			__index = function()
				error("simulated Journalator State.Logs failure")
			end,
		})
		local boomMock = api.install_journalator_api({
			logs = boomLogs,
			getRange = function()
				error("simulated Journalator GetRange failure")
			end,
		})
		check(HuckJournalator.LogsAvailable() == true, "LogsAvailable detects logs/getRange surface")
		check(HuckJournalator.LogsAvailable({ demo = true }) == false, "LogsAvailable is false in opts.demo mode")
		check(HuckJournalator.MatchLedgerDelta(-500, api.serverTime, id, {}, { demo = true }) == nil, "MatchLedgerDelta suppressed in opts.demo mode")
		check(HuckJournalator.MatchLedgerDelta(-500, api.serverTime, id, {}) == nil, "throwing Logs and GetRange return nil safely")
		check(HuckLedgerCapture.ReconcileUnknownWithJournalator() == 0, "ReconcileUnknownWithJournalator survives throwing Journalator")
		check(boomMock ~= nil, "mock object created")

		-- Secret tables and secret field values are rejected without error.
		local secretMoney = "secret-money"
		local secretTime = "secret-time"
		api.secrets[secretMoney] = true
		api.secrets[secretTime] = true
		local secretTable = { { money = 500, time = api.serverTime + 1, source = { character = "Hero", realm = "TestRealm" } } }
		api.secretTables[secretTable] = true
		local secretSource = { character = "Hero", realm = "TestRealm" }
		api.secretTables[secretSource] = true
		api.install_journalator_api({
			logs = {
				Taxis = secretTable,
				TrainingCosts = {
					{ money = secretMoney, time = api.serverTime + 1, source = { character = "Hero", realm = "TestRealm" } },
					{ money = 500, time = secretTime, source = { character = "Hero", realm = "TestRealm" } },
					{ money = 500, time = api.serverTime + 1, source = secretSource },
				},
			},
		})
		check(HuckJournalator.MatchLedgerDelta(-500, api.serverTime, id, {}) == nil, "secret tables and secret fields never match")

		-- Fallback to Archiving.GetRange ONLY when State.Logs[section] is missing.
		local getRangeCalls = {}
		local rangeEntry = {
			money = 750,
			time = api.serverTime + 2,
			source = { character = "Hero", realm = "TestRealm" },
		}
		api.install_journalator_api({
			logs = {
				Taxis = {}, -- present (empty): GetRange must NOT be called for Taxis
				-- TrainingCosts missing: GetRange SHOULD be called
			},
			getRange = function(since, section)
				getRangeCalls[#getRangeCalls + 1] = { since = since, section = section }
				if section == "TrainingCosts" then
					return { rangeEntry }
				end
				return {}
			end,
		})
		local src, conf, kind, key = HuckJournalator.MatchLedgerDelta(-750, api.serverTime, id, {})
		check(src == "training" and conf == "medium" and kind == "journalator_training" and type(key) == "string", "falls back to Archiving.GetRange when State.Logs[section] is missing")
		local calledTaxis = false
		local calledTraining = false
		local c = 1
		while c <= #getRangeCalls do
			if getRangeCalls[c].section == "Taxis" then
				calledTaxis = true
			end
			if getRangeCalls[c].section == "TrainingCosts" then
				calledTraining = true
				check(getRangeCalls[c].since == api.serverTime - 15, "GetRange called with rowServerTime - 15")
			end
			c = c + 1
		end
		check(calledTaxis == false, "GetRange not called when State.Logs.Taxis exists")
		check(calledTraining == true, "GetRange called for missing State.Logs.TrainingCosts")
		check(rangeEntry.source.character == "Hero" and rangeEntry.consumed == nil, "Journalator entry table was never mutated")

		-- Bounded scan (newest 25 entries of append-ordered State.Logs).
		local bigTaxis = {}
		bigTaxis[1] = { money = 333, time = api.serverTime + 1, source = { character = "Hero", realm = "TestRealm" } }
		local idx = 2
		while idx <= 30 do
			bigTaxis[idx] = { money = 9999, time = api.serverTime + idx, source = { character = "Hero", realm = "TestRealm" } }
			idx = idx + 1
		end
		api.install_journalator_api({ logs = { Taxis = bigTaxis } })
		check(HuckJournalator.MatchLedgerDelta(-333, api.serverTime, id, {}) == nil, "entry beyond newest 25 in State.Logs is outside bounded scan")
		bigTaxis[30] = { money = 333, time = api.serverTime + 2, source = { character = "Hero", realm = "TestRealm" } }
		local tailSrc = HuckJournalator.MatchLedgerDelta(-333, api.serverTime, id, {})
		check(tailSrc == "flight", "newest entry at tail of State.Logs matches within bounded 25 scan")
	end)

	H.register("ledger", "prd_14b_retroactive_attribution_all_monitors_and_eventbus", function()
		start_session(50000)
		api.install_auctionator()
		local logs = {
			Taxis = {},
			TrainingCosts = {},
			VendorRepairs = {},
			Vendoring = {},
		}
		api.install_journalator_api({ logs = logs })
		HuckJournalator.WatchLogsUpdated()

		-- 1. Flight (-500) attributed via EventBus journalator_logs_updated 2s later.
		spend_or_gain(-500, 10)
		local tFlight = api.serverTime
		logs.Taxis[1] = {
			money = 500,
			time = tFlight + 2,
			zone = "Ironforge",
			source = { character = "Hero", realm = "TestRealm", faction = "Alliance" },
		}
		api.fire_journalator_logs_updated()

		-- 2. Training (-1200) attributed via Export fallback (no EventBus fire).
		spend_or_gain(-1200, 20)
		local tTrain = api.serverTime
		logs.TrainingCosts[1] = {
			money = 1200,
			time = tTrain + 4,
			itemName = "Arcane Intellect",
			source = { character = "Hero", realm = "Test Realm", faction = "Alliance" },
		}

		-- 3. VendorRepair (-350) when merchant already closed before PLAYER_MONEY.
		spend_or_gain(-350, 20)
		local tRepair = api.serverTime
		logs.VendorRepairs[1] = {
			money = 350,
			time = tRepair + 1,
			source = { character = "Hero", realm = "TestRealm", faction = "Alliance" },
		}

		-- 4. Vendoring purchase (-100) with fractional unitPrice rounding (33.33 * 3 = 99.99 -> 100).
		spend_or_gain(-100, 20)
		local tBuy = api.serverTime
		logs.Vendoring[1] = {
			vendorType = "purchase",
			unitPrice = 33.33,
			count = 3,
			itemName = "Refreshing Spring Water",
			time = tBuy + 3,
			source = { character = "Hero", realm = "TestRealm", faction = "Alliance" },
		}

		-- 5. Vendoring sell (+420) attributed retroactively.
		spend_or_gain(420, 20)
		local tSell = api.serverTime
		logs.Vendoring[2] = {
			vendorType = "sell",
			unitPrice = 140,
			count = 3,
			itemName = "Ruined Pelt",
			time = tSell + 2,
			source = { character = "Hero", realm = "TestRealm", faction = "Alliance" },
		}

		api.slash()
		local snap = latest()
		local ledger = snap.ledger
		local view = snap.ledgerView.session
		local expectedNet = -500 - 1200 - 350 - 100 + 420
		check(ledger.observedDeltaCopper == expectedNet, "observedDeltaCopper equals exact observed net")
		check(ledger.attributedCopper == expectedNet, "all five Journalator-attributed rows moved into attributedCopper")
		check(ledger.unknownCopper == 0, "unknownCopper reduced to 0")
		check(ledger.complete == true, "ledger remains complete")
		check(#ledger.records == 5, "exact count of 5 observed rows (no synthetic rows)")

		check(ledger.records[1].source == "flight" and ledger.records[1].confidence == "medium" and has_kind(ledger.records[1], "journalator_taxi"), "flight upgraded via EventBus with journalator_taxi")
		check(ledger.records[2].source == "training" and ledger.records[2].confidence == "medium" and has_kind(ledger.records[2], "journalator_training"), "training upgraded before Export with journalator_training")
		check(ledger.records[3].source == "repair" and ledger.records[3].confidence == "medium" and has_kind(ledger.records[3], "journalator_repair"), "repair upgraded with journalator_repair")
		check(ledger.records[4].source == "purchase" and ledger.records[4].confidence == "medium" and has_kind(ledger.records[4], "journalator_vendor"), "purchase upgraded with rounding and journalator_vendor")
		check(ledger.records[5].source == "vendor_sale" and ledger.records[5].confidence == "medium" and has_kind(ledger.records[5], "journalator_vendor"), "vendor_sale upgraded with journalator_vendor")

		check(view.reconciled == true, "session ledgerView stays reconciled == true")
		check(view.netCopper == expectedNet, "session view netCopper matches")
		check(view.attributedCopper == expectedNet and view.unknownCopper == 0, "session view attributed/unknown totals match")
		local flightGroup = find_source_group(view.sources, "flight")
		local trainGroup = find_source_group(view.sources, "training")
		local repairGroup = find_source_group(view.sources, "repair")
		local vendorGroup = find_source_group(view.sources, "vendor")
		check(flightGroup ~= nil and flightGroup.label == "Flight" and flightGroup.outCopper == -500 and flightGroup.confidence == "medium", "LedgerView exposes Flight source group")
		check(trainGroup ~= nil and trainGroup.label == "Training" and trainGroup.outCopper == -1200 and trainGroup.confidence == "medium", "LedgerView exposes Training source group")
		check(repairGroup ~= nil and repairGroup.outCopper == -350, "LedgerView exposes Repair source group")
		check(vendorGroup ~= nil and vendorGroup.inCopper == 420 and vendorGroup.outCopper == -100 and vendorGroup.netCopper == 320, "LedgerView groups purchase and vendor_sale under Vendor")

		-- Privacy check: zero forbidden keys or leaked strings in exported ledger or ledgerView.
		local banned = { "Ironforge", "Arcane Intellect", "Refreshing Spring Water", "Ruined Pelt", "Hero", "TestRealm", "Test Realm" }
		check(contains_forbidden_or_string(ledger, banned) == nil, "exported ledger contains zero forbidden keys or Journalator names")
		check(contains_forbidden_or_string(view, banned) == nil, "exported ledgerView contains zero forbidden keys or Journalator names")

		-- Boundary checks on time window [-3, +15].
		local id = { name = "Hero", realm = "Test Realm" }
		local baseT = 1700005000
		api.install_journalator_api({
			logs = {
				Taxis = {
					{ money = 111, time = baseT - 4, source = { character = "Hero", realm = "TestRealm" } },
					{ money = 222, time = baseT - 3, source = { character = "Hero", realm = "TestRealm" } },
					{ money = 333, time = baseT + 15, source = { character = "Hero", realm = "TestRealm" } },
					{ money = 444, time = baseT + 16, source = { character = "Hero", realm = "TestRealm" } },
				},
			},
		})
		check(HuckJournalator.MatchLedgerDelta(-111, baseT, id, {}) == nil, "entry at rowServerTime - 4 is outside window")
		check(HuckJournalator.MatchLedgerDelta(-222, baseT, id, {}) == "flight", "entry at rowServerTime - 3 is inside window")
		check(HuckJournalator.MatchLedgerDelta(-333, baseT, id, {}) == "flight", "entry at rowServerTime + 15 is inside window")
		check(HuckJournalator.MatchLedgerDelta(-444, baseT, id, {}) == nil, "entry at rowServerTime + 16 is outside window")
	end)

	H.register("ledger", "prd_14b_never_overrides_native_or_invents_rows_or_touches_gaps", function()
		start_session(40000)
		local logs = {
			Taxis = {},
			TrainingCosts = {},
			VendorRepairs = {},
			Vendoring = {},
		}
		api.install_journalator_api({ logs = logs })

		-- Native high-confidence repair (-600) while merchant is open.
		api.repairCost = 600
		api.canRepair = true
		api.fire("MERCHANT_SHOW")
		spend_or_gain(-600, 10)
		api.fire("MERCHANT_CLOSED")
		local tRepair = api.serverTime

		-- Native high-confidence quest (+900).
		api.questRewardMoney = 900
		api.fire("QUEST_COMPLETE")
		api.fire("QUEST_TURNED_IN", 101, 0, 900)
		spend_or_gain(900, 10)
		local tQuest = api.serverTime

		-- Put conflicting Journalator entries at the exact same copper/timestamps plus an orphan entry with no PLAYER_MONEY.
		logs.Taxis[1] = { money = 600, time = tRepair + 1, source = { character = "Hero", realm = "TestRealm" } }
		logs.Vendoring[1] = { vendorType = "sell", unitPrice = 900, count = 1, time = tQuest + 1, source = { character = "Hero", realm = "TestRealm" } }
		logs.TrainingCosts[1] = { money = 7777, time = tQuest + 2, source = { character = "Hero", realm = "TestRealm" } }

		-- Also create a money gap row (-250 across a secret money read) with a matching Taxis entry.
		local secretMoney = "secret-gap-money"
		api.secrets[secretMoney] = true
		api.money = secretMoney
		api.fire("PLAYER_MONEY")
		api.serverTime = api.serverTime + 10
		api.money = 40000 - 600 + 900 - 250
		api.fire("PLAYER_MONEY")
		api.flush()
		logs.Taxis[2] = { money = 250, time = api.serverTime + 1, source = { character = "Hero", realm = "TestRealm" } }

		api.slash()
		local ledger = latest().ledger
		check(#ledger.records == 3, "no synthetic row created for orphan Journalator TrainingCosts entry")
		check(ledger.records[1].source == "repair" and ledger.records[1].confidence == "high", "native repair high-confidence row is never overridden")
		check(ledger.records[2].source == "quest" and ledger.records[2].confidence == "high", "native quest high-confidence row is never overridden")
		check(ledger.records[3].source == "unknown" and ledger.records[3].copper == -250, "gap row is never retroactively attributed by Journalator")
		check(ledger.observedDeltaCopper == -600 + 900 - 250, "observedDeltaCopper never altered by orphan Journalator entries")
	end)

	H.register("ledger", "prd_14b_character_isolation_single_use_and_ambiguity", function()
		start_session(30000)
		local logs = {
			Taxis = {},
			TrainingCosts = {},
			VendorRepairs = {},
			Vendoring = {},
		}
		api.install_journalator_api({ logs = logs })

		-- Character isolation: other character, other realm, missing source, missing realm never match.
		spend_or_gain(-400, 10)
		local tIso = api.serverTime
		logs.Taxis[1] = { money = 400, time = tIso + 1, source = { character = "OtherAlt", realm = "TestRealm" } }
		logs.Taxis[2] = { money = 400, time = tIso + 1, source = { character = "Hero", realm = "OtherRealm" } }
		logs.Taxis[3] = { money = 400, time = tIso + 1 }
		logs.Taxis[4] = { money = 400, time = tIso + 1, source = { character = "Hero" } }
		logs.Taxis[5] = { money = 400, time = tIso + 1, source = { realm = "TestRealm" } }

		local id = { name = "Hero", realm = "Test Realm" }
		check(HuckJournalator.MatchLedgerDelta(-400, tIso, id, {}) == nil, "alt/other-realm/missing-source entries never match")
		check(HuckJournalator.MatchLedgerDelta(-400, tIso, { name = "Hero" }, {}) == nil, "identity without realm never matches")
		check(HuckJournalator.MatchLedgerDelta(-400, tIso, { realm = "Test Realm" }, {}) == nil, "identity without name never matches")

		-- Single-use consumption: two identical -500 deltas with ONE -500 Taxis entry.
		spend_or_gain(-500, 30)
		local tDup1 = api.serverTime
		spend_or_gain(-500, 1)
		logs.Taxis[6] = { money = 500, time = tDup1 + 2, zone = "Stormwind", source = { character = "Hero", realm = "TestRealm" } }

		-- Ambiguity: two unconsumed entries from DIFFERENT sources match -800 -> stays unknown.
		spend_or_gain(-800, 30)
		local tAmb = api.serverTime
		logs.Taxis[7] = { money = 800, time = tAmb + 2, source = { character = "Hero", realm = "TestRealm" } }
		logs.TrainingCosts[1] = { money = 800, time = tAmb + 3, source = { character = "Hero", realm = "TestRealm" } }

		-- Verify matchKey privacy directly.
		local sKey, _, _, mKey = HuckJournalator.MatchLedgerDelta(-500, tDup1, id, {})
		check(sKey == "flight" and type(mKey) == "string", "matchKey returned on unique match")
		check(string.find(mKey, "Stormwind", 1, true) == nil and string.find(mKey, "Hero", 1, true) == nil and string.find(mKey, "TestRealm", 1, true) == nil, "matchKey contains zero destination or character strings")

		api.slash()
		local ledger = latest().ledger
		check(#ledger.records == 4, "4 observed deltas recorded")
		check(ledger.records[1].source == "unknown", "other-character -400 delta stays unknown")
		check(ledger.records[2].source == "flight" and ledger.records[2].confidence == "medium", "first -500 delta consumes the single Taxis entry")
		check(ledger.records[3].source == "unknown", "second identical -500 delta stays unknown (single-use consumption)")
		check(ledger.records[4].source == "unknown", "ambiguous -800 delta (Taxis + TrainingCosts) stays unknown")
		check(ledger.attributedCopper == -500, "attributedCopper equals -500")
		check(ledger.unknownCopper == -400 - 500 - 800, "unknownCopper equals remaining -1700")
		check(ledger.attributedCopper + ledger.unknownCopper == ledger.observedDeltaCopper, "attributed + unknown == observed")
		check(latest().ledgerView.session.reconciled == true, "session reconciles with mixed attributed and unknown rows")
		check(HuckDB.ledger.journalatorConsumed == nil, "journalatorConsumed is never persisted to HuckDB")

		-- Switching character resets in-memory consumed keys cleanly.
		api.name = "SecondHero"
		api.realm = "Test Realm"
		api.normalizedRealm = "TestRealm"
		api.unitRealm = "Test Realm"
		api.money = 10000
		api.fire("PLAYER_ENTERING_WORLD", true, false)
		api.flush()
		spend_or_gain(-500, 10)
		logs.Taxis[8] = { money = 500, time = api.serverTime + 1, source = { character = "SecondHero", realm = "TestRealm" } }
		api.slash()
		local altLedger = latest().ledger
		check(#altLedger.records == 1 and altLedger.records[1].source == "flight", "new character gets fresh session attribution")
	end)

	H.register("ledger", "prd_14b_ledger_ui_renders_all_nine_sources_with_zero_layout_faults", function()
		start_session(90000)
		check(HuckLedger.KnownSource("flight") == "flight", "KnownSource accepts flight")
		check(HuckLedger.KnownSource("training") == "training", "KnownSource accepts training")
		check(HuckLedger.SourceGroup("flight") == "flight", "SourceGroup maps flight")
		check(HuckLedger.SourceGroup("training") == "training", "SourceGroup maps training")

		-- Build a session with ALL 9 source groups populated to verify zero clipping/overlap on Ledger tab.
		local baseRows = {
			{ sequence = 1, sessionId = "s-all", observedAt = "2026-12-08T10:00:00Z", copper = 5000, source = "auction", confidence = "medium", evidenceKinds = { "auction_invoice" } },
			{ sequence = 2, sessionId = "s-all", observedAt = "2026-12-08T10:01:00Z", copper = 1200, source = "vendor_sale", confidence = "high", evidenceKinds = { "merchant_open" } },
			{ sequence = 3, sessionId = "s-all", observedAt = "2026-12-08T10:02:00Z", copper = 3000, source = "quest", confidence = "high", evidenceKinds = { "quest_turned_in" } },
			{ sequence = 4, sessionId = "s-all", observedAt = "2026-12-08T10:03:00Z", copper = 800, source = "loot", confidence = "high", evidenceKinds = { "chat_money" } },
			{ sequence = 5, sessionId = "s-all", observedAt = "2026-12-08T10:04:00Z", copper = 400, source = "transfer_refund", confidence = "medium", evidenceKinds = { "mail_inbox" } },
			{ sequence = 6, sessionId = "s-all", observedAt = "2026-12-08T10:05:00Z", copper = -600, source = "repair", confidence = "high", evidenceKinds = { "repair_cost" } },
			{ sequence = 7, sessionId = "s-all", observedAt = "2026-12-08T10:06:00Z", copper = -500, source = "flight", confidence = "medium", evidenceKinds = { "player_money", "journalator_taxi" } },
			{ sequence = 8, sessionId = "s-all", observedAt = "2026-12-08T10:07:00Z", copper = -1500, source = "training", confidence = "medium", evidenceKinds = { "player_money", "journalator_training" } },
			{ sequence = 9, sessionId = "s-all", observedAt = "2026-12-08T10:08:00Z", copper = -200, source = "unknown", confidence = "unknown", evidenceKinds = { "player_money" } },
		}
		local net = 5000 + 1200 + 3000 + 800 + 400 - 600 - 500 - 1500 - 200
		local view = HuckLedger.BuildView({
			captureRows = baseRows,
			sessionIds = { "s-all" },
			checkpoint = {
				sessionId = "s-all",
				cashBaselineValid = true,
				netCashCopper = net,
				moneyCopper = 90000 + net,
				valid = true,
				cached = false,
			},
			capturedAt = "2026-12-08T10:10:00Z",
		})
		check(#view.session.sources == 9, "BuildView produces all 9 source groups")
		check(view.session.sources[7].key == "flight" and view.session.sources[7].label == "Flight", "7th source row is Flight")
		check(view.session.sources[8].key == "training" and view.session.sources[8].label == "Training", "8th source row is Training")
		check(view.session.reconciled == true, "all-9-sources view reconciles")

		-- Render Ledger tab with all 9 rows populated and run HuckSelfCheck.
		HuckDashboard.Show()
		HuckDashboard.SelectTab("ledger")
		HuckDB.latest.ledgerView = view
		HuckDB.latest.character = { name = "Hero", realm = "Test Realm", normalizedRealm = "TestRealm" }
		local origPeek = HuckTelemetry.Peek
		HuckTelemetry.Peek = function()
			return { sessionId = "s-all" }
		end
		HuckLedger.SetFilter("session")
		HuckTelemetry.Peek = origPeek

		local sc = HuckSelfCheck.Check(HuckDashboard.Window())
		local counts = sc.counts
		local faults = counts.overlap + counts.outside + counts.truncated + counts.straddle
		check(sc.leaves > 10, "SelfCheck inspected visible Ledger leaves with all 9 rows")
		check(faults == 0, "Ledger with all 9 source rows (including Flight and Training) has 0 layout faults (got " .. tostring(faults) .. ")")
	end)

	H.register("ledger", "prd_14b_match_key_stable_across_getrange_prepend_and_state_logs", function()
		start_session(30000)
		local id = { name = "Hero", realm = "Test Realm" }
		local t0 = api.serverTime
		local entryA = { money = 500, time = t0 + 2, source = { character = "Hero", realm = "TestRealm" } }
		local entryNewer = { money = 999, time = t0 + 30, source = { character = "Hero", realm = "TestRealm" } }

		-- 1. Match via Archiving.GetRange when entryA is at index 1.
		local rangeList = { entryA }
		api.install_journalator_api({
			getRange = function(_, section)
				if section == "Taxis" then
					return rangeList
				end
				return {}
			end,
		})
		local src1, _, _, key1 = HuckJournalator.MatchLedgerDelta(-500, t0, id, {})
		check(src1 == "flight" and type(key1) == "string", "GetRange initial match succeeds")
		local consumed = { [key1] = true }

		-- 2. Prepend a newer entry to GetRange (newest-first shifts entryA from index 1 to index 2).
		rangeList = { entryNewer, entryA }
		check(HuckJournalator.MatchLedgerDelta(-500, t0, id, consumed) == nil, "GetRange prepend does not change matchKey or allow reuse")

		-- 3. Switch to State.Logs (append order, where entryA sits at a different array index).
		api.install_journalator_api({
			logs = {
				Taxis = {
					{ money = 111, time = t0 - 100, source = { character = "Hero", realm = "TestRealm" } },
					{ money = 222, time = t0 - 50, source = { character = "Hero", realm = "TestRealm" } },
					entryA,
				},
			},
		})
		check(HuckJournalator.MatchLedgerDelta(-500, t0, id, consumed) == nil, "State.Logs produces the exact same matchKey as GetRange")

		-- 4. Two identical same-second entries still get distinct ordinals and match two separate rows.
		local dupBuy1 = { vendorType = "purchase", unitPrice = 250, count = 2, time = t0 + 3, source = { character = "Hero", realm = "TestRealm" } }
		local dupBuy2 = { vendorType = "purchase", unitPrice = 250, count = 2, time = t0 + 3, source = { character = "Hero", realm = "TestRealm" } }
		api.install_journalator_api({ logs = { Vendoring = { dupBuy1, dupBuy2 } } })
		local dConsumed = {}
		local sA, _, _, kA = HuckJournalator.MatchLedgerDelta(-500, t0, id, dConsumed)
		check(sA == "purchase" and type(kA) == "string", "first same-second Vendoring entry matches")
		dConsumed[kA] = true
		local sB, _, _, kB = HuckJournalator.MatchLedgerDelta(-500, t0, id, dConsumed)
		check(sB == "purchase" and type(kB) == "string" and kB ~= kA, "second same-second Vendoring entry gets distinct ordinal key")
		dConsumed[kB] = true
		check(HuckJournalator.MatchLedgerDelta(-500, t0, id, dConsumed) == nil, "third delta does not reuse either same-second entry")
	end)

	H.register("ledger", "prd_14b_reload_never_reuses_consumed_journalator_spend", function()
		start_session(40000)
		local tStart = api.serverTime
		local logs = {
			Taxis = {
				{ money = 500, time = tStart + 12, source = { character = "Hero", realm = "TestRealm" } },
			},
		}
		api.install_journalator_api({ logs = logs })

		-- Two identical -500 deltas before /reload, with only ONE -500 Taxis entry.
		spend_or_gain(-500, 10)
		spend_or_gain(-500, 1)
		api.slash()
		local pre = latest().ledger
		check(#pre.records == 2, "two rows committed before reload")
		check(pre.records[1].source == "flight" and pre.records[2].source == "unknown", "only first row attributed before reload")

		-- Verify serverTime is never persisted to HuckDB.ledger records.
		local persistedHasServerTime = false
		for _, store in pairs(HuckDB.ledger.byCharacter) do
			local i = 1
			while type(store.records) == "table" and i <= #store.records do
				if store.records[i].serverTime ~= nil then
					persistedHasServerTime = true
				end
				i = i + 1
			end
		end
		check(persistedHasServerTime == false, "serverTime is kept in memory only, not persisted in HuckDB.ledger")

		-- Simulate /reload in the same session with the same Journalator log still present,
		-- plus a second pre-reload entry from another source (ambiguity case) that must still be excluded.
		logs.TrainingCosts = {
			{ money = 500, time = tStart + 12, source = { character = "Hero", realm = "TestRealm" } },
		}
		api.fire("PLAYER_LOGOUT")
		reload_addon()
		api.install_journalator_api({ logs = logs })
		api.serverTime = tStart + 13
		api.fire("PLAYER_ENTERING_WORLD", false, true)
		api.flush()

		-- Pre-reload row 2 (unknown) must NOT be labelled by the already-consumed Taxis entry.
		check(HuckLedgerCapture.ReconcileUnknownWithJournalator() == 0, "reload does not re-label pre-reload unknown row")

		-- Even a brand-new -500 unknown delta 1s after reload (within [-3, +15] of tStart + 12)
		-- must NOT reuse any pre-reload Journalator entry (even with ambiguity or flush skew).
		spend_or_gain(-500, 1)

		-- A genuine NEW post-reload flight (-700 at tStart + 15, logged at tStart + 16) DOES match cleanly.
		spend_or_gain(-700, 1)
		logs.Taxis[2] = { money = 700, time = tStart + 16, source = { character = "Hero", realm = "TestRealm" } }

		api.slash()
		local post = latest().ledger
		check(#post.records == 4, "four total rows after post-reload deltas")
		check(post.records[1].source == "flight", "row 1 remains flight after reload")
		check(post.records[2].source == "unknown", "row 2 remains unknown after reload")
		check(post.records[3].source == "unknown", "new post-reload delta does not reuse pre-reload Journalator entry")
		check(post.records[4].source == "flight" and post.records[4].confidence == "medium", "genuine new post-reload flight matches cleanly")
		check(post.attributedCopper == -1200 and post.unknownCopper == -1000, "totals stay exact across reload")
		check(latest().ledgerView.session.reconciled == true, "session remains reconciled after reload")

		-- Reload where GetServerTime() is temporarily unreadable must still block pre-reload entries
		-- WITHOUT blocking the first new post-reload spend that fires journalator_logs_updated.
		api.fire("PLAYER_LOGOUT")
		reload_addon()
		api.install_auctionator()
		api.install_journalator_api({ logs = logs })
		HuckJournalator.WatchLogsUpdated()
		api.serverTime = nil
		api.fire("PLAYER_ENTERING_WORLD", false, true)
		api.flush()

		-- Restore server time right after reload; a new -700 unknown delta at tStart + 15 (even BEFORE pre-reload tStart + 16!)
		-- must NOT steal the pre-reload -700 Taxis entry at tStart + 16, while a new -900 flight logged at tStart + 21
		-- AND a later -320 training entry with 3-second lookbehind (rowServerTime - 3) MUST both match normally.
		api.serverTime = tStart + 15
		spend_or_gain(-700, 0)
		api.serverTime = tStart + 19
		spend_or_gain(-900, 0)
		api.serverTime = tStart + 21
		logs.Taxis[3] = { money = 900, time = tStart + 21, source = { character = "Hero", realm = "TestRealm" } }
		api.fire_journalator_logs_updated()

		-- Post-reload 3-second lookbehind still works for the rest of the session.
		logs.TrainingCosts[2] = { money = 320, time = tStart + 47, source = { character = "Hero", realm = "TestRealm" } }
		api.serverTime = tStart + 50
		spend_or_gain(-320, 0)

		api.slash()
		local postNil = latest().ledger
		check(#postNil.records == 7, "seven total rows after second reload")
		check(postNil.records[5].source == "unknown", "unreadable-time reload blocks pre-reload entry even when entry.time >= new delta time")
		check(postNil.records[6].source == "flight" and postNil.records[6].confidence == "medium", "unreadable-time reload does not block new post-reload spend on journalator_logs_updated")
		check(postNil.records[7].source == "training" and postNil.records[7].confidence == "medium", "3-second lookbehind remains intact after unreadable-time reload")

		-- Reload when UnitName is temporarily nil (and a legacy no-ruleset stream exists in telemetry),
		-- INCLUDING a cash delta recorded while UnitName is STILL nil, must never clear pendingReloadSnapshot
		-- or attribute pre-identity / post-identity rows to pre-reload Journalator entries.
		HuckDB.telemetry.characters = HuckDB.telemetry.characters or {}
		HuckDB.telemetry.characters["fallback:TestRealm-Hero"] = {
			storageId = "fallback:TestRealm-Hero",
			ledger = {},
			samples = {},
			summaries = {},
		}
		api.fire("PLAYER_LOGOUT")
		reload_addon()
		api.install_journalator_api({ logs = logs })
		api.name = nil
		api.fire("PLAYER_ENTERING_WORLD", false, true)
		api.flush()

		-- Cash delta while UnitName is STILL nil (stores incomplete identity, pendingReloadSnapshot stays true).
		api.serverTime = tStart + 51
		spend_or_gain(-320, 0)

		-- Now UnitName becomes readable; reconcile (Export / EventBus) must snapshot pre-reload keys first
		-- and never attribute the pre-identity delta to pre-reload TrainingCosts[2].
		api.name = "Hero"
		check(HuckLedgerCapture.ReconcileUnknownWithJournalator() == 0, "reconcile runs pendingReloadSnapshot before matching and blocks pre-reload entry")

		-- A second -320 delta right after identity becomes readable must ALSO stay unknown
		-- (incomplete -> readable identity transition must NOT clear pendingReloadSnapshot).
		api.serverTime = tStart + 52
		spend_or_gain(-320, 0)
		spend_or_gain(-410, 1)
		logs.VendorRepairs = {
			{ money = 410, time = tStart + 54, source = { character = "Hero", realm = "TestRealm" } },
		}
		api.slash()
		local postNoName = latest().ledger
		check(#postNoName.records == 9, "nine total rows for Hero after third reload")
		check(postNoName.records[8].source == "unknown", "reload with incomplete-then-readable identity still blocks pre-reload entry")
		check(postNoName.records[9].source == "repair" and postNoName.records[9].confidence == "medium", "new post-reload repair still matches after deferred identity snapshot")

		-- Reload when Journalator logs are NOT yet available must NOT arm pendingReloadSnapshot or drop later spends.
		api.fire("PLAYER_LOGOUT")
		reload_addon()
		Journalator = nil
		api.serverTime = tStart + 60
		api.fire("PLAYER_ENTERING_WORLD", false, true)
		api.flush()
		spend_or_gain(-650, 1)
		api.install_journalator_api({
			logs = {
				Taxis = {
					{ money = 650, time = tStart + 63, source = { character = "Hero", realm = "TestRealm" } },
				},
			},
		})
		api.slash()
		local postLateJrn = latest().ledger
		check(#postLateJrn.records == 10, "ten total rows after reload without Journalator")
		check(postLateJrn.records[10].source == "flight" and postLateJrn.records[10].confidence == "medium", "reload while LogsAvailable is false does not permanently block later spend matching")
	end)
	end)()
end
end
