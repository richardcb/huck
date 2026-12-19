local LEDGER_SCHEMA_VERSION = 1
local MAX_TOKEN_LEN = 64
local TOKEN_SEPARATORS = " |-/:\\,;._"
local DETAIL_CAP = 200
local DETAIL_VIEW_ROWS = 11
local DETAIL_ROW_H = 28
local DETAIL_VIEW_H = DETAIL_ROW_H * DETAIL_VIEW_ROWS
local SOURCE_ROW_H = 36
local TABLE_W = 446
local TABLE_PAD = 12
local GRID_W = 422
local COL_SOURCE = 0
local COL_SOURCE_W = 84
local COL_CONF = 88
local COL_CONF_W = 24
local COL_BARS = 118
local COL_BARS_W = 200
local COL_NET = 322
local COL_NET_W = 100
local BAR_CELL_H = 18
local BAR_FILL_H = 12
local AXIS_X = 100
local SOURCE_CARD_H = 382
local DETAIL_TOP = -116
local DETAIL_CARD_W = 466
local DETAIL_CARD_H = 382

local SOURCE_ORDER = {
	"auction",
	"vendor",
	"quest",
	"loot",
	"mail",
	"repair",
	"flight",
	"training",
	"unknown",
}

local Ledger = {
	filter = "session",
	lastModel = nil,
	lastExport = nil,
	views = nil,
	scrollOffset = 0,
}

local Theme = HuckTheme
local TEXT = Theme.TEXT
local MUTED = Theme.MUTED
local GREEN = Theme.POSITIVE
local RED = Theme.NEGATIVE
local IN_BAR = Theme.IN_BAR
local OUT_BAR = Theme.OUT_BAR
local UNKNOWN_BAR = Theme.UNKNOWN_BAR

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
	if fs ~= nil and fs.SetText then
		fs:SetText(text or "")
	end
end

local function SetColor(fs, rgb)
	if fs ~= nil and fs.SetTextColor and type(rgb) == "table" then
		fs:SetTextColor(rgb[1], rgb[2], rgb[3], 1)
	end
end

local function SplitCopper(copper)
	local n = Floor(copper)
	if n == nil then
		return nil
	end
	local neg = n < 0
	if neg then
		n = -n
	end
	return math.floor(n / 10000), math.floor((n % 10000) / 100), n % 100, neg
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

local function ClampScroll(value, minV, maxV)
	if type(value) ~= "number" then
		value = 0
	end
	if type(minV) ~= "number" then
		minV = 0
	end
	if type(maxV) ~= "number" then
		maxV = 0
	end
	if value < minV then
		return minV
	end
	if value > maxV then
		return maxV
	end
	return value
end

local function KnownSource(source)
	if source == "loot" then
		return "loot"
	end
	if source == "vendor_sale" then
		return "vendor_sale"
	end
	if source == "quest" then
		return "quest"
	end
	if source == "auction" then
		return "auction"
	end
	if source == "repair" then
		return "repair"
	end
	if source == "purchase" then
		return "purchase"
	end
	if source == "transfer_refund" then
		return "transfer_refund"
	end
	if source == "flight" then
		return "flight"
	end
	if source == "training" then
		return "training"
	end
	return "unknown"
end

local function SourceGroup(source)
	local known = KnownSource(source)
	if known == "auction" then
		return "auction"
	end
	if known == "vendor_sale" or known == "purchase" then
		return "vendor"
	end
	if known == "quest" then
		return "quest"
	end
	if known == "loot" then
		return "loot"
	end
	if known == "transfer_refund" then
		return "mail"
	end
	if known == "repair" then
		return "repair"
	end
	if known == "flight" then
		return "flight"
	end
	if known == "training" then
		return "training"
	end
	return "unknown"
end

local function SourceLabel(group)
	if group == "auction" then
		return "Auction House"
	end
	if group == "vendor" then
		return "Vendor"
	end
	if group == "quest" then
		return "Quest"
	end
	if group == "loot" then
		return "Loot"
	end
	if group == "mail" then
		return "Mail"
	end
	if group == "repair" then
		return "Repair"
	end
	if group == "flight" then
		return "Flight"
	end
	if group == "training" then
		return "Training"
	end
	return "Unknown"
end

local function ConfidenceRank(confidence)
	if confidence == "high" then
		return 3
	end
	if confidence == "medium" then
		return 2
	end
	if confidence == "low" then
		return 1
	end
	return 0
end

local function KnownConfidence(confidence)
	if confidence == "high" then
		return "high"
	end
	if confidence == "medium" then
		return "medium"
	end
	if confidence == "low" then
		return "low"
	end
	return "unknown"
end

local function ConfidenceLabel(confidence)
	local known = KnownConfidence(confidence)
	if known == "high" then
		return "Verified"
	end
	if known == "medium" or known == "low" then
		return "Likely"
	end
	return "Unknown"
end

local function ConfidenceMark(confidence)
	local known = KnownConfidence(confidence)
	if known == "high" then
		return "Verified"
	end
	if known == "medium" or known == "low" then
		return "~ Likely"
	end
	return "? Unknown"
end

local function KindLabel(kind)
	if kind == "chat_money" then
		return "Looted gold"
	end
	if kind == "merchant_open" then
		return "merchant open"
	end
	if kind == "repair_cost" then
		return "Repaired all"
	end
	if kind == "buyback" then
		return "buyback"
	end
	if kind == "quest_turned_in" then
		return "Quest reward  turn-in"
	end
	if kind == "quest_complete" then
		return "Quest reward"
	end
	if kind == "mail_inbox" then
		return "mailbox"
	end
	if kind == "mail_open" then
		return "mailbox open"
	end
	if kind == "mail_returned" then
		return "mail returned"
	end
	if kind == "mail_cod" then
		return "COD"
	end
	if kind == "auction_house" then
		return "auction house"
	end
	if kind == "auction_invoice" then
		return "AH sale receipt via mailbox"
	end
	if kind == "trade_money" then
		return "trade"
	end
	if kind == "player_money" then
		return "Cash changed"
	end
	if kind == "journalator_taxi" then
		return "Journalator flight"
	end
	if kind == "journalator_training" then
		return "Journalator training"
	end
	if kind == "journalator_repair" then
		return "Journalator repair"
	end
	if kind == "journalator_vendor" then
		return "Journalator vendor"
	end
	return nil
end

local function ClockFromIso(value)
	if type(value) ~= "string" then
		return nil
	end
	if HuckChart ~= nil and HuckChart.FormatClock ~= nil and HuckChart.ParseStamp ~= nil then
		local clock = HuckChart.FormatClock(value, HuckChart.ParseStamp(value), false)
		if type(clock) == "string" and clock ~= "" then
			return clock
		end
	end
	local h, m = string.match(value, "T(%d%d):(%d%d)")
	if h == nil then
		return nil
	end
	return h .. ":" .. m
end

local function EvidenceText(row)
	if type(row) ~= "table" then
		return "Cash changed"
	end
	if row.source == "unknown" and row.gap == true then
		return "Cash changed across a coverage gap"
	end
	local parts = {}
	local kinds = row.evidenceKinds
	if type(kinds) == "table" then
		local i = 1
		while i <= #kinds do
			local label = KindLabel(kinds[i])
			if label ~= nil then
				parts[#parts + 1] = label
			end
			i = i + 1
		end
	end
	if #parts == 0 then
		if KnownSource(row.source) == "unknown" then
			return "Cash changed"
		end
		return SourceLabel(SourceGroup(row.source))
	end
	local text = parts[1]
	local p = 2
	while p <= #parts do
		text = text .. "  " .. parts[p]
		p = p + 1
	end
	return text
end

local function CopyKinds(value)
	local out = {}
	if type(value) ~= "table" then
		return out
	end
	local i = 1
	while i <= #value do
		local kind = HuckIdentity.StoreValue(value[i])
		if type(kind) == "string" then
			out[#out + 1] = kind
		end
		i = i + 1
	end
	return out
end

local function CopyRecord(row)
	if type(row) ~= "table" then
		return nil
	end
	local copper = HuckIdentity.StoreValue(row.copper)
	if type(copper) ~= "number" then
		copper = HuckIdentity.StoreValue(row.ledgerCopper)
	end
	if type(copper) ~= "number" then
		return nil
	end
	copper = Floor(copper)
	if copper == nil then
		return nil
	end
	local source = KnownSource(HuckIdentity.StoreValue(row.source))
	local confidence = KnownConfidence(HuckIdentity.StoreValue(row.confidence))
	return {
		sequence = Floor(HuckIdentity.StoreValue(row.sequence)),
		generation = Floor(HuckIdentity.StoreValue(row.generation)),
		sessionId = HuckIdentity.StoreValue(row.sessionId),
		observedAt = HuckIdentity.StoreValue(row.observedAt),
		copper = copper,
		moneyAfter = Floor(HuckIdentity.StoreValue(row.moneyAfter) or HuckIdentity.StoreValue(row.moneyAfterCopper)),
		source = source,
		confidence = confidence,
		coalesced = row.coalesced == true,
		evidenceCount = Floor(HuckIdentity.StoreValue(row.evidenceCount)),
		evidenceKinds = CopyKinds(row.evidenceKinds),
		windowMs = Floor(HuckIdentity.StoreValue(row.windowMs)),
		moneyEventCount = Floor(HuckIdentity.StoreValue(row.moneyEventCount)),
		gap = row.gap == true,
	}
end

local function RecordKey(row)
	local sessionId = ""
	if type(row.sessionId) == "string" then
		sessionId = row.sessionId
	end
	local generation = "0"
	if type(row.generation) == "number" then
		generation = tostring(row.generation)
	end
	local sequence = "0"
	if type(row.sequence) == "number" then
		sequence = tostring(row.sequence)
	end
	return sessionId .. ":" .. generation .. ":" .. sequence
end

local function SequenceKey(row)
	local sessionId = ""
	if type(row.sessionId) == "string" then
		sessionId = row.sessionId
	end
	local sequence = "0"
	if type(row.sequence) == "number" then
		sequence = tostring(row.sequence)
	end
	return sessionId .. ":" .. sequence
end

local function RememberRow(rows, fullSeen, looseSeen, copy)
	local full = RecordKey(copy)
	local loose = SequenceKey(copy)
	local prev = fullSeen[full]
	if type(prev) ~= "number" then
		prev = looseSeen[loose]
		if type(prev) == "number" then
			local existing = rows[prev]
			if type(existing) == "table" and type(existing.generation) == "number" and type(copy.generation) == "number" then
				prev = nil
			end
		end
	end
	if type(prev) == "number" then
		rows[prev] = copy
		fullSeen[full] = prev
		looseSeen[loose] = prev
		return true
	end
	local idx = #rows + 1
	fullSeen[full] = idx
	looseSeen[loose] = idx
	return false
end

local function ValidContract(ledger)
	if type(ledger) ~= "table" then
		return false
	end
	local version = HuckIdentity.StoreValue(ledger.schemaVersion)
	return type(version) == "number" and version == LEDGER_SCHEMA_VERSION
end

local function LiveCharacter()
	return HuckIdentity.Live()
end

local function SanitizeToken(value)
	if type(value) ~= "string" then
		return ""
	end
	local trimmed = string.match(value, "^%s*(.-)%s*$") or ""
	local out = {}
	local i = 1
	while i <= #trimmed do
		local ch = string.sub(trimmed, i, i)
		if string.match(ch, "%w") then
			out[#out + 1] = ch
		elseif string.find(TOKEN_SEPARATORS, ch, 1, true) then
			out[#out + 1] = "-"
		end
		i = i + 1
	end
	local token = table.concat(out)
	token = string.gsub(token, "^-+", "")
	token = string.gsub(token, "-+$", "")
	if #token > MAX_TOKEN_LEN then
		token = string.sub(token, 1, MAX_TOKEN_LEN)
		token = string.gsub(token, "-+$", "")
	end
	return token
end

local function NeedleMatches(token, realm, name)
	if type(token) ~= "string" or token == "" then
		return false
	end
	if type(name) ~= "string" or name == "" then
		return false
	end
	if type(realm) ~= "string" or realm == "" then
		return false
	end
	local needle = SanitizeToken(realm .. "|" .. name)
	if needle == "" then
		return false
	end
	if token == needle then
		return true
	end
	return string.sub(token, 1, #needle + 1) == needle .. "-"
end

local function TokenMatchesLive(token)
	local live = LiveCharacter()
	local forms = HuckIdentity.RealmForms(live)
	local i = 1
	while i <= #forms do
		if NeedleMatches(token, forms[i], live.name) then
			return true
		end
		i = i + 1
	end
	return false
end

local function RowMatchesLiveCharacter(row)
	if type(row) ~= "table" then
		return false
	end
	local character = row.character
	if type(character) ~= "table" then
		return false
	end
	return TokenMatchesLive(HuckIdentity.StoreValue(character.token))
end

local suppressDemo = false

local function DemoViews()
	if suppressDemo == true then
		return false
	end
	return HuckShots ~= nil and HuckShots.IsDemo() == true
end

local function CurrentSessionId()
	if DemoViews() then
		return HuckShots.ViewSessionId()
	end
	if HuckTelemetry == nil or HuckTelemetry.Peek == nil then
		return nil
	end
	local peek = HuckTelemetry.Peek(LiveCharacter())
	if type(peek) == "table" then
		return HuckIdentity.StoreValue(peek.sessionId)
	end
	return nil
end

local function StreamForLive()
	if DemoViews() then
		return HuckShots.ViewChartBundle()
	end
	if HuckTelemetry == nil or HuckTelemetry.ChartBundle == nil then
		return nil
	end
	return HuckTelemetry.ChartBundle(LiveCharacter())
end

local function ProbeContract()
	if ForeverProbeLedger == nil or ForeverProbeLedger.Snapshot == nil then
		return nil
	end
	if ForeverProbeLedger.IsOptIn ~= nil and ForeverProbeLedger.IsOptIn() ~= true then
		return nil
	end
	local snap = ForeverProbeLedger.Snapshot()
	if ValidContract(snap) and snap.optedIn == true then
		return snap
	end
	return nil
end

function Ledger.Contract()
	if DemoViews() then
		return HuckShots.ViewLedger()
	end
	local latest
	if type(HuckDB) == "table" then
		latest = HuckDB.latest
	end
	if type(latest) == "table" and ValidContract(latest.ledger) then
		return latest.ledger
	end
	return ProbeContract()
end

local function TelemetryLedgerRows()
	if DemoViews() then
		local extra = HuckShots.ViewTelemetryLedger()
		if type(extra) == "table" then
			return extra
		end
		return {}
	end
	local rows = {}
	if type(HuckDB) ~= "table" then
		return rows
	end
	local tel = HuckDB.telemetry
	if type(tel) ~= "table" then
		return rows
	end
	local records = tel.records
	if type(records) ~= "table" then
		return rows
	end
	local i = 1
	while i <= #records do
		local row = records[i]
		if type(row) == "table" and row.role == "ledger" and RowMatchesLiveCharacter(row) then
			rows[#rows + 1] = row
		end
		i = i + 1
	end
	return rows
end

local function EmptyGroups()
	local groups = {}
	local i = 1
	while i <= #SOURCE_ORDER do
		local key = SOURCE_ORDER[i]
		groups[key] = {
			key = key,
			label = SourceLabel(key),
			confidence = "unknown",
			confidenceRank = 4,
			inCopper = 0,
			outCopper = 0,
			netCopper = 0,
			count = 0,
		}
		i = i + 1
	end
	return groups
end

local function SortDetails(rows)
	local i = 1
	while i <= #rows do
		local j = i + 1
		while j <= #rows do
			local a = rows[i]
			local b = rows[j]
			local at = a.observedAt or ""
			local bt = b.observedAt or ""
			local swap = false
			if bt > at then
				swap = true
			elseif bt == at then
				local as = a.sequence or 0
				local bs = b.sequence or 0
				if bs > as then
					swap = true
				end
			end
			if swap then
				rows[i] = b
				rows[j] = a
			end
			j = j + 1
		end
		i = i + 1
	end
end

local MAX_SESSIONS = 30

local function CapSessionIds(ids, checkpoint)
	local out = {}
	local seen = {}
	local function add(id)
		if type(id) ~= "string" or id == "" or seen[id] == true then
			return
		end
		seen[id] = true
		out[#out + 1] = id
	end
	if type(checkpoint) == "table" then
		add(checkpoint.sessionId)
	end
	if type(ids) == "table" then
		local i = 1
		while i <= #ids do
			add(ids[i])
			i = i + 1
		end
	end
	while #out > MAX_SESSIONS do
		table.remove(out)
	end
	return out
end

local function MergeRows(captureRows, telemetryRows)
	local scoped = {}
	local seen = {}
	local seenLoose = {}
	local unscoped = {}
	local unscopedSeen = {}
	local unscopedLoose = {}
	local function take(row)
		local copy = CopyRecord(row)
		if copy == nil then
			return
		end
		if type(copy.sessionId) ~= "string" or copy.sessionId == "" then
			if type(copy.sequence) == "number" then
				if RememberRow(unscoped, unscopedSeen, unscopedLoose, copy) then
					return
				end
			end
			unscoped[#unscoped + 1] = copy
			return
		end
		if type(copy.sequence) == "number" then
			if RememberRow(scoped, seen, seenLoose, copy) then
				return
			end
		end
		scoped[#scoped + 1] = copy
	end
	local function takeAll(list)
		if type(list) ~= "table" then
			return
		end
		local i = 1
		while i <= #list do
			take(list[i])
			i = i + 1
		end
	end
	takeAll(captureRows)
	takeAll(telemetryRows)
	return scoped, unscoped
end

local function PeriodById(periods, sessionId)
	if type(periods) ~= "table" or type(sessionId) ~= "string" then
		return nil
	end
	local i = 1
	while i <= #periods do
		local period = periods[i]
		if type(period) == "table" and period.sessionId == sessionId and period.covered == true then
			return period
		end
		i = i + 1
	end
	return nil
end

local function RowsForSession(rows, sessionId)
	local out = {}
	local i = 1
	while i <= #rows do
		if rows[i].sessionId == sessionId then
			out[#out + 1] = rows[i]
		end
		i = i + 1
	end
	return out
end

local function BlankTotals()
	return {
		incomeCopper = 0,
		spendCopper = 0,
		netCopper = 0,
		attributedCopper = 0,
		unknownCopper = 0,
		unknownSpendCopper = 0,
		gap = false,
		sources = EmptyGroups(),
	}
end

local function ApplyCopper(totals, source, confidence, copper, gap)
	if type(copper) ~= "number" then
		return
	end
	totals.netCopper = totals.netCopper + copper
	if copper > 0 then
		totals.incomeCopper = totals.incomeCopper + copper
	elseif copper < 0 then
		totals.spendCopper = totals.spendCopper + copper
	end
	if source == "unknown" then
		totals.unknownCopper = totals.unknownCopper + copper
		if copper < 0 then
			totals.unknownSpendCopper = totals.unknownSpendCopper + copper
		end
	else
		totals.attributedCopper = totals.attributedCopper + copper
	end
	if gap == true then
		totals.gap = true
	end
	local group = totals.sources[SourceGroup(source)]
	group.count = group.count + 1
	group.netCopper = group.netCopper + copper
	if copper > 0 then
		group.inCopper = group.inCopper + copper
	elseif copper < 0 then
		group.outCopper = group.outCopper + copper
	end
	local rank = ConfidenceRank(confidence)
	if rank < group.confidenceRank then
		group.confidenceRank = rank
		group.confidence = KnownConfidence(confidence)
	end
end

local function ApplyPeriod(totals, period)
	totals.incomeCopper = totals.incomeCopper + (period.incomeCopper or 0)
	totals.spendCopper = totals.spendCopper + (period.spendCopper or 0)
	totals.netCopper = totals.netCopper + (period.netCopper or 0)
	totals.attributedCopper = totals.attributedCopper + (period.attributedCopper or 0)
	totals.unknownCopper = totals.unknownCopper + (period.unknownCopper or 0)
	totals.unknownSpendCopper = totals.unknownSpendCopper + (period.unknownSpendCopper or 0)
	if period.gap == true then
		totals.gap = true
	end
	if type(period.sources) ~= "table" then
		return
	end
	for key, src in pairs(period.sources) do
		local group = totals.sources[key]
		if type(src) == "table" and type(group) == "table" then
			group.inCopper = group.inCopper + (src.inCopper or 0)
			group.outCopper = group.outCopper + (src.outCopper or 0)
			group.netCopper = group.netCopper + (src.netCopper or 0)
			group.count = group.count + (src.count or 0)
			local rank = src.confidenceRank
			if type(rank) ~= "number" then
				rank = ConfidenceRank(src.confidence)
			end
			if rank < group.confidenceRank then
				group.confidenceRank = rank
				group.confidence = KnownConfidence(src.confidence)
			end
		end
	end
end

local function DetailFrom(row)
	return {
		sequence = row.sequence,
		observedAt = row.observedAt,
		clock = ClockFromIso(row.observedAt),
		source = row.source,
		sourceLabel = SourceLabel(SourceGroup(row.source)),
		evidence = EvidenceText(row),
		confidence = KnownConfidence(row.confidence),
		confidenceLabel = ConfidenceLabel(row.confidence),
		copper = row.copper,
		sessionId = row.sessionId,
	}
end

local function CapDetails(picked)
	SortDetails(picked)
	local truncated = false
	while #picked > DETAIL_CAP do
		table.remove(picked)
		truncated = true
	end
	return picked, truncated
end

local function DetailsFor(rows, idSet)
	local picked = {}
	local i = 1
	while i <= #rows do
		local row = rows[i]
		if idSet[row.sessionId] == true then
			picked[#picked + 1] = DetailFrom(row)
		end
		i = i + 1
	end
	return CapDetails(picked)
end

local function LegacyDetails(rows)
	local picked = {}
	local i = 1
	while i <= #rows do
		picked[#picked + 1] = DetailFrom(rows[i])
		i = i + 1
	end
	return CapDetails(picked)
end

local function SourcesFrom(groups)
	local sources = {}
	local g = 1
	while g <= #SOURCE_ORDER do
		local key = SOURCE_ORDER[g]
		local group = groups[key]
		if group.count > 0 or group.netCopper ~= 0 then
			if group.confidenceRank == 4 then
				group.confidence = "unknown"
			end
			sources[#sources + 1] = {
				key = group.key,
				label = group.label,
				confidence = group.confidence,
				confidenceLabel = ConfidenceLabel(group.confidence),
				inCopper = group.inCopper,
				outCopper = group.outCopper,
				netCopper = group.netCopper,
			}
		end
		g = g + 1
	end
	return sources
end

local function CashEndpoint(checkpoint, sessionId)
	if type(checkpoint) ~= "table" or type(sessionId) ~= "string" or checkpoint.sessionId ~= sessionId then
		return "missing"
	end
	if checkpoint.cashBaselineValid ~= true or type(checkpoint.netCashCopper) ~= "number" then
		return "missing"
	end
	if checkpoint.valid == false or type(checkpoint.moneyCopper) ~= "number" or checkpoint.cached == true then
		return "unusable"
	end
	return "ok"
end

local function SessionNeedsPartial(rowCount, ledger, sessionId, checkpoint)
	local truncated = type(ledger) == "table" and ledger.truncated == true
	if not truncated then
		return false
	end
	if rowCount > 0 then
		return true
	end
	if type(checkpoint) == "table" and checkpoint.sessionId == sessionId and checkpoint.close ~= "logout" then
		return false
	end
	return true
end

local function SliceStatus(filter, partial, missingBaseline, gap, unusable, reconciled)
	if filter == "retained" then
		return "Retained period"
	end
	if missingBaseline then
		return "missing baseline"
	end
	if gap or unusable then
		return "incomplete interval"
	end
	if partial then
		return "partial"
	end
	if reconciled then
		return "Reconciled with cash change"
	end
	return "not reconciled"
end

local function BuildSlice(filter, idList, rows, periods, checkpoint, ledger, legacyRows)
	local idSet = {}
	local i = 1
	while i <= #idList do
		idSet[idList[i]] = true
		i = i + 1
	end
	local totals = BlankTotals()
	local partial = false
	local useLegacy = type(legacyRows) == "table"
	if useLegacy then
		if #legacyRows > 0 then
			partial = true
		end
		i = 1
		while i <= #legacyRows do
			local row = legacyRows[i]
			ApplyCopper(totals, row.source, row.confidence, row.copper, row.gap == true)
			i = i + 1
		end
	else
		i = 1
		while i <= #idList do
			local id = idList[i]
			local period = PeriodById(periods, id)
			if period ~= nil then
				ApplyPeriod(totals, period)
			else
				local subset = RowsForSession(rows, id)
				local r = 1
				while r <= #subset do
					local row = subset[r]
					ApplyCopper(totals, row.source, row.confidence, row.copper, row.gap == true)
					r = r + 1
				end
				if SessionNeedsPartial(#subset, ledger, id, checkpoint) then
					partial = true
				end
			end
			i = i + 1
		end
	end
	local details, detailTruncated
	if useLegacy then
		details, detailTruncated = LegacyDetails(legacyRows)
	else
		details, detailTruncated = DetailsFor(rows, idSet)
	end
	local truncated = detailTruncated
	if type(ledger) == "table" and ledger.truncated == true then
		truncated = true
	end
	local sources = SourcesFrom(totals.sources)
	local endpoint = "ok"
	local missingBaseline = false
	local unusable = false
	local sessionId = nil
	if filter == "session" then
		sessionId = idList[1]
		endpoint = CashEndpoint(checkpoint, sessionId)
		missingBaseline = endpoint == "missing"
		unusable = endpoint == "unusable"
	end
	local reconciled = false
	if filter == "session" and partial ~= true and totals.gap ~= true and endpoint == "ok" then
		reconciled = totals.netCopper == checkpoint.netCashCopper
	end
	if filter == "retained" then
		reconciled = false
		missingBaseline = false
		unusable = false
		endpoint = "retained"
	end
	local sessionCount = #idList
	if filter == "session" and sessionCount == 0 and (useLegacy or type(checkpoint) == "table") then
		sessionCount = 1
	end
	local complete = partial ~= true and totals.gap ~= true and (totals.attributedCopper + totals.unknownCopper == totals.netCopper)
	local status = SliceStatus(filter, partial, missingBaseline, totals.gap, unusable, reconciled)
	return {
		filter = filter,
		sessionId = sessionId,
		sessionCount = sessionCount,
		incomeCopper = totals.incomeCopper,
		spendCopper = totals.spendCopper,
		netCopper = totals.netCopper,
		attributedCopper = totals.attributedCopper,
		unknownCopper = totals.unknownCopper,
		unknownSpendCopper = totals.unknownSpendCopper,
		sourceCount = #sources,
		complete = complete == true,
		reconciled = reconciled == true,
		truncated = truncated == true,
		gap = totals.gap == true,
		missingBaseline = missingBaseline == true,
		partial = partial == true,
		cashEndpoint = endpoint,
		totalsFromContract = false,
		detailCount = #details,
		detailCap = DETAIL_CAP,
		sources = sources,
		details = details,
		present = sessionCount > 0 or #details > 0 or type(ledger) == "table",
		status = status,
	}
end

function Ledger.BuildView(inputs)
	inputs = inputs or {}
	local scoped, unscoped = MergeRows(inputs.captureRows, inputs.telemetryRows)
	local retainedIds = CapSessionIds(inputs.sessionIds, inputs.checkpoint)
	local sessionIds = {}
	if type(inputs.checkpoint) == "table" and type(inputs.checkpoint.sessionId) == "string" and inputs.checkpoint.sessionId ~= "" then
		sessionIds[1] = inputs.checkpoint.sessionId
	end
	local legacy = nil
	if #retainedIds == 0 and #sessionIds == 0 then
		legacy = unscoped
	end
	local session = BuildSlice("session", sessionIds, scoped, inputs.periods, inputs.checkpoint, inputs.ledger, legacy)
	local retainedLegacy = nil
	if #retainedIds == 0 then
		retainedLegacy = unscoped
	end
	local retained = BuildSlice("retained", retainedIds, scoped, inputs.periods, inputs.checkpoint, inputs.ledger, retainedLegacy)
	retained.reconciled = false
	retained.missingBaseline = false
	retained.cashEndpoint = "retained"
	retained.status = "Retained period"
	session.retainedSessionCount = #retainedIds
	retained.retainedSessionCount = #retainedIds
	return {
		schemaVersion = LEDGER_SCHEMA_VERSION,
		detailCap = DETAIL_CAP,
		capturedAt = inputs.capturedAt,
		session = session,
		retained = retained,
	}
end

local function SessionIdsFromBundle(bundle)
	local ids = {}
	local seen = {}
	local function add(id)
		if type(id) ~= "string" or id == "" or seen[id] == true then
			return
		end
		seen[id] = true
		ids[#ids + 1] = id
	end
	if type(bundle) ~= "table" then
		return ids
	end
	if type(bundle.active) == "table" then
		add(bundle.active.sessionId)
	end
	if type(bundle.summaries) == "table" then
		local i = #bundle.summaries
		while i >= 1 do
			local row = bundle.summaries[i]
			if type(row) == "table" then
				add(row.sessionId)
			end
			i = i - 1
		end
	end
	return ids
end

local function CollectInputs()
	local contract = Ledger.Contract()
	local captureRows = {}
	if type(contract) == "table" and type(contract.records) == "table" then
		captureRows = contract.records
	end
	local telemetryRows = {}
	local sessionIds = {}
	local checkpoint = nil
	if DemoViews() then
		telemetryRows = TelemetryLedgerRows()
		local bundle = StreamForLive()
		sessionIds = SessionIdsFromBundle(bundle)
		if type(bundle) == "table" then
			checkpoint = bundle.active
		end
	else
		local live = LiveCharacter()
		if HuckTelemetry ~= nil then
			if HuckTelemetry.SessionIds ~= nil then
				sessionIds = HuckTelemetry.SessionIds(live) or {}
			end
			if HuckTelemetry.LedgerRows ~= nil then
				telemetryRows = HuckTelemetry.LedgerRows(live) or {}
			end
			if HuckTelemetry.Peek ~= nil then
				checkpoint = HuckTelemetry.Peek(live)
			end
		end
		if #telemetryRows == 0 then
			telemetryRows = TelemetryLedgerRows()
		end
	end
	return {
		ledger = contract,
		captureRows = captureRows,
		telemetryRows = telemetryRows,
		sessionIds = sessionIds,
		checkpoint = checkpoint,
	}
end

function Ledger.Summarize(opts)
	opts = opts or {}
	local filter = opts.filter
	if filter ~= "retained" then
		filter = "session"
	end
	local inputs = opts
	if opts.ledger == nil and opts.captureRows == nil and opts.periods == nil and opts.checkpoint == nil and opts.sessionIds == nil then
		inputs = CollectInputs()
	end
	local view = Ledger.BuildView(inputs)
	if filter == "retained" then
		return view.retained
	end
	return view.session
end

function Ledger.Export()
	suppressDemo = true
	local ok, export = pcall(function()
		return {
			schemaVersion = LEDGER_SCHEMA_VERSION,
			detailCap = DETAIL_CAP,
			session = Ledger.Summarize({ filter = "session" }),
			retained = Ledger.Summarize({ filter = "retained" }),
		}
	end)
	suppressDemo = false
	if not ok then
		error(export)
	end
	Ledger.lastExport = export
	return export
end

local function PaintMoney(row, copper, opts)
	Theme.PaintMoney(row, copper, opts)
end

local function MakeMoney(parent, font, coinSize)
	local fSize = font == GameFontNormal and 15 or 11
	return Theme.Money(parent, { size = coinSize or 8, withCopper = true, fontSize = fSize })
end

local function LayoutMoney(row, anchor, x, y)
	Theme.PlaceMoney(row, anchor, "TOPLEFT", x, y)
end

local function PaintConfidenceChip(chip, confidence)
	if chip == nil then
		return
	end
	local known = KnownConfidence(confidence)
	Theme.PaintConfidenceBadge(chip, known)
end

local function PaintBar(tex, width, rgb, a)
	if tex == nil then
		return
	end
	if type(width) ~= "number" or width <= 0 then
		SetShown(tex, false)
		return
	end
	if width < 2 then
		width = 2
	end
	if tex.SetWidth then
		tex:SetWidth(width)
	end
	if tex.SetColorTexture and type(rgb) == "table" then
		tex:SetColorTexture(rgb[1], rgb[2], rgb[3], a or 1)
	end
	SetShown(tex, true)
end

local function HideSourceRow(row)
	SetText(row.name, "")
	SetText(row.confidence, "")
	PaintBar(row.outBar, 0)
	PaintBar(row.inBar, 0)
	SetShown(row.outBox, false)
	SetShown(row.inBox, false)
	PaintMoney(row.net, nil, { missing = "" })
	SetShown(row.frame, false)
end

local function PaintOutlineBar(box, width)
	if box == nil then
		return
	end
	if type(width) ~= "number" or width <= 0 then
		SetShown(box, false)
		return
	end
	if width < 2 then
		width = 2
	end
	if box.SetWidth then
		box:SetWidth(width)
	end
	SetShown(box, true)
end

local function PaintDiverging(row, outW, inW, unknown)
	if unknown == true then
		PaintBar(row.outBar, 0)
		PaintBar(row.inBar, 0)
		PaintOutlineBar(row.outBox, outW)
		PaintOutlineBar(row.inBox, inW)
		return
	end
	SetShown(row.outBox, false)
	SetShown(row.inBox, false)
	PaintBar(row.outBar, outW, OUT_BAR, 1)
	PaintBar(row.inBar, inW, IN_BAR, 1)
end

local function PaintSourceRow(row, source, scale)
	if source == nil then
		HideSourceRow(row)
		return
	end
	SetShown(row.frame, true)
	SetText(row.name, source.label)
	SetColor(row.name, TEXT)
	PaintConfidenceChip(row.chip, source.confidence)
	local outW = 0
	local inW = 0
	if type(scale) == "number" and scale > 0 then
		if type(source.outCopper) == "number" and source.outCopper < 0 then
			outW = math.floor(AXIS_X * (-source.outCopper) / scale + 0.5)
		end
		if type(source.inCopper) == "number" and source.inCopper > 0 then
			inW = math.floor(AXIS_X * source.inCopper / scale + 0.5)
		end
	end
	PaintDiverging(row, outW, inW, source.key == "unknown")
	PaintMoney(row.net, source.netCopper, { signed = true })
end

local function HideDetailRow(row)
	SetText(row.time, "")
	SetText(row.source, "")
	SetText(row.evidence, "")
	SetText(row.confidence, "")
	PaintMoney(row.amount, nil, { missing = "" })
	SetShown(row.frame, false)
end

local function PaintDetailRow(row, detail)
	if detail == nil then
		HideDetailRow(row)
		return
	end
	SetShown(row.frame, true)
	SetText(row.time, detail.clock or "—")
	SetColor(row.time, MUTED)
	SetText(row.source, detail.sourceLabel or "Unknown")
	SetColor(row.source, TEXT)
	SetText(row.evidence, detail.evidence or "")
	SetColor(row.evidence, MUTED)
	PaintConfidenceChip(row.chip, detail.confidence)
	PaintMoney(row.amount, detail.copper, { signed = true })
	Theme.Hover(row.frame, detail.sourceLabel or "Event", {
		(detail.clock or "—") .. "  " .. (detail.evidence or "No extra evidence"),
		"Confidence: " .. ConfidenceLabel(detail.confidence),
	})
end

local function SourceScale(sources)
	local maxAbs = 0
	local i = 1
	while i <= #sources do
		local row = sources[i]
		if type(row.inCopper) == "number" and row.inCopper > maxAbs then
			maxAbs = row.inCopper
		end
		if type(row.outCopper) == "number" and -row.outCopper > maxAbs then
			maxAbs = -row.outCopper
		end
		i = i + 1
	end
	return maxAbs
end

local function ReconcileText(model)
	if model.reconciled then
		return "Reconciled with cash change"
	end
	if type(model.status) == "string" and model.status ~= "" then
		return model.status
	end
	if model.missingBaseline then
		return "missing baseline"
	end
	if model.gap then
		return "incomplete interval"
	end
	return "not reconciled"
end

local function FormatAge(seconds)
	local n = Floor(seconds)
	if n == nil then
		return nil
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

local function SavedAgeSeconds(snapshot, stamp)
	local now = nil
	if type(GetServerTime) == "function" then
		now = HuckIdentity.StoreValue(GetServerTime())
	end
	if type(now) ~= "number" then
		return nil
	end
	if type(snapshot) == "table" and type(snapshot.serverTime) == "number" then
		if stamp == snapshot.capturedAt then
			return now - snapshot.serverTime
		end
		local view = snapshot.ledgerView
		if type(view) == "table" and stamp == view.capturedAt then
			return now - snapshot.serverTime
		end
	end
	if HuckChart ~= nil and HuckChart.ParseStamp ~= nil then
		local t = HuckChart.ParseStamp(stamp)
		if type(t) == "number" then
			return now - t
		end
	end
	return nil
end

local function DetailCountText(model)
	local shown = model.detailCount
	if shown > DETAIL_VIEW_ROWS then
		shown = DETAIL_VIEW_ROWS
	end
	local text = "Showing " .. tostring(shown) .. " of " .. tostring(model.detailCount)
	if model.filter == "session" then
		text = text .. " this session"
	end
	return text
end

local function PaintSourceRows(views, sources)
	local scale = SourceScale(sources)
	local i = 1
	while i <= #views.sourceRows do
		PaintSourceRow(views.sourceRows[i], sources[i], scale)
		i = i + 1
	end
end

local function PaintDetailRows(views, details, offset)
	local startIndex = 1
	if type(offset) == "number" and DETAIL_ROW_H > 0 then
		startIndex = math.floor(offset / DETAIL_ROW_H) + 1
	end
	if startIndex < 1 then
		startIndex = 1
	end
	local i = 1
	while i <= #views.detailRows do
		PaintDetailRow(views.detailRows[i], details[startIndex + i - 1])
		i = i + 1
	end
end

local function UpdateDetailScroll(views, detailCount)
	local maxScroll = 0
	if type(detailCount) == "number" and detailCount > DETAIL_VIEW_ROWS then
		maxScroll = (detailCount - DETAIL_VIEW_ROWS) * DETAIL_ROW_H
	end
	local slider = views.slider
	if slider ~= nil and slider.SetMinMaxValues then
		slider:SetMinMaxValues(0, maxScroll)
	end
	local cur = ClampScroll(Ledger.scrollOffset, 0, maxScroll)
	Ledger.scrollOffset = cur
	if slider ~= nil and slider.SetValue then
		slider:SetValue(cur)
	end
	SetShown(slider, maxScroll > 0)
	return cur
end

local function UnavailableModel(filter)
	if filter ~= "retained" then
		filter = "session"
	end
	return {
		filter = filter,
		present = false,
		unavailable = true,
		reconciled = false,
		partial = false,
		missingBaseline = false,
		gap = false,
		incomeCopper = 0,
		spendCopper = 0,
		netCopper = 0,
		attributedCopper = 0,
		unknownCopper = 0,
		unknownSpendCopper = 0,
		sourceCount = 0,
		sessionCount = 0,
		detailCount = 0,
		detailCap = DETAIL_CAP,
		sources = {},
		details = {},
		status = "Unavailable",
		complete = false,
		truncated = false,
		totalsFromContract = false,
	}
end

local function SavedStamp(snapshot)
	if type(snapshot) ~= "table" then
		return nil
	end
	local view = snapshot.ledgerView
	if type(view) == "table" and type(view.capturedAt) == "string" and view.capturedAt ~= "" then
		return view.capturedAt
	end
	if type(snapshot.capturedAt) == "string" and snapshot.capturedAt ~= "" then
		return snapshot.capturedAt
	end
	return nil
end

local function WithSavedMark(slice, snapshot)
	local model = {}
	if type(slice) == "table" then
		for key, value in pairs(slice) do
			model[key] = value
		end
	end
	model.savedData = true
	local stamp = SavedStamp(snapshot)
	if type(stamp) == "string" then
		local age = FormatAge(SavedAgeSeconds(snapshot, stamp))
		if type(age) == "string" then
			model.savedLabel = "Saved " .. age
		else
			model.savedLabel = "Saved, time unknown"
		end
	else
		model.savedLabel = "Saved, time unknown"
	end
	return model
end

local function SavedSnapshot()
	if type(HuckDB) ~= "table" or type(HuckDB.latest) ~= "table" then
		return nil
	end
	return HuckDB.latest
end

local function SavedMatchesLive(snapshot)
	if type(snapshot) ~= "table" or HuckIdentity == nil or HuckIdentity.Same == nil then
		return false
	end
	return HuckIdentity.Same(snapshot.character, LiveCharacter()) == true
end

function Ledger.ModelFor(filter)
	filter = filter == "retained" and "retained" or "session"
	if DemoViews() then
		return Ledger.Summarize({ filter = filter })
	end
	local snapshot = SavedSnapshot()
	local view = nil
	if type(snapshot) == "table" then
		view = snapshot.ledgerView
	end
	if type(view) == "table" and SavedMatchesLive(snapshot) then
		if filter == "retained" and type(view.retained) == "table" then
			return WithSavedMark(view.retained, snapshot)
		end
		if filter ~= "retained" and type(view.session) == "table" then
			local current = CurrentSessionId()
			if type(view.session.sessionId) == "string" and view.session.sessionId == current then
				return WithSavedMark(view.session, snapshot)
			end
			return UnavailableModel("session")
		end
	end
	if Ledger.Contract() ~= nil then
		return Ledger.Summarize({ filter = filter })
	end
	return UnavailableModel(filter)
end

function Ledger.Model()
	local model = Ledger.ModelFor(Ledger.filter)
	Ledger.lastModel = model
	return model
end

function Ledger.Refresh()
	if Ledger.views == nil then
		return
	end
	local model = Ledger.Model()
	local views = Ledger.views
	PaintMoney(views.incomeMoney, model.incomeCopper, { signed = true })
	local sourceLabel = tostring(model.sourceCount) .. " sources"
	if model.sourceCount == 1 then
		sourceLabel = "1 source"
	end
	SetText(views.incomeSub, sourceLabel)
	PaintMoney(views.spendMoney, model.spendCopper, { signed = true })
	if type(model.unknownSpendCopper) == "number" and model.unknownSpendCopper < 0 then
		local ug, us = SplitCopper(model.unknownSpendCopper)
		SetText(views.spendSub, "incl. " .. tostring(ug) .. "g " .. string.format("%02ds", us) .. " unknown")
	else
		SetText(views.spendSub, "")
	end
	if model.missingBaseline then
		PaintMoney(views.netMoney, nil, { missing = "incomplete" })
	else
		PaintMoney(views.netMoney, model.netCopper, { signed = true })
	end
	if model.reconciled then
		SetText(views.netSub, "reconciled with cash change")
		SetColor(views.netSub, GREEN)
		Theme.PaintTick(views.netTick, true)
		if views.reconcilePill ~= nil then
			Theme.PaintStatusPill(views.reconcilePill, "live", "Reconciled with observed cash")
			Theme.PaintTick(views.reconcileTick, true)
		end
	else
		local status = model.status
		if type(status) ~= "string" or status == "" then
			status = "not reconciled"
		end
		SetText(views.netSub, status)
		Theme.PaintTick(views.netTick, false)
		local neutral = model.unavailable or model.missingBaseline or model.gap or model.partial or model.filter == "retained" or model.cashEndpoint == "unusable"
		SetColor(views.netSub, neutral and MUTED or RED)
		if views.reconcilePill ~= nil then
			Theme.PaintStatusPill(views.reconcilePill, neutral and "muted" or "stale", status)
			Theme.PaintTick(views.reconcileTick, false)
		end
	end
	local retainedCount = model.retainedSessionCount
	if type(retainedCount) ~= "number" then
		retainedCount = model.sessionCount
	end
	if views.periodSeg ~= nil then
		views.periodSeg:SetOptionLabel("retained", "Retained " .. tostring(retainedCount) .. " sessions")
		views.periodSeg:SetSelected(model.filter == "retained" and "retained" or "session", true)
	end
	PaintSourceRows(views, model.sources)
	if model.reconciled then
		SetText(views.sourceNote, "Attributed plus unknown residual equals observed cash change.")
	else
		SetText(views.sourceNote, ReconcileText(model))
	end
	Theme.Hover(views.sourceNote, "Reconciliation", {
		"A gap may show a net change without timing or source.",
		"Attributed plus unknown residual equals observed cash change when reconciled.",
		"Unknown is never guessed into a source.",
	})
	local offset = UpdateDetailScroll(views, model.detailCount)
	PaintDetailRows(views, model.details, offset)
	SetText(views.detailNote, DetailCountText(model))
	if model.savedData == true and type(model.savedLabel) == "string" and model.savedLabel ~= "" then
		SetText(views.detailSaved, model.savedLabel)
		SetShown(views.detailSaved, true)
	else
		SetText(views.detailSaved, "")
		SetShown(views.detailSaved, false)
	end
	Theme.Hover(views.detailNote, "Detail", {
		"Detail keeps the last 200 records.",
		"Totals survive pruning.",
	})
	if views.detailSaved ~= nil then
		Theme.Hover(views.detailSaved, "Saved data", {
			"This Ledger slice is the last matching capture, not live cash.",
		})
	end
	local empty = model.detailCount == 0
	SetShown(views.scroll, not empty)
	SetShown(views.empty, empty)
	if empty then
		if model.unavailable then
			SetText(views.empty, "No saved session")
		elseif model.filter == "retained" then
			SetText(views.empty, "No gold detail")
		else
			SetText(views.empty, "No gold moved this session")
		end
	end
	if views.emptyRetainedBtn ~= nil then
		local showJump = empty and model.filter == "session" and type(retainedCount) == "number" and retainedCount > 0
		SetShown(views.emptyRetainedBtn, showJump)
		if showJump then
			views.emptyRetainedBtn:SetButtonText("View Retained " .. tostring(retainedCount) .. " Sessions")
		end
	end
end

function Ledger.SetFilter(filter)
	if filter ~= "retained" then
		filter = "session"
	end
	Ledger.filter = filter
	Ledger.scrollOffset = 0
	Ledger.Refresh()
end

function Ledger.ResetView()
	Ledger.filter = "session"
	Ledger.scrollOffset = 0
	Ledger.Refresh()
end

local function MakeOutlineBox(parent, rgb)
	local box = CreateFrame("Frame", nil, parent)
	box:SetSize(1, BAR_FILL_H)
	Theme.Border(box, rgb)
	box:Hide()
	return box
end

local function MakeSourceRow(parent, index)
	local y = -28 - ((index - 1) * SOURCE_ROW_H)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", TABLE_PAD, y)
	frame:SetSize(GRID_W, SOURCE_ROW_H)
	local row = { frame = frame }
	row.name = Theme.Text(frame, "body", 12, TEXT, COL_SOURCE_W - 2)
	row.name:SetPoint("LEFT", frame, "LEFT", COL_SOURCE, 0)
	row.chip = Theme.ConfidenceBadge(frame, { compact = true })
	row.chip:SetPoint("LEFT", frame, "LEFT", COL_CONF, 0)
	row.confidence = row.chip.label
	row.barCell = CreateFrame("Frame", nil, frame)
	row.barCell:SetPoint("LEFT", frame, "LEFT", COL_BARS, 0)
	row.barCell:SetSize(COL_BARS_W, BAR_CELL_H)
	row.axis = Theme.Hairline(row.barCell, Theme.BORDER)
	row.axis:SetPoint("LEFT", row.barCell, "LEFT", AXIS_X, 0)
	row.axis:SetSize(1, BAR_CELL_H)
	row.outBar = row.barCell:CreateTexture(nil, "ARTWORK")
	row.outBar:SetPoint("RIGHT", row.axis, "LEFT", 0, 0)
	row.outBar:SetSize(1, BAR_FILL_H)
	row.inBar = row.barCell:CreateTexture(nil, "ARTWORK")
	row.inBar:SetPoint("LEFT", row.axis, "RIGHT", 0, 0)
	row.inBar:SetSize(1, BAR_FILL_H)
	row.outBox = MakeOutlineBox(row.barCell, UNKNOWN_BAR)
	row.outBox:SetPoint("RIGHT", row.axis, "LEFT", 0, 0)
	row.inBox = MakeOutlineBox(row.barCell, UNKNOWN_BAR)
	row.inBox:SetPoint("LEFT", row.axis, "RIGHT", 0, 0)
	row.netCell = CreateFrame("Frame", nil, frame)
	row.netCell:SetPoint("LEFT", frame, "LEFT", COL_NET, 0)
	row.netCell:SetSize(COL_NET_W, SOURCE_ROW_H)
	row.net = MakeMoney(row.netCell, GameFontNormalSmall, 7)
	Theme.PlaceMoneyRight(row.net, row.netCell, "RIGHT", -2, 0)
	row.rule = Theme.Hairline(frame, Theme.BORDER_SUBTLE)
	row.rule:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	row.rule:SetSize(GRID_W, 1)
	return row
end

local function MakeDetailRow(parent, index)
	local y = -((index - 1) * DETAIL_ROW_H)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	frame:SetSize(432, DETAIL_ROW_H)
	local row = { frame = frame }
	row.time = Theme.Text(frame, "number", 11, MUTED, 44)
	row.time:SetPoint("LEFT", frame, "LEFT", 2, 0)
	row.source = Theme.Text(frame, "body", 11, TEXT, 72)
	row.source:SetPoint("LEFT", frame, "LEFT", 48, 0)
	row.evidence = Theme.Text(frame, "body", 11, MUTED, 152)
	row.evidence:SetPoint("LEFT", frame, "LEFT", 124, 0)
	row.chip = Theme.ConfidenceBadge(frame, { compact = true })
	row.chip:SetPoint("LEFT", frame, "LEFT", 282, 0)
	row.confidence = row.chip.label
	row.amount = MakeMoney(frame, GameFontNormalSmall, 7)
	Theme.PlaceMoneyRight(row.amount, frame, "RIGHT", -4, 0)
	row.rule = Theme.Hairline(frame, Theme.BORDER_SUBTLE)
	row.rule:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	row.rule:SetSize(432, 1)
	return row
end

function Ledger.Build(parent)
	if Ledger.views ~= nil then
		return Ledger.views
	end
	local views = { root = parent }
	local font = GameFontNormal

	views.title = Theme.Label(parent, "title", 13, Theme.ACCENT)
	views.title:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -13)
	SetText(views.title, "CASH FLOW & ATTRIBUTION")

	views.reconcilePill = Theme.StatusPill(parent, "Reconciled with observed cash")
	views.reconcilePill:SetPoint("LEFT", views.title, "RIGHT", 12, 0)
	views.reconcileTick = Theme.Tick(views.reconcilePill, 11)
	views.reconcileTick:SetPoint("LEFT", views.reconcilePill, "LEFT", 5, 0)

	views.periodSeg = Theme.SegmentedControl(parent, {
		{ id = "session", label = "This session", width = 94 },
		{ id = "retained", label = "Retained 1 sessions", width = 144 },
	}, {
		height = 26,
		selected = "session",
		onChange = function(id)
			Ledger.SetFilter(id)
		end,
	})
	views.periodSeg:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, -10)
	views.sessionChip = views.periodSeg.byId.session
	views.retainedChip = views.periodSeg.byId.retained

	-- Unified 3-column Ledger Summary Band (replaces 3 floating KPI cards)
	local band = Theme.Card(parent, 16, -44, 924, 62)
	views.summaryBand = band
	local sep1 = Theme.Hairline(band, Theme.BORDER_SUBTLE)
	sep1:SetPoint("TOPLEFT", band, "TOPLEFT", 308, -8)
	sep1:SetSize(1, 46)
	local sep2 = Theme.Hairline(band, Theme.BORDER_SUBTLE)
	sep2:SetPoint("TOPLEFT", band, "TOPLEFT", 616, -8)
	sep2:SetSize(1, 46)

	views.incomeTitle = Theme.Label(band, "title", 10, MUTED)
	views.incomeTitle:SetPoint("TOPLEFT", band, "TOPLEFT", 14, -8)
	SetText(views.incomeTitle, "TOTAL INCOME")
	views.incomeMoney = MakeMoney(band, font, 10)
	LayoutMoney(views.incomeMoney, band, 14, -30)
	views.incomeSub = Theme.Text(band, "body", 11, MUTED, 280)
	views.incomeSub:SetPoint("TOPLEFT", band, "TOPLEFT", 14, -44)

	views.spendTitle = Theme.Label(band, "title", 10, MUTED)
	views.spendTitle:SetPoint("TOPLEFT", band, "TOPLEFT", 322, -8)
	SetText(views.spendTitle, "TOTAL SPEND")
	views.spendMoney = MakeMoney(band, font, 10)
	LayoutMoney(views.spendMoney, band, 322, -30)
	views.spendSub = Theme.Text(band, "body", 11, MUTED, 280)
	views.spendSub:SetPoint("TOPLEFT", band, "TOPLEFT", 322, -44)

	views.netTitle = Theme.Label(band, "title", 10, MUTED)
	views.netTitle:SetPoint("TOPLEFT", band, "TOPLEFT", 630, -8)
	SetText(views.netTitle, "NET CASH FLOW")
	views.netMoney = MakeMoney(band, font, 10)
	LayoutMoney(views.netMoney, band, 630, -30)
	views.netTick = Theme.Tick(band, 11)
	views.netTick:SetPoint("TOPLEFT", band, "TOPLEFT", 630, -45)
	views.netSub = Theme.Text(band, "body", 11, GREEN, 264)
	views.netSub:SetPoint("LEFT", views.netTick, "RIGHT", 4, 0)

	-- Left Split Pane: 9-source diverging chart (446 x 382)
	local sourceCard = Theme.Card(parent, 16, DETAIL_TOP, TABLE_W, SOURCE_CARD_H)
	views.sourceCard = sourceCard
	views.sourceHead = Theme.Label(sourceCard, "title", 10, MUTED)
	views.sourceHead:SetPoint("TOPLEFT", sourceCard, "TOPLEFT", TABLE_PAD + COL_SOURCE, -10)
	SetText(views.sourceHead, "SOURCE")
	views.confHead = Theme.Label(sourceCard, "title", 10, MUTED)
	views.confHead:SetPoint("TOPLEFT", sourceCard, "TOPLEFT", TABLE_PAD + COL_CONF - 4, -10)
	SetText(views.confHead, "CONF")
	views.outHead = Theme.Label(sourceCard, "title", 10, MUTED)
	views.outHead:SetPoint("TOPRIGHT", sourceCard, "TOPLEFT", TABLE_PAD + COL_BARS + AXIS_X - 6, -10)
	if views.outHead.SetJustifyH then
		views.outHead:SetJustifyH("RIGHT")
	end
	SetText(views.outHead, "<- OUT")
	views.inHead = Theme.Label(sourceCard, "title", 10, MUTED)
	views.inHead:SetPoint("TOPLEFT", sourceCard, "TOPLEFT", TABLE_PAD + COL_BARS + AXIS_X + 6, -10)
	SetText(views.inHead, "IN ->")
	views.netHead = Theme.Label(sourceCard, "title", 10, MUTED)
	views.netHead:SetPoint("TOPRIGHT", sourceCard, "TOPLEFT", TABLE_PAD + COL_NET + COL_NET_W - 2, -10)
	if views.netHead.SetJustifyH then
		views.netHead:SetJustifyH("RIGHT")
	end
	SetText(views.netHead, "NET")
	views.sourceRows = {}
	local si = 1
	while si <= #SOURCE_ORDER do
		views.sourceRows[si] = MakeSourceRow(sourceCard, si)
		si = si + 1
	end
	views.sourceNote = Theme.Text(sourceCard, "body", 11, MUTED, GRID_W)
	views.sourceNote:SetPoint("BOTTOMLEFT", sourceCard, "BOTTOMLEFT", TABLE_PAD, 8)

	-- Right Split Pane: Attributed Events Table (466 x 382)
	local detailCard = Theme.Card(parent, 474, DETAIL_TOP, DETAIL_CARD_W, DETAIL_CARD_H)
	views.detailCard = detailCard
	views.timeHead = Theme.Label(detailCard, "title", 10, MUTED)
	views.timeHead:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 14, -10)
	SetText(views.timeHead, "TIME")
	views.detailSourceHead = Theme.Label(detailCard, "title", 10, MUTED)
	views.detailSourceHead:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 60, -10)
	SetText(views.detailSourceHead, "SOURCE")
	views.evidenceHead = Theme.Label(detailCard, "title", 10, MUTED)
	views.evidenceHead:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 136, -10)
	SetText(views.evidenceHead, "EVIDENCE")
	views.detailConfHead = Theme.Label(detailCard, "title", 10, MUTED)
	views.detailConfHead:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 290, -10)
	SetText(views.detailConfHead, "CONF")
	views.amountHead = Theme.Label(detailCard, "title", 10, MUTED)
	views.amountHead:SetPoint("TOPRIGHT", detailCard, "TOPLEFT", 12 + 432 - 4, -10)
	if views.amountHead.SetJustifyH then
		views.amountHead:SetJustifyH("RIGHT")
	end
	SetText(views.amountHead, "AMOUNT")

	local scroll = CreateFrame("ScrollFrame", nil, detailCard)
	scroll:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 12, -28)
	scroll:SetSize(432, DETAIL_VIEW_H)
	if scroll.EnableMouse then
		scroll:EnableMouse(true)
	end
	if scroll.EnableMouseWheel then
		scroll:EnableMouseWheel(true)
	end
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(432, DETAIL_VIEW_H)
	scroll:SetScrollChild(child)
	views.scroll = scroll
	views.scrollChild = child
	local slider = Theme.ThinSlider(detailCard, DETAIL_VIEW_H, DETAIL_ROW_H)
	slider:SetPoint("TOPRIGHT", detailCard, "TOPRIGHT", -6, -28)
	views.sliderThumb = slider.themeThumb
	views.slider = slider
	views.detailRows = {}
	local di = 1
	while di <= DETAIL_VIEW_ROWS do
		views.detailRows[di] = MakeDetailRow(child, di)
		di = di + 1
	end
	slider:SetScript("OnValueChanged", function(self, value)
		if type(value) ~= "number" and self.GetValue then
			value = self:GetValue()
		end
		local minV, maxV = 0, 0
		if self.GetMinMaxValues then
			minV, maxV = self:GetMinMaxValues()
		end
		value = ClampScroll(value, minV, maxV)
		Ledger.scrollOffset = value
		if Ledger.lastModel ~= nil then
			PaintDetailRows(views, Ledger.lastModel.details or {}, value)
		end
	end)
	local function OnWheel(_, delta)
		if type(delta) ~= "number" then
			delta = 0
		end
		local minV, maxV = 0, 0
		if slider.GetMinMaxValues then
			minV, maxV = slider:GetMinMaxValues()
		end
		slider:SetValue(ClampScroll(Ledger.scrollOffset - (delta * DETAIL_ROW_H), minV, maxV))
	end
	scroll:SetScript("OnMouseWheel", OnWheel)
	if detailCard.EnableMouseWheel then
		detailCard:EnableMouseWheel(true)
	end
	detailCard:SetScript("OnMouseWheel", OnWheel)

	views.detailNote = Theme.Text(detailCard, "body", 11, MUTED, 250)
	views.detailNote:SetPoint("BOTTOMLEFT", detailCard, "BOTTOMLEFT", 14, 8)
	views.detailSaved = Theme.Text(detailCard, "body", 11, MUTED, 180)
	views.detailSaved:SetPoint("BOTTOMRIGHT", detailCard, "BOTTOMRIGHT", -14, 8)
	if views.detailSaved.SetJustifyH then
		views.detailSaved:SetJustifyH("RIGHT")
	end
	SetText(views.detailSaved, "")

	views.empty = Theme.Label(detailCard, "body", 13, MUTED)
	views.empty:SetPoint("CENTER", detailCard, "CENTER", 0, 12)
	if views.empty.SetJustifyH then
		views.empty:SetJustifyH("CENTER")
	end
	SetText(views.empty, "")
	views.empty:Hide()

	views.emptyRetainedBtn = Theme.Button(detailCard, "View Retained Sessions", {
		variant = "primary",
		width = 186,
		height = 28,
		fontSize = 11,
		onClick = function()
			Ledger.SetFilter("retained")
		end,
	})
	views.emptyRetainedBtn:SetPoint("TOP", views.empty, "BOTTOM", 0, -12)
	if views.emptyRetainedBtn.SetFrameLevel and scroll.GetFrameLevel then
		views.emptyRetainedBtn:SetFrameLevel((scroll:GetFrameLevel() or 0) + 1)
	end
	views.emptyRetainedBtn:Hide()

	Ledger.views = views
	return views
end

Ledger.DETAIL_VIEW_ROWS = DETAIL_VIEW_ROWS
Ledger.DETAIL_ROW_H = DETAIL_ROW_H
Ledger.DETAIL_CAP = DETAIL_CAP
Ledger.SOURCE_ORDER = SOURCE_ORDER
Ledger.SOURCE_ROW_H = SOURCE_ROW_H
Ledger.AXIS_X = AXIS_X
Ledger.BAR_FILL_H = BAR_FILL_H
Ledger.KnownSource = KnownSource
Ledger.SourceGroup = SourceGroup
Ledger.ConfidenceLabel = ConfidenceLabel
Ledger.ConfidenceMark = ConfidenceMark
Ledger.GRID = {
	width = GRID_W,
	source = COL_SOURCE,
	sourceW = COL_SOURCE_W,
	conf = COL_CONF,
	confW = COL_CONF_W,
	bars = COL_BARS,
	barsW = COL_BARS_W,
	net = COL_NET,
	netW = COL_NET_W,
	tablePad = TABLE_PAD,
	tableW = TABLE_W,
}

HuckLedger = Ledger
