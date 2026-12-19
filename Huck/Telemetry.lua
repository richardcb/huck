local SCHEMA_VERSION = 1
local PLAYER = "player"
local MAX_TOKEN_LEN = 64
local BYTE_BUDGET = 1024 * 1024
local SAMPLE_PERIOD = 60
local MAX_SAMPLES_PER_CHARACTER = 400
local MAX_SAMPLES_GLOBAL = 1600
local LONG_RANGE_PERIOD = 600
local LONG_RANGE_CAP = 2000
local MAX_SUMMARIES_PER_CHARACTER = 30
local MAX_SUMMARIES_GLOBAL = 120
local MAX_LEDGER_PER_CHARACTER = 200
local MAX_LEDGER_GLOBAL = 800
local MAX_SNAPSHOTS_PER_CHARACTER = 8
local MAX_CHARACTERS = 10
local SEPARATORS = " |-/:\\,;._"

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
		elseif string.find(SEPARATORS, ch, 1, true) then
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

local function IdentityFrom(character, client)
	if type(character) == "table" then
		if HuckIdentity ~= nil and HuckIdentity.ApplyRealmFallback ~= nil then
			character = HuckIdentity.ApplyRealmFallback({
				name = character.name,
				realm = character.realm,
				normalizedRealm = character.normalizedRealm,
				unitRealm = character.unitRealm,
			})
		end
		local realm = character.realm
		if type(realm) ~= "string" or realm == "" then
			realm = character.normalizedRealm
		end
		if type(realm) ~= "string" or realm == "" then
			realm = character.unitRealm
		end
		local name = character.name
		if type(realm) == "string" and realm ~= "" and type(name) == "string" and name ~= "" then
			local ruleset = ""
			if type(client) == "table" and type(client.ruleset) == "string" then
				ruleset = client.ruleset
			end
			local token = SanitizeToken(realm .. "|" .. name .. "|" .. ruleset)
			if token ~= "" then
				return { kind = "fallback", token = token }
			end
		end
	end
	local guid = HuckIdentity.StoreValue(SafeCall(UnitGUID, PLAYER))
	if type(guid) == "string" then
		local token = SanitizeToken(guid)
		if token ~= "" then
			return { kind = "id", token = token }
		end
	end
	return nil
end

local function StorageId(key)
	return key.kind .. ":" .. key.token
end

local function NowStamp()
	local serverTime = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	local stamp
	if type(serverTime) == "number" and type(date) == "function" then
		stamp = HuckIdentity.StoreValue(SafeCall(date, "!%Y-%m-%dT%H:%M:%SZ", serverTime))
	end
	return stamp, serverTime
end

local function ReadGetTime()
	return HuckIdentity.StoreValue(SafeCall(GetTime))
end

local function ZoneOf(location)
	if type(location) ~= "table" then
		return nil
	end
	if type(location.zone) == "string" and location.zone ~= "" then
		return location.zone
	end
	return nil
end

local function Estimate(value, depth)
	if depth > 20 then
		return 32
	end
	local t = type(value)
	if t == "nil" then
		return 4
	end
	if t == "boolean" then
		return 8
	end
	if t == "number" then
		return 16
	end
	if t == "string" then
		return #value + 16
	end
	if t ~= "table" then
		return 16
	end
	local n = 32
	for key, child in pairs(value) do
		if type(key) == "string" then
			n = n + #key + 8
		else
			n = n + 8
		end
		n = n + Estimate(child, depth + 1)
	end
	return n
end

local function DivHalfAway(numerator, denominator)
	if type(numerator) ~= "number" or type(denominator) ~= "number" or denominator == 0 then
		return nil
	end
	local num = numerator
	local den = denominator
	if den < 0 then
		num = -num
		den = -den
	end
	local negative = num < 0
	if negative then
		num = -num
	end
	local quotient = math.floor(num / den)
	local remainder = num - quotient * den
	if remainder * 2 >= den then
		quotient = quotient + 1
	end
	if negative then
		return -quotient
	end
	return quotient
end

local Hydrate
local frozenTel
local EnsureStream
local SeedLongRange
local TryLongRange

local function SavedTelemetry()
	if type(HuckDB) ~= "table" or type(HuckDB.telemetry) ~= "table" then
		return nil
	end
	return HuckDB.telemetry
end

local function RowMatchesKey(row, key)
	if type(row) ~= "table" or type(row.character) ~= "table" or type(key) ~= "table" then
		return false
	end
	return row.character.kind == key.kind and row.character.token == key.token
end

local function Bind()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	local tel = HuckDB.telemetry
	if type(tel) ~= "table" then
		tel = {}
		HuckDB.telemetry = tel
	end
	tel.schemaVersion = SCHEMA_VERSION
	if type(tel.generation) ~= "number" or tel.generation < 1 then
		tel.generation = 1
	else
		tel.generation = math.floor(tel.generation)
	end
	if tel.reloadPending ~= true then
		tel.reloadPending = false
	end
	if type(tel.streams) ~= "table" then
		tel.streams = {}
	end
	if type(tel.records) ~= "table" then
		tel.records = {}
	end
	Hydrate(tel)
	return tel
end

local function EnsureLists(stream)
	if type(stream.samples) ~= "table" then
		stream.samples = {}
	end
	if type(stream.summaries) ~= "table" then
		stream.summaries = {}
	end
	if type(stream.snapshots) ~= "table" then
		stream.snapshots = {}
	end
	if type(stream.ledger) ~= "table" then
		stream.ledger = {}
	end
	if type(stream.longRange) ~= "table" then
		stream.longRange = {}
	end
end

Hydrate = function(tel)
	frozenTel = nil
	local i = 1
	local any = false
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" then
			EnsureLists(stream)
			if #stream.samples > 0 or #stream.summaries > 0 or #stream.snapshots > 0 or #stream.ledger > 0 then
				any = true
			end
		end
		i = i + 1
	end
	if any then
		i = 1
		while i <= #tel.streams do
			SeedLongRange(tel.streams[i])
			i = i + 1
		end
		return
	end
	local records = tel.records
	if type(records) ~= "table" then
		return
	end
	local r = 1
	while r <= #records do
		local row = records[r]
		if type(row) == "table" and type(row.character) == "table" and type(row.character.kind) == "string" then
			local stream = EnsureStream(tel, row.character)
			EnsureLists(stream)
			if row.role == "sample" then
				stream.samples[#stream.samples + 1] = row
			elseif row.role == "summary" then
				stream.summaries[#stream.summaries + 1] = row
			elseif row.role == "snapshot" then
				stream.snapshots[#stream.snapshots + 1] = row
			elseif row.role == "ledger" then
				stream.ledger[#stream.ledger + 1] = row
			end
		end
		r = r + 1
	end
	i = 1
	while i <= #tel.streams do
		SeedLongRange(tel.streams[i])
		i = i + 1
	end
end

local function Freeze(tel)
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" then
			stream.samples = nil
			stream.summaries = nil
			stream.snapshots = nil
			stream.ledger = nil
			stream.lastClosed = nil
			if type(stream.longRange) == "table" and #stream.longRange > LONG_RANGE_CAP then
				while #stream.longRange > LONG_RANGE_CAP do
					table.remove(stream.longRange, 1)
				end
			end
		end
		i = i + 1
	end
	frozenTel = tel
end

local function LastClosedRow(stream)
	if type(stream) ~= "table" then
		return nil
	end
	if type(stream.lastClosed) == "table" then
		return stream.lastClosed
	end
	if type(stream.summaries) == "table" and #stream.summaries > 0 then
		return stream.summaries[#stream.summaries]
	end
	return nil
end

local function FindStream(tel, key)
	local id = StorageId(key)
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and stream.storageId == id then
			return stream, i
		end
		i = i + 1
	end
	return nil, nil
end

local function LiveCharacter()
	return HuckIdentity.Live()
end

local function StreamTokenMatchesCharacter(token, character)
	if type(token) ~= "string" or type(character) ~= "table" then
		return false
	end
	local name = character.name
	if type(name) ~= "string" or name == "" then
		return false
	end
	local forms = HuckIdentity.RealmForms(character)
	local i = 1
	while i <= #forms do
		local realm = forms[i]
		if type(realm) == "string" and realm ~= "" then
			local needle = SanitizeToken(realm .. "|" .. name)
			if needle ~= "" then
				if token == needle then
					return true
				end
				if string.sub(token, 1, #needle + 1) == needle .. "-" then
					return true
				end
			end
		end
		i = i + 1
	end
	return false
end

local function FindStreamForCharacter(tel, character, client)
	local key = IdentityFrom(character, client)
	if key ~= nil then
		local stream = FindStream(tel, key)
		if stream ~= nil then
			return stream
		end
	end
	local found
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and type(stream.key) == "table" and StreamTokenMatchesCharacter(stream.key.token, character) then
			if found ~= nil then
				return nil
			end
			found = stream
		end
		i = i + 1
	end
	return found
end

local function NextSequence(stream)
	local seq = stream.nextSequence
	if type(seq) ~= "number" or seq < 1 then
		seq = 1
	end
	seq = math.floor(seq)
	stream.nextSequence = seq + 1
	return seq
end

local function TouchObserved(stream, observedAt, serverTime)
	stream.lastObservedAt = observedAt
	if type(serverTime) == "number" then
		stream.lastServerTime = serverTime
	end
end

EnsureStream = function(tel, key)
	local stream = FindStream(tel, key)
	if stream ~= nil then
		EnsureLists(stream)
		return stream
	end
	stream = {
		storageId = StorageId(key),
		key = { kind = key.kind, token = key.token },
		nextSequence = 1,
		samples = {},
		summaries = {},
		snapshots = {},
		ledger = {},
		longRange = {},
		active = nil,
	}
	EnsureLists(stream)
	tel.streams[#tel.streams + 1] = stream
	return stream
end

local function TickActive(active)
	local now = ReadGetTime()
	if type(now) ~= "number" then
		return
	end
	if type(active.lastGetTime) == "number" then
		local dt = now - active.lastGetTime
		if dt > 0 then
			local carry = active.tickCarry
			if type(carry) ~= "number" then
				carry = 0
			end
			carry = carry + dt
			local whole = math.floor(carry)
			active.tickCarry = carry - whole
			active.sessionSeconds = (active.sessionSeconds or 0) + whole
		end
	end
	active.lastGetTime = now
end

local function GoldRate(active)
	local seconds = active.sessionSeconds
	if type(seconds) ~= "number" or seconds <= 0 then
		return nil
	end
	if active.cashBaselineValid ~= true then
		return nil
	end
	if active.coverageSufficient == false or type(active.netCash) ~= "number" then
		return nil
	end
	return DivHalfAway(active.netCash * 3600, seconds)
end

local function XpRate(active)
	local seconds = active.sessionSeconds
	if type(seconds) ~= "number" or seconds <= 0 then
		return nil
	end
	if active.xpComplete ~= true or type(active.xpGained) ~= "number" then
		return nil
	end
	if active.xpMeaningful == false then
		return nil
	end
	if active.coverageSufficient == false then
		return nil
	end
	return DivHalfAway(active.xpGained * 3600, seconds)
end

local function PutNum(row, key, value)
	local n = Floor(value)
	if n ~= nil then
		row[key] = n
	end
end

local function PutStr(row, key, value)
	if type(value) == "string" then
		row[key] = value
	end
end

local function PutBool(row, key, value, default)
	if value == nil then
		row[key] = default
		return
	end
	row[key] = value == true
end

local function AttachRates(row, active)
	local gold = GoldRate(active)
	local xp = XpRate(active)
	if type(gold) == "number" and type(xp) == "number" then
		row.goldPerHourCopper = gold
		row.xpPerHour = xp
	end
end

local function AttachValuation(row, valuation)
	if type(row) ~= "table" or type(valuation) ~= "table" then
		return
	end
	PutNum(row, "itemsValue", valuation.itemsValue)
	PutNum(row, "netWorthCopper", valuation.netWorthCopper)
	if valuation.cashIncomplete == true then
		row.cashIncomplete = true
	end
	PutStr(row, "valuationAt", valuation.valuationAt)
end

local function ValuationFromSnapshot(snapshot)
	if type(snapshot) ~= "table" or type(snapshot.wealth) ~= "table" then
		return nil
	end
	local wealth = snapshot.wealth
	local out = {}
	PutNum(out, "itemsValue", wealth.itemsValue)
	if type(wealth.gold) == "number" and type(wealth.itemsValue) == "number" then
		out.netWorthCopper = Floor(wealth.gold + wealth.itemsValue)
	elseif type(wealth.gold) ~= "number" then
		out.cashIncomplete = true
	end
	local at = snapshot.capturedAt
	if type(snapshot.bags) == "table" and type(snapshot.bags.cachedAt) == "string" then
		at = snapshot.bags.cachedAt
	end
	PutStr(out, "valuationAt", at)
	if out.itemsValue == nil and out.netWorthCopper == nil and out.cashIncomplete ~= true then
		return nil
	end
	return out
end

local function CopyKey(key)
	return { kind = key.kind, token = key.token }
end

local function RowFromActive(tel, stream, active, role, close)
	local row = {
		character = CopyKey(stream.key),
		generation = tel.generation,
		sequence = active.sequence,
		sessionId = active.sessionId,
		role = role,
	}
	PutStr(row, "observedAt", active.observedAt)
	PutNum(row, "sessionSeconds", active.sessionSeconds)
	if type(active.netCash) == "number" then
		row.netCashCopper = Floor(active.netCash)
	end
	local complete = active.xpComplete == true
	row.xpSequenceComplete = complete
	if complete and type(active.xpGained) == "number" then
		row.xpGained = Floor(active.xpGained)
	end
	PutBool(row, "valid", active.valid, true)
	PutBool(row, "cached", active.cached, false)
	PutBool(row, "gap", active.gap, false)
	PutBool(row, "cashBaselineValid", active.cashBaselineValid, type(active.netCash) == "number")
	PutBool(row, "coverageSufficient", active.coverageSufficient, true)
	PutBool(row, "xpMeaningful", active.xpMeaningful, true)
	PutNum(row, "moneyCopper", active.money)
	PutNum(row, "level", active.level)
	PutNum(row, "xp", active.xp)
	PutNum(row, "xpMax", active.xpMax)
	PutStr(row, "zone", active.zone)
	PutStr(row, "moneyAt", active.moneyAt)
	PutStr(row, "xpAt", active.xpAt)
	PutStr(row, "inventoryAt", active.inventoryAt)
	PutStr(row, "pricesAt", active.pricesAt)
	row.close = close or active.close or "open"
	AttachRates(row, active)
	return row
end

local function ApplyObservation(active, character, location, stamp, cached)
	if type(character) ~= "table" then
		character = {}
	end
	local money = character.money
	if type(money) == "number" then
		active.money = money
		active.moneyAt = stamp
		active.cached = cached == true
		if type(active.baselineMoney) == "number" then
			active.netCash = money - active.baselineMoney
			active.cashBaselineValid = true
		end
	elseif cached == true and type(active.money) == "number" then
		active.cached = true
		active.moneyAt = active.moneyAt or stamp
	elseif type(money) ~= "number" then
		if type(active.money) == "number" then
			active.cached = true
		else
			active.valid = false
		end
	end
	if type(character.level) == "number" then
		active.level = character.level
	end
	if type(character.xp) == "number" then
		active.xp = character.xp
		active.xpAt = stamp
	end
	if type(character.xpMax) == "number" then
		active.xpMax = character.xpMax
		if character.xpMax <= 0 then
			active.xpMeaningful = false
		end
	end
	local zone = ZoneOf(location)
	if zone ~= nil then
		active.zone = zone
	end
	active.observedAt = stamp
end

local function NewActive(tel, stream, character, location, stamp, close)
	local money = nil
	if type(character) == "table" and type(character.money) == "number" then
		money = character.money
	end
	local xpMax = nil
	if type(character) == "table" then
		xpMax = character.xpMax
	end
	local active = {
		sequence = NextSequence(stream),
		sessionId = "s" .. tostring(tel.generation) .. "-" .. tostring(stream.nextSequence - 1),
		sessionSeconds = 0,
		tickCarry = 0,
		lastGetTime = ReadGetTime(),
		baselineMoney = money,
		cashBaselineValid = type(money) == "number",
		netCash = type(money) == "number" and 0 or nil,
		money = money,
		xpGained = 0,
		xpComplete = true,
		xpMeaningful = not (type(xpMax) == "number" and xpMax <= 0),
		coverageSufficient = true,
		valid = true,
		cached = false,
		gap = false,
		close = close or "open",
		lastSampleTime = nil,
	}
	if type(character) == "table" then
		active.lastLevel = character.level
		active.lastXp = character.xp
		active.lastXpMax = character.xpMax
	end
	ApplyObservation(active, character, location, stamp, false)
	stream.active = active
	TouchObserved(stream, stamp)
	return active
end

local function CloseActive(tel, stream, close)
	local active = stream.active
	if type(active) ~= "table" then
		return
	end
	TickActive(active)
	active.close = close
	active.sequence = NextSequence(stream)
	local summary = RowFromActive(tel, stream, active, "summary", close)
	stream.summaries[#stream.summaries + 1] = summary
	stream.lastClosed = summary
	local tail = {
		observedAt = summary.observedAt,
		sessionId = active.sessionId,
		generation = summary.generation,
		sequence = summary.sequence,
		moneyCopper = summary.moneyCopper,
		sessionSeconds = summary.sessionSeconds,
		gap = summary.gap,
	}
	local itemsValue
	if type(stream.samples) == "table" then
		local i = #stream.samples
		while i >= 1 do
			local sample = stream.samples[i]
			if type(sample) == "table" and sample.sessionId == active.sessionId then
				if type(tail.moneyCopper) ~= "number" and type(sample.moneyCopper) == "number" then
					tail.moneyCopper = sample.moneyCopper
				end
				if itemsValue == nil and type(sample.itemsValue) == "number" then
					itemsValue = sample.itemsValue
				end
				if type(tail.moneyCopper) == "number" and type(itemsValue) == "number" then
					break
				end
			end
			i = i - 1
		end
	end
	if type(tail.moneyCopper) == "number" and type(itemsValue) == "number" then
		tail.itemsValue = itemsValue
		tail.netWorthCopper = Floor(tail.moneyCopper + itemsValue)
	end
	TryLongRange(stream, tail, true)
	stream.active = nil
end

local function CopyCharacter(character)
	local copy = {}
	if type(character) ~= "table" then
		return copy
	end
	for key, value in pairs(character) do
		copy[key] = value
	end
	return copy
end

local function TrustLogoutZero(confirmed, lastGood)
	if type(lastGood) == "number" and lastGood ~= 0 then
		return false
	end
	if confirmed == true then
		return true
	end
	return type(lastGood) == "number" and lastGood == 0
end

local function FilterLogoutCharacter(active, character)
	local copy = CopyCharacter(character)
	local cached = false
	if type(copy.money) == "number" and copy.money == 0 then
		if not TrustLogoutZero(active.moneyConfirmedZero, active.money) then
			copy.money = nil
			cached = true
		end
	end
	if type(copy.xp) == "number" and copy.xp == 0 then
		if not TrustLogoutZero(active.xpConfirmedZero, active.xp) then
			copy.xp = nil
			cached = true
		end
	end
	if type(copy.xpMax) == "number" and copy.xpMax == 0 then
		if not TrustLogoutZero(active.xpMaxConfirmedZero, active.xpMax) then
			copy.xpMax = nil
			cached = true
		end
	end
	return copy, cached
end

local function AbandonOthers(tel, keepKey)
	local keep = StorageId(keepKey)
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and stream.storageId ~= keep and type(stream.active) == "table" then
			CloseActive(tel, stream, "abandoned")
		end
		i = i + 1
	end
end

local function PruneList(list, cap)
	if type(list) ~= "table" then
		return
	end
	while #list > cap do
		table.remove(list, 1)
	end
end

local function OldestStreamIndex(tel, currentId)
	local best = nil
	local bestTime = nil
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and stream.storageId ~= currentId then
			local t = stream.lastServerTime
			if type(t) ~= "number" then
				t = 0
			end
			if best == nil or t < bestTime then
				best = i
				bestTime = t
			end
		end
		i = i + 1
	end
	return best
end

local function CountGlobal(tel, field)
	local n = 0
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and type(stream[field]) == "table" then
			n = n + #stream[field]
		end
		i = i + 1
	end
	return n
end

local function DropOldestSample(tel)
	local bestStream = nil
	local bestIndex = nil
	local bestAt = nil
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and type(stream.samples) == "table" and #stream.samples > 0 then
			local sample = stream.samples[1]
			local at = sample and sample.observedAt
			if bestAt == nil or (type(at) == "string" and at < bestAt) then
				bestStream = stream
				bestIndex = 1
				bestAt = at or ""
			end
		end
		i = i + 1
	end
	if bestStream ~= nil then
		table.remove(bestStream.samples, bestIndex)
		bestStream.truncated = true
	end
end

local function DropOldestLedger(tel)
	local bestStream = nil
	local bestIndex = nil
	local bestAt = nil
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and type(stream.ledger) == "table" and #stream.ledger > 0 then
			local row = stream.ledger[1]
			local at = row and row.observedAt
			if bestAt == nil or (type(at) == "string" and at < bestAt) then
				bestStream = stream
				bestIndex = 1
				bestAt = at or ""
			end
		end
		i = i + 1
	end
	if bestStream ~= nil then
		table.remove(bestStream.ledger, bestIndex)
		bestStream.ledgerTruncated = true
	end
end

local function Prune(tel, currentId)
	while #tel.streams > MAX_CHARACTERS do
		local index = OldestStreamIndex(tel, currentId)
		if index == nil then
			break
		end
		table.remove(tel.streams, index)
	end
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" then
			PruneList(stream.samples, MAX_SAMPLES_PER_CHARACTER)
			PruneList(stream.summaries, MAX_SUMMARIES_PER_CHARACTER)
			PruneList(stream.snapshots, MAX_SNAPSHOTS_PER_CHARACTER)
			if type(stream.ledger) == "table" and #stream.ledger > MAX_LEDGER_PER_CHARACTER then
				stream.ledgerTruncated = true
			end
			PruneList(stream.ledger, MAX_LEDGER_PER_CHARACTER)
		end
		i = i + 1
	end
	while CountGlobal(tel, "ledger") > MAX_LEDGER_GLOBAL do
		local before = CountGlobal(tel, "ledger")
		DropOldestLedger(tel)
		if CountGlobal(tel, "ledger") >= before then
			break
		end
	end
	while CountGlobal(tel, "samples") > MAX_SAMPLES_GLOBAL do
		DropOldestSample(tel)
	end
	while CountGlobal(tel, "summaries") > MAX_SUMMARIES_GLOBAL do
		local j = 1
		local dropped = false
		while j <= #tel.streams do
			local stream = tel.streams[j]
			if type(stream) == "table" and type(stream.summaries) == "table" and #stream.summaries > 0 then
				table.remove(stream.summaries, 1)
				dropped = true
				break
			end
			j = j + 1
		end
		if not dropped then
			break
		end
	end
	while Estimate(tel, 0) > BYTE_BUDGET do
		local before = CountGlobal(tel, "samples")
		DropOldestSample(tel)
		if CountGlobal(tel, "samples") >= before then
			break
		end
	end
end

local function RebuildRecords(tel)
	local records = {}
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" then
			local lists = { stream.samples, stream.summaries, stream.snapshots, stream.ledger }
			local l = 1
			while l <= #lists do
				local list = lists[l]
				if type(list) == "table" then
					local r = 1
					while r <= #list do
						records[#records + 1] = list[r]
						r = r + 1
					end
				end
				l = l + 1
			end
			if type(stream.active) == "table" then
				records[#records + 1] = RowFromActive(tel, stream, stream.active, "checkpoint", stream.active.close or "open")
			end
		end
		i = i + 1
	end
	tel.records = records
	tel.schemaVersion = SCHEMA_VERSION
end

local function CompactChartPoint(row)
	if type(row) ~= "table" then
		return nil
	end
	local point = {
		observedAt = row.observedAt,
		sessionId = row.sessionId,
		generation = row.generation,
		sequence = row.sequence,
		role = "sample",
	}
	if type(row.moneyCopper) == "number" then
		point.moneyCopper = row.moneyCopper
	end
	if type(row.netWorthCopper) == "number" then
		point.netWorthCopper = row.netWorthCopper
	end
	if type(row.itemsValue) == "number" then
		point.itemsValue = row.itemsValue
	end
	if type(row.sessionSeconds) == "number" then
		point.sessionSeconds = row.sessionSeconds
	end
	if row.gap == true then
		point.gap = true
	end
	return point
end

local function CountLongRange(tel)
	local n = 0
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and type(stream.longRange) == "table" then
			n = n + #stream.longRange
		end
		i = i + 1
	end
	return n
end

local function EstimateLongRange(tel)
	local n = 0
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" then
			n = n + Estimate(stream.longRange, 0)
		end
		i = i + 1
	end
	return n
end

local function DropOldestLongRange(tel)
	local bestStream = nil
	local bestIndex = nil
	local bestAt = nil
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and type(stream.longRange) == "table" and #stream.longRange > 0 then
			local row = stream.longRange[1]
			local at = row and row.observedAt
			if bestAt == nil or (type(at) == "string" and at < bestAt) then
				bestStream = stream
				bestIndex = 1
				bestAt = at or ""
			end
		end
		i = i + 1
	end
	if bestStream ~= nil then
		table.remove(bestStream.longRange, bestIndex)
	end
end

SeedLongRange = function(stream)
	if type(stream) ~= "table" then
		return
	end
	if type(stream.longRange) ~= "table" then
		stream.longRange = {}
	end
	if #stream.longRange > 0 or type(stream.samples) ~= "table" or #stream.samples == 0 then
		return
	end
	local thinned = stream.samples
	if HuckChart ~= nil and HuckChart.ThinSamples ~= nil then
		thinned = HuckChart.ThinSamples(stream.samples, LONG_RANGE_PERIOD, LONG_RANGE_CAP)
	end
	local i = 1
	while i <= #thinned do
		local point = CompactChartPoint(thinned[i])
		if point ~= nil then
			stream.longRange[#stream.longRange + 1] = point
		end
		i = i + 1
	end
end

TryLongRange = function(stream, row, force)
	if type(stream) ~= "table" or type(row) ~= "table" then
		return
	end
	if type(stream.longRange) ~= "table" then
		stream.longRange = {}
	end
	local list = stream.longRange
	local last = list[#list]
	if last ~= nil and last.sessionId == row.sessionId and last.sequence == row.sequence then
		return
	end
	local due = last == nil or force == true
	if last ~= nil and due ~= true then
		if last.sessionId ~= row.sessionId then
			due = true
		elseif row.gap == true and last.gap ~= true then
			due = true
		elseif type(row.itemsValue) == "number" and type(row.netWorthCopper) == "number" then
			if last.netWorthCopper ~= row.netWorthCopper or last.itemsValue ~= row.itemsValue then
				due = true
			end
		end
		if due ~= true then
			if type(row.sessionSeconds) == "number" and type(last.sessionSeconds) == "number" then
				if row.sessionSeconds - last.sessionSeconds >= LONG_RANGE_PERIOD then
					due = true
				end
			elseif HuckChart ~= nil and HuckChart.ParseStamp ~= nil then
				local t = HuckChart.ParseStamp(row.observedAt)
				local t0 = HuckChart.ParseStamp(last.observedAt)
				if type(t) == "number" and type(t0) == "number" and t - t0 >= LONG_RANGE_PERIOD then
					due = true
				end
			end
		end
	end
	if due ~= true then
		return
	end
	local point = CompactChartPoint(row)
	if point == nil then
		return
	end
	list[#list + 1] = point
	while #list > LONG_RANGE_CAP do
		table.remove(list, 1)
	end
end

local function Persist(tel, currentId)
	if frozenTel == tel then
		Hydrate(tel)
	end
	Prune(tel, currentId)
	RebuildRecords(tel)
	while Estimate(tel.records, 0) + EstimateLongRange(tel) > BYTE_BUDGET do
		local beforeRange = CountLongRange(tel)
		local droppedRange = false
		if beforeRange > 0 then
			DropOldestLongRange(tel)
			droppedRange = CountLongRange(tel) < beforeRange
		end
		if droppedRange ~= true then
			local before = CountGlobal(tel, "samples")
			DropOldestSample(tel)
			RebuildRecords(tel)
			if CountGlobal(tel, "samples") >= before then
				break
			end
		end
	end
	Freeze(tel)
end

local function MaybeSample(tel, stream, active, serverTime, force, valuation)
	local due = force == true
	if not due and type(serverTime) == "number" then
		local last = active.lastSampleTime
		if type(last) ~= "number" or serverTime - last >= SAMPLE_PERIOD then
			due = true
		end
	end
	if not due then
		return
	end
	active.lastSampleTime = serverTime
	local sampleSeq = NextSequence(stream)
	local row = RowFromActive(tel, stream, active, "sample", active.close or "open")
	row.sequence = sampleSeq
	row.role = "sample"
	AttachValuation(row, valuation)
	stream.samples[#stream.samples + 1] = row
	TryLongRange(stream, row)
end

local function BumpCheckpoint(stream, active)
	active.sequence = NextSequence(stream)
end

local function KeysMatch(a, b)
	return type(a) == "table" and type(b) == "table" and a.kind == b.kind and a.token == b.token
end

local function StartFresh(tel, key, character, location, stamp, abandonReason)
	local current = FindStream(tel, key)
	if current ~= nil and type(current.active) == "table" then
		CloseActive(tel, current, abandonReason or "abandoned")
	end
	AbandonOthers(tel, key)
	local stream = EnsureStream(tel, key)
	NewActive(tel, stream, character, location, stamp, "open")
	BumpCheckpoint(stream, stream.active)
	MaybeSample(tel, stream, stream.active, nil, true)
	Persist(tel, stream.storageId)
	return stream
end

local function Resume(tel, key, character, location, stamp)
	local stream = EnsureStream(tel, key)
	local active = stream.active
	if type(active) ~= "table" then
		return StartFresh(tel, key, character, location, stamp, "abandoned")
	end
	active.lastGetTime = ReadGetTime()
	active.tickCarry = 0
	ApplyObservation(active, character, location, stamp, false)
	BumpCheckpoint(stream, active)
	Persist(tel, stream.storageId)
	return stream
end

local function ActiveFor(tel, key)
	local stream = FindStream(tel, key)
	if stream == nil then
		return nil, nil
	end
	return stream, stream.active
end

local function ObserveBody(character, client, location)
	local key = IdentityFrom(character, client)
	if key == nil then
		return nil, nil, nil
	end
	local tel = Bind()
	local stamp, serverTime = NowStamp()
	local stream, active = ActiveFor(tel, key)
	if type(active) ~= "table" then
		stream = StartFresh(tel, key, character, location, stamp, "abandoned")
		active = stream.active
	else
		TickActive(active)
		ApplyObservation(active, character, location, stamp, false)
		BumpCheckpoint(stream, active)
		MaybeSample(tel, stream, active, serverTime, false)
		TouchObserved(stream, stamp, serverTime)
		Persist(tel, stream.storageId)
	end
	return tel, stream, active
end

local function ApplyXpDelta(active, character)
	if type(character) ~= "table" then
		return
	end
	local level = character.level
	local xp = character.xp
	local xpMax = character.xpMax
	if type(xpMax) == "number" and xpMax <= 0 then
		active.xpMeaningful = false
	end
	local lastLevel = active.lastLevel
	local lastXp = active.lastXp
	local lastXpMax = active.lastXpMax
	if type(lastLevel) ~= "number" then
		active.lastLevel = level
		active.lastXp = xp
		active.lastXpMax = xpMax
		return
	end
	if type(level) == "number" and level > lastLevel + 1 then
		active.xpComplete = false
	elseif type(level) == "number" and level == lastLevel + 1 then
		if type(lastXpMax) == "number" and type(lastXp) == "number" and type(xp) == "number" then
			local gained = lastXpMax - lastXp + xp
			if gained < 0 then
				active.xpComplete = false
			elseif active.xpComplete == true then
				active.xpGained = (active.xpGained or 0) + gained
			end
		else
			active.xpComplete = false
		end
	elseif type(level) == "number" and level == lastLevel then
		if type(xp) == "number" and type(lastXp) == "number" then
			if xp >= lastXp then
				if active.xpComplete == true then
					active.xpGained = (active.xpGained or 0) + (xp - lastXp)
				end
			else
				active.xpComplete = false
			end
		end
	elseif type(level) == "number" and level < lastLevel then
		active.xpComplete = false
		active.gap = true
	end
	if type(level) == "number" then
		active.lastLevel = level
	end
	if type(xp) == "number" then
		active.lastXp = xp
	end
	if type(xpMax) == "number" then
		active.lastXpMax = xpMax
	end
end

local Telemetry = {}

function Telemetry.OnEntering(isInitialLogin, isReloadingUi, character, client, location)
	local key = IdentityFrom(character, client)
	if key == nil then
		return
	end
	local tel = Bind()
	local stamp = NowStamp()
	local reloadEvidence = isReloadingUi == true or tel.reloadPending == true
	tel.reloadPending = false
	if isInitialLogin == true then
		StartFresh(tel, key, character, location, stamp, "abandoned")
		return
	end
	if reloadEvidence then
		local stream = FindStream(tel, key)
		if stream ~= nil and type(stream.active) == "table" and KeysMatch(stream.key, key) then
			Resume(tel, key, character, location, stamp)
			return
		end
		StartFresh(tel, key, character, location, stamp, "abandoned")
		return
	end
	local stream, active = ActiveFor(tel, key)
	if type(active) == "table" then
		TickActive(active)
		ApplyObservation(active, character, location, stamp, false)
		BumpCheckpoint(stream, active)
		Persist(tel, stream.storageId)
		return
	end
	StartFresh(tel, key, character, location, stamp, "abandoned")
end

function Telemetry.OnMoney(character, client, location)
	local _, _, active = ObserveBody(character, client, location)
	if type(active) == "table" and type(character) == "table" and type(character.money) == "number" then
		active.moneyConfirmedZero = character.money == 0
	end
end

function Telemetry.OnXP(character, client, location, eventName, eventLevel)
	local tel, stream, active = ObserveBody(character, client, location)
	if type(active) ~= "table" then
		return
	end
	if eventName == "PLAYER_LEVEL_UP" and type(eventLevel) == "number" then
		active.pendingLevelUp = eventLevel
		if type(character) == "table" and type(character.level) == "number" then
			if eventLevel > character.level + 1 or (type(active.lastLevel) == "number" and eventLevel > active.lastLevel + 1) then
				active.xpComplete = false
			end
		end
	end
	ApplyXpDelta(active, character)
	if type(character) == "table" then
		if type(character.xp) == "number" then
			active.xpConfirmedZero = character.xp == 0
		end
		if type(character.xpMax) == "number" then
			active.xpMaxConfirmedZero = character.xpMax == 0
		end
	end
	if active.pendingLevelUp ~= nil and type(active.lastLevel) == "number" and active.lastLevel >= active.pendingLevelUp then
		active.pendingLevelUp = nil
	end
	BumpCheckpoint(stream, active)
	Persist(tel, stream.storageId)
end

function Telemetry.OnSlashReload()
	local tel = Bind()
	tel.reloadPending = true
	local i = 1
	while i <= #tel.streams do
		local stream = tel.streams[i]
		if type(stream) == "table" and type(stream.active) == "table" then
			TickActive(stream.active)
			stream.active.lastGetTime = nil
			BumpCheckpoint(stream, stream.active)
		end
		i = i + 1
	end
	Persist(tel)
end

function Telemetry.OnLogout(slashSuppressed, character, client, location)
	local tel = Bind()
	local stamp = NowStamp()
	local key = IdentityFrom(character, client)
	if slashSuppressed == true then
		tel.reloadPending = true
		if key ~= nil then
			local stream, active = ActiveFor(tel, key)
			if type(active) == "table" then
				TickActive(active)
				local filtered, cached = FilterLogoutCharacter(active, character)
				if type(character) ~= "table" or type(filtered.money) ~= "number" then
					cached = true
				end
				ApplyObservation(active, filtered, location, stamp, cached)
				active.lastGetTime = nil
				BumpCheckpoint(stream, active)
			end
		end
		Persist(tel, key and StorageId(key) or nil)
		return
	end
	if key == nil then
		local i = 1
		while i <= #tel.streams do
			if type(tel.streams[i]) == "table" and type(tel.streams[i].active) == "table" then
				CloseActive(tel, tel.streams[i], "logout")
			end
			i = i + 1
		end
		Persist(tel)
		return
	end
	local stream, active = ActiveFor(tel, key)
	if type(active) ~= "table" then
		Persist(tel)
		return
	end
	TickActive(active)
	local filtered, cached = FilterLogoutCharacter(active, character)
	if type(character) ~= "table" or type(filtered.money) ~= "number" then
		cached = true
	end
	ApplyObservation(active, filtered, location, stamp, cached)
	CloseActive(tel, stream, "logout")
	Persist(tel, stream.storageId)
end

function Telemetry.ApplyLogoutReads(character, client)
	if type(character) ~= "table" then
		return
	end
	local key = IdentityFrom(character, client)
	if key == nil then
		return
	end
	local tel = Bind()
	local stream = FindStream(tel, key)
	if stream == nil then
		return
	end
	local row = LastClosedRow(stream)
	if type(row) ~= "table" and type(stream.active) == "table" then
		row = RowFromActive(tel, stream, stream.active, "checkpoint", stream.active.close or "open")
	end
	if type(row) ~= "table" then
		return
	end
	local overlaid = false
	local seenAt
	local function reused(stamp)
		overlaid = true
		if type(stamp) ~= "string" then
			stamp = row.observedAt
		end
		if type(stamp) == "string" and (seenAt == nil or stamp < seenAt) then
			seenAt = stamp
		end
	end
	if (character.money == nil or character.money == 0) and type(row.moneyCopper) == "number" and row.moneyCopper ~= 0 then
		character.money = row.moneyCopper
		reused(row.moneyAt)
	end
	if (character.xp == nil or character.xp == 0) and type(row.xp) == "number" and row.xp ~= 0 then
		character.xp = row.xp
		reused(row.xpAt)
	end
	if (character.xpMax == nil or character.xpMax == 0) and type(row.xpMax) == "number" and row.xpMax ~= 0 then
		character.xpMax = row.xpMax
		reused(row.xpAt)
	end
	if overlaid then
		character.fromCache = true
		if type(character.cachedAt) ~= "string" and type(seenAt) == "string" then
			character.cachedAt = seenAt
		end
	end
end

function Telemetry.OnSnapshot(snapshot)
	if type(snapshot) ~= "table" then
		return
	end
	local key = IdentityFrom(snapshot.character, snapshot.client)
	if key == nil then
		return
	end
	local tel = Bind()
	local stream = EnsureStream(tel, key)
	local stamp = snapshot.capturedAt
	if type(stamp) ~= "string" then
		stamp = NowStamp()
	end
	if type(stream.active) == "table" then
		TickActive(stream.active)
		if type(snapshot.character) == "table" then
			ApplyObservation(stream.active, snapshot.character, snapshot.location, stamp, snapshot.character.fromCache == true)
		end
		if type(snapshot.bags) == "table" and type(snapshot.bags.cachedAt) == "string" then
			stream.active.inventoryAt = snapshot.bags.cachedAt
		elseif type(snapshot.capturedAt) == "string" then
			stream.active.inventoryAt = snapshot.capturedAt
		end
		if type(snapshot.prices) == "table" and type(snapshot.prices.cachedAt) == "string" then
			stream.active.pricesAt = snapshot.prices.cachedAt
		elseif type(snapshot.prices) == "table" and type(snapshot.capturedAt) == "string" then
			stream.active.pricesAt = snapshot.capturedAt
		end
		BumpCheckpoint(stream, stream.active)
		MaybeSample(tel, stream, stream.active, snapshot.serverTime, true, ValuationFromSnapshot(snapshot))
	end
	local row = {
		character = CopyKey(key),
		generation = tel.generation,
		sequence = NextSequence(stream),
		sessionId = type(stream.active) == "table" and stream.active.sessionId or ("s" .. tostring(tel.generation) .. "-" .. tostring(stream.nextSequence - 1)),
		role = "snapshot",
	}
	PutStr(row, "observedAt", stamp)
	PutStr(row, "snapshotCapturedAt", snapshot.capturedAt)
	PutStr(row, "snapshotTrigger", snapshot.trigger)
	if type(stream.active) == "table" then
		PutNum(row, "sessionSeconds", stream.active.sessionSeconds)
		if type(stream.active.netCash) == "number" then
			row.netCashCopper = Floor(stream.active.netCash)
		end
		row.xpSequenceComplete = stream.active.xpComplete == true
		if stream.active.xpComplete == true and type(stream.active.xpGained) == "number" then
			row.xpGained = Floor(stream.active.xpGained)
		end
		PutBool(row, "valid", stream.active.valid, true)
		PutBool(row, "cached", stream.active.cached, false)
		PutBool(row, "gap", stream.active.gap, false)
		PutBool(row, "cashBaselineValid", stream.active.cashBaselineValid, type(stream.active.netCash) == "number")
		PutBool(row, "coverageSufficient", stream.active.coverageSufficient, true)
		PutBool(row, "xpMeaningful", stream.active.xpMeaningful, true)
		PutNum(row, "moneyCopper", stream.active.money)
		PutNum(row, "level", stream.active.level)
		PutNum(row, "xp", stream.active.xp)
		PutNum(row, "xpMax", stream.active.xpMax)
		PutStr(row, "zone", stream.active.zone)
		PutStr(row, "moneyAt", stream.active.moneyAt)
		PutStr(row, "xpAt", stream.active.xpAt)
		PutStr(row, "inventoryAt", stream.active.inventoryAt)
		PutStr(row, "pricesAt", stream.active.pricesAt)
		row.close = stream.active.close or "open"
		AttachRates(row, stream.active)
	end
	stream.snapshots[#stream.snapshots + 1] = row
	TouchObserved(stream, stamp, snapshot.serverTime)
	Persist(tel, stream.storageId)
end

function Telemetry.ExportCheckpoint(character, client)
	local key = IdentityFrom(character, client)
	if key == nil then
		return nil
	end
	local tel = Bind()
	local stream, active = ActiveFor(tel, key)
	if type(active) == "table" then
		return RowFromActive(tel, stream, active, "checkpoint", active.close or "open")
	end
	return LastClosedRow(stream)
end

function Telemetry.Peek(character, client)
	local tel = Bind()
	if type(character) ~= "table" then
		character = LiveCharacter()
	end
	local stream = FindStreamForCharacter(tel, character, client)
	if type(stream) ~= "table" then
		return nil
	end
	if type(stream.active) == "table" then
		TickActive(stream.active)
		return RowFromActive(tel, stream, stream.active, "checkpoint", stream.active.close or "open")
	end
	return LastClosedRow(stream)
end

local function FindLedgerRow(stream, sequence)
	if type(stream) ~= "table" or type(stream.ledger) ~= "table" or type(sequence) ~= "number" then
		return nil
	end
	local i = 1
	while i <= #stream.ledger do
		if stream.ledger[i].sequence == sequence then
			return stream.ledger[i], i
		end
		i = i + 1
	end
	return nil
end

function Telemetry.WriteLedgerRow(character, client, entry)
	if type(entry) ~= "table" or type(entry.copper) ~= "number" then
		return nil
	end
	local key = IdentityFrom(character, client)
	if key == nil then
		return nil
	end
	local tel = Bind()
	local stream = EnsureStream(tel, key)
	EnsureLists(stream)
	local stamp = entry.observedAt
	if type(stamp) ~= "string" then
		stamp = NowStamp()
	end
	local correcting = type(entry.sequence) == "number"
	local row = FindLedgerRow(stream, entry.sequence)
	if correcting and type(row) ~= "table" then
		local oldSource = entry.previousSource
		if type(oldSource) ~= "string" then
			oldSource = "unknown"
		end
		local newSource = entry.source or "unknown"
		if oldSource ~= newSource then
			local unknown = stream.ledgerUnknown
			if type(unknown) ~= "number" then
				unknown = 0
			end
			local attributed = stream.ledgerAttributed
			if type(attributed) ~= "number" then
				attributed = 0
			end
			if oldSource == "unknown" then
				unknown = unknown - entry.copper
			else
				attributed = attributed - entry.copper
			end
			if newSource == "unknown" then
				unknown = unknown + entry.copper
			else
				attributed = attributed + entry.copper
			end
			stream.ledgerUnknown = unknown
			stream.ledgerAttributed = attributed
		end
		TouchObserved(stream, stamp)
		Persist(tel, stream.storageId)
		return entry.sequence, entry.sessionId, tel.generation, stream.storageId
	end
	if type(row) ~= "table" then
		row = {
			character = CopyKey(key),
			generation = tel.generation,
			sequence = NextSequence(stream),
			role = "ledger",
		}
		if type(stream.active) == "table" and type(stream.active.sessionId) == "string" then
			row.sessionId = stream.active.sessionId
		elseif type(stream.lastClosed) == "table" and type(stream.lastClosed.sessionId) == "string" then
			row.sessionId = stream.lastClosed.sessionId
		else
			row.sessionId = "s" .. tostring(tel.generation) .. "-" .. tostring(row.sequence)
		end
		stream.ledger[#stream.ledger + 1] = row
		local observed = stream.ledgerObservedDelta
		if type(observed) ~= "number" then
			observed = 0
		end
		stream.ledgerObservedDelta = observed + entry.copper
		local attributed = stream.ledgerAttributed
		if type(attributed) ~= "number" then
			attributed = 0
		end
		local unknown = stream.ledgerUnknown
		if type(unknown) ~= "number" then
			unknown = 0
		end
		if entry.source == "unknown" then
			stream.ledgerUnknown = unknown + entry.copper
		else
			stream.ledgerAttributed = attributed + entry.copper
		end
	else
		local oldSource = row.source
		if oldSource == "unknown" and entry.source ~= "unknown" then
			local unknown = stream.ledgerUnknown
			if type(unknown) ~= "number" then
				unknown = 0
			end
			local attributed = stream.ledgerAttributed
			if type(attributed) ~= "number" then
				attributed = 0
			end
			stream.ledgerUnknown = unknown - row.ledgerCopper
			stream.ledgerAttributed = attributed + entry.copper
		elseif oldSource ~= "unknown" and entry.source == "unknown" then
			local unknown = stream.ledgerUnknown
			if type(unknown) ~= "number" then
				unknown = 0
			end
			local attributed = stream.ledgerAttributed
			if type(attributed) ~= "number" then
				attributed = 0
			end
			stream.ledgerAttributed = attributed - row.ledgerCopper
			stream.ledgerUnknown = unknown + entry.copper
		end
	end
	PutStr(row, "observedAt", stamp)
	row.ledgerCopper = Floor(entry.copper)
	row.source = entry.source or "unknown"
	row.confidence = entry.confidence or "unknown"
	if entry.coalesced == true then
		row.coalesced = true
	else
		row.coalesced = nil
	end
	PutNum(row, "evidenceCount", entry.evidenceCount)
	if type(entry.moneyAfter) == "number" then
		row.moneyAfterCopper = Floor(entry.moneyAfter)
	end
	if entry.gap == true then
		stream.ledgerGap = true
	end
	TouchObserved(stream, stamp)
	Persist(tel, stream.storageId)
	return row.sequence, row.sessionId, tel.generation, stream.storageId
end

function Telemetry.SessionIds(character, client)
	local key = IdentityFrom(character, client)
	if key == nil then
		return {}
	end
	local tel = SavedTelemetry()
	if tel == nil then
		return {}
	end
	local stream = FindStream(tel, key)
	local ids = {}
	local seen = {}
	local function add(id)
		if type(id) ~= "string" or id == "" or seen[id] == true then
			return
		end
		seen[id] = true
		ids[#ids + 1] = id
	end
	if type(stream) == "table" and type(stream.active) == "table" then
		add(stream.active.sessionId)
	end
	if type(stream) == "table" and type(stream.summaries) == "table" then
		local i = #stream.summaries
		while i >= 1 do
			local summary = stream.summaries[i]
			if type(summary) == "table" then
				add(summary.sessionId)
			end
			i = i - 1
		end
		return ids
	end
	local records = tel.records
	if type(records) ~= "table" then
		return ids
	end
	local i = #records
	while i >= 1 do
		local row = records[i]
		if RowMatchesKey(row, key) and row.role == "summary" then
			add(row.sessionId)
		end
		i = i - 1
	end
	return ids
end

function Telemetry.LedgerRows(character, client)
	local key = IdentityFrom(character, client)
	if key == nil then
		return {}
	end
	local tel = SavedTelemetry()
	if tel == nil then
		return {}
	end
	local stream = FindStream(tel, key)
	if type(stream) == "table" and type(stream.ledger) == "table" then
		local out = {}
		local i = 1
		while i <= #stream.ledger do
			out[i] = stream.ledger[i]
			i = i + 1
		end
		return out
	end
	local records = tel.records
	if type(records) ~= "table" then
		return {}
	end
	local out = {}
	local i = 1
	while i <= #records do
		local row = records[i]
		if RowMatchesKey(row, key) and row.role == "ledger" then
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

function Telemetry.LedgerExport(character, client)
	local key = IdentityFrom(character, client)
	if key == nil then
		return nil
	end
	local tel = Bind()
	local stream = FindStream(tel, key)
	if stream == nil then
		return nil
	end
	EnsureLists(stream)
	local observed = stream.ledgerObservedDelta
	if type(observed) ~= "number" then
		observed = 0
	end
	local attributed = stream.ledgerAttributed
	if type(attributed) ~= "number" then
		attributed = 0
	end
	local unknown = stream.ledgerUnknown
	if type(unknown) ~= "number" then
		unknown = 0
	end
	return {
		storageId = stream.storageId,
		observedDeltaCopper = Floor(observed),
		attributedCopper = Floor(attributed),
		unknownCopper = Floor(unknown),
		complete = (attributed + unknown == observed) and stream.ledgerGap ~= true,
		truncated = stream.ledgerTruncated == true,
		gap = stream.ledgerGap == true,
		generation = tel.generation,
		sessionId = type(stream.active) == "table" and stream.active.sessionId or nil,
		rows = stream.ledger,
	}
end

function Telemetry.ChartBundle(character, client)
	local tel = Bind()
	if type(character) ~= "table" then
		character = LiveCharacter()
	end
	local stream = FindStreamForCharacter(tel, character, client)
	local samples = {}
	local summaries = {}
	local active
	if type(stream) == "table" then
		if type(stream.samples) == "table" then
			local i = 1
			while i <= #stream.samples do
				samples[#samples + 1] = stream.samples[i]
				i = i + 1
			end
		end
		if type(stream.summaries) == "table" then
			local i = 1
			while i <= #stream.summaries do
				local row = stream.summaries[i]
				local quarantined = false
				if HuckChart ~= nil and HuckChart.IsQuarantinedSummary ~= nil then
					quarantined = HuckChart.IsQuarantinedSummary(row) == true
				end
				if quarantined ~= true then
					summaries[#summaries + 1] = row
				end
				i = i + 1
			end
		end
		if type(stream.active) == "table" then
			TickActive(stream.active)
			active = RowFromActive(tel, stream, stream.active, "checkpoint", stream.active.close or "open")
		end
	end
	local longRange = {}
	if type(stream) == "table" and type(stream.longRange) == "table" then
		local i = 1
		while i <= #stream.longRange do
			longRange[#longRange + 1] = stream.longRange[i]
			i = i + 1
		end
	end
	return {
		samples = samples,
		summaries = summaries,
		active = active,
		longRange = longRange,
		retainedCount = #samples,
	}
end

Telemetry.SanitizeToken = SanitizeToken
Telemetry.IdentityFrom = IdentityFrom
Telemetry.StorageId = StorageId

HuckTelemetry = Telemetry
