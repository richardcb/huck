local STALE_DAYS = 7
local PLAYER = "player"

local Overview = {
	soulboundView = false,
	showNetWorth = true,
	showGold = true,
	chartRange = "all",
	detail = false,
	lastModel = nil,
	views = nil,
}

local Theme = HuckTheme
local CASH_COL = Theme.CASH_COL
local NET_LINE = Theme.NET_LINE
local GOLD_LINE = Theme.GOLD_LINE
local BAGS_COL = Theme.BAGS_COL
local BANK_COL = Theme.BANK_COL
local GEAR_COL = Theme.GEAR_COL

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

local function Floor(value)
	if type(value) ~= "number" then
		return nil
	end
	if value >= 0 then
		return math.floor(value)
	end
	return -math.floor(-value)
end

local function Comma(n)
	local num = Floor(n)
	if num == nil then
		return ""
	end
	local sign = ""
	if num < 0 then
		sign = "-"
		num = -num
	end
	local s = tostring(num)
	local k
	repeat
		s, k = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return sign .. s
end

local function SetText(fs, text)
	Theme.SetText(fs, text)
end

local function PaintMoney(row, copper, opts)
	Theme.PaintMoney(row, copper, opts)
end

local function GroupValue(group)
	if type(group) ~= "table" then
		return 0, 0, 0
	end
	local value = group.value
	if type(value) ~= "number" then
		value = 0
	end
	local bound = group.boundValue
	if type(bound) ~= "number" then
		bound = 0
	end
	local unpriced = group.unpriced
	if type(unpriced) ~= "number" then
		unpriced = 0
	end
	return value, bound, unpriced
end

local function GoldReason(session)
	if type(session) ~= "table" then
		return "insufficient_coverage"
	end
	if type(session.goldPerHourCopper) == "number" then
		return nil
	end
	if type(session.sessionSeconds) ~= "number" or session.sessionSeconds <= 0 then
		return "zero_duration"
	end
	if session.cashBaselineValid == false then
		return "invalid_baseline"
	end
	return "insufficient_coverage"
end

local function XpReason(session)
	if type(session) ~= "table" then
		return "insufficient_coverage"
	end
	if type(session.xpPerHour) == "number" then
		return nil
	end
	if type(session.sessionSeconds) ~= "number" or session.sessionSeconds <= 0 then
		return "zero_duration"
	end
	if session.xpMeaningful == false then
		return "xp_not_meaningful"
	end
	return "insufficient_coverage"
end

local function FormatDuration(seconds)
	local n = Floor(seconds)
	if n == nil then
		return "—"
	end
	if n < 0 then
		n = 0
	end
	local h = math.floor(n / 3600)
	local m = math.floor((n % 3600) / 60)
	local s = n % 60
	if h > 0 then
		return string.format("%dh %dm", h, m)
	end
	if m > 0 then
		return string.format("%dm %ds", m, s)
	end
	return string.format("%ds", s)
end

local function FormatAge(seconds)
	local n = Floor(seconds)
	if n == nil then
		return "unknown"
	end
	if n < 0 then
		n = 0
	end
	if n < 60 then
		return "live"
	end
	if n < 3600 then
		return string.format("%dm", math.floor(n / 60))
	end
	if n < 86400 then
		return string.format("%dh", math.floor(n / 3600))
	end
	local days = math.floor(n / 86400)
	local hours = math.floor((n % 86400) / 3600)
	if hours > 0 then
		return string.format("%dd %dh", days, hours)
	end
	return string.format("%dd", days)
end

local function FormatXp(n)
	local v = Floor(n)
	if v == nil then
		return "—"
	end
	if v >= 10000 then
		local k = math.floor((v / 1000) * 10 + 0.5) / 10
		if k == math.floor(k) then
			return string.format("%dk", k)
		end
		return string.format("%.1fk", k)
	end
	return Comma(v)
end

local function SectionAge(section, snapshot, now)
	if type(section) == "table" and type(section.cachedServerTime) == "number" then
		return now - section.cachedServerTime
	end
	if type(section) == "table" and section.fromCache == true then
		return nil
	end
	if type(snapshot) == "table" and type(snapshot.serverTime) == "number" then
		return now - snapshot.serverTime
	end
	return nil
end

local function FillTimingCue(model, cashHas, bagHas, stamp)
	if cashHas and bagHas then
		if stamp == "split" then
			model.timingCue = "Cash and bags from different captures"
		elseif stamp == "unknown" then
			model.timingCue = "Capture time comparison unknown"
		end
		return
	end
	if model.cashTimeUnknown then
		model.timingCue = "Cash capture time unknown"
	elseif model.inventoryTimeUnknown then
		model.timingCue = "Bag capture time unknown"
	end
end

local function BankAge(bank, now)
	if type(bank) == "table" and type(bank.cachedServerTime) == "number" then
		return now - bank.cachedServerTime
	end
	return nil
end

local function StampHas(iso, serverTime)
	if type(iso) == "string" and iso ~= "" then
		return true
	end
	return type(serverTime) == "number"
end

local function ComponentStamp(section, snapshot)
	if type(section) == "table" then
		if section.fromCache == true then
			return section.cachedAt, section.cachedServerTime
		end
		if type(section.cachedAt) == "string" or type(section.cachedServerTime) == "number" then
			return section.cachedAt, section.cachedServerTime
		end
	end
	if type(snapshot) == "table" then
		return snapshot.capturedAt, snapshot.serverTime
	end
	return nil, nil
end

local function BankScanAvailable(bank)
	if type(bank) ~= "table" then
		return false
	end
	if bank.scanned == true or bank.fromCache == true then
		return true
	end
	if type(bank.cachedServerTime) == "number" or (type(bank.cachedAt) == "string" and bank.cachedAt ~= "") then
		return true
	end
	return false
end

local function BankState(bank)
	if not BankScanAvailable(bank) then
		return "never_scanned"
	end
	if type(bank) == "table" and bank.fromCache == true then
		if type(bank.cachedServerTime) ~= "number" then
			return "cached_unknown"
		end
		return "cached"
	end
	return "live"
end

local function PriceStale(prices, priceAge)
	if type(priceAge) == "number" and priceAge >= STALE_DAYS * 86400 then
		return true, nil
	end
	if type(prices) ~= "table" or type(prices.items) ~= "table" then
		return false, nil
	end
	local old = 0
	local i = 1
	while i <= #prices.items do
		local row = prices.items[i]
		if type(row) == "table" and type(row.age) == "number" and row.age >= STALE_DAYS then
			old = old + 1
		end
		i = i + 1
	end
	return old > 0, old
end

local function DemoActive()
	return HuckShots ~= nil and HuckShots.IsDemo() == true
end

local function SameSessionCharacter(session, row)
	if type(session) ~= "table" or type(row) ~= "table" then
		return false
	end
	if session.sessionId ~= row.sessionId then
		return false
	end
	local a = session.character
	local b = row.character
	return type(a) == "table" and type(b) == "table" and a.kind == b.kind and a.token == b.token
end

local function SessionStartTotal(session)
	if type(session) ~= "table" or type(session.sessionId) ~= "string" then
		return nil, false
	end
	if type(session.character) ~= "table" then
		return nil, false
	end
	local history
	if DemoActive() and HuckShots.ViewHistory ~= nil then
		history = HuckShots.ViewHistory()
	elseif type(HuckDB) == "table" then
		history = HuckDB.history
	end
	if type(history) ~= "table" then
		return nil, false
	end
	local i = 1
	while i <= #history do
		local snap = history[i]
		if type(snap) == "table" and SameSessionCharacter(session, snap.session) then
			local wealth = snap.wealth
			if type(wealth) == "table" then
				if type(wealth.gold) ~= "number" then
					return nil, true
				end
				if type(wealth.total) == "number" then
					return wealth.total, false
				end
			end
		end
		i = i + 1
	end
	return nil, false
end

local function CharacterChip(character)
	local parts = {}
	if type(character) == "table" then
		if type(character.name) == "string" and character.name ~= "" then
			parts[#parts + 1] = character.name
		end
		local level = character.level
		local className = character.className
		if type(level) == "number" and type(className) == "string" and className ~= "" then
			parts[#parts + 1] = "Lv " .. tostring(Floor(level)) .. " " .. className
		elseif type(level) == "number" then
			parts[#parts + 1] = "Lv " .. tostring(Floor(level))
		end
	end
	parts[#parts + 1] = "Forever"
	return table.concat(parts, "  ")
end

local function LiveCharacter()
	local character = HuckIdentity.Live()
	character.level = HuckIdentity.StoreValue(SafeCall(UnitLevel, PLAYER))
	local className = HuckIdentity.StoreValue(SafeCall(UnitClass, PLAYER))
	if type(className) == "string" then
		character.className = className
	end
	return character
end

local ACTION_VERDICTS = {
	disenchant = true,
	ah = true,
	vendor = true,
}

local function FlattenProfessions(professions)
	local list = {}
	if type(professions) ~= "table" then
		return list
	end
	local function add(group)
		if type(group) ~= "table" then
			return
		end
		local i = 1
		while i <= #group do
			if type(group[i]) == "table" then
				list[#list + 1] = group[i]
			end
			i = i + 1
		end
	end
	add(professions.primary)
	add(professions.secondary)
	return list
end

local function ActionableAdvice(snapshot)
	local items
	local source
	if HuckCapture ~= nil and HuckCapture.Select ~= nil then
		local selected = HuckCapture.Select()
		if type(selected) == "table" then
			source = selected.source
		end
	end
	if source == "saved" and HuckAdvice ~= nil and type(HuckAdvice.lastModel) == "table" then
		items = HuckAdvice.lastModel.items
	elseif type(snapshot) == "table" and type(snapshot.advice) == "table" then
		items = snapshot.advice.items
	end
	local out = {}
	if type(items) ~= "table" then
		return out
	end
	local i = 1
	while i <= #items and #out < 4 do
		local row = items[i]
		if type(row) == "table" and ACTION_VERDICTS[row.verdict] == true then
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

local function FillEta(model, session, snapChar, capture)
	local level = model.level
	local xp = model.xp
	local xpMax = model.xpMax
	if type(xp) ~= "number" or type(xpMax) ~= "number" then
		if type(snapChar) == "table" then
			if type(xp) ~= "number" then
				xp = snapChar.xp
			end
			if type(xpMax) ~= "number" then
				xpMax = snapChar.xpMax
			end
		end
	end
	if type(level) ~= "number" and type(snapChar) == "table" then
		level = snapChar.level
	end
	model.barLevel = level
	model.barXp = xp
	model.barXpMax = xpMax
	if type(level) == "number" and level >= 60 then
		model.etaReason = "capped"
		return
	end
	if type(xpMax) == "number" and xpMax <= 0 then
		model.etaReason = "capped"
		return
	end
	if type(xp) ~= "number" or type(xpMax) ~= "number" then
		model.etaReason = "missing_bar"
		return
	end
	if xp < 0 or xp > xpMax then
		model.etaReason = "incomplete_level"
		return
	end
	if type(session) == "table" then
		if session.xpSequenceComplete == false then
			model.etaReason = "incomplete_level"
			return
		end
		if session.xpMeaningful == false then
			model.etaReason = "capped"
			return
		end
		if session.cached == true then
			model.etaReason = "cached_bar"
			return
		end
		if session.coverageSufficient == false then
			model.etaReason = "coverage"
			return
		end
	end
	if type(capture) == "table" and type(capture.wealthGroup) == "table" and capture.wealthGroup.state == "cached" then
		model.etaReason = "cached_bar"
		return
	end
	local rate = model.xpPerHour
	if type(rate) ~= "number" or rate <= 0 then
		model.etaReason = "rate"
		return
	end
	local remain = xpMax - xp
	if remain < 0 then
		remain = 0
	end
	model.etaSeconds = Floor((remain * 3600) / rate)
end

local function FillHome(model, capture, snapshot, session, character, wealth)
	local snapChar
	if type(snapshot) == "table" then
		snapChar = snapshot.character
	end
	local restedXp
	if type(snapChar) == "table" then
		restedXp = snapChar.restedXp
	end
	model.restedXp = restedXp
	model.restedKnown = type(restedXp) == "number" and restedXp > 0
	local restedState
	if type(capture) == "table" then
		if type(capture.wealthGroup) == "table" and type(capture.wealthGroup.state) == "string" then
			restedState = capture.wealthGroup.state
		end
		if capture.adviceState == "retained" then
			restedState = "retained"
		end
	end
	model.restedState = restedState
	FillEta(model, session, snapChar, capture)
	if HuckCapture ~= nil and HuckCapture.SavingsGoal ~= nil then
		local goal = HuckCapture.SavingsGoal(character)
		model.savingsGold = goal.gold
		model.savingsCopper = goal.copper
		model.savingsSource = goal.source
		model.savingsLabel = goal.label
	end
	local wallet
	if type(wealth) == "table" and type(wealth.gold) == "number" then
		wallet = wealth.gold
	elseif type(snapChar) == "table" and type(snapChar.money) == "number" then
		wallet = snapChar.money
	end
	model.savingsWallet = wallet
	model.savingsUnavailable = type(wallet) ~= "number"
	if type(capture) == "table" and type(capture.wealthGroup) == "table" then
		model.savingsAt = capture.wealthGroup.capturedAt
		model.savingsServerTime = capture.wealthGroup.serverTime
		model.savingsState = capture.wealthGroup.state
	end
	local professions
	if type(snapshot) == "table" then
		professions = snapshot.professions
		if type(professions) ~= "table" and HuckCharacter ~= nil and HuckCharacter.Summarize ~= nil then
			professions = HuckCharacter.Summarize(snapshot.skills, snapshot.recipes)
		end
	end
	model.professions = FlattenProfessions(professions)
	model.homeActions = ActionableAdvice(snapshot)
	if type(capture) == "table" then
		model.adviceState = capture.adviceState
	end
	if HuckLedger ~= nil and type(HuckLedger.ModelFor) == "function" then
		model.recentLedger = HuckLedger.ModelFor("session")
	end
end

function Overview.SetPreviewMaxLevel(on)
	if on == nil then
		Overview._previewMaxLevel = nil
		return
	end
	Overview._previewMaxLevel = on == true
end

function Overview.Model()
	local capture = { source = "none" }
	if HuckCapture ~= nil and HuckCapture.Select ~= nil then
		capture = HuckCapture.Select()
	end
	local snapshot = capture.snapshot
	local character = LiveCharacter()
	if capture.source == "demo" and HuckShots ~= nil and HuckShots.ViewCharacter ~= nil then
		local demoChar = HuckShots.ViewCharacter()
		if type(demoChar) == "table" then
			character = demoChar
		end
	end
	local liveSnapshot
	if capture.source ~= "none" then
		liveSnapshot = snapshot
	end
	local client
	if type(liveSnapshot) == "table" then
		client = liveSnapshot.client
	end
	local session
	if DemoActive() and HuckShots.ViewSession ~= nil then
		session = HuckShots.ViewSession()
	elseif HuckTelemetry ~= nil and HuckTelemetry.Peek ~= nil then
		session = HuckTelemetry.Peek(character, client)
	end
	local wealth
	if type(liveSnapshot) == "table" then
		wealth = liveSnapshot.wealth
	end
	local model = {
		soulboundView = Overview.soulboundView == true,
		staleDays = STALE_DAYS,
	}
	if type(session) == "table" then
		model.session = session
		model.sessionSeconds = session.sessionSeconds
		model.netCashCopper = session.netCashCopper
		model.goldPerHourCopper = session.goldPerHourCopper
		model.xpPerHour = session.xpPerHour
		model.goldRateReason = GoldReason(session)
		model.xpRateReason = XpReason(session)
		model.xpGained = session.xpGained
		model.level = session.level
		model.xp = session.xp
		model.xpMax = session.xpMax
		model.xpMeaningful = session.xpMeaningful
		model.coverageSufficient = session.coverageSufficient
		model.cashBaselineValid = session.cashBaselineValid
		model.sessionId = session.sessionId
		if type(session.moneyCopper) == "number" then
			model.moneyCopper = session.moneyCopper
			model.cashCached = session.cached == true
		end
	else
		model.goldRateReason = "insufficient_coverage"
		model.xpRateReason = "insufficient_coverage"
	end
	if type(wealth) == "table" then
		model.itemsValue = wealth.itemsValue
		model.boundValue = wealth.boundValue
		model.priced = wealth.priced
		model.unpriced = wealth.unpriced
		model.bagsValue, model.bagsBound, model.bagsUnpriced = GroupValue(wealth.bags)
		model.bankValue, model.bankBound, model.bankUnpriced = GroupValue(wealth.bank)
		model.gearValue, model.gearBound, model.gearUnpriced = GroupValue(wealth.equipment)
		if type(wealth.bank) == "table" and wealth.bank.fromCache == true then
			model.bankFromCache = true
		end
		if model.moneyCopper == nil and type(wealth.gold) == "number" then
			model.moneyCopper = wealth.gold
			model.cashCached = true
		end
	else
		model.itemsValue = 0
		model.boundValue = 0
		model.priced = 0
		model.unpriced = 0
		model.bagsValue, model.bagsBound, model.bagsUnpriced = 0, 0, 0
		model.bankValue, model.bankBound, model.bankUnpriced = 0, 0, 0
		model.gearValue, model.gearBound, model.gearUnpriced = 0, 0, 0
	end
	if type(liveSnapshot) == "table" and type(liveSnapshot.bank) == "table" and liveSnapshot.bank.fromCache == true then
		model.bankFromCache = true
	end
	if model.moneyCopper == nil then
		model.cashIncomplete = true
		model.totalIncomplete = true
		model.total = model.itemsValue
	else
		model.total = model.moneyCopper + (model.itemsValue or 0)
		model.totalIncomplete = false
	end
	local startTotal, startIncomplete = SessionStartTotal(session)
	if startIncomplete or model.totalIncomplete then
		model.netWorthChange = nil
		model.netWorthChangeUnavailable = true
	elseif type(startTotal) == "number" and type(model.total) == "number" then
		model.netWorthChange = model.total - startTotal
	else
		model.netWorthChangeUnavailable = true
	end
	local now = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	if type(now) ~= "number" then
		now = 0
	end
	local cashIso
	local cashServer
	local bagIso
	local bagServer
	if type(liveSnapshot) == "table" then
		model.inventoryAge = SectionAge(liveSnapshot.bags, liveSnapshot, now)
		model.bankAge = BankAge(liveSnapshot.bank, now)
		model.bankState = BankState(liveSnapshot.bank)
		model.priceAge = SectionAge(liveSnapshot.prices, liveSnapshot, now)
		model.pricesMissing = liveSnapshot.prices == nil
		model.pricesStale, model.pricesOld = PriceStale(liveSnapshot.prices, model.priceAge)
		bagIso, bagServer = ComponentStamp(liveSnapshot.bags, liveSnapshot)
		if type(session) ~= "table" or type(session.moneyCopper) ~= "number" then
			cashIso, cashServer = ComponentStamp(liveSnapshot.character, liveSnapshot)
		end
	else
		model.pricesMissing = true
		model.bankState = "never_scanned"
	end
	if type(session) == "table" and type(session.moneyCopper) == "number" then
		cashIso = session.moneyAt
		cashServer = nil
	end
	model.cashAt = cashIso
	model.inventoryAt = bagIso
	local cashHas = StampHas(cashIso, cashServer)
	local bagHas = StampHas(bagIso, bagServer)
	model.cashTimeUnknown = cashHas ~= true and model.cashIncomplete ~= true
	model.inventoryTimeUnknown = bagHas ~= true and type(liveSnapshot) == "table"
	local stamp = "unknown"
	if HuckCapture ~= nil and HuckCapture.StampCompare ~= nil then
		stamp = HuckCapture.StampCompare(cashIso, cashServer, bagIso, bagServer)
	end
	FillTimingCue(model, cashHas, bagHas, stamp)
	model.captureSource = capture.source
	local stageLevel = character.level
	if type(model.level) == "number" then
		stageLevel = model.level
	end
	if Overview._previewMaxLevel == true then
		stageLevel = 60
		model.level = 60
	end
	model.showLevellingStrip = type(stageLevel) == "number" and stageLevel < 60
	model.moneyXpLive = model.cashIncomplete ~= true and model.cashCached ~= true
	FillHome(model, capture, liveSnapshot, session, character, wealth)
	if Overview._previewMaxLevel == true then
		model.barLevel = 60
		model.etaReason = "capped"
		model.etaSeconds = nil
	end
	if model.level ~= nil then
		character = {
			name = character.name,
			level = model.level,
			className = character.className,
		}
	end
	model.characterChip = CharacterChip(character)
	model.sessionLabel = FormatDuration(model.sessionSeconds)
	Overview.lastModel = model
	return model
end

local function RateTooltip(reason)
	if reason == "zero_duration" then
		return "No session time yet"
	end
	if reason == "invalid_baseline" then
		return "No cash baseline"
	end
	if reason == "xp_not_meaningful" then
		return "XP is not meaningful"
	end
	if reason == "insufficient_coverage" then
		return "Insufficient coverage"
	end
	return "Unavailable"
end

local function PaintBar(views, parts, total)
	local x = 0
	local width = views.barWidth
	local i = 1
	while i <= #parts do
		local part = parts[i]
		local seg = views.barSegs[i]
		local w = 0
		if type(total) == "number" and total > 0 and type(part) == "number" and part > 0 then
			w = math.floor((part / total) * width)
			if w < 2 then
				w = 2
			end
		end
		seg:ClearAllPoints()
		seg:SetPoint("LEFT", views.bar, "LEFT", x, 0)
		seg:SetSize(w, 10)
		if w <= 0 then
			seg:Hide()
		else
			seg:Show()
			x = x + w + 2
		end
		i = i + 1
	end
end

local function Percent(part, total)
	if type(total) ~= "number" or total <= 0 or type(part) ~= "number" then
		return "—"
	end
	return tostring(math.floor((part / total) * 100 + 0.5)) .. "%"
end

local function PaintBreakdown(views, model)
	local cash = model.moneyCopper
	local bags = model.bagsValue
	local bank = model.bankValue
	local gear = model.gearValue
	local soulbound = model.soulboundView == true
	if soulbound then
		cash = nil
		bags = model.bagsBound or 0
		bank = model.bankBound or 0
		gear = model.gearBound or 0
		SetText(views.soulboundBtn.label, "Full view")
		SetText(views.brTitle, "SOULBOUND BREAKDOWN")
	else
		SetText(views.soulboundBtn.label, "Soulbound view")
		SetText(views.brTitle, "VALUE BREAKDOWN")
	end
	Theme.PaintChip(views.soulboundBtn, true)
	SetText(views.brHint, "")
	SetText(views.boundNote, "")
	local sum = 0
	if soulbound then
		sum = (bags or 0) + (bank or 0) + (gear or 0)
	else
		if type(cash) == "number" then
			sum = sum + cash
		end
		sum = sum + (bags or 0) + (bank or 0) + (gear or 0)
	end
	PaintBar(views, { soulbound and 0 or (cash or 0), bags or 0, bank or 0, gear or 0 }, sum)
	if soulbound then
		PaintMoney(views.cashMoney, nil, { missing = "not bound", hideCopper = true })
		SetText(views.cashPct, "n/a")
		SetText(views.cashAge, "not bound")
	else
		PaintMoney(views.cashMoney, cash, { missing = "incomplete", hideCopper = true })
		SetText(views.cashPct, Percent(cash, sum))
		if model.cashIncomplete then
			SetText(views.cashAge, "missing")
		elseif model.moneyXpLive then
			SetText(views.cashAge, "live")
		else
			SetText(views.cashAge, "cached")
		end
	end
	PaintMoney(views.bagsMoney, bags, { hideCopper = true })
	PaintMoney(views.bankMoney, bank, { hideCopper = true })
	PaintMoney(views.gearMoney, gear, { hideCopper = true })
	SetText(views.bagsPct, Percent(bags, sum))
	SetText(views.bankPct, Percent(bank, sum))
	SetText(views.gearPct, Percent(gear, sum))
	if model.inventoryTimeUnknown == true then
		SetText(views.bagsAge, "unknown")
	else
		SetText(views.bagsAge, FormatAge(model.inventoryAge))
	end
	if model.bankState == "never_scanned" then
		SetText(views.bankAge, "not yet scanned")
	elseif model.bankState == "cached_unknown" then
		SetText(views.bankAge, "cached, age unknown")
	elseif model.bankFromCache then
		SetText(views.bankAge, "cached " .. (FormatAge(model.bankAge) or ""))
	else
		SetText(views.bankAge, FormatAge(model.bankAge))
	end
	if model.inventoryTimeUnknown == true then
		SetText(views.gearAge, "unknown")
	else
		SetText(views.gearAge, FormatAge(model.inventoryAge))
	end
	PaintMoney(views.boundMoney, model.boundValue, { hideCopper = true })
end

local function PaintAges(views, model)
	local moneyKind = "cached"
	local moneyText = "Money/XP cached"
	if model.moneyXpLive then
		moneyKind = "live"
		moneyText = "Money/XP live"
	elseif model.cashIncomplete then
		moneyKind = "missing"
		moneyText = "Money/XP missing"
	end
	Theme.PaintStatusChip(views.ageMoney, moneyKind, moneyText)
	if model.inventoryTimeUnknown == true then
		Theme.PaintStatusChip(views.ageInv, "missing", "Inventory unknown")
	else
		local invAge = FormatAge(model.inventoryAge) or "unknown"
		local invKind = "live"
		if invAge == "unknown" then
			invKind = "missing"
		end
		Theme.PaintStatusChip(views.ageInv, invKind, "Inventory " .. invAge)
	end
	local bankKind = "live"
	local bankText = "Bank " .. (FormatAge(model.bankAge) or "unknown")
	if model.bankState == "never_scanned" then
		bankKind = "missing"
		bankText = "Bank not yet scanned"
	elseif model.bankState == "cached_unknown" then
		bankKind = "cached"
		bankText = "Bank cached, age unknown"
	elseif model.bankFromCache or model.bankState == "cached" then
		bankKind = "cached"
		bankText = "Bank " .. (FormatAge(model.bankAge) or "unknown") .. " cached"
	elseif model.bankState == "live" then
		bankKind = "live"
		if FormatAge(model.bankAge) == "unknown" then
			bankText = "Bank live"
		end
	end
	Theme.PaintStatusChip(views.ageBank, bankKind, bankText)
	local priceKind = "live"
	local priceText = "Prices " .. (FormatAge(model.priceAge) or "unknown")
	if model.pricesMissing then
		priceKind = "missing"
		priceText = "Prices none"
	elseif model.pricesStale then
		priceKind = "stale"
		if type(model.pricesOld) == "number" and model.pricesOld > 0 then
			priceText = tostring(model.pricesOld) .. (model.pricesOld == 1 and " price" or " prices") .. " over " .. tostring(STALE_DAYS) .. "d old"
		else
			priceText = "Prices " .. (FormatAge(model.priceAge) or "unknown") .. " stale"
		end
	end
	Theme.PaintStatusChip(views.agePrices, priceKind, priceText)
	if views.ageRow ~= nil then
		views.ageRow:Layout()
	end
	if type(model.timingCue) == "string" and model.timingCue ~= "" then
		SetText(views.timingCue, model.timingCue)
		Theme.SetShown(views.timingCue, true)
		if views.ageInv ~= nil then
			Theme.Hover(views.ageInv, "Inventory timing", { model.timingCue })
		end
	else
		SetText(views.timingCue, "")
		Theme.SetShown(views.timingCue, false)
	end
end

local function PlainAdviceState(raw)
	if raw == "retained" then
		return "Using last saved bags"
	end
	if raw == "unavailable" then
		return "Bags unavailable"
	end
	return ""
end

local function PlainVerdictText(verdict)
	if verdict == "disenchant" then
		return "Disenchant"
	end
	if verdict == "ah" then
		return "Sell on AH"
	end
	if verdict == "vendor" then
		return "Vendor"
	end
	return "Keep"
end

local function PlainConfidenceText(confidence)
	if confidence == "high" then
		return "Verified"
	end
	if confidence == "medium" or confidence == "low" then
		return "Likely"
	end
	return "Unknown"
end

local function ProfessionCapText(row)
	if type(row) ~= "table" then
		return "—"
	end
	if row.incomplete == true and type(row.rank) ~= "number" then
		return "missing"
	end
	if type(row.rank) ~= "number" then
		return "missing"
	end
	if type(row.maxRank) ~= "number" then
		return tostring(Floor(row.rank))
	end
	local text = tostring(Floor(row.rank)) .. " / " .. tostring(Floor(row.maxRank))
	if row.rank >= row.maxRank and row.maxRank > 0 then
		return text .. " cap"
	end
	return text
end

local function PaintHomeProfessionsAndActions(views, model)
	local profCount = 0
	local p = 1
	while p <= #views.profRows do
		local slot = views.profRows[p]
		local row = model.professions and model.professions[p]
		if type(row) == "table" then
			profCount = profCount + 1
			SetText(slot.name, row.name or "Profession")
			SetText(slot.rank, ProfessionCapText(row))
			if slot.bar ~= nil then
				slot.bar:SetValues(row.rank or 0, row.maxRank or 1, 0)
			end
			Theme.SetShown(slot.parent, true)
		else
			Theme.SetShown(slot.parent, false)
		end
		p = p + 1
	end
	Theme.SetShown(views.profEmpty, profCount == 0)

	local actions = type(model.homeActions) == "table" and model.homeActions or {}
	local a = 1
	while a <= #views.actionRows do
		local slot = views.actionRows[a]
		local row = actions[a]
		if type(row) == "table" then
			slot.boundItem = row
			Theme.PaintItemIcon(slot.icon, row.itemId, row.quality)
			SetText(slot.name, row.name or ("Item " .. tostring(row.itemId or "")))
			Theme.SetColor(slot.name, Theme.QualityColor(row.quality))
			Theme.PaintVerdictBadge(slot.verdictBadge, row.verdict, PlainVerdictText(row.verdict))
			local conf = PlainConfidenceText(row.confidence)
			if type(row.priceAgeDays) == "number" then
				conf = conf .. "  " .. FormatAge(row.priceAgeDays * 86400)
			end
			SetText(slot.meta, conf)
			PaintMoney(slot.gain, row.bestCopper, { hideCopper = true, missing = "—", rgb = Theme.POSITIVE })
			Theme.SetShown(slot.parent, true)
		else
			slot.boundItem = nil
			Theme.SetShown(slot.parent, false)
		end
		a = a + 1
	end
	Theme.SetShown(views.actionsEmpty, #actions == 0)
	if views.adviceLink ~= nil then
		local totalAct = #actions
		if HuckAdvice ~= nil and type(HuckAdvice.lastModel) == "table" and type(HuckAdvice.lastModel.actionCount) == "number" then
			totalAct = math.max(totalAct, HuckAdvice.lastModel.actionCount)
		end
		if totalAct > 0 then
			views.adviceLink:SetButtonText("Open all " .. tostring(totalAct) .. " in Advice ->")
		else
			views.adviceLink:SetButtonText("Open Advice ->")
		end
	end
	if views.adviceState ~= nil then
		SetText(views.adviceState, PlainAdviceState(model.adviceState))
	end
end

local function PaintRecentLedger(views, model)
	if views.ledgerCard == nil then
		return
	end
	local lm = model.recentLedger
	local details = (type(lm) == "table" and type(lm.details) == "table") and lm.details or {}
	if views.ledgerSummary ~= nil then
		if type(lm) ~= "table" or lm.unavailable == true then
			SetText(views.ledgerSummary, "No gold activity captured this session.")
			Theme.SetColor(views.ledgerSummary, Theme.MUTED)
		elseif lm.reconciled == true then
			local summary = "Reconciled with observed cash"
			if lm.savedData == true and type(lm.savedLabel) == "string" and lm.savedLabel ~= "" then
				summary = summary .. "  (" .. lm.savedLabel .. ")"
			end
			SetText(views.ledgerSummary, summary)
			Theme.SetColor(views.ledgerSummary, Theme.POSITIVE)
		else
			local summary = type(lm.status) == "string" and lm.status ~= "" and lm.status or "Session cash ledger"
			if lm.savedData == true and type(lm.savedLabel) == "string" and lm.savedLabel ~= "" then
				summary = summary .. "  (" .. lm.savedLabel .. ")"
			end
			SetText(views.ledgerSummary, summary)
			Theme.SetColor(views.ledgerSummary, Theme.MUTED)
		end
	end
	local shown = 0
	local i = 1
	while views.ledgerRows ~= nil and i <= #views.ledgerRows do
		local slot = views.ledgerRows[i]
		local row = details[i]
		if type(row) == "table" then
			shown = shown + 1
			SetText(slot.clock, row.clock or "—")
			SetText(slot.source, row.sourceLabel or "Unknown")
			SetText(slot.evidence, row.evidence or "")
			PaintMoney(slot.amount, row.copper, { signed = true, hideCopper = true })
			Theme.Hover(slot.parent, row.sourceLabel or "Event", {
				(row.clock or "—") .. "  " .. (row.evidence or "No extra evidence"),
				"Confidence: " .. (row.confidenceLabel or "Unknown"),
			})
			Theme.SetShown(slot.parent, true)
		else
			SetText(slot.clock, "")
			SetText(slot.source, "")
			SetText(slot.evidence, "")
			PaintMoney(slot.amount, nil, { missing = "" })
			Theme.SetShown(slot.parent, false)
		end
		i = i + 1
	end
	if views.ledgerEmpty ~= nil then
		if type(lm) == "table" and lm.unavailable == true then
			SetText(views.ledgerEmpty, "No saved session.")
		else
			SetText(views.ledgerEmpty, "No gold moved this session.")
		end
		Theme.SetShown(views.ledgerEmpty, shown == 0)
	end
end

local function PaintHome(views, model)
	PaintHomeProfessionsAndActions(views, model)
	PaintRecentLedger(views, model)
	if views.levelStrip == nil then
		return
	end
	local levelling = model.showLevellingStrip == true
	Theme.SetShown(views.levelStrip, levelling and Overview.detail ~= true)
	if not levelling then
		return
	end
	local level = model.barLevel
	if type(level) == "number" then
		SetText(views.levelText, "Lv " .. tostring(Floor(level)))
	else
		SetText(views.levelText, "Lv —")
	end
	if type(model.barXp) == "number" and type(model.barXpMax) == "number" and model.barXpMax > 0 then
		local pct = math.floor((model.barXp / model.barXpMax) * 100 + 0.5)
		SetText(views.xpText, Comma(model.barXp) .. " / " .. Comma(model.barXpMax) .. " (" .. tostring(pct) .. "%)")
		if views.xpBar ~= nil then
			local restedExtra = (model.restedKnown == true and type(model.restedXp) == "number") and model.restedXp or 0
			views.xpBar:SetValues(model.barXp, model.barXpMax, restedExtra)
		end
	else
		SetText(views.xpText, "XP bar unavailable")
		if views.xpBar ~= nil then
			views.xpBar:SetValues(0, 1, 0)
		end
	end
	if type(model.etaSeconds) == "number" then
		SetText(views.etaText, "ETA " .. FormatDuration(model.etaSeconds))
	else
		SetText(views.etaText, "ETA unavailable")
	end
	if model.restedKnown == true then
		local restedLabel = "Rested " .. FormatXp(model.restedXp)
		if model.restedState == "retained" or model.restedState == "cached" then
			restedLabel = restedLabel .. " (" .. model.restedState .. ")"
		end
		SetText(views.restedText, restedLabel)
	else
		SetText(views.restedText, "Rested unknown")
	end
	if model.savingsUnavailable == true then
		PaintMoney(views.savingsWallet, nil, { missing = "unavailable" })
		SetText(views.savingsNote, "Wallet unavailable")
		if views.savingsBar ~= nil then
			views.savingsBar:SetValues(0, 1, 0)
		end
	else
		PaintMoney(views.savingsWallet, model.savingsWallet, { hideCopper = true, missing = "unavailable" })
		local targetCopper = model.savingsCopper or ((model.savingsGold or 100) * 10000)
		local pct = 0
		if type(targetCopper) == "number" and targetCopper > 0 and type(model.savingsWallet) == "number" then
			pct = math.min(100, math.floor((model.savingsWallet / targetCopper) * 100 + 0.5))
		end
		local note = "Goal " .. tostring(model.savingsGold or 100) .. "g (" .. tostring(pct) .. "%)"
		if type(model.savingsLabel) == "string" and model.savingsLabel ~= "" then
			note = model.savingsLabel .. " " .. tostring(model.savingsGold or 100) .. "g (" .. tostring(pct) .. "%)"
		end
		SetText(views.savingsNote, note)
		if views.savingsBar ~= nil then
			views.savingsBar:SetValues(model.savingsWallet or 0, targetCopper, 0)
		end
	end
	if views.savingsBox ~= nil and views.savingsBox.SetText then
		local focused = views.savingsBox.HasFocus and views.savingsBox:HasFocus() == true
		if focused ~= true then
			views.savingsBox:SetText(tostring(model.savingsGold or 100))
		end
	end
end

function Overview.RefreshChrome()
	if Overview.views == nil then
		return
	end
	local model = Overview.Model()
	local views = Overview.views
	if views.sessionChipFrame ~= nil then
		Theme.PaintStatusPill(views.sessionChipFrame, "live", "Session " .. (model.sessionLabel or "0m"))
	else
		SetText(views.sessionChip, "Session " .. (model.sessionLabel or "0m"))
	end
	SetText(views.characterChip, model.characterChip)
	PaintAges(views, model)
end

function Overview.Refresh()
	if Overview.views == nil then
		return
	end
	local model = Overview.Model()
	local views = Overview.views
	if views.sessionChipFrame ~= nil then
		Theme.PaintStatusPill(views.sessionChipFrame, "live", "Session " .. (model.sessionLabel or "0m"))
	else
		SetText(views.sessionChip, "Session " .. (model.sessionLabel or "0m"))
	end
	SetText(views.characterChip, model.characterChip)
	PaintMoney(views.netWorth, model.totalIncomplete and nil or model.total, { missing = "incomplete" })
	Theme.SetColor(views.netWorthNote, Theme.MUTED)
	if model.netWorthChangeUnavailable or model.totalIncomplete then
		PaintMoney(views.netWorthDelta, nil, { missing = "" })
		SetText(views.netWorthNote, "")
	else
		PaintMoney(views.netWorthDelta, model.netWorthChange or 0, { signed = true, hideCopper = true })
		SetText(views.netWorthNote, "session")
	end
	if views.netWorthNote ~= nil and views.netWorthDelta ~= nil then
		local anchor = views.netWorthDelta.tail or views.netWorthDelta.gold
		views.netWorthNote:ClearAllPoints()
		if anchor ~= nil and (views.netWorthDelta.plain or "") ~= "" then
			views.netWorthNote:SetPoint("LEFT", anchor, "RIGHT", 5, 0)
		else
			views.netWorthNote:SetPoint("TOPLEFT", views.hero, "TOPLEFT", 14, -46)
		end
	end
	PaintMoney(views.cashChange, model.netCashCopper, { signed = true, hideCopper = true, missing = "—" })
	if type(model.goldPerHourCopper) == "number" then
		PaintMoney(views.goldHour, model.goldPerHourCopper, { signed = true, hideCopper = true })
		SetText(views.goldHourSuffix, "/hr")
		local tail = views.goldHour.tail or views.goldHour.gold
		views.goldHourSuffix:ClearAllPoints()
		if tail ~= nil then
			views.goldHourSuffix:SetPoint("LEFT", tail, "RIGHT", 2, 0)
		end
	else
		PaintMoney(views.goldHour, nil, { missing = "—" })
		SetText(views.goldHourSuffix, "")
	end
	PaintBreakdown(views, model)
	PaintAges(views, model)
	if views.coverage then
		SetText(views.coverage, "")
	end
	Overview.PaintChart()
	Theme.SetShown(views.hero, true)
	local i = 1
	while views.standard ~= nil and i <= #views.standard do
		Theme.SetShown(views.standard[i], Overview.detail ~= true)
		i = i + 1
	end
	Theme.SetShown(views.sessionTable, Overview.detail == true)
	PaintHome(views, model)
end

local function UiTable()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	if type(HuckDB.ui) ~= "table" then
		HuckDB.ui = {}
	end
	return HuckDB.ui
end

local function LoadChartPrefs()
	if HuckShots ~= nil and HuckShots.IsRunning() == true then
		return
	end
	local ui = UiTable()
	if ui.chartNetWorth == false then
		Overview.showNetWorth = false
	else
		Overview.showNetWorth = true
	end
	if ui.chartGold == false then
		Overview.showGold = false
	else
		Overview.showGold = true
	end
	if ui.chartRange == "7d" or ui.chartRange == "all" or ui.chartRange == "session" then
		Overview.chartRange = ui.chartRange
	elseif ui.chartRange == "last3" then
		Overview.chartRange = "7d"
	else
		Overview.chartRange = "all"
	end
end

local function SaveChartPrefs()
	if HuckShots ~= nil and HuckShots.IsRunning() == true then
		return
	end
	local ui = UiTable()
	ui.chartNetWorth = Overview.showNetWorth == true
	ui.chartGold = Overview.showGold == true
	ui.chartRange = Overview.chartRange
end

local function PaintChip(btn, on, onColor)
	Theme.PaintChip(btn, on, onColor)
end

local function SetShown(frame, on)
	if frame == nil then
		return
	end
	if on then
		if frame.Show then
			frame:Show()
		end
	elseif frame.Hide then
		frame:Hide()
	end
end

function Overview.SetSoulboundView(on)
	Overview.soulboundView = on == true
	Overview.Refresh()
end

function Overview.SetChartRange(range)
	if range == "last3" then
		range = "7d"
	elseif range ~= "session" and range ~= "7d" and range ~= "all" then
		range = "all"
	end
	Overview.chartRange = range
	SaveChartPrefs()
	Overview.Refresh()
end

function Overview.ToggleChartLine(kind)
	if kind == "netWorth" then
		Overview.showNetWorth = not Overview.showNetWorth
	elseif kind == "gold" then
		Overview.showGold = not Overview.showGold
	end
	SaveChartPrefs()
	Overview.Refresh()
end

function Overview.SetDetail(on)
	Overview.detail = on == true
	Overview.Refresh()
end

function Overview.ResetView()
	Overview.soulboundView = false
	Overview.detail = false
	Overview._previewMaxLevel = nil
	LoadChartPrefs()
end

function Overview.SessionNetDelta(samples, sessionId)
	if type(samples) ~= "table" or type(sessionId) ~= "string" then
		return nil
	end
	local first
	local last
	local i = 1
	while i <= #samples do
		local row = samples[i]
		if type(row) == "table" and row.sessionId == sessionId and type(row.netWorthCopper) == "number" then
			if first == nil then
				first = row.netWorthCopper
			end
			last = row.netWorthCopper
		end
		i = i + 1
	end
	if type(first) == "number" and type(last) == "number" then
		return last - first
	end
	return nil
end

function Overview.WithLiveTail(source, open, model)
	if
		type(source) ~= "table"
		or type(open) ~= "table"
		or type(model) ~= "table"
		or type(open.sessionId) ~= "string"
		or type(open.observedAt) ~= "string"
		or model.sessionId ~= open.sessionId
		or type(model.moneyCopper) ~= "number"
	then
		return source
	end
	local rows = {}
	local n = 1
	while n <= #source do
		rows[n] = source[n]
		n = n + 1
	end
	local tail = {
		sessionId = open.sessionId,
		generation = open.generation,
		observedAt = open.observedAt,
		sequence = (open.sequence or 0) + 0.5,
		moneyCopper = model.moneyCopper,
		role = "live",
	}
	if model.totalIncomplete ~= true and type(model.total) == "number" and type(model.itemsValue) == "number" then
		tail.itemsValue = model.itemsValue
		tail.netWorthCopper = model.total
	end
	rows[#rows + 1] = tail
	return rows
end

function Overview.PaintChart()
	local views = Overview.views
	if views == nil or HuckChart == nil then
		return
	end
	LoadChartPrefs()
	local bundle = { samples = {}, summaries = {}, retainedCount = 0 }
	if DemoActive() and HuckShots.ViewChartBundle ~= nil then
		local demoBundle = HuckShots.ViewChartBundle()
		if type(demoBundle) == "table" then
			bundle = demoBundle
		end
	elseif HuckTelemetry ~= nil and HuckTelemetry.ChartBundle ~= nil then
		bundle = HuckTelemetry.ChartBundle()
	end
	local source = bundle.samples
	if Overview.chartRange == "all" or Overview.chartRange == "7d" then
		if type(bundle.longRange) == "table" and #bundle.longRange > 0 then
			source = bundle.longRange
		end
	elseif type(source) ~= "table" or #source < 2 then
		if type(bundle.longRange) == "table" and #bundle.longRange > 0 then
			source = bundle.longRange
		end
	end
	if DemoActive() ~= true then
		source = Overview.WithLiveTail(source, bundle.active, Overview.lastModel)
	end
	local selected = HuckChart.Select(source, bundle.summaries, bundle.active, Overview.chartRange)
	PaintChip(views.lineNet, Overview.showNetWorth == true, NET_LINE)
	PaintChip(views.lineGold, Overview.showGold == true, GOLD_LINE)
	if views.rangeSeg ~= nil then
		views.rangeSeg:SetSelected(Overview.chartRange, true)
	end
	local detail = Overview.detail == true
	SetShown(views.backBtn, detail)
	SetShown(views.detailTitle, detail)
	SetShown(views.sessionTable, detail)
	if views.heroTitle then
		if detail then
			SetText(views.heroTitle, "")
		else
			SetText(views.heroTitle, "NET WORTH")
		end
	end
	SetShown(views.netWorth.prefix, not detail)
	SetShown(views.netWorth.gold, not detail)
	SetShown(views.netWorth.goldCoin, not detail and views.netWorth.goldCoin:IsShown())
	SetShown(views.netWorth.silver, not detail and views.netWorth.silver:IsShown())
	SetShown(views.netWorth.silverCoin, not detail and views.netWorth.silverCoin:IsShown())
	SetShown(views.netWorth.copperFs, not detail and views.netWorth.copperFs:IsShown())
	SetShown(views.netWorth.copperCoin, not detail and views.netWorth.copperCoin:IsShown())
	SetShown(views.heroSubGroup, not detail)
	local i = 1
	while i <= #views.standard do
		SetShown(views.standard[i], not detail)
		i = i + 1
	end
	local showStrip = Overview.lastModel ~= nil and Overview.lastModel.showLevellingStrip == true
	if views.hero ~= nil then
		views.hero:ClearAllPoints()
		if detail then
			views.hero:SetPoint("TOPLEFT", views.root, "TOPLEFT", 16, -12)
			views.hero:SetSize(556, 292)
		elseif showStrip then
			views.hero:SetPoint("TOPLEFT", views.root, "TOPLEFT", 16, -94)
			views.hero:SetSize(556, 194)
		else
			views.hero:SetPoint("TOPLEFT", views.root, "TOPLEFT", 16, -12)
			views.hero:SetSize(556, 276)
		end
	end
	if HuckChart.Layout ~= nil and HuckChart.views ~= nil then
		if detail then
			HuckChart.Layout(HuckChart.views, 12, -46, 532, 236)
		elseif showStrip then
			HuckChart.Layout(HuckChart.views, 12, -62, 532, 126)
		else
			HuckChart.Layout(HuckChart.views, 12, -62, 532, 208)
		end
	end
	HuckChart.Paint({
		selected = selected.rows,
		sessionIds = selected.sessionIds,
		range = Overview.chartRange,
		showNetWorth = Overview.showNetWorth,
		showGold = Overview.showGold,
		retainedCount = bundle.retainedCount,
		active = bundle.active,
	})
	if views.sessionRows ~= nil then
		local rows = {}
		if type(bundle.active) == "table" then
			rows[#rows + 1] = bundle.active
		end
		if type(bundle.summaries) == "table" then
			local s = #bundle.summaries
			while s >= 1 and #rows < 4 do
				rows[#rows + 1] = bundle.summaries[s]
				s = s - 1
			end
		end
		local r = 1
		while r <= #views.sessionRows do
			local slot = views.sessionRows[r]
			local row = rows[r]
			if type(row) == "table" and detail then
				local name = row.sessionId or ""
				if r == 1 and bundle.active ~= nil and row.sessionId == bundle.active.sessionId then
					name = name .. "  now"
				end
				SetText(slot.name, name)
				SetText(slot.length, FormatDuration(row.sessionSeconds))
				PaintMoney(slot.cash, row.netCashCopper, { signed = true, hideCopper = true, missing = "—" })
				local netDelta = Overview.SessionNetDelta(bundle.samples, row.sessionId)
				PaintMoney(slot.net, netDelta, { signed = true, hideCopper = true, missing = "—" })
				if type(row.goldPerHourCopper) == "number" then
					PaintMoney(slot.rate, row.goldPerHourCopper, { signed = true, hideCopper = true })
				else
					PaintMoney(slot.rate, nil, { missing = "—" })
				end
				SetShown(slot.parent, true)
			else
				SetShown(slot.parent, false)
			end
			r = r + 1
		end
	end
end

local function BuildLevelStrip(parent, views)
	local strip = Theme.Card(parent, 16, -12, 556, 74)
	views.levelStrip = strip

	views.levelText = Theme.Label(strip, "title", 13, Theme.ACCENT)
	views.levelText:SetPoint("TOPLEFT", strip, "TOPLEFT", 14, -6)
	SetText(views.levelText, "Lv —")
	views.xpText = Theme.Text(strip, "body", 11, Theme.TEXT_SECONDARY, 190)
	views.xpText:SetPoint("TOPLEFT", strip, "TOPLEFT", 66, -7)
	SetText(views.xpText, "")
	views.restedText = Theme.Text(strip, "body", 11, Theme.INFO, 135)
	views.restedText:SetPoint("TOPLEFT", strip, "TOPLEFT", 262, -7)
	SetText(views.restedText, "Rested unknown")
	views.etaText = Theme.Text(strip, "body", 11, Theme.TEXT, 130)
	views.etaText:SetPoint("TOPRIGHT", strip, "TOPRIGHT", -14, -7)
	if views.etaText.SetJustifyH then
		views.etaText:SetJustifyH("RIGHT")
	end
	SetText(views.etaText, "ETA unavailable")

	views.xpBar = Theme.ProgressBar(strip, 528, 6, {
		primaryColor = Theme.XP_FILL,
		secondaryColor = Theme.RESTED_FILL,
	})
	views.xpBar:SetPoint("TOPLEFT", strip, "TOPLEFT", 14, -24)

	local savingsTitle = Theme.Label(strip, "title", 10, Theme.ACCENT)
	savingsTitle:SetPoint("TOPLEFT", strip, "TOPLEFT", 14, -36)
	SetText(savingsTitle, "MOUNT FUND")
	views.savingsWallet = Theme.Money(strip, { size = 8, fontSize = 11, withCopper = false })
	Theme.PlaceMoney(views.savingsWallet, strip, "TOPLEFT", 98, -42)
	views.savingsNote = Theme.Text(strip, "body", 10, Theme.TEXT_SECONDARY, 195)
	views.savingsNote:SetPoint("TOPLEFT", strip, "TOPLEFT", 176, -37)
	SetText(views.savingsNote, "Goal 100g")

	local savingsReset = Theme.Button(strip, "Reset", {
		variant = "secondary",
		width = 48,
		height = 20,
		fontSize = 10,
		onClick = function()
			if HuckCapture ~= nil then
				HuckCapture.ResetSavingsGoal()
			end
			SetText(views.savingsFeedback, "Reset to default mount goal.")
			Theme.SetColor(views.savingsFeedback, Theme.MUTED)
			Overview.Refresh()
		end,
	})
	savingsReset:SetPoint("TOPRIGHT", strip, "TOPRIGHT", -14, -33)
	views.savingsReset = savingsReset

	local function SubmitSavingsGoal()
		local raw = views.savingsBox and views.savingsBox.GetText and (views.savingsBox:GetText() or "") or ""
		local trimmed = string.match(raw, "^%s*(.-)%s*$") or ""
		local gold = tonumber(trimmed)
		if type(gold) ~= "number" or gold <= 0 or math.floor(gold) ~= gold then
			SetText(views.savingsFeedback, "Whole gold greater than 0.")
			Theme.SetColor(views.savingsFeedback, Theme.NEGATIVE)
			return
		end
		if HuckCapture ~= nil then
			HuckCapture.SetSavingsGoalGold(gold)
		end
		SetText(views.savingsFeedback, "Mount goal saved: " .. tostring(gold) .. "g.")
		Theme.SetColor(views.savingsFeedback, Theme.POSITIVE)
		Overview.Refresh()
	end

	local savingsSet = Theme.Button(strip, "Set", {
		variant = "primary",
		width = 38,
		height = 20,
		fontSize = 10,
		onClick = SubmitSavingsGoal,
	})
	savingsSet:SetPoint("RIGHT", savingsReset, "LEFT", -4, 0)
	views.savingsSet = savingsSet

	local savingsBox = CreateFrame("EditBox", nil, strip)
	savingsBox:SetPoint("RIGHT", savingsSet, "LEFT", -4, 0)
	savingsBox:SetSize(60, 20)
	Theme.TextInput(savingsBox, { size = 10, onEnter = SubmitSavingsGoal })
	if savingsBox.SetMaxLetters then
		savingsBox:SetMaxLetters(6)
	end
	if savingsBox.SetText then
		savingsBox:SetText("100")
	end
	views.savingsBox = savingsBox

	views.savingsBar = Theme.ProgressBar(strip, 332, 5, { primaryColor = Theme.ACCENT })
	views.savingsBar:SetPoint("TOPLEFT", strip, "TOPLEFT", 14, -58)

	views.savingsFeedback = Theme.Text(strip, "body", 10, Theme.MUTED, 184)
	views.savingsFeedback:SetPoint("TOPRIGHT", strip, "TOPRIGHT", -14, -55)
	if views.savingsFeedback.SetJustifyH then
		views.savingsFeedback:SetJustifyH("RIGHT")
	end
	SetText(views.savingsFeedback, "")
	Theme.SetShown(strip, false)
end

local function BuildNetWorthCard(parent, views)
	local hero = Theme.Card(parent, 16, -94, 556, 194)
	views.hero = hero

	local back = Theme.Button(hero, "< Overview", {
		variant = "secondary",
		width = 88,
		height = 22,
		fontSize = 11,
		onClick = function()
			Overview.SetDetail(false)
		end,
	})
	back:SetPoint("TOPLEFT", hero, "TOPLEFT", 12, -8)
	back:Hide()
	views.backBtn = back

	local detailTitle = Theme.Label(hero, "body", 12, Theme.TEXT)
	detailTitle:SetPoint("LEFT", back, "RIGHT", 10, 0)
	SetText(detailTitle, "Net worth and gold over time")
	detailTitle:Hide()
	views.detailTitle = detailTitle

	local heroTitle = Theme.Label(hero, "title", 10, Theme.ACCENT)
	heroTitle:SetPoint("TOPLEFT", hero, "TOPLEFT", 14, -8)
	SetText(heroTitle, "NET WORTH")
	views.heroTitle = heroTitle

	views.netWorth = Theme.Money(hero, { size = 11, fontSize = 16, withCopper = true })
	Theme.PlaceMoney(views.netWorth, hero, "TOPLEFT", 14, -31)

	local sub = CreateFrame("Frame", nil, hero)
	sub:SetPoint("TOPLEFT", hero, "TOPLEFT", 0, 0)
	sub:SetSize(400, 62)
	views.heroSubGroup = sub

	views.netWorthDelta = Theme.Money(sub, { size = 8, fontSize = 11, withCopper = false })
	Theme.PlaceMoney(views.netWorthDelta, hero, "TOPLEFT", 14, -51)
	views.netWorthNote = Theme.Label(sub, "body", 10, Theme.MUTED)
	views.netWorthNote:SetPoint("TOPLEFT", hero, "TOPLEFT", 100, -45)

	views.cashLabel = Theme.Label(sub, "body", 10, Theme.MUTED)
	views.cashLabel:SetPoint("TOPLEFT", hero, "TOPLEFT", 174, -45)
	SetText(views.cashLabel, "Cash")
	views.cashChange = Theme.Money(sub, { size = 8, fontSize = 11, withCopper = false })
	Theme.PlaceMoney(views.cashChange, hero, "TOPLEFT", 204, -51)

	views.goldHour = Theme.Money(sub, { size = 8, fontSize = 11, withCopper = false })
	Theme.PlaceMoney(views.goldHour, hero, "TOPLEFT", 300, -51)
	views.goldHourSuffix = Theme.Label(sub, "body", 10, Theme.MUTED)
	views.goldHourSuffix:SetPoint("LEFT", views.goldHour.gold, "RIGHT", 2, 0)

	views.lineGold = Theme.Button(hero, "Gold", {
		variant = "secondary",
		width = 58,
		height = 20,
		fontSize = 10,
		onClick = function()
			Overview.ToggleChartLine("gold")
		end,
	})
	views.lineGold:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -12, -7)
	views.lineNet = Theme.Button(hero, "Net worth", {
		variant = "secondary",
		width = 74,
		height = 20,
		fontSize = 10,
		onClick = function()
			Overview.ToggleChartLine("netWorth")
		end,
	})
	views.lineNet:SetPoint("RIGHT", views.lineGold, "LEFT", -5, 0)

	views.rangeSeg = Theme.SegmentedControl(hero, {
		{ id = "session", label = "Session", width = 56 },
		{ id = "7d", label = "7d", width = 36 },
		{ id = "all", label = "All", width = 36 },
	}, {
		height = 20,
		selected = "all",
		onChange = function(id)
			Overview.SetChartRange(id)
		end,
	})
	views.rangeSeg:SetPoint("TOPRIGHT", hero, "TOPRIGHT", -12, -31)
	views.rangeSession = views.rangeSeg.byId.session
	views.range7d = views.rangeSeg.byId["7d"]
	views.rangeAll = views.rangeSeg.byId.all

	if HuckChart ~= nil then
		HuckChart.Build(hero)
		local plot = HuckChart.views and HuckChart.views.plot
		if plot ~= nil then
			if plot.EnableMouse then
				plot:EnableMouse(true)
			end
			plot:SetScript("OnMouseUp", function()
				if Overview.detail ~= true then
					Overview.SetDetail(true)
				end
			end)
		end
	end

	Theme.Hover(hero, "Net worth", {
		"Estimate from cash plus bags, bank and gear.",
		"Session change includes price moves, not earnings.",
		"Missing cash makes the total incomplete.",
		function()
			return RateTooltip(Overview.lastModel and Overview.lastModel.goldRateReason)
		end,
	})
end

local function BuildBreakdownCard(parent, views)
	local br = Theme.Card(parent, 16, -296, 556, 112)
	views.breakdownCard = br
	views.standard[#views.standard + 1] = br
	local brTitle = Theme.Label(br, "title", 10, Theme.ACCENT)
	brTitle:SetPoint("TOPLEFT", br, "TOPLEFT", 14, -7)
	SetText(brTitle, "VALUE BREAKDOWN")
	views.brTitle = brTitle
	local brHint = Theme.Label(br, "body", 10, Theme.MUTED)
	brHint:SetPoint("LEFT", brTitle, "RIGHT", 8, 0)
	SetText(brHint, "")
	views.brHint = brHint
	views.soulboundBtn = Theme.Button(br, "Soulbound view", {
		variant = "secondary",
		width = 112,
		height = 20,
		fontSize = 10,
		onClick = function()
			Overview.SetSoulboundView(not Overview.soulboundView)
		end,
	})
	views.soulboundBtn:SetPoint("TOPRIGHT", br, "TOPRIGHT", -14, -5)

	views.bar = CreateFrame("Frame", nil, br)
	views.bar:SetPoint("TOPLEFT", br, "TOPLEFT", 14, -30)
	views.bar:SetSize(528, 8)
	views.barWidth = 528
	views.barSegs = {}
	local barCols = { CASH_COL, BAGS_COL, BANK_COL, GEAR_COL }
	local bi = 1
	while bi <= 4 do
		local seg = views.bar:CreateTexture(nil, "ARTWORK")
		seg:SetHeight(8)
		Theme.SetFill(seg, barCols[bi], 1)
		views.barSegs[bi] = seg
		bi = bi + 1
	end
	local function Col(x, labelText, color)
		local dot = Theme.Dot(br, 8, color)
		dot:SetPoint("TOPLEFT", br, "TOPLEFT", x, -44)
		local title = Theme.Label(br, "body", 11, Theme.TEXT)
		title:SetPoint("LEFT", dot, "RIGHT", 5, 0)
		SetText(title, labelText)
		local pct = Theme.Label(br, "number", 10, Theme.MUTED)
		pct:SetPoint("LEFT", title, "RIGHT", 5, 0)
		local money = Theme.Money(br, { size = 8, fontSize = 11, withCopper = false })
		Theme.PlaceMoney(money, br, "TOPLEFT", x, -64)
		local age = Theme.Text(br, "body", 10, Theme.MUTED, 122)
		age:SetPoint("TOPLEFT", br, "TOPLEFT", x, -74)
		return pct, money, age
	end
	views.cashPct, views.cashMoney, views.cashAge = Col(14, "Cash", CASH_COL)
	views.bagsPct, views.bagsMoney, views.bagsAge = Col(148, "Bags", BAGS_COL)
	views.bankPct, views.bankMoney, views.bankAge = Col(282, "Bank", BANK_COL)
	views.gearPct, views.gearMoney, views.gearAge = Col(416, "Gear", GEAR_COL)

	local boundRule = Theme.Hairline(br, Theme.BORDER_SUBTLE)
	boundRule:SetPoint("TOPLEFT", br, "TOPLEFT", 14, -90)
	boundRule:SetSize(528, 1)
	local boundTitle = Theme.Label(br, "body", 10, Theme.TEXT_SECONDARY)
	boundTitle:SetPoint("TOPLEFT", br, "TOPLEFT", 14, -95)
	SetText(boundTitle, "Soulbound subtotal")
	views.boundMoney = Theme.Money(br, { size = 8, fontSize = 10, withCopper = false })
	Theme.PlaceMoney(views.boundMoney, br, "TOPLEFT", 126, -101)
	views.boundNote = Theme.Label(br, "body", 10, Theme.MUTED)
	views.boundNote:SetPoint("LEFT", br, "TOPLEFT", 210, -101)

	Theme.Hover(br, "Value breakdown", {
		"Cash + bags + bank + gear = net worth.",
		"Soulbound value is already inside those buckets and is not added again.",
		"Bound items use vendor prices.",
	})
end

local function BuildProfessionsCard(parent, views)
	local profCard = Theme.Card(parent, 16, -416, 556, 78)
	views.profCard = profCard
	views.standard[#views.standard + 1] = profCard
	local profTitle = Theme.Label(profCard, "title", 10, Theme.ACCENT)
	profTitle:SetPoint("TOPLEFT", profCard, "TOPLEFT", 14, -7)
	SetText(profTitle, "PROFESSIONS")
	views.profRows = {}
	local pr = 1
	while pr <= 4 do
		local col = (pr - 1) % 2
		local rIdx = math.floor((pr - 1) / 2)
		local row = CreateFrame("Frame", nil, profCard)
		row:SetPoint("TOPLEFT", profCard, "TOPLEFT", 14 + (col * 270), -22 - (rIdx * 25))
		row:SetSize(258, 22)
		local slot = { parent = row }
		slot.name = Theme.Text(row, "body", 11, Theme.TEXT, 152)
		slot.name:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
		slot.rank = Theme.Label(row, "number", 11, Theme.TEXT_SECONDARY)
		slot.rank:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
		if slot.rank.SetJustifyH then
			slot.rank:SetJustifyH("RIGHT")
		end
		slot.bar = Theme.ProgressBar(row, 258, 5, { primaryColor = Theme.INFO })
		slot.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -14)
		views.profRows[pr] = slot
		pr = pr + 1
	end
	views.profEmpty = Theme.Label(profCard, "body", 11, Theme.MUTED)
	views.profEmpty:SetPoint("TOPLEFT", profCard, "TOPLEFT", 14, -34)
	SetText(views.profEmpty, "No professions recorded yet.")
	Theme.SetShown(views.profEmpty, false)
end

local function BuildSessionTable(parent, views)
	local tableCard = Theme.Card(parent, 16, -314, 556, 180)
	views.sessionTable = tableCard
	local headers = {
		{ "SESSION", 14 },
		{ "LENGTH", 142 },
		{ "CASH", 224 },
		{ "NET WORTH", 328 },
		{ "GOLD / HR", 442 },
	}
	local hi = 1
	while hi <= #headers do
		local fs = Theme.Label(tableCard, "title", 10, Theme.MUTED)
		fs:SetPoint("TOPLEFT", tableCard, "TOPLEFT", headers[hi][2], -10)
		SetText(fs, headers[hi][1])
		hi = hi + 1
	end
	views.sessionRows = {}
	local sr = 1
	while sr <= 4 do
		local row = CreateFrame("Frame", nil, tableCard)
		row:SetPoint("TOPLEFT", tableCard, "TOPLEFT", 14, -22 - (sr * 30))
		row:SetSize(528, 24)
		local slot = { parent = row }
		slot.name = Theme.Text(row, "body", 11, Theme.TEXT, 122)
		slot.name:SetPoint("LEFT", row, "LEFT", 0, 0)
		slot.length = Theme.Text(row, "body", 11, Theme.MUTED, 76)
		slot.length:SetPoint("LEFT", row, "LEFT", 128, 0)
		slot.cash = Theme.Money(row, { size = 7, fontSize = 11, withCopper = false })
		Theme.PlaceMoney(slot.cash, row, "LEFT", 210, 0)
		slot.net = Theme.Money(row, { size = 7, fontSize = 11, withCopper = false })
		Theme.PlaceMoney(slot.net, row, "LEFT", 314, 0)
		slot.rate = Theme.Money(row, { size = 7, fontSize = 11, withCopper = false })
		Theme.PlaceMoney(slot.rate, row, "LEFT", 428, 0)
		views.sessionRows[sr] = slot
		sr = sr + 1
	end
	tableCard:Hide()
end

local function BuildActionsCard(parent, views)
	local actionsCard = Theme.Card(parent, 584, -12, 356, 236)
	views.actionsCard = actionsCard
	local actTitle = Theme.Label(actionsCard, "title", 11, Theme.ACCENT)
	actTitle:SetPoint("TOPLEFT", actionsCard, "TOPLEFT", 12, -10)
	SetText(actTitle, "DO NEXT")
	views.adviceState = Theme.Text(actionsCard, "body", 10, Theme.MUTED, 136)
	views.adviceState:SetPoint("TOPLEFT", actionsCard, "TOPLEFT", 74, -11)
	SetText(views.adviceState, "")

	views.adviceLink = Theme.Button(actionsCard, "Open Advice ->", {
		variant = "secondary",
		width = 122,
		height = 22,
		fontSize = 10,
		onClick = function()
			if HuckDashboard ~= nil and HuckDashboard.SelectTab ~= nil then
				HuckDashboard.SelectTab("advice")
			end
		end,
	})
	views.adviceLink:SetPoint("TOPRIGHT", actionsCard, "TOPRIGHT", -12, -7)

	views.actionRows = {}
	local ar = 1
	while ar <= 4 do
		local row = Theme.ActionRow(actionsCard, 332, 44, { alt = (ar % 2) == 0 })
		row:SetPoint("TOPLEFT", actionsCard, "TOPLEFT", 12, -36 - ((ar - 1) * 48))
		local slot = { parent = row }
		slot.icon = Theme.ItemIcon(row, 22)
		slot.icon.frame:SetPoint("LEFT", row, "LEFT", 10, 0)
		slot.name = Theme.Text(row, "body", 11, Theme.TEXT, 192)
		slot.name:SetPoint("TOPLEFT", row, "TOPLEFT", 40, -5)
		slot.gain = Theme.Money(row, { size = 8, fontSize = 11, withCopper = false })
		Theme.PlaceMoneyRight(slot.gain, row, "RIGHT", -10, 7)
		slot.verdictBadge = Theme.VerdictBadge(row, { width = 74, height = 18, fontSize = 10 })
		slot.verdictBadge:SetPoint("TOPLEFT", row, "TOPLEFT", 40, -22)
		slot.verdict = slot.verdictBadge.label
		slot.meta = Theme.Text(row, "body", 10, Theme.MUTED, 148)
		slot.meta:SetPoint("LEFT", slot.verdictBadge, "RIGHT", 8, 0)
		row:SetScript("OnClick", function()
			if HuckAdvice ~= nil and type(HuckAdvice.SelectItem) == "function" and slot.boundItem ~= nil then
				HuckAdvice.SelectItem(slot.boundItem)
			end
			if HuckDashboard ~= nil and HuckDashboard.SelectTab ~= nil then
				HuckDashboard.SelectTab("advice")
			end
		end)
		views.actionRows[ar] = slot
		ar = ar + 1
	end
	views.actionsEmpty = Theme.Label(actionsCard, "body", 12, Theme.MUTED)
	views.actionsEmpty:SetPoint("CENTER", actionsCard, "CENTER", 0, -10)
	if views.actionsEmpty.SetJustifyH then
		views.actionsEmpty:SetJustifyH("CENTER")
	end
	SetText(views.actionsEmpty, "No bag or bank actions right now.")
	Theme.SetShown(views.actionsEmpty, false)
end

local function BuildRecentLedgerCard(parent, views)
	local ledgerCard = Theme.Card(parent, 584, -258, 356, 236)
	views.ledgerCard = ledgerCard
	local ledgerTitle = Theme.Label(ledgerCard, "title", 11, Theme.ACCENT)
	ledgerTitle:SetPoint("TOPLEFT", ledgerCard, "TOPLEFT", 12, -10)
	SetText(ledgerTitle, "RECENT LEDGER")

	views.ledgerLink = Theme.Button(ledgerCard, "Open Ledger ->", {
		variant = "secondary",
		width = 112,
		height = 22,
		fontSize = 10,
		onClick = function()
			if HuckDashboard ~= nil and HuckDashboard.SelectTab ~= nil then
				HuckDashboard.SelectTab("ledger")
			end
		end,
	})
	views.ledgerLink:SetPoint("TOPRIGHT", ledgerCard, "TOPRIGHT", -12, -7)

	views.ledgerSummary = Theme.Text(ledgerCard, "body", 10, Theme.MUTED, 332)
	views.ledgerSummary:SetPoint("TOPLEFT", ledgerCard, "TOPLEFT", 12, -33)
	SetText(views.ledgerSummary, "Session cash ledger")

	local rule = Theme.Hairline(ledgerCard, Theme.BORDER_SUBTLE)
	rule:SetPoint("TOPLEFT", ledgerCard, "TOPLEFT", 12, -49)
	rule:SetSize(332, 1)

	views.ledgerRows = {}
	local lr = 1
	while lr <= 5 do
		local row = Theme.ActionRow(ledgerCard, 332, 30, { alt = (lr % 2) == 0 })
		row:SetPoint("TOPLEFT", ledgerCard, "TOPLEFT", 12, -55 - ((lr - 1) * 34))
		local slot = { parent = row }
		slot.clock = Theme.Text(row, "number", 10, Theme.MUTED, 36)
		slot.clock:SetPoint("LEFT", row, "LEFT", 8, 0)
		slot.source = Theme.Text(row, "body", 11, Theme.TEXT, 74)
		slot.source:SetPoint("LEFT", row, "LEFT", 48, 0)
		slot.evidence = Theme.Text(row, "body", 10, Theme.MUTED, 134)
		slot.evidence:SetPoint("LEFT", row, "LEFT", 126, 0)
		slot.amount = Theme.Money(row, { size = 8, fontSize = 11, withCopper = false })
		Theme.PlaceMoneyRight(slot.amount, row, "RIGHT", -8, 0)
		row:SetScript("OnClick", function()
			if HuckDashboard ~= nil and HuckDashboard.SelectTab ~= nil then
				HuckDashboard.SelectTab("ledger")
			end
		end)
		views.ledgerRows[lr] = slot
		lr = lr + 1
	end
	views.ledgerEmpty = Theme.Label(ledgerCard, "body", 11, Theme.MUTED)
	views.ledgerEmpty:SetPoint("CENTER", ledgerCard, "CENTER", 0, -14)
	if views.ledgerEmpty.SetJustifyH then
		views.ledgerEmpty:SetJustifyH("CENTER")
	end
	SetText(views.ledgerEmpty, "No gold moved this session.")
	Theme.SetShown(views.ledgerEmpty, false)
end

local function SyncColumnBeam(views)
	if views == nil or views.columnBeam == nil then
		return
	end
	local cfg = HuckBiomeChrome ~= nil and type(HuckBiomeChrome.GetConfig) == "function" and HuckBiomeChrome.GetConfig() or nil
	if type(cfg) == "table" and type(cfg.railV) == "string" then
		if views.columnBeam.SetTexture then
			views.columnBeam:SetTexture(cfg.railV)
		end
		if views.columnBeam.SetVertexColor then
			views.columnBeam:SetVertexColor(1, 1, 1, 1)
		end
		if views.columnBeam.SetAlpha then
			views.columnBeam:SetAlpha(1)
		end
		Theme.SetShown(views.columnBeam, true)
	else
		Theme.SetShown(views.columnBeam, false)
	end
end

function Overview.Build(parent)
	if Overview.views ~= nil then
		return Overview.views
	end
	local views = { root = parent, standard = {} }
	BuildLevelStrip(parent, views)
	BuildNetWorthCard(parent, views)
	BuildBreakdownCard(parent, views)
	BuildProfessionsCard(parent, views)
	BuildSessionTable(parent, views)
	BuildActionsCard(parent, views)
	BuildRecentLedgerCard(parent, views)

	local columnBeam = parent:CreateTexture(nil, "ARTWORK")
	columnBeam:SetPoint("TOPLEFT", parent, "TOPLEFT", 573, -8)
	columnBeam:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 573, 10)
	columnBeam:SetWidth(10)
	Theme.SetShown(columnBeam, false)
	views.columnBeam = columnBeam

	-- Fallback Data Age pills when built standalone (replaced by Dashboard footer pills via AttachChrome)
	local ageRow = Theme.Row(parent, 6)
	ageRow:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 16, 4)
	views.ageRow = ageRow
	views.ageMoney = ageRow:Add(Theme.StatusPill(parent, "Money live"))
	views.ageInv = ageRow:Add(Theme.StatusPill(parent, "Bags live"))
	views.ageBank = ageRow:Add(Theme.StatusPill(parent, "Bank cached"))
	views.agePrices = ageRow:Add(Theme.StatusPill(parent, "Prices live"))
	ageRow:Layout()
	Theme.SetShown(ageRow, false)
	views.timingCue = Theme.Label(parent, "body", 11, Theme.MUTED)
	views.timingCue:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 16, 1)
	Theme.SetShown(views.timingCue, false)

	Overview.views = views
	SyncColumnBeam(views)
	if Overview.themeBeamBound ~= true and type(Theme.OnThemeChanged) == "function" then
		Overview.themeBeamBound = true
		Theme.OnThemeChanged(function()
			SyncColumnBeam(Overview.views)
		end)
	end
	LoadChartPrefs()
	return views
end

function Overview.AttachChrome(characterChip, sessionChip, coverage, chrome)
	if Overview.views == nil then
		return
	end
	local views = Overview.views
	views.characterChip = characterChip
	views.sessionChip = sessionChip
	if coverage ~= nil then
		views.coverage = coverage
	end
	if type(chrome) == "table" then
		if chrome.sessionChipFrame ~= nil then
			views.sessionChipFrame = chrome.sessionChipFrame
		end
		if chrome.footerAges ~= nil then
			Theme.SetShown(views.ageRow, false)
			Theme.SetShown(views.ageMoney, false)
			Theme.SetShown(views.ageInv, false)
			Theme.SetShown(views.ageBank, false)
			Theme.SetShown(views.agePrices, false)
			views.ageRow = chrome.footerAges
			views.ageMoney = chrome.ageMoney
			views.ageInv = chrome.ageInv
			views.ageBank = chrome.ageBank
			views.agePrices = chrome.agePrices
			Theme.Hover(views.agePrices, "Prices", {
				"Stale means 7 days or older.",
				"Unvalued items are missing prices, not worthless.",
			})
		end
	end
end

Overview.FormatDuration = FormatDuration
Overview.STALE_DAYS = STALE_DAYS

HuckOverview = Overview
