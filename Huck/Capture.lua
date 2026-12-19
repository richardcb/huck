local COPPER_PER_GOLD = 10000
local DEFAULT_SAVINGS_GOLD = 100
local ISO_PATTERN = "^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)Z$"

local Capture = {
	view = nil,
	pending = false,
	deferred = nil,
	dirty = {},
	publishCount = 0,
	LIVE_SETTLE = 0.25,
	LIVE_CADENCE = 1.0,
	DEFAULT_SAVINGS_GOLD = DEFAULT_SAVINGS_GOLD,
}

local function DemoActive()
	return HuckShots ~= nil and HuckShots.IsDemo() == true
end

local function IsoOk(iso)
	if type(iso) ~= "string" or iso == "" then
		return false
	end
	return string.match(iso, ISO_PATTERN) ~= nil
end

local function FormatIso(serverTime)
	if type(serverTime) ~= "number" or type(date) ~= "function" then
		return nil
	end
	local ok, stamp = pcall(date, "!%Y-%m-%dT%H:%M:%SZ", serverTime)
	if ok and type(stamp) == "string" and stamp ~= "" then
		return stamp
	end
	return nil
end

local function StampSide(iso, serverTime)
	local epoch
	if type(serverTime) == "number" then
		epoch = serverTime
	end
	local stamp
	if IsoOk(iso) then
		stamp = iso
	end
	if stamp == nil then
		stamp = FormatIso(epoch)
	end
	if epoch == nil and stamp == nil then
		return nil
	end
	return { epoch = epoch, iso = stamp }
end

function Capture.StampCompare(isoA, serverA, isoB, serverB)
	local a = StampSide(isoA, serverA)
	local b = StampSide(isoB, serverB)
	if a == nil or b == nil then
		return "unknown"
	end
	if type(a.epoch) == "number" and type(b.epoch) == "number" then
		if a.epoch == b.epoch then
			return "same"
		end
		return "split"
	end
	if type(a.iso) == "string" and type(b.iso) == "string" then
		if a.iso == b.iso then
			return "same"
		end
		return "split"
	end
	return "unknown"
end

local function LiveIdentity()
	if HuckIdentity == nil or HuckIdentity.Live == nil then
		return { name = nil }
	end
	return HuckIdentity.Live()
end

local function IdentityReadable(character)
	if type(character) ~= "table" or type(character.name) ~= "string" or character.name == "" then
		return false
	end
	if HuckIdentity == nil or HuckIdentity.RealmForms == nil then
		return false
	end
	local forms = HuckIdentity.RealmForms(character)
	return type(forms) == "table" and #forms > 0
end

local function PrefsKey(character)
	if not IdentityReadable(character) then
		return nil
	end
	local forms = HuckIdentity.RealmForms(character)
	local i = 1
	while i <= #forms do
		local stripped = HuckIdentity.StripSpaces(forms[i])
		if stripped ~= nil then
			return character.name .. "\0" .. stripped
		end
		i = i + 1
	end
	return nil
end

local function CharactersMap(create)
	if type(HuckDB) ~= "table" then
		if create ~= true then
			return nil
		end
		HuckDB = {}
	end
	if type(HuckDB.ui) ~= "table" then
		if create ~= true then
			return nil
		end
		HuckDB.ui = {}
	end
	if type(HuckDB.ui.characters) ~= "table" then
		if create ~= true then
			return nil
		end
		HuckDB.ui.characters = {}
	end
	return HuckDB.ui.characters
end

local function FindPrefsRow(character)
	local map = CharactersMap(false)
	if type(map) ~= "table" or type(character) ~= "table" then
		return nil, nil
	end
	if HuckIdentity == nil or HuckIdentity.Same == nil then
		return nil, nil
	end
	local firstRow
	local firstKey
	for key, row in pairs(map) do
		if type(row) == "table" and HuckIdentity.Same(row, character) then
			if firstRow == nil then
				firstRow = row
				firstKey = key
			end
		end
	end
	return firstRow, firstKey
end

local function ValidGoalGold(value)
	if type(value) ~= "number" then
		return false
	end
	if value <= 0 then
		return false
	end
	return value % 1 == 0
end

local function EnsurePrefsRow(character)
	if HuckIdentity ~= nil and HuckIdentity.ApplyRealmFallback ~= nil then
		character = HuckIdentity.ApplyRealmFallback(character)
	end
	local map = CharactersMap(true)
	local row, key = FindPrefsRow(character)
	if type(row) == "table" then
		row.name = character.name
		if type(character.realm) == "string" and character.realm ~= "" then
			row.realm = character.realm
		elseif type(character.normalizedRealm) == "string" and character.normalizedRealm ~= "" then
			row.realm = character.normalizedRealm
		elseif type(character.unitRealm) == "string" and character.unitRealm ~= "" then
			row.realm = character.unitRealm
		end
		if type(character.normalizedRealm) == "string" and character.normalizedRealm ~= "" then
			row.normalizedRealm = character.normalizedRealm
		end
		if type(character.unitRealm) == "string" and character.unitRealm ~= "" then
			row.unitRealm = character.unitRealm
		end
		return row, key
	end
	key = PrefsKey(character)
	if key == nil then
		return nil, nil
	end
	row = {
		name = character.name,
		realm = character.realm or character.normalizedRealm or character.unitRealm,
		normalizedRealm = character.normalizedRealm,
		unitRealm = character.unitRealm,
	}
	map[key] = row
	return row, key
end

function Capture.SavingsGoal(character)
	if DemoActive() then
		return {
			gold = DEFAULT_SAVINGS_GOLD,
			copper = DEFAULT_SAVINGS_GOLD * COPPER_PER_GOLD,
			source = "demo",
			label = "Likely",
		}
	end
	if type(character) ~= "table" then
		character = LiveIdentity()
	end
	local gold = DEFAULT_SAVINGS_GOLD
	local source = "default"
	local label = "Likely"
	local row = FindPrefsRow(character)
	if type(row) == "table" and ValidGoalGold(row.savingsGoalGold) then
		gold = row.savingsGoalGold
		source = "override"
		label = nil
	end
	return {
		gold = gold,
		copper = gold * COPPER_PER_GOLD,
		source = source,
		label = label,
	}
end

function Capture.SetSavingsGoalGold(gold)
	if DemoActive() then
		return
	end
	if not ValidGoalGold(gold) then
		return
	end
	local character = LiveIdentity()
	if not IdentityReadable(character) then
		return
	end
	local row = EnsurePrefsRow(character)
	if type(row) ~= "table" then
		return
	end
	row.savingsGoalGold = gold
end

function Capture.ResetSavingsGoal()
	if DemoActive() then
		return
	end
	local character = LiveIdentity()
	if not IdentityReadable(character) then
		return
	end
	local row = FindPrefsRow(character)
	if type(row) == "table" then
		row.savingsGoalGold = nil
	end
end

local DEMO_PREFS = {
	keepItems = {},
	reservedCounts = {},
	listingMinCopper = 0,
}

function Capture.DemoPrefs()
	return {
		keepItems = DEMO_PREFS.keepItems,
		reservedCounts = DEMO_PREFS.reservedCounts,
		listingMinCopper = DEMO_PREFS.listingMinCopper,
	}
end

function Capture.LivePrefs(create)
	if DemoActive() then
		return nil
	end
	local character = LiveIdentity()
	if not IdentityReadable(character) then
		return nil
	end
	if create == true then
		local row = EnsurePrefsRow(character)
		return row
	end
	local row = FindPrefsRow(character)
	return row
end

function Capture.KeepMap(character)
	if DemoActive() then
		return DEMO_PREFS.keepItems
	end
	if type(character) ~= "table" then
		character = LiveIdentity()
	end
	local row = FindPrefsRow(character)
	if type(row) ~= "table" or type(row.keepItems) ~= "table" then
		return {}
	end
	return row.keepItems
end

function Capture.ReservedMap(character)
	if DemoActive() then
		return DEMO_PREFS.reservedCounts
	end
	if type(character) ~= "table" then
		character = LiveIdentity()
	end
	local row = FindPrefsRow(character)
	if type(row) ~= "table" or type(row.reservedCounts) ~= "table" then
		return {}
	end
	return row.reservedCounts
end

function Capture.KeepItem(character, itemId)
	local map = Capture.KeepMap(character)
	if type(itemId) ~= "number" then
		return false
	end
	return map[itemId] == true or map[tostring(itemId)] == true
end

function Capture.SetKeepItem(itemId, keep)
	if DemoActive() then
		return
	end
	if type(itemId) ~= "number" then
		return
	end
	local character = LiveIdentity()
	if not IdentityReadable(character) then
		return
	end
	local row = EnsurePrefsRow(character)
	if type(row) ~= "table" then
		return
	end
	if type(row.keepItems) ~= "table" then
		row.keepItems = {}
	end
	if keep == true then
		row.keepItems[itemId] = true
	else
		row.keepItems[itemId] = nil
	end
end

function Capture.ReservedCount(character, itemId)
	local map = Capture.ReservedMap(character)
	if type(itemId) ~= "number" then
		return 0
	end
	local value = map[itemId]
	if value == nil then
		value = map[tostring(itemId)]
	end
	if type(value) == "number" and value > 0 then
		return value
	end
	return 0
end

function Capture.SetReservedCount(itemId, count)
	if DemoActive() then
		return
	end
	if type(itemId) ~= "number" then
		return
	end
	local character = LiveIdentity()
	if not IdentityReadable(character) then
		return
	end
	local row = EnsurePrefsRow(character)
	if type(row) ~= "table" then
		return
	end
	if type(row.reservedCounts) ~= "table" then
		row.reservedCounts = {}
	end
	if type(count) ~= "number" or count <= 0 then
		row.reservedCounts[itemId] = nil
		return
	end
	row.reservedCounts[itemId] = math.floor(count)
end

function Capture.ListingMinCopper(character)
	if DemoActive() then
		local value = DEMO_PREFS.listingMinCopper
		if type(value) == "number" and value > 0 then
			return value
		end
		return 0
	end
	if type(character) ~= "table" then
		character = LiveIdentity()
	end
	local row = FindPrefsRow(character)
	if type(row) == "table" and type(row.listingMinCopper) == "number" and row.listingMinCopper > 0 then
		return row.listingMinCopper
	end
	return 0
end

function Capture.SetListingMinCopper(copper)
	if DemoActive() then
		return
	end
	local character = LiveIdentity()
	if not IdentityReadable(character) then
		return
	end
	local row = EnsurePrefsRow(character)
	if type(row) ~= "table" then
		return
	end
	if type(copper) ~= "number" or copper <= 0 then
		row.listingMinCopper = nil
		return
	end
	row.listingMinCopper = math.floor(copper)
end

local function SavedSection(name, character)
	if type(HuckDB) ~= "table" or type(HuckDB.latest) ~= "table" then
		return nil
	end
	local latest = HuckDB.latest
	if HuckIdentity == nil or not HuckIdentity.Same(latest.character, character) then
		return nil
	end
	if type(latest[name]) == "table" then
		return latest[name]
	end
	return nil
end

local function BankUsable(bank)
	if type(bank) ~= "table" then
		return false
	end
	if bank.scanned == true or bank.fromCache == true then
		return true
	end
	if type(bank.items) == "table" and #bank.items > 0 then
		return true
	end
	return false
end

local function PreferBank(saved, live)
	if BankUsable(live) and not BankUsable(saved) then
		return live
	end
	if BankUsable(saved) then
		return saved
	end
	if type(live) == "table" then
		return live
	end
	return saved
end

local function Assemble(view)
	local snapshot = {}
	local group = view.wealthGroup
	local identity = view.identity
	if type(group) == "table" then
		snapshot.character = group.character
		snapshot.equipment = group.equipment
		snapshot.bags = group.bags
		snapshot.wealth = group.wealth
		snapshot.capturedAt = group.capturedAt
		snapshot.serverTime = group.serverTime
		if type(group.character) == "table" then
			identity = group.character
		end
	end
	if type(view.quests) == "table" then
		snapshot.quests = view.quests.data
	end
	if type(view.skills) == "table" then
		snapshot.skills = view.skills.data
	end
	local savedBank = SavedSection("bank", identity)
	local liveBank
	if type(view.bank) == "table" then
		liveBank = view.bank.data
	end
	snapshot.bank = PreferBank(savedBank, liveBank)
	snapshot.recipes = SavedSection("recipes", identity)
	if snapshot.recipes == nil and type(view.recipes) == "table" then
		snapshot.recipes = view.recipes.data
	end
	local lookup
	if type(view.prices) == "table" then
		snapshot.prices = view.prices.data
		lookup = view.prices.lookup
		if type(view.prices.coverage) == "table" then
			snapshot.priceCoverage = view.prices.coverage
		end
	else
		snapshot.prices = SavedSection("prices", identity)
	end
	if snapshot.priceCoverage == nil then
		if type(HuckCapture.CollectPriceCoverage) == "function" then
			snapshot.priceCoverage = HuckCapture.CollectPriceCoverage(
				snapshot.equipment,
				snapshot.bags,
				snapshot.bank,
				snapshot.prices,
				lookup
			)
		else
			snapshot.priceCoverage = SavedSection("priceCoverage", identity)
		end
	end
	snapshot.advice = view.advice
	snapshot.client = view.client
	snapshot.location = view.location
	if snapshot.capturedAt == nil and type(view.capturedAt) == "string" then
		snapshot.capturedAt = view.capturedAt
	end
	if snapshot.serverTime == nil and type(view.serverTime) == "number" then
		snapshot.serverTime = view.serverTime
	end
	if HuckCharacter ~= nil and HuckCharacter.Summarize ~= nil then
		snapshot.professions = HuckCharacter.Summarize(snapshot.skills, snapshot.recipes)
	else
		snapshot.professions = view.professions
	end
	return snapshot
end

function Capture.Select()
	if DemoActive() then
		local snapshot
		if HuckShots.ViewSnapshot ~= nil then
			snapshot = HuckShots.ViewSnapshot()
		end
		return {
			source = "demo",
			snapshot = snapshot,
			wealthGroup = nil,
			adviceState = "ok",
			pending = false,
			deferred = nil,
		}
	end
	local live = LiveIdentity()
	local view = Capture.view
	if type(view) == "table" and HuckIdentity ~= nil and HuckIdentity.Same(view.identity, live) then
		return {
			source = "live",
			snapshot = Assemble(view),
			wealthGroup = view.wealthGroup,
			adviceState = view.adviceState or "ok",
			pending = Capture.pending == true,
			deferred = Capture.deferred,
		}
	end
	if type(HuckDB) == "table" and type(HuckDB.latest) == "table" then
		local latest = HuckDB.latest
		if HuckIdentity ~= nil and HuckIdentity.Same(latest.character, live) then
			return {
				source = "saved",
				snapshot = latest,
				wealthGroup = nil,
				adviceState = "ok",
				pending = Capture.pending == true,
				deferred = Capture.deferred,
			}
		end
	end
	return {
		source = "none",
		snapshot = nil,
		wealthGroup = nil,
		adviceState = "unavailable",
		pending = Capture.pending == true,
		deferred = Capture.deferred,
	}
end

function Capture.Status()
	local selected = Capture.Select()
	local dirty = Capture.dirty
	if type(dirty) ~= "table" then
		dirty = {}
	end
	return {
		pending = Capture.pending == true,
		deferred = Capture.deferred,
		dirty = dirty,
		identityOk = IdentityReadable(LiveIdentity()),
		source = selected.source,
		adviceState = selected.adviceState,
	}
end

function Capture.Request()
end

function Capture.Seed()
end

function Capture.Invalidate()
	Capture.view = nil
	Capture.pending = false
	Capture.deferred = nil
	Capture.dirty = {}
end

function Capture.SetFamilyEnabled()
end

HuckCapture = Capture
