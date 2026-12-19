local LEDGER_SCHEMA_VERSION = 1
local MAX_RECORDS = 200
local MAX_POOL = 80
local MAX_KIND = 40
local COALESCE_SECONDS = 0.25
local EVIDENCE_TTL = 2.0
local EXTRA_EVENTS = {
	"CHAT_MSG_MONEY",
	"MERCHANT_SHOW",
	"MERCHANT_CLOSED",
	"QUEST_TURNED_IN",
	"QUEST_COMPLETE",
	"MAIL_INBOX_UPDATE",
	"MAIL_SHOW",
	"MAIL_CLOSED",
	"MAIL_SUCCESS",
	"AUCTION_HOUSE_SHOW",
	"AUCTION_HOUSE_CLOSED",
	"PLAYER_TRADE_MONEY",
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"PLAYER_LOGOUT",
}

local lastMoney = nil
local lastGoodMoney = nil
local window = nil
local pool = {}
local merchantOpen = false
local auctionOpen = false
local mailOpen = false
local repairCost = nil
local inboxMoney = nil
local inboxCod = nil
local inboxReturned = false
local auctionInvoiceCopper = nil
local inboxAmounts = {}
local invoiceAmounts = {}
local inboxCodAmounts = {}
local buybackPrice = nil
local questRewardCopper = nil
local frame
local lastIdentity = nil
local flushGen = 0
local inboxSampleAt = nil
local repairSampleAt = nil
local journalatorConsumed = {}
local journalatorConsumedIdentity = nil
local pendingReloadSnapshot = false
local sessionRecordIds = {}
local sessionRowServerTime = {}

local function StoreNumber(value)
	if value == nil or HuckIdentity.IsSecret(value) or not HuckIdentity.CanAccess(value) then
		return nil
	end
	if type(value) ~= "number" then
		return nil
	end
	return value
end

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return
	end
	local packed = { pcall(fn, ...) }
	if not packed[1] then
		return
	end
	return packed[2], packed[3], packed[4], packed[5], packed[6], packed[7], packed[8], packed[9], packed[10], packed[11]
end

local function IsoNow()
	if date and GetServerTime then
		local ok, formatted = pcall(date, "!%Y-%m-%dT%H:%M:%SZ", GetServerTime())
		if ok then
			return formatted
		end
	end
	return nil
end

local function IsoAt(serverTime)
	if date and type(serverTime) == "number" then
		local ok, formatted = pcall(date, "!%Y-%m-%dT%H:%M:%SZ", serverTime)
		if ok then
			return formatted
		end
	end
	return IsoNow()
end

local function GameTime()
	if GetTime then
		return StoreNumber(SafeCall(GetTime))
	end
	return nil
end

local function ReadServerTime()
	if GetServerTime then
		return StoreNumber(SafeCall(GetServerTime))
	end
	return nil
end

local function ReadMoney()
	return StoreNumber(SafeCall(GetMoney))
end

local function KindToken(value)
	if type(value) ~= "string" then
		return nil
	end
	if #value > MAX_KIND then
		return nil
	end
	if string.match(value, "^[a-z][a-z0-9_]*$") == nil then
		return nil
	end
	return value
end

local function StripMoneyDecorations(text)
	if type(text) ~= "string" then
		return ""
	end
	local out = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
	out = string.gsub(out, "|r", "")
	out = string.gsub(out, ",", "")
	return out
end

local function ParseCopperFromMoneyText(text)
	if type(text) ~= "string" then
		return nil
	end
	local coin = tonumber(string.match(text, "coin:(%d+)"))
	if coin ~= nil then
		return coin
	end
	local cleaned = StripMoneyDecorations(text)
	local gold = tonumber(string.match(cleaned, "(%d+)|T[^|]*GoldIcon"))
		or tonumber(string.match(cleaned, "(%d+)%s+[Gg]old"))
		or 0
	local silver = tonumber(string.match(cleaned, "(%d+)|T[^|]*SilverIcon"))
		or tonumber(string.match(cleaned, "(%d+)%s+[Ss]ilver"))
		or 0
	local copper = tonumber(string.match(cleaned, "(%d+)|T[^|]*CopperIcon"))
		or tonumber(string.match(cleaned, "(%d+)%s+[Cc]opper"))
		or 0
	if gold == 0 and silver == 0 and copper == 0 then
		gold = tonumber(string.match(cleaned, "GoldIcon[^%d]*(%d+)")) or 0
		silver = tonumber(string.match(cleaned, "SilverIcon[^%d]*(%d+)")) or 0
		copper = tonumber(string.match(cleaned, "CopperIcon[^%d]*(%d+)")) or 0
	end
	if gold == 0 and silver == 0 and copper == 0 then
		return nil
	end
	return gold * 10000 + silver * 100 + copper
end

local function EnsureStore()
	if type(HuckDB) ~= "table" then
		HuckDB = {}
	end
	local db = HuckDB.ledger
	if type(db) ~= "table" then
		db = {}
		HuckDB.ledger = db
	end
	db.schemaVersion = LEDGER_SCHEMA_VERSION
	if type(db.byCharacter) ~= "table" then
		db.byCharacter = {}
	end
	return db
end

local function CharacterStore(storageId)
	local db = EnsureStore()
	if type(storageId) ~= "string" or storageId == "" then
		return nil
	end
	local row = db.byCharacter[storageId]
	if type(row) ~= "table" then
		row = {
			observedDeltaCopper = 0,
			attributedCopper = 0,
			unknownCopper = 0,
			complete = true,
			truncated = false,
			gap = false,
			records = {},
			periods = {},
			nextId = 1,
		}
		db.byCharacter[storageId] = row
	end
	if type(row.records) ~= "table" then
		row.records = {}
	end
	if type(row.nextId) ~= "number" or row.nextId < 1 then
		row.nextId = 1
	end
	if type(row.observedDeltaCopper) ~= "number" then
		row.observedDeltaCopper = 0
	end
	if type(row.attributedCopper) ~= "number" then
		row.attributedCopper = 0
	end
	if type(row.unknownCopper) ~= "number" then
		row.unknownCopper = 0
	end
	if type(row.periods) ~= "table" then
		row.periods = {}
	end
	return row
end

local function RecomputeComplete(store)
	store.complete = (store.attributedCopper + store.unknownCopper == store.observedDeltaCopper) and store.gap ~= true
end

local function UniqueKinds(events)
	local seen = {}
	local kinds = {}
	local i = 1
	while i <= #events do
		local kind = events[i].kind
		if kind ~= nil and seen[kind] ~= true then
			seen[kind] = true
			kinds[#kinds + 1] = kind
		end
		i = i + 1
	end
	return kinds
end

local function DedupeSampleKind(kind)
	return kind == "mail_inbox" or kind == "auction_invoice" or kind == "mail_cod"
end

local function DedupeEvents(events)
	local seen = {}
	local out = {}
	local i = 1
	while i <= #events do
		local row = events[i]
		if DedupeSampleKind(row.kind) then
			local copper = row.copper
			if type(copper) ~= "number" then
				copper = ""
			end
			local key = tostring(row.kind) .. ":" .. tostring(copper)
			if seen[key] ~= true then
				seen[key] = true
				out[#out + 1] = row
			end
		else
			out[#out + 1] = row
		end
		i = i + 1
	end
	return out
end

local function CopyNumberList(src)
	local out = {}
	if type(src) ~= "table" then
		return out
	end
	local i = 1
	while i <= #src do
		if type(src[i]) == "number" then
			out[#out + 1] = src[i]
		end
		i = i + 1
	end
	return out
end

local function SumNumberList(list)
	local sum = 0
	if type(list) ~= "table" then
		return 0
	end
	local i = 1
	while i <= #list do
		if type(list[i]) == "number" then
			sum = sum + list[i]
		end
		i = i + 1
	end
	return sum
end

local function NumberListMatches(list, expected)
	if type(list) ~= "table" or type(expected) ~= "number" then
		return false
	end
	local sum = 0
	local found = false
	local i = 1
	while i <= #list do
		local copper = list[i]
		if type(copper) == "number" then
			if copper == expected then
				return true
			end
			sum = sum + copper
			found = true
		end
		i = i + 1
	end
	return found and sum == expected
end

local function RemoveNumberAmount(list, expected)
	if type(list) ~= "table" or type(expected) ~= "number" then
		return false
	end
	local i = 1
	while i <= #list do
		if list[i] == expected then
			table.remove(list, i)
			return true
		end
		i = i + 1
	end
	if NumberListMatches(list, expected) then
		while #list > 0 do
			table.remove(list, 1)
		end
		return true
	end
	return false
end

local function NilIfZero(value)
	if type(value) ~= "number" or value == 0 then
		return nil
	end
	return value
end

local function CopperMatches(events, kind, delta)
	local sum = 0
	local found = false
	local i = 1
	while i <= #events do
		if events[i].kind == kind and type(events[i].copper) == "number" then
			if events[i].copper == delta then
				return true
			end
			sum = sum + events[i].copper
			found = true
		end
		i = i + 1
	end
	return found and sum == delta
end

local function LastCopper(events, kind)
	local last = nil
	local i = 1
	while i <= #events do
		if events[i].kind == kind and type(events[i].copper) == "number" then
			last = events[i].copper
		end
		i = i + 1
	end
	return last
end

local function HasKind(events, kind)
	local i = 1
	while i <= #events do
		if events[i].kind == kind then
			return true
		end
		i = i + 1
	end
	return false
end

local function CtxFlag(ctx, name)
	return type(ctx) == "table" and ctx[name] == true
end

local function CtxNumber(ctx, name)
	if type(ctx) ~= "table" then
		return nil
	end
	if type(ctx[name]) == "number" then
		return ctx[name]
	end
	return nil
end

local function EventOrCtxCopper(events, kind, ctx, ctxName)
	local copper = LastCopper(events, kind)
	if copper == nil then
		copper = CtxNumber(ctx, ctxName)
	end
	return copper
end

local function CopperOrCtxMatches(events, kind, expected, ctx, ctxName)
	if type(expected) ~= "number" then
		return false
	end
	if CopperMatches(events, kind, expected) then
		return true
	end
	return CtxNumber(ctx, ctxName) == expected
end

local function CtxList(ctx, name)
	if type(ctx) ~= "table" then
		return nil
	end
	if type(ctx[name]) == "table" then
		return ctx[name]
	end
	return nil
end

local function MailAmountMatches(events, kind, expected, ctx, sumName, listName)
	if CopperOrCtxMatches(events, kind, expected, ctx, sumName) then
		return true
	end
	return NumberListMatches(CtxList(ctx, listName), expected)
end

local function AppendMerchant(matches, delta, events, ctx)
	local merchant = HasKind(events, "merchant_open") or CtxFlag(ctx, "merchantOpen")
	if not merchant then
		return
	end
	local repairCopper = EventOrCtxCopper(events, "repair_cost", ctx, "repairCost")
	local repairMatch = type(repairCopper) == "number" and repairCopper > 0 and delta == -repairCopper
	if repairMatch then
		matches[#matches + 1] = { source = "repair", confidence = "high" }
		return
	end
	local buyback = EventOrCtxCopper(events, "buyback", ctx, "buybackPrice")
	if delta > 0 and type(buyback) == "number" and buyback == delta then
		matches[#matches + 1] = { source = "vendor_sale", confidence = "high" }
		return
	end
	if #matches > 0 then
		return
	end
	if delta < 0 then
		matches[#matches + 1] = { source = "purchase", confidence = "medium" }
		return
	end
	if delta > 0 then
		matches[#matches + 1] = { source = "vendor_sale", confidence = "medium" }
	end
end

local function MailEvidence(events, ctx)
	return HasKind(events, "mail_inbox")
		or HasKind(events, "mail_open")
		or HasKind(events, "mail_cod")
		or HasKind(events, "mail_returned")
		or HasKind(events, "mail_success")
		or HasKind(events, "auction_invoice")
		or CtxFlag(ctx, "mailOpen")
		or CtxNumber(ctx, "inboxMoney") ~= nil
		or CtxNumber(ctx, "auctionInvoiceCopper") ~= nil
		or CtxNumber(ctx, "inboxCod") ~= nil
		or (type(CtxList(ctx, "inboxAmounts")) == "table" and #CtxList(ctx, "inboxAmounts") > 0)
		or (type(CtxList(ctx, "invoiceAmounts")) == "table" and #CtxList(ctx, "invoiceAmounts") > 0)
end

local function AppendMail(matches, delta, events, ctx)
	local mail = MailEvidence(events, ctx)
	local auctionMail = mail and delta > 0 and MailAmountMatches(events, "auction_invoice", delta, ctx, "auctionInvoiceCopper", "invoiceAmounts")
	local inboxMatch = mail and delta > 0 and MailAmountMatches(events, "mail_inbox", delta, ctx, "inboxMoney", "inboxAmounts")
	local auctionUi = HasKind(events, "auction_house") or CtxFlag(ctx, "auctionOpen")
	if auctionMail then
		matches[#matches + 1] = { source = "auction", confidence = "medium" }
	elseif inboxMatch then
		if auctionUi then
			matches[#matches + 1] = { source = "auction", confidence = "medium" }
		elseif HasKind(events, "mail_returned") or CtxFlag(ctx, "inboxReturned") then
			matches[#matches + 1] = { source = "transfer_refund", confidence = "high" }
		else
			matches[#matches + 1] = { source = "transfer_refund", confidence = "medium" }
		end
	elseif auctionUi and delta > 0 then
		matches[#matches + 1] = { source = "auction", confidence = "low" }
	end
	if mail and delta < 0 and MailAmountMatches(events, "mail_cod", -delta, ctx, "inboxCod", "inboxCodAmounts") then
		matches[#matches + 1] = { source = "transfer_refund", confidence = "medium" }
	end
end

local function UniqueMatch(matches)
	if #matches == 0 then
		return "unknown", "unknown"
	end
	local source = matches[1].source
	local confidence = matches[1].confidence
	local i = 2
	while i <= #matches do
		if matches[i].source ~= source then
			return "unknown", "low"
		end
		i = i + 1
	end
	return source, confidence
end

local function PickSource(delta, events, ctx)
	local matches = {}
	if delta > 0 and CopperMatches(events, "chat_money", delta) then
		matches[#matches + 1] = { source = "loot", confidence = "high" }
	end
	if delta > 0 and (CopperMatches(events, "quest_turned_in", delta) or CopperMatches(events, "quest_complete", delta)) then
		matches[#matches + 1] = { source = "quest", confidence = "high" }
	end
	if #matches == 0 then
		AppendMail(matches, delta, events, ctx)
	else
		AppendMail(matches, delta, events, nil)
	end
	AppendMerchant(matches, delta, events, ctx)
	if HasKind(events, "trade_money") and #matches == 0 then
		matches[#matches + 1] = { source = "transfer_refund", confidence = "low" }
	end
	return UniqueMatch(matches)
end

local function SampleRepair()
	local cost, canRepair = SafeCall(GetRepairAllCost)
	repairCost = StoreNumber(cost)
	repairSampleAt = GameTime()
	if canRepair == true and (repairCost == nil or repairCost == 0) then
		local allowed = SafeCall(CanMerchantRepair)
		if allowed == true then
			repairCost = repairCost or 0
		end
	end
end

local function SampleBuyback()
	buybackPrice = nil
	local n = StoreNumber(SafeCall(GetNumBuybackItems))
	if type(n) ~= "number" or n < 1 then
		return
	end
	local _, _, price = SafeCall(GetBuybackItemInfo, 1)
	buybackPrice = StoreNumber(price)
end

local function SampleInbox()
	inboxMoney = 0
	inboxCod = 0
	inboxReturned = false
	auctionInvoiceCopper = 0
	inboxAmounts = {}
	invoiceAmounts = {}
	inboxCodAmounts = {}
	local n = StoreNumber(SafeCall(GetInboxNumItems))
	if n == nil then
		inboxMoney = nil
		inboxCod = nil
		auctionInvoiceCopper = nil
		inboxAmounts = nil
		invoiceAmounts = nil
		inboxCodAmounts = nil
		inboxSampleAt = nil
		return
	end
	inboxSampleAt = GameTime()
	local i = 1
	while i <= n do
		local _, _, _, _, money, cod, _, _, _, wasReturned = SafeCall(GetInboxHeaderInfo, i)
		money = StoreNumber(money)
		cod = StoreNumber(cod)
		if type(money) == "number" and money > 0 then
			inboxMoney = inboxMoney + money
			inboxAmounts[#inboxAmounts + 1] = money
		end
		if type(cod) == "number" and cod > 0 then
			inboxCod = inboxCod + cod
			inboxCodAmounts[#inboxCodAmounts + 1] = cod
		end
		if wasReturned == true then
			inboxReturned = true
		end
		local invoiceType = SafeCall(GetInboxInvoiceInfo, i)
		if invoiceType == "seller" and type(money) == "number" and money > 0 then
			auctionInvoiceCopper = auctionInvoiceCopper + money
			invoiceAmounts[#invoiceAmounts + 1] = money
		end
		i = i + 1
	end
	inboxMoney = NilIfZero(inboxMoney)
	inboxCod = NilIfZero(inboxCod)
	auctionInvoiceCopper = NilIfZero(auctionInvoiceCopper)
end

local function SampleQuestReward()
	local reward = StoreNumber(SafeCall(GetRewardMoney))
	if reward == nil or reward == 0 then
		reward = StoreNumber(SafeCall(GetQuestLogRewardMoney))
	end
	if type(reward) == "number" then
		questRewardCopper = reward
	else
		questRewardCopper = nil
	end
	return questRewardCopper
end

local function SampleIsFresh(at)
	if type(at) ~= "number" then
		return false
	end
	local now = GameTime()
	if type(now) ~= "number" then
		return true
	end
	return (now - at) <= EVIDENCE_TTL
end

local function CaptureContext()
	local ctx = {
		merchantOpen = merchantOpen,
		auctionOpen = auctionOpen,
		mailOpen = mailOpen,
	}
	if inboxReturned and (mailOpen or SampleIsFresh(inboxSampleAt)) then
		ctx.inboxReturned = true
	end
	if SampleIsFresh(repairSampleAt) or merchantOpen then
		ctx.repairCost = repairCost
	end
	if mailOpen or SampleIsFresh(inboxSampleAt) then
		ctx.inboxMoney = inboxMoney
		ctx.inboxCod = inboxCod
		ctx.auctionInvoiceCopper = auctionInvoiceCopper
		ctx.inboxAmounts = CopyNumberList(inboxAmounts)
		ctx.invoiceAmounts = CopyNumberList(invoiceAmounts)
		ctx.inboxCodAmounts = CopyNumberList(inboxCodAmounts)
	end
	if merchantOpen then
		ctx.buybackPrice = buybackPrice
	end
	if type(questRewardCopper) == "number" then
		ctx.questRewardCopper = questRewardCopper
	end
	return ctx
end

local function MergeContext(target)
	if type(target) ~= "table" then
		return
	end
	if merchantOpen then
		target.merchantOpen = true
	end
	if auctionOpen then
		target.auctionOpen = true
	end
	if mailOpen then
		target.mailOpen = true
	end
	local mailFresh = mailOpen or SampleIsFresh(inboxSampleAt)
	if inboxReturned and mailFresh then
		target.inboxReturned = true
	end
	if type(repairCost) == "number" and (SampleIsFresh(repairSampleAt) or merchantOpen) then
		if target.repairCost == nil or target.repairCost == 0 then
			target.repairCost = repairCost
		end
	end
	if mailFresh then
		if type(inboxMoney) == "number" then
			target.inboxMoney = inboxMoney
		end
		if type(inboxCod) == "number" then
			target.inboxCod = inboxCod
		end
		if type(auctionInvoiceCopper) == "number" then
			target.auctionInvoiceCopper = auctionInvoiceCopper
		end
		if type(inboxAmounts) == "table" then
			target.inboxAmounts = CopyNumberList(inboxAmounts)
		end
		if type(invoiceAmounts) == "table" then
			target.invoiceAmounts = CopyNumberList(invoiceAmounts)
		end
		if type(inboxCodAmounts) == "table" then
			target.inboxCodAmounts = CopyNumberList(inboxCodAmounts)
		end
	end
	if merchantOpen and type(buybackPrice) == "number" then
		target.buybackPrice = buybackPrice
	end
	if type(questRewardCopper) == "number" then
		target.questRewardCopper = questRewardCopper
	end
end

local function AgeOf(row, now)
	if type(now) ~= "number" or type(row) ~= "table" or type(row.at) ~= "number" then
		return nil
	end
	return now - row.at
end

local function TrimPool(now)
	local kept = {}
	local i = 1
	while i <= #pool do
		local row = pool[i]
		local age = AgeOf(row, now)
		if age == nil or age <= EVIDENCE_TTL then
			kept[#kept + 1] = row
		end
		i = i + 1
	end
	pool = kept
end

local function PoolHas(kind, copper)
	local i = 1
	while i <= #pool do
		if pool[i].kind == kind and pool[i].copper == copper then
			return true
		end
		i = i + 1
	end
	return false
end

local function ExactCopperPriority(kind)
	if kind == "chat_money" then
		return 1
	end
	if kind == "quest_turned_in" then
		return 2
	end
	if kind == "quest_complete" then
		return 3
	end
	if kind == "repair_cost" then
		return 4
	end
	if kind == "buyback" then
		return 5
	end
	if kind == "auction_invoice" then
		return 6
	end
	if kind == "mail_inbox" then
		return 7
	end
	if kind == "mail_cod" then
		return 8
	end
	return 50
end

local function TakeMatching(delta, now)
	TrimPool(now)
	local attached = {}
	local kept = {}
	local exact = {}
	local i = 1
	while i <= #pool do
		local row = pool[i]
		local takeFlag = false
		local isExact = false
		if type(row.copper) == "number" then
			if row.copper == delta or row.copper == -delta then
				isExact = true
			end
		elseif row.kind == "mail_success" or row.kind == "mail_returned" or row.kind == "mail_open"
			or row.kind == "trade_money" then
			takeFlag = true
		end
		if takeFlag then
			attached[#attached + 1] = row
		elseif isExact then
			exact[#exact + 1] = row
		else
			kept[#kept + 1] = row
		end
		i = i + 1
	end
	local tookChatSum = false
	if delta > 0 then
		local chatSum = 0
		local chatRows = {}
		local k = 1
		while k <= #kept do
			if kept[k].kind == "chat_money" and type(kept[k].copper) == "number" then
				chatSum = chatSum + kept[k].copper
				chatRows[#chatRows + 1] = k
			end
			k = k + 1
		end
		if chatSum == delta and #chatRows > 0 then
			local drop = {}
			local c = 1
			while c <= #chatRows do
				drop[chatRows[c]] = true
				attached[#attached + 1] = kept[chatRows[c]]
				c = c + 1
			end
			local nextKept = {}
			local n = 1
			while n <= #kept do
				if drop[n] ~= true then
					nextKept[#nextKept + 1] = kept[n]
				end
				n = n + 1
			end
			kept = nextKept
			tookChatSum = true
		end
	end
	if tookChatSum then
		local e = 1
		while e <= #exact do
			kept[#kept + 1] = exact[e]
			e = e + 1
		end
	elseif #exact > 0 then
		local best = exact[1]
		local bestPri = ExactCopperPriority(best.kind)
		local e = 2
		while e <= #exact do
			local pri = ExactCopperPriority(exact[e].kind)
			if pri < bestPri then
				best = exact[e]
				bestPri = pri
			end
			e = e + 1
		end
		attached[#attached + 1] = best
		e = 1
		while e <= #exact do
			if exact[e] ~= best then
				local sameQuest = (best.kind == "quest_turned_in" or best.kind == "quest_complete")
					and (exact[e].kind == "quest_turned_in" or exact[e].kind == "quest_complete")
				if sameQuest ~= true then
					kept[#kept + 1] = exact[e]
				end
			end
			e = e + 1
		end
	end
	pool = kept
	return DedupeEvents(attached)
end

local function DropKind(kind)
	local kept = {}
	local i = 1
	while i <= #pool do
		if pool[i].kind ~= kind then
			kept[#kept + 1] = pool[i]
		end
		i = i + 1
	end
	pool = kept
	if window == nil then
		return
	end
	local nextEvents = {}
	local e = 1
	while e <= #window.events do
		if window.events[e].kind ~= kind then
			nextEvents[#nextEvents + 1] = window.events[e]
		end
		e = e + 1
	end
	window.events = nextEvents
end

local function RefreshMailSums()
	inboxMoney = NilIfZero(SumNumberList(inboxAmounts))
	inboxCod = NilIfZero(SumNumberList(inboxCodAmounts))
	auctionInvoiceCopper = NilIfZero(SumNumberList(invoiceAmounts))
end

local function ConsumeMailDelta(delta, source)
	if source == "auction" then
		if delta > 0 then
			RemoveNumberAmount(invoiceAmounts, delta)
			RemoveNumberAmount(inboxAmounts, delta)
		end
	elseif source == "transfer_refund" then
		if delta > 0 then
			RemoveNumberAmount(inboxAmounts, delta)
		elseif delta < 0 then
			RemoveNumberAmount(inboxCodAmounts, -delta)
		end
	else
		return
	end
	RefreshMailSums()
end

local function AppendPool(row)
	pool[#pool + 1] = row
	while #pool > MAX_POOL do
		table.remove(pool, 1)
	end
end

local function NoteEvidence(kind, copper)
	local token = KindToken(kind)
	if token == nil then
		return
	end
	if DedupeSampleKind(token) and PoolHas(token, copper) then
		return
	end
	local row = { kind = token, copper = copper, at = GameTime() }
	if window ~= nil then
		local exists = false
		if DedupeSampleKind(token) then
			local i = 1
			while i <= #window.events do
				if window.events[i].kind == token and window.events[i].copper == copper then
					exists = true
				end
				i = i + 1
			end
		end
		if exists ~= true then
			window.events[#window.events + 1] = row
		end
		MergeContext(window.ctx)
		return
	end
	AppendPool(row)
end

local function NoteAmountList(kind, amounts)
	if type(amounts) ~= "table" then
		return
	end
	local i = 1
	while i <= #amounts do
		NoteEvidence(kind, amounts[i])
		i = i + 1
	end
end

local function NoteInboxSamples()
	NoteAmountList("mail_inbox", inboxAmounts)
	if inboxReturned then
		NoteEvidence("mail_returned")
	end
	NoteAmountList("mail_cod", inboxCodAmounts)
	NoteAmountList("auction_invoice", invoiceAmounts)
end

local function CopyRecord(row)
	local kinds = {}
	if type(row.evidenceKinds) == "table" then
		local i = 1
		while i <= #row.evidenceKinds do
			kinds[i] = row.evidenceKinds[i]
			i = i + 1
		end
	end
	return {
		id = row.id,
		sequence = row.sequence,
		generation = row.generation,
		sessionId = row.sessionId,
		observedAt = row.observedAt,
		copper = row.copper,
		moneyAfter = row.moneyAfter,
		source = row.source,
		confidence = row.confidence,
		coalesced = row.coalesced,
		evidenceCount = row.evidenceCount,
		evidenceKinds = kinds,
		windowMs = row.windowMs,
		moneyEventCount = row.moneyEventCount,
		correctableUntil = row.correctableUntil,
		gap = row.gap == true and true or nil,
	}
end

local function PersistStore(store)
	while #store.records > MAX_RECORDS do
		table.remove(store.records, 1)
		store.truncated = true
	end
	RecomputeComplete(store)
end

local function AdjustTotals(store, oldSource, newSource, copper)
	if oldSource == newSource then
		return
	end
	if oldSource == "unknown" then
		store.unknownCopper = store.unknownCopper - copper
	else
		store.attributedCopper = store.attributedCopper - copper
	end
	if newSource == "unknown" then
		store.unknownCopper = store.unknownCopper + copper
	else
		store.attributedCopper = store.attributedCopper + copper
	end
end

local function WriteRow(character, client, row, previousSource)
	if HuckTelemetry == nil or HuckTelemetry.WriteLedgerRow == nil then
		return
	end
	local sequence, sessionId = HuckTelemetry.WriteLedgerRow(character, client, {
		copper = row.copper,
		moneyAfter = row.moneyAfter,
		source = row.source,
		confidence = row.confidence,
		coalesced = row.coalesced,
		evidenceCount = row.evidenceCount,
		observedAt = row.observedAt,
		sequence = row.sequence,
		sessionId = row.sessionId,
		previousSource = previousSource,
		gap = row.gap,
	})
	row.sequence = sequence
	if type(sessionId) == "string" then
		row.sessionId = sessionId
	end
end

local function HasReadableIdentity(character)
	if type(character) ~= "table" then
		return false
	end
	if type(character.name) ~= "string" or character.name == "" then
		return false
	end
	if HuckIdentity ~= nil and type(HuckIdentity.RealmForms) == "function" then
		return #HuckIdentity.RealmForms(character) > 0
	end
	return type(character.realm) == "string" and character.realm ~= ""
end

local function ResetJournalatorSession()
	journalatorConsumed = {}
	journalatorConsumedIdentity = nil
	pendingReloadSnapshot = false
	sessionRecordIds = {}
	sessionRowServerTime = {}
end

local function RememberIdentity(character, client)
	if type(character) == "table" then
		if type(lastIdentity) == "table" and HasReadableIdentity(lastIdentity.character) and HasReadableIdentity(character) then
			if HuckIdentity ~= nil and type(HuckIdentity.Same) == "function" then
				if HuckIdentity.Same(lastIdentity.character, character) ~= true then
					ResetJournalatorSession()
				end
			end
		end
		if HasReadableIdentity(character) or type(lastIdentity) ~= "table" or not HasReadableIdentity(lastIdentity.character) then
			lastIdentity = { character = character, client = client }
		end
	end
end

local function ActiveIdentity()
	if type(lastIdentity) == "table" then
		return lastIdentity.character, lastIdentity.client
	end
	return nil, nil
end

local function PeriodSourceGroup(source)
	if source == "auction" then
		return "auction"
	end
	if source == "vendor_sale" or source == "purchase" then
		return "vendor"
	end
	if source == "quest" then
		return "quest"
	end
	if source == "loot" then
		return "loot"
	end
	if source == "transfer_refund" then
		return "mail"
	end
	if source == "repair" then
		return "repair"
	end
	if source == "flight" then
		return "flight"
	end
	if source == "training" then
		return "training"
	end
	return "unknown"
end

local function PeriodConfidenceRank(confidence)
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

local function FindPeriod(store, sessionId)
	if type(store) ~= "table" or type(store.periods) ~= "table" then
		return nil
	end
	if type(sessionId) ~= "string" or sessionId == "" then
		return nil
	end
	local i = 1
	while i <= #store.periods do
		local period = store.periods[i]
		if type(period) == "table" and period.sessionId == sessionId then
			return period
		end
		i = i + 1
	end
	return nil
end

local function EnsurePeriod(store, sessionId)
	local period = FindPeriod(store, sessionId)
	if period ~= nil then
		return period
	end
	if type(sessionId) ~= "string" or sessionId == "" then
		return nil
	end
	period = {
		sessionId = sessionId,
		incomeCopper = 0,
		spendCopper = 0,
		netCopper = 0,
		attributedCopper = 0,
		unknownCopper = 0,
		unknownSpendCopper = 0,
		gap = false,
		covered = true,
		sources = {},
	}
	store.periods[#store.periods + 1] = period
	return period
end

local function TouchPeriodSource(period, source, copper, confidence, sign)
	local key = PeriodSourceGroup(source)
	local group = period.sources[key]
	if type(group) ~= "table" then
		if sign < 0 then
			return
		end
		group = {
			inCopper = 0,
			outCopper = 0,
			netCopper = 0,
			count = 0,
			confidence = "unknown",
			confidenceRank = 4,
		}
		period.sources[key] = group
	end
	local amount = copper * sign
	group.netCopper = group.netCopper + amount
	if copper > 0 then
		group.inCopper = group.inCopper + amount
	elseif copper < 0 then
		group.outCopper = group.outCopper + amount
	end
	group.count = group.count + sign
	if sign > 0 then
		local rank = PeriodConfidenceRank(confidence)
		if rank < group.confidenceRank then
			group.confidenceRank = rank
			group.confidence = confidence or "unknown"
		end
	end
	if group.count <= 0 then
		period.sources[key] = nil
	end
end

local function AddPeriodMovement(store, row)
	local period = EnsurePeriod(store, row.sessionId)
	if period == nil or type(row.copper) ~= "number" then
		return
	end
	local copper = row.copper
	if copper > 0 then
		period.incomeCopper = period.incomeCopper + copper
	elseif copper < 0 then
		period.spendCopper = period.spendCopper + copper
	end
	period.netCopper = period.netCopper + copper
	if row.source == "unknown" then
		period.unknownCopper = period.unknownCopper + copper
		if copper < 0 then
			period.unknownSpendCopper = period.unknownSpendCopper + copper
		end
	else
		period.attributedCopper = period.attributedCopper + copper
	end
	if row.gap == true then
		period.gap = true
	end
	TouchPeriodSource(period, row.source, copper, row.confidence, 1)
end

local function MovePeriodMovement(store, sessionId, oldSource, newSource, copper, confidence)
	if oldSource == newSource or type(copper) ~= "number" then
		return
	end
	local period = FindPeriod(store, sessionId)
	if period == nil then
		return
	end
	if oldSource == "unknown" then
		period.unknownCopper = period.unknownCopper - copper
		if copper < 0 then
			period.unknownSpendCopper = period.unknownSpendCopper - copper
		end
	else
		period.attributedCopper = period.attributedCopper - copper
	end
	if newSource == "unknown" then
		period.unknownCopper = period.unknownCopper + copper
		if copper < 0 then
			period.unknownSpendCopper = period.unknownSpendCopper + copper
		end
	else
		period.attributedCopper = period.attributedCopper + copper
	end
	TouchPeriodSource(period, oldSource, copper, confidence, -1)
	TouchPeriodSource(period, newSource, copper, confidence, 1)
end

local function PrunePeriods(store, character, client)
	if HuckTelemetry == nil or HuckTelemetry.SessionIds == nil then
		return
	end
	local keep = HuckTelemetry.SessionIds(character, client)
	if type(keep) ~= "table" or #keep == 0 then
		return
	end
	local allowed = {}
	local i = 1
	while i <= #keep do
		allowed[keep[i]] = true
		i = i + 1
	end
	local nextPeriods = {}
	i = 1
	while i <= #store.periods do
		local period = store.periods[i]
		if type(period) == "table" and allowed[period.sessionId] == true then
			nextPeriods[#nextPeriods + 1] = period
		end
		i = i + 1
	end
	store.periods = nextPeriods
end

local function FindCharacterStore(storageId)
	if type(HuckDB) ~= "table" or type(HuckDB.ledger) ~= "table" then
		return nil
	end
	local byCharacter = HuckDB.ledger.byCharacter
	if type(byCharacter) ~= "table" or type(storageId) ~= "string" then
		return nil
	end
	local store = byCharacter[storageId]
	if type(store) ~= "table" then
		return nil
	end
	return store
end

local function CommitRecord(character, client, built)
	RememberIdentity(character, client)
	if HuckTelemetry == nil or HuckTelemetry.WriteLedgerRow == nil then
		return built
	end
	local sequence, sessionId, generation, storageId = HuckTelemetry.WriteLedgerRow(character, client, {
		copper = built.copper,
		moneyAfter = built.moneyAfter,
		source = built.source,
		confidence = built.confidence,
		coalesced = built.coalesced,
		evidenceCount = built.evidenceCount,
		observedAt = built.observedAt,
		gap = built.gap,
	})
	built.sequence = sequence
	built.sessionId = sessionId
	built.generation = generation
	local store = CharacterStore(storageId)
	if store == nil then
		return built
	end
	built.id = store.nextId
	store.nextId = store.nextId + 1
	if built.gap ~= true then
		sessionRecordIds[built.id] = true
		if type(built.serverTime) == "number" then
			sessionRowServerTime[built.id] = built.serverTime
		end
	end
	store.observedDeltaCopper = store.observedDeltaCopper + built.copper
	if built.source == "unknown" then
		store.unknownCopper = store.unknownCopper + built.copper
	else
		store.attributedCopper = store.attributedCopper + built.copper
	end
	if built.gap == true then
		store.gap = true
	end
	store.records[#store.records + 1] = CopyRecord(built)
	AddPeriodMovement(store, built)
	PrunePeriods(store, character, client)
	PersistStore(store)
	return built
end

local function LastCorrectable(store, delta, now)
	local i = #store.records
	while i >= 1 do
		local row = store.records[i]
		if row.source == "unknown" and row.copper == delta then
			local untilTime = row.correctableUntil
			if type(untilTime) == "number" and type(now) == "number" and now <= untilTime then
				return row, i
			end
		end
		i = i - 1
	end
	return nil
end

local function FlushWindow()
	if window == nil then
		return
	end
	local current = window
	window = nil
	if type(current.delta) ~= "number" or current.delta == 0 then
		return
	end
	local events = DedupeEvents(current.events)
	local source, confidence = PickSource(current.delta, events, current.ctx)
	local kinds = UniqueKinds(events)
	local coalesced = current.moneyEvents > 1 or #events > 1
	local now = GameTime()
	local eventServerTime = nil
	if current.gap ~= true and current.blockJournalator ~= true then
		eventServerTime = current.serverTime or ReadServerTime()
	end
	local built = {
		observedAt = eventServerTime ~= nil and IsoAt(eventServerTime) or IsoNow(),
		serverTime = eventServerTime,
		copper = current.delta,
		moneyAfter = current.moneyAfter,
		source = source,
		confidence = confidence,
		coalesced = coalesced,
		evidenceCount = #events,
		evidenceKinds = kinds,
		windowMs = math.floor(COALESCE_SECONDS * 1000),
		moneyEventCount = current.moneyEvents,
		correctableUntil = type(now) == "number" and (now + EVIDENCE_TTL) or nil,
		gap = current.gap == true,
	}
	CommitRecord(current.character, current.client, built)
	if built.source == "auction" or built.source == "transfer_refund" then
		ConsumeMailDelta(current.delta, built.source)
	elseif built.source == "quest" then
		questRewardCopper = nil
	elseif built.source == "repair" then
		repairCost = nil
	end
end

local function ScheduleFlush()
	if C_Timer and C_Timer.After and window ~= nil then
		flushGen = flushGen + 1
		local gen = flushGen
		window.generation = gen
		C_Timer.After(COALESCE_SECONDS, function()
			if window ~= nil and window.generation == gen then
				FlushWindow()
			end
		end)
	else
		FlushWindow()
	end
end

local function TryCorrect(kind, copper)
	local character, client = ActiveIdentity()
	if character == nil or HuckTelemetry == nil then
		return false
	end
	local exported = HuckTelemetry.LedgerExport(character, client)
	if type(exported) ~= "table" then
		return false
	end
	local store = CharacterStore(exported.storageId)
	if store == nil then
		return false
	end
	local now = GameTime()
	local delta = copper
	if kind == "repair_cost" or kind == "mail_cod" then
		if type(copper) == "number" then
			delta = -copper
		end
	end
	local row = LastCorrectable(store, delta, now)
	if row == nil and type(delta) == "number" then
		row = LastCorrectable(store, copper, now)
	end
	if row == nil then
		return false
	end
	local events = { { kind = kind, copper = copper, at = now } }
	if type(row.evidenceKinds) == "table" then
		local i = 1
		while i <= #row.evidenceKinds do
			events[#events + 1] = { kind = row.evidenceKinds[i] }
			i = i + 1
		end
	end
	local source, confidence = PickSource(row.copper, DedupeEvents(events), CaptureContext())
	if source == "unknown" then
		return false
	end
	local oldSource = row.source
	row.source = source
	row.confidence = confidence
	row.evidenceCount = (row.evidenceCount or 0) + 1
	local kinds = row.evidenceKinds
	if type(kinds) ~= "table" then
		kinds = {}
		row.evidenceKinds = kinds
	end
	local seen = false
	local k = 1
	while k <= #kinds do
		if kinds[k] == kind then
			seen = true
		end
		k = k + 1
	end
	if seen ~= true then
		kinds[#kinds + 1] = kind
	end
	row.coalesced = true
	AdjustTotals(store, oldSource, source, row.copper)
	MovePeriodMovement(store, row.sessionId, oldSource, source, row.copper, confidence)
	local i = 1
	while i <= #store.records do
		if store.records[i].sequence == row.sequence then
			store.records[i] = CopyRecord(row)
		end
		i = i + 1
	end
	PersistStore(store)
	WriteRow(character, client, row, oldSource)
	return true
end

local function SnapshotPreReloadJournalator(identity, opts)
	if HuckJournalator == nil or type(HuckJournalator.SnapshotExistingMatchKeys) ~= "function" then
		return false
	end
	if type(HuckJournalator.LogsAvailable) == "function" and HuckJournalator.LogsAvailable(opts) ~= true then
		return false
	end
	if not HasReadableIdentity(identity) then
		return false
	end
	local existing = HuckJournalator.SnapshotExistingMatchKeys(identity, opts)
	if type(existing) ~= "table" then
		return false
	end
	for key, flag in pairs(existing) do
		if flag == true then
			journalatorConsumed[key] = true
		end
	end
	journalatorConsumedIdentity = identity
	pendingReloadSnapshot = false
	return true
end

local function OnMoney(character, client)
	RememberIdentity(character, client)
	if pendingReloadSnapshot and type(character) == "table" then
		SnapshotPreReloadJournalator(character, { forExport = true })
	end
	if window ~= nil then
		FlushWindow()
	end
	local money = ReadMoney()
	if type(character) == "table" and type(character.money) == "number" and money == nil then
		money = character.money
	end
	if money == nil then
		local exported = nil
		if HuckTelemetry ~= nil then
			exported = HuckTelemetry.LedgerExport(character, client)
		end
		if type(exported) == "table" then
			local store = CharacterStore(exported.storageId)
			if store ~= nil then
				store.gap = true
				RecomputeComplete(store)
			end
		end
		lastMoney = nil
		return
	end
	if lastMoney == nil then
		if lastGoodMoney ~= nil and money ~= lastGoodMoney then
			local built = {
				observedAt = IsoNow(),
				copper = money - lastGoodMoney,
				moneyAfter = money,
				source = "unknown",
				confidence = "unknown",
				coalesced = false,
				evidenceCount = 0,
				evidenceKinds = {},
				windowMs = math.floor(COALESCE_SECONDS * 1000),
				moneyEventCount = 1,
				correctableUntil = nil,
				gap = true,
			}
			CommitRecord(character, client, built)
		end
		lastMoney = money
		lastGoodMoney = money
		return
	end
	local delta = money - lastMoney
	lastMoney = money
	lastGoodMoney = money
	if delta == 0 then
		return
	end
	local now = GameTime()
	local events = TakeMatching(delta, now)
	events[#events + 1] = { kind = "player_money", copper = delta, at = now }
	window = {
		character = character,
		client = client,
		delta = delta,
		moneyAfter = money,
		moneyEvents = 1,
		events = DedupeEvents(events),
		generation = 0,
		ctx = CaptureContext(),
		serverTime = pendingReloadSnapshot ~= true and ReadServerTime() or nil,
		blockJournalator = pendingReloadSnapshot == true,
	}
	if merchantOpen then
		SampleBuyback()
		if type(buybackPrice) == "number" then
			window.ctx.buybackPrice = buybackPrice
		end
	end
	ScheduleFlush()
end

local function IsJournalatorSource(source)
	return source == "flight"
		or source == "training"
		or source == "repair"
		or source == "purchase"
		or source == "vendor_sale"
end

local function ApplyJournalatorMatch(store, character, client, index, row, source, confidence, token, matchKey)
	local oldSource = row.source
	row.source = source
	row.confidence = confidence
	local kinds = row.evidenceKinds
	if type(kinds) ~= "table" then
		kinds = {}
		row.evidenceKinds = kinds
	end
	local seen = false
	local k = 1
	while k <= #kinds do
		if kinds[k] == token then
			seen = true
		end
		k = k + 1
	end
	if seen ~= true then
		kinds[#kinds + 1] = token
		row.evidenceCount = (row.evidenceCount or 0) + 1
	end
	row.coalesced = true
	journalatorConsumed[matchKey] = true
	AdjustTotals(store, oldSource, source, row.copper)
	MovePeriodMovement(store, row.sessionId, oldSource, source, row.copper, confidence)
	store.records[index] = CopyRecord(row)
	WriteRow(character, client, row, oldSource)
end

local function RowInCurrentSession(row, currentSessionId)
	if type(row) ~= "table" then
		return false
	end
	if type(currentSessionId) == "string" and currentSessionId ~= "" then
		return row.sessionId == currentSessionId
	end
	return sessionRecordIds[row.id] == true
end

local function ReconcileUnknownWithJournalator(character, client, opts)
	if HuckJournalator == nil or type(HuckJournalator.LogsAvailable) ~= "function" or type(HuckJournalator.MatchLedgerDelta) ~= "function" then
		return 0
	end
	if HuckJournalator.LogsAvailable(opts) ~= true then
		return 0
	end
	if type(character) ~= "table" then
		character, client = ActiveIdentity()
	end
	if (type(character) ~= "table" or not HasReadableIdentity(character)) and HuckIdentity ~= nil and type(HuckIdentity.Live) == "function" then
		local live = HuckIdentity.Live()
		if HasReadableIdentity(live) then
			character = live
		end
	end
	if pendingReloadSnapshot then
		SnapshotPreReloadJournalator(character, opts)
		if pendingReloadSnapshot then
			return 0
		end
	end
	if type(character) ~= "table" or HuckTelemetry == nil or type(HuckTelemetry.LedgerExport) ~= "function" then
		return 0
	end
	local exported = HuckTelemetry.LedgerExport(character, client)
	if type(exported) ~= "table" then
		return 0
	end
	local store = FindCharacterStore(exported.storageId)
	if store == nil then
		return 0
	end
	if journalatorConsumedIdentity ~= nil and HasReadableIdentity(journalatorConsumedIdentity) and HasReadableIdentity(character) then
		if HuckIdentity ~= nil and type(HuckIdentity.Same) == "function" and HuckIdentity.Same(journalatorConsumedIdentity, character) ~= true then
			journalatorConsumed = {}
		end
	end
	if HasReadableIdentity(character) then
		journalatorConsumedIdentity = character
	end
	local currentSessionId = exported.sessionId
	if (type(currentSessionId) ~= "string" or currentSessionId == "") and type(HuckTelemetry.ExportCheckpoint) == "function" then
		local cp = HuckTelemetry.ExportCheckpoint(character, client)
		if type(cp) == "table" and type(cp.sessionId) == "string" and cp.sessionId ~= "" then
			currentSessionId = cp.sessionId
		end
	end
	local upgraded = 0
	local i = 1
	while i <= #store.records do
		local row = store.records[i]
		local rowServerTime = type(row) == "table" and sessionRowServerTime[row.id] or nil
		if
			RowInCurrentSession(row, currentSessionId)
			and row.source == "unknown"
			and row.gap ~= true
			and type(row.copper) == "number"
			and row.copper ~= 0
			and type(rowServerTime) == "number"
		then
			local source, confidence, evidenceKind, matchKey =
				HuckJournalator.MatchLedgerDelta(row.copper, rowServerTime, character, journalatorConsumed, opts)
			local token = KindToken(evidenceKind)
			if IsJournalatorSource(source) and confidence == "medium" and token ~= nil and type(matchKey) == "string" and matchKey ~= "" then
				ApplyJournalatorMatch(store, character, client, i, row, source, confidence, token, matchKey)
				upgraded = upgraded + 1
			end
		end
		i = i + 1
	end
	if upgraded > 0 then
		PersistStore(store)
	end
	return upgraded
end

local function OnEntering(_isInitialLogin, isReloadingUi)
	lastMoney = ReadMoney()
	if lastMoney ~= nil then
		lastGoodMoney = lastMoney
	end
	local live = nil
	if HuckIdentity ~= nil and type(HuckIdentity.Live) == "function" then
		live = HuckIdentity.Live()
	end
	if type(lastIdentity) == "table" and HasReadableIdentity(lastIdentity.character) and HasReadableIdentity(live) then
		if HuckIdentity ~= nil and type(HuckIdentity.Same) == "function" and HuckIdentity.Same(lastIdentity.character, live) ~= true then
			ResetJournalatorSession()
		end
	end
	if isReloadingUi == true then
		local reloadOpts = { forExport = true }
		if HuckJournalator ~= nil and type(HuckJournalator.LogsAvailable) == "function" and HuckJournalator.LogsAvailable(reloadOpts) == true then
			if not SnapshotPreReloadJournalator(live, reloadOpts) then
				pendingReloadSnapshot = true
			end
		end
	elseif pendingReloadSnapshot then
		SnapshotPreReloadJournalator(live, { forExport = true })
	end
	if HuckJournalator ~= nil and type(HuckJournalator.WatchLogsUpdated) == "function" then
		HuckJournalator.WatchLogsUpdated()
	end
end

local function OnLogout()
	FlushWindow()
end

local function QuestTurnedInMoney(...)
	local _, _, moneyReward = ...
	local money = StoreNumber(moneyReward)
	if money == nil or money == 0 then
		local sampled = StoreNumber(SafeCall(GetRewardMoney))
		if sampled == nil or sampled == 0 then
			sampled = StoreNumber(SafeCall(GetQuestLogRewardMoney))
		end
		if type(sampled) == "number" and sampled > 0 then
			money = sampled
		else
			money = questRewardCopper
		end
	end
	questRewardCopper = nil
	return money
end

local function OnEvent(_, event, ...)
	if event == "PLAYER_LOGIN" then
		OnEntering(false, false)
	elseif event == "PLAYER_ENTERING_WORLD" then
		local isInitialLogin, isReloadingUi = ...
		OnEntering(isInitialLogin, isReloadingUi)
	end
	if event == "PLAYER_LOGOUT" then
		OnLogout()
		return
	end
	if event == "CHAT_MSG_MONEY" then
		local copper = ParseCopperFromMoneyText(...)
		if type(copper) ~= "number" or copper <= 0 then
			return
		end
		if TryCorrect("chat_money", copper) then
			return
		end
		NoteEvidence("chat_money", copper)
		return
	end
	if event == "MERCHANT_SHOW" then
		merchantOpen = true
		SampleRepair()
		SampleBuyback()
		NoteEvidence("merchant_open")
		if type(repairCost) == "number" and repairCost > 0 then
			NoteEvidence("repair_cost", repairCost)
		end
		return
	end
	if event == "MERCHANT_CLOSED" then
		merchantOpen = false
		buybackPrice = nil
		NoteEvidence("merchant_closed")
		return
	end
	if event == "QUEST_COMPLETE" then
		local reward = SampleQuestReward()
		DropKind("quest_complete")
		DropKind("quest_turned_in")
		if type(reward) == "number" and reward > 0 then
			NoteEvidence("quest_complete", reward)
		end
		return
	end
	if event == "QUEST_TURNED_IN" then
		local money = QuestTurnedInMoney(...)
		if type(money) == "number" and money > 0 then
			if window ~= nil and type(window.delta) == "number" and window.delta == money then
				NoteEvidence("quest_turned_in", money)
				DropKind("quest_complete")
				return
			end
			if TryCorrect("quest_turned_in", money) then
				DropKind("quest_complete")
				return
			end
			if window == nil then
				NoteEvidence("quest_turned_in", money)
			else
				AppendPool({ kind = "quest_turned_in", copper = money, at = GameTime() })
			end
			DropKind("quest_complete")
		end
		return
	end
	if event == "MAIL_SHOW" then
		mailOpen = true
		NoteEvidence("mail_open")
		SampleInbox()
		NoteInboxSamples()
		return
	end
	if event == "MAIL_INBOX_UPDATE" then
		if mailOpen ~= true then
			return
		end
		SampleInbox()
		NoteInboxSamples()
		return
	end
	if event == "MAIL_CLOSED" then
		mailOpen = false
		NoteEvidence("mail_closed")
		return
	end
	if event == "MAIL_SUCCESS" then
		NoteEvidence("mail_success")
		return
	end
	if event == "AUCTION_HOUSE_SHOW" then
		auctionOpen = true
		NoteEvidence("auction_house")
		return
	end
	if event == "AUCTION_HOUSE_CLOSED" then
		auctionOpen = false
		return
	end
	if event == "PLAYER_TRADE_MONEY" then
		NoteEvidence("trade_money")
	end
end

local function Export(character, client)
	FlushWindow()
	if type(character) ~= "table" and lastIdentity ~= nil then
		character = lastIdentity.character
		client = lastIdentity.client
	end
	ReconcileUnknownWithJournalator(character, client, { forExport = true })
	local exported
	if HuckTelemetry ~= nil and type(character) == "table" then
		exported = HuckTelemetry.LedgerExport(character, client)
	end
	local records = {}
	local observed = 0
	local attributed = 0
	local unknown = 0
	local truncated = false
	local gap = false
	if type(exported) == "table" then
		local store = CharacterStore(exported.storageId)
		if store ~= nil then
			observed = store.observedDeltaCopper
			attributed = store.attributedCopper
			unknown = store.unknownCopper
			truncated = store.truncated == true
			gap = store.gap == true
			local i = 1
			while i <= #store.records do
				records[i] = CopyRecord(store.records[i])
				records[i].correctableUntil = nil
				i = i + 1
			end
		else
			observed = exported.observedDeltaCopper
			attributed = exported.attributedCopper
			unknown = exported.unknownCopper
			truncated = exported.truncated
			gap = exported.gap
		end
	end
	return {
		schemaVersion = LEDGER_SCHEMA_VERSION,
		observedDeltaCopper = observed,
		attributedCopper = attributed,
		unknownCopper = unknown,
		complete = (attributed + unknown == observed) and gap ~= true,
		truncated = truncated,
		gap = gap,
		records = records,
	}
end

frame = CreateFrame("Frame")
local e = 1
while e <= #EXTRA_EVENTS do
	HuckIdentity.RegisterEvent(frame, EXTRA_EVENTS[e])
	e = e + 1
end
frame:SetScript("OnEvent", OnEvent)

local function Periods(character, client)
	if HuckTelemetry == nil or HuckTelemetry.LedgerExport == nil then
		return {}
	end
	local exported = HuckTelemetry.LedgerExport(character, client)
	if type(exported) ~= "table" then
		return {}
	end
	local store = FindCharacterStore(exported.storageId)
	if store == nil or type(store.periods) ~= "table" then
		return {}
	end
	return store.periods
end

HuckLedgerCapture = {
	OnMoney = OnMoney,
	OnEntering = OnEntering,
	OnLogout = OnLogout,
	Export = Export,
	Flush = FlushWindow,
	Periods = Periods,
	ReconcileUnknownWithJournalator = ReconcileUnknownWithJournalator,
}
