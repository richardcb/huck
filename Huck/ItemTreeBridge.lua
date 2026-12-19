local SUPPORTED_VERSION = 1
local MAX_QUEST_IDS = 5
local MAX_TAGS = 6
local MAX_TAG_LEN = 32
local MAX_TEXT_LEN = 40
local MAX_SCAN = 200
local UP_TO_PART_KEYS = { "crates", "route", "stock", "quests" }

local injectedApi = nil
local subscribedApi = nil
local subscribers = {}

local function Bool(value)
	return HuckIdentity.StoreValue(value) == true
end

local function PositiveInt(value)
	local num = HuckIdentity.StoreValue(value)
	if type(num) ~= "number" or num ~= num or num == math.huge or num == -math.huge then
		return nil
	end
	if num <= 0 or math.floor(num) ~= num then
		return nil
	end
	return num
end

local function FiniteNumber(value)
	local num = HuckIdentity.StoreValue(value)
	if type(num) ~= "number" or num ~= num or num == math.huge or num == -math.huge then
		return nil
	end
	return num
end

local function SanitizeText(value, maxLen)
	local raw = HuckIdentity.StoreValue(value)
	if type(raw) ~= "string" then
		return nil
	end
	local out = raw
	out = string.gsub(out, "|c%x%x%x%x%x%x%x%x", "")
	out = string.gsub(out, "|c%x%x%x%x%x%x", "")
	out = string.gsub(out, "|r", "")
	out = string.gsub(out, "|H.-|h(.-)|h", "%1")
	out = string.gsub(out, "|H.-|h", "")
	out = string.gsub(out, "|T.-|t", "")
	out = string.gsub(out, "|A.-|a", "")
	out = string.gsub(out, "|K.-|k", "")
	out = string.gsub(out, "|n", " ")
	out = string.gsub(out, "|h", "")
	out = string.gsub(out, "|%a", "")
	out = string.gsub(out, "|", "")
	out = string.gsub(out, "[%c\127]", "")
	out = string.gsub(out, "%s+", " ")
	out = string.match(out, "^%s*(.-)%s*$") or ""
	if out == "" then
		return nil
	end
	local limit = maxLen or MAX_TEXT_LEN
	if #out > limit then
		out = string.sub(out, 1, limit)
		out = string.match(out, "^%s*(.-)%s*$") or ""
		if out == "" then
			return nil
		end
	end
	return out
end

local function InLockdown()
	if type(InCombatLockdown) ~= "function" then
		return false
	end
	local ok, raw = pcall(InCombatLockdown)
	if not ok then
		return true
	end
	local value = HuckIdentity.StoreValue(raw)
	if value == nil then
		return true
	end
	return value == true
end

local function IsHuckDemo(opts)
	if type(opts) == "table" and opts.demo == true then
		return true
	end
	if type(opts) == "table" and opts.forExport == true then
		return false
	end
	if HuckShots ~= nil and type(HuckShots.IsDemo) == "function" then
		local ok, value = pcall(HuckShots.IsDemo)
		if ok and value == true then
			return true
		end
	end
	return false
end

local function IsHuckShotsActive(opts)
	if IsHuckDemo(opts) then
		return true
	end
	if HuckShots ~= nil and type(HuckShots.IsRunning) == "function" then
		local ok, value = pcall(HuckShots.IsRunning)
		if ok and value == true then
			return true
		end
	end
	return false
end

local function ResolveAPI(opts)
	if type(opts) == "table" then
		if opts.itemTreeApi ~= nil then
			return opts.itemTreeApi
		end
		if opts.api ~= nil then
			return opts.api
		end
	end
	if injectedApi ~= nil then
		return injectedApi
	end
	return ItemTreeAPI
end

local function Available(opts)
	if IsHuckDemo(opts) then
		return false
	end
	local api = ResolveAPI(opts)
	if not HuckIdentity.CanAccessTable(api) then
		return false
	end
	if HuckIdentity.StoreValue(api.version) ~= SUPPORTED_VERSION then
		return false
	end
	local demo = api.demo
	if demo ~= nil then
		if not HuckIdentity.CanAccessTable(demo) then
			return false
		end
		if Bool(demo.on) then
			return false
		end
	end
	return true
end

local function IsReady(opts)
	if not Available(opts) then
		return false
	end
	local api = ResolveAPI(opts)
	if type(api.IsReady) ~= "function" then
		return false
	end
	local ok, ready = pcall(api.IsReady)
	return ok == true and Bool(ready)
end

local function RequestDataIfSafe(opts)
	if not Available(opts) then
		return false
	end
	if IsReady(opts) then
		return true
	end
	if InLockdown() then
		return false
	end
	local api = ResolveAPI(opts)
	if type(api.RequestData) ~= "function" then
		return false
	end
	local ok, loaded = pcall(api.RequestData)
	return ok == true and Bool(loaded)
end

local function BoundedQuestIds(list)
	local out = {}
	if not HuckIdentity.CanAccessTable(list) then
		return out
	end
	local seen = {}
	local n = #list
	if n > MAX_SCAN then
		n = MAX_SCAN
	end
	local i = 1
	while i <= n do
		local id = PositiveInt(list[i])
		if id ~= nil and seen[id] ~= true then
			seen[id] = true
			out[#out + 1] = id
		end
		i = i + 1
	end
	table.sort(out)
	while #out > MAX_QUEST_IDS do
		table.remove(out)
	end
	return out
end

local function BoundedTags(list)
	local out = {}
	if not HuckIdentity.CanAccessTable(list) then
		return out
	end
	local seen = {}
	local n = #list
	if n > MAX_SCAN then
		n = MAX_SCAN
	end
	local i = 1
	while i <= n and #out < MAX_TAGS do
		local tag = SanitizeText(list[i], MAX_TAG_LEN)
		if tag ~= nil and seen[tag] ~= true then
			seen[tag] = true
			out[#out + 1] = tag
		end
		i = i + 1
	end
	return out
end

local function CopyUpToParts(parts)
	if not HuckIdentity.CanAccessTable(parts) then
		return nil
	end
	local out = {}
	local count = 0
	local i = 1
	while i <= #UP_TO_PART_KEYS do
		local key = UP_TO_PART_KEYS[i]
		local value = PositiveInt(parts[key])
		if value ~= nil then
			out[key] = value
			count = count + 1
		end
		i = i + 1
	end
	if count == 0 then
		return nil
	end
	return out
end

local function BuildContext(facts, heldMail)
	local keep = HuckIdentity.CanAccessTable(facts.keep) and facts.keep or nil
	local quests = HuckIdentity.CanAccessTable(facts.quests) and facts.quests or nil
	local route = HuckIdentity.CanAccessTable(facts.route) and facts.route or nil
	local crate = keep ~= nil and HuckIdentity.CanAccessTable(keep.crate) and keep.crate or nil
	local darkmoon = keep ~= nil and HuckIdentity.CanAccessTable(keep.darkmoon) and keep.darkmoon or nil

	local keepOff = keep ~= nil and Bool(keep.off)

	return {
		known = Bool(facts.known),
		noDisenchant = Bool(facts.noDisenchant),
		marked = keep ~= nil and Bool(keep.marked) and not keepOff,
		never = keep ~= nil and Bool(keep.never),
		always = keep ~= nil and Bool(keep.always),
		tool = keep ~= nil and Bool(keep.tool),
		finished = keep ~= nil and Bool(keep.finished),
		staleQuest = quests ~= nil and Bool(quests.stale),
		questPredicted = quests ~= nil and Bool(quests.predicted),
		questNeeds = BoundedQuestIds(quests ~= nil and quests.needs or nil),
		questStarts = BoundedQuestIds(quests ~= nil and quests.starts or nil),
		crateVerdict = crate ~= nil and SanitizeText(crate.verdict, MAX_TEXT_LEN) or nil,
		crateFavour = crate ~= nil and FiniteNumber(crate.favour) or nil,
		darkmoonQuest = darkmoon ~= nil and PositiveInt(darkmoon.quest) or nil,
		darkmoonCount = darkmoon ~= nil and PositiveInt(darkmoon.count) or nil,
		routeNeeded = route ~= nil and Bool(route.needed),
		routeNeed = route ~= nil and PositiveInt(route.need) or nil,
		routeProfession = route ~= nil and SanitizeText(route.profession, MAX_TEXT_LEN) or nil,
		upTo = keep ~= nil and PositiveInt(keep.upTo) or nil,
		upToParts = CopyUpToParts(keep ~= nil and keep.upToParts or nil),
		tags = BoundedTags(keep ~= nil and keep.tags or nil),
		heldMail = heldMail,
	}
end

local function GetContext(itemId, link, opts)
	local id = PositiveInt(itemId)
	if id == nil then
		return nil
	end
	if not Available(opts) or not IsReady(opts) then
		return nil
	end
	local api = ResolveAPI(opts)
	if type(api.GetItemFacts) ~= "function" then
		return nil
	end
	local safeLink = HuckIdentity.StoreValue(link)
	if type(safeLink) ~= "string" or safeLink == "" then
		safeLink = nil
	end
	local ok, facts = pcall(api.GetItemFacts, id, safeLink)
	if ok ~= true or not HuckIdentity.CanAccessTable(facts) then
		return nil
	end
	local heldMail = nil
	if type(api.GetHeldCounts) == "function" then
		local okHeld, _, _, mail = pcall(api.GetHeldCounts, id)
		if okHeld == true then
			heldMail = PositiveInt(mail)
		end
	end
	local okBuild, ctx = pcall(BuildContext, facts, heldMail)
	if okBuild ~= true or type(ctx) ~= "table" then
		return nil
	end
	return ctx
end

local function AddSubscriber(onChange)
	if type(onChange) ~= "function" then
		return
	end
	local i = 1
	while i <= #subscribers do
		if subscribers[i] == onChange then
			return
		end
		i = i + 1
	end
	subscribers[#subscribers + 1] = onChange
end

local function Subscribe(onChange, opts)
	if not Available(opts) then
		return false
	end
	local api = ResolveAPI(opts)
	if subscribedApi == api then
		AddSubscriber(onChange)
		return true
	end
	subscribedApi = api
	subscribers = {}
	AddSubscriber(onChange)
	local function dispatch(kind, itemIds)
		if IsHuckShotsActive(opts) then
			return
		end
		if not Available(opts) then
			return
		end
		local i = 1
		while i <= #subscribers do
			local fn = subscribers[i]
			if type(fn) == "function" then
				pcall(fn, kind, itemIds)
			end
			i = i + 1
		end
	end
	local registered = false
	if type(api.RegisterReadyCallback) == "function" then
		local ok = pcall(api.RegisterReadyCallback, function()
			dispatch("ready")
		end)
		if ok == true then
			registered = true
		end
	end
	if type(api.RegisterChangeCallback) == "function" then
		local ok = pcall(api.RegisterChangeCallback, function(what, itemIds)
			dispatch(HuckIdentity.StoreValue(what) or "change", itemIds)
		end)
		if ok == true then
			registered = true
		end
	end
	if not registered then
		subscribedApi = nil
		subscribers = {}
	end
	return registered
end

local function SetAPI(mockApi)
	injectedApi = mockApi
	subscribedApi = nil
	subscribers = {}
end

HuckItemTree = {
	SUPPORTED_VERSION = SUPPORTED_VERSION,
	MAX_QUEST_IDS = MAX_QUEST_IDS,
	MAX_TAGS = MAX_TAGS,
	Available = Available,
	IsReady = IsReady,
	RequestDataIfSafe = RequestDataIfSafe,
	Subscribe = Subscribe,
	GetContext = GetContext,
	SetAPI = SetAPI,
	SanitizeText = SanitizeText,
}
