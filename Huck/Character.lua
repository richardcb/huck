local MAX_PROFESSION_ROWS = 8
local RECIPE_VIEW_ROWS = 14
local RECIPE_ROW_H = 28
local RECIPE_VIEW_H = RECIPE_VIEW_ROWS * RECIPE_ROW_H
local BAR_W = 404
local BAR_H = 6
local PROF_ROW_H = 36
local MAX_FACTIONS = 400
local MAX_COMPLETED_QUESTS = 4000
local REP_VIEW_ROWS = 11
local REP_ROW_H = 38
local REP_BAR_W = 424
local QUEST_VIEW_ROWS = 4
local QUEST_ROW_H = 40
local TOP_CARD_H = 486
local LEFT_PROF_H = 262
local QUEST_CARD_H = 214
local GRID_W = 410
local TABLE_PAD = 12
local COL_QUEST_NAME = 0
local COL_QUEST_NAME_W = 218
local COL_QUEST_BAR = 224
local COL_QUEST_BAR_W = 120
local COL_QUEST_COUNT = 350
local COL_QUEST_COUNT_W = 60

local GROUP_HEADER_GAP = 14

local PRIMARY_IDS = {
	[164] = true,
	[165] = true,
	[171] = true,
	[182] = true,
	[186] = true,
	[197] = true,
	[202] = true,
	[333] = true,
	[393] = true,
}
local SECONDARY_IDS = {
	[129] = true,
	[185] = true,
	[356] = true,
}
local PRIMARY_NAMES = {
	alchemy = true,
	blacksmithing = true,
	enchanting = true,
	engineering = true,
	herbalism = true,
	leatherworking = true,
	mining = true,
	skinning = true,
	tailoring = true,
}
local SECONDARY_NAMES = {
	cooking = true,
	["first aid"] = true,
	fishing = true,
}

local Character = {
	filterText = "",
	selectedKey = nil,
	lastModel = nil,
	views = nil,
	scrollOffset = 0,
	repOffset = 0,
	questOffset = 0,
}

local Theme = HuckTheme
local GOLD = Theme.ACCENT
local TEXT = Theme.TEXT
local MUTED = Theme.MUTED
local TRACK = Theme.BAR_TRACK
local BAR_BLUE = Theme.INFO
local WARN = Theme.WARNING
local GREEN = Theme.POSITIVE
local RED = Theme.NEGATIVE
local STANDING_COLOR = Theme.STANDING_COLOR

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

local function Lower(text)
	if type(text) ~= "string" then
		return nil
	end
	return string.lower(text)
end

local function ProfessionGroup(skillId, name)
	if type(skillId) == "number" then
		if PRIMARY_IDS[skillId] == true then
			return "primary"
		end
		if SECONDARY_IDS[skillId] == true then
			return "secondary"
		end
	end
	local key = Lower(name)
	if key == nil then
		return nil
	end
	if PRIMARY_NAMES[key] == true then
		return "primary"
	end
	if SECONDARY_NAMES[key] == true then
		return "secondary"
	end
	return nil
end

local function SameProfession(row, profession, professionId)
	if type(row) ~= "table" then
		return false
	end
	if type(professionId) == "number" then
		if row.professionId == professionId or row.skillId == professionId then
			return true
		end
	end
	local wanted = Lower(profession)
	if wanted == nil then
		return false
	end
	if Lower(row.profession) == wanted then
		return true
	end
	if Lower(row.name) == wanted then
		return true
	end
	return false
end

local function RecipeMatches(recipe, profession)
	if type(recipe) ~= "table" or type(profession) ~= "table" then
		return false
	end
	if type(profession.skillId) == "number" and recipe.professionId == profession.skillId then
		return true
	end
	local skillName = Lower(profession.name)
	local recipeName = Lower(recipe.profession)
	if skillName ~= nil and recipeName ~= nil and skillName == recipeName then
		return true
	end
	return false
end

local function CountRecipes(items, profession)
	local n = 0
	if type(items) ~= "table" then
		return n
	end
	local i = 1
	while i <= #items do
		if RecipeMatches(items[i], profession) then
			n = n + 1
		end
		i = i + 1
	end
	return n
end

local function FindScan(scans, profession)
	if type(scans) ~= "table" or type(profession) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #scans do
		local scan = scans[i]
		if SameProfession(scan, profession.name, profession.skillId) then
			return scan
		end
		i = i + 1
	end
	return nil
end

local function ProfessionKey(row)
	if type(row) ~= "table" then
		return nil
	end
	if type(row.skillId) == "number" then
		return "id:" .. tostring(Floor(row.skillId))
	end
	local name = Lower(row.name)
	if name ~= nil and name ~= "" then
		return "name:" .. name
	end
	return nil
end

local function BuildProfession(skill, items, scans, recipes)
	local name = skill.name
	if type(name) ~= "string" or name == "" then
		name = nil
	end
	local skillId = skill.skillId
	if type(skillId) ~= "number" then
		skillId = nil
	end
	local rank = skill.rank
	if type(rank) ~= "number" then
		rank = nil
	end
	local maxRank = skill.maxRank
	if type(maxRank) ~= "number" then
		maxRank = nil
	end
	local group = ProfessionGroup(skillId, name)
	if group == nil then
		return nil
	end
	local row = {
		name = name,
		skillId = skillId,
		group = group,
		rank = rank,
		maxRank = maxRank,
		index = skill.index,
		recipeCount = CountRecipes(items, { name = name, skillId = skillId }),
		scanned = false,
		incomplete = name == nil or skillId == nil or rank == nil or maxRank == nil,
	}
	local scan = FindScan(scans, row)
	if type(scan) == "table" then
		row.scanned = true
		if type(scan.cachedAt) == "string" then
			row.cachedAt = scan.cachedAt
		end
		if type(scan.cachedServerTime) == "number" then
			row.cachedServerTime = scan.cachedServerTime
		end
	elseif row.recipeCount > 0 then
		row.scanned = true
		if type(recipes) == "table" then
			if type(recipes.cachedAt) == "string" then
				row.cachedAt = recipes.cachedAt
			end
			if type(recipes.cachedServerTime) == "number" then
				row.cachedServerTime = recipes.cachedServerTime
			end
		end
	end
	return row
end

local function CopyProfession(row)
	if type(row) ~= "table" then
		return nil
	end
	return {
		name = row.name,
		skillId = row.skillId,
		group = row.group,
		rank = row.rank,
		maxRank = row.maxRank,
		index = row.index,
		recipeCount = row.recipeCount,
		scanned = row.scanned,
		incomplete = row.incomplete,
		cachedAt = row.cachedAt,
		cachedServerTime = row.cachedServerTime,
	}
end

local function MergeProfession(a, b)
	local keep = a
	local other = b
	local aid = -1
	local bid = -1
	if type(a) == "table" and type(a.skillId) == "number" then
		aid = a.skillId
	end
	if type(b) == "table" and type(b.skillId) == "number" then
		bid = b.skillId
	end
	if bid > aid then
		keep = b
		other = a
	end
	local merged = CopyProfession(keep)
	if merged == nil then
		return CopyProfession(other)
	end
	if other ~= nil then
		if merged.scanned ~= true and other.scanned == true then
			merged.scanned = true
			merged.cachedAt = other.cachedAt
			merged.cachedServerTime = other.cachedServerTime
		end
		local keepCount = 0
		local otherCount = 0
		if type(merged.recipeCount) == "number" then
			keepCount = merged.recipeCount
		end
		if type(other.recipeCount) == "number" then
			otherCount = other.recipeCount
		end
		if otherCount > keepCount then
			merged.recipeCount = otherCount
		end
	end
	return merged
end

local function DedupeProfessions(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	local byName = {}
	local i = 1
	while i <= #list do
		local row = list[i]
		if type(row) == "table" then
			local key = Lower(row.name)
			if key == nil then
				out[#out + 1] = CopyProfession(row)
			elseif byName[key] == nil then
				out[#out + 1] = CopyProfession(row)
				byName[key] = #out
			else
				local idx = byName[key]
				out[idx] = MergeProfession(out[idx], row)
			end
		end
		i = i + 1
	end
	return out
end

local function CountScanned(primary, secondary)
	local scanned = 0
	local unscanned = 0
	local function countScan(list)
		local i = 1
		while i <= #list do
			if list[i].scanned == true then
				scanned = scanned + 1
			else
				unscanned = unscanned + 1
			end
			i = i + 1
		end
	end
	countScan(primary)
	countScan(secondary)
	return scanned, unscanned
end

function Character.Summarize(skills, recipes)
	local items
	local scans
	if type(recipes) == "table" then
		items = recipes.items
		scans = recipes.scans
	end
	local primary = {}
	local secondary = {}
	if type(skills) == "table" then
		local i = 1
		while i <= #skills do
			local skill = skills[i]
			if type(skill) == "table" then
				local row = BuildProfession(skill, items, scans, recipes)
				if row ~= nil then
					if row.group == "primary" then
						primary[#primary + 1] = row
					else
						secondary[#secondary + 1] = row
					end
				end
			end
			i = i + 1
		end
	end
	primary = DedupeProfessions(primary)
	secondary = DedupeProfessions(secondary)
	local attached = 0
	local other = 0
	if type(items) == "table" then
		local r = 1
		while r <= #items do
			local recipe = items[r]
			local matched = false
			local p = 1
			while p <= #primary do
				if RecipeMatches(recipe, primary[p]) then
					matched = true
					break
				end
				p = p + 1
			end
			if not matched then
				local s = 1
				while s <= #secondary do
					if RecipeMatches(recipe, secondary[s]) then
						matched = true
						break
					end
					s = s + 1
				end
			end
			if matched then
				attached = attached + 1
			else
				other = other + 1
			end
			r = r + 1
		end
	end
	local scanned, unscanned = CountScanned(primary, secondary)
	return {
		primary = primary,
		secondary = secondary,
		recipeCount = attached,
		otherRecipeCount = other,
		scanned = scanned,
		unscanned = unscanned,
	}
end

local function CopyList(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	local i = 1
	while i <= #list do
		out[i] = list[i]
		i = i + 1
	end
	return out
end

local function StandingBand(standing, minV, maxV)
	local span
	if type(minV) == "number" and type(maxV) == "number" then
		span = maxV - minV
	end
	if type(span) ~= "number" or span <= 0 or type(standing) ~= "number" then
		return {
			barValid = false,
			fill = 0,
		}
	end
	local current = standing - minV
	if current < 0 then
		current = 0
	end
	if current > span then
		current = span
	end
	return {
		barValid = true,
		current = current,
		span = span,
		fill = current / span,
	}
end

local function FactionKind(row)
	if type(row) ~= "table" then
		return "faction"
	end
	if row.isHeader == true and row.isHeaderWithRep ~= true then
		return "header"
	end
	return "faction"
end

local function BuildFaction(row)
	if type(row) ~= "table" then
		return nil
	end
	local name = row.name
	if type(name) ~= "string" or name == "" then
		name = nil
	end
	local standing = row.standing
	if type(standing) ~= "number" then
		standing = nil
	end
	local minV = row.min
	if type(minV) ~= "number" then
		minV = nil
	end
	local maxV = row.max
	if type(maxV) ~= "number" then
		maxV = nil
	end
	local reaction = row.reaction
	if type(reaction) ~= "number" then
		reaction = nil
	end
	local label = row.standingLabel
	if type(label) ~= "string" or label == "" then
		label = nil
	end
	local band = StandingBand(standing, minV, maxV)
	local kind = FactionKind(row)
	if kind == "header" then
		band.barValid = false
		band.fill = 0
		band.current = nil
		band.span = nil
	end
	local out = {
		kind = kind,
		name = name,
		factionId = row.factionId,
		reaction = reaction,
		standingLabel = label,
		standing = standing,
		min = minV,
		max = maxV,
		current = band.current,
		span = band.span,
		fill = band.fill,
		barValid = band.barValid == true,
		isHeader = row.isHeader == true,
		isHeaderWithRep = row.isHeaderWithRep == true,
	}
	return out
end

local function ObjectiveNeed(obj)
	if type(obj) ~= "table" then
		return nil, nil
	end
	local have = obj.have
	local need = obj.need
	if type(have) ~= "number" or type(need) ~= "number" or need <= 0 then
		return nil, nil
	end
	return have, need
end

local function PickObjective(objectives)
	if type(objectives) ~= "table" then
		return nil
	end
	local firstValid
	local i = 1
	while i <= #objectives do
		local obj = objectives[i]
		local have, need = ObjectiveNeed(obj)
		if need ~= nil then
			if firstValid == nil then
				firstValid = obj
			end
			local finished = obj.finished == true
			if not finished and have < need then
				return obj
			end
		end
		i = i + 1
	end
	return firstValid
end

local function BuildQuest(quest)
	if type(quest) ~= "table" then
		return nil
	end
	local title = quest.title
	if type(title) ~= "string" or title == "" then
		title = nil
	end
	local complete = quest.isComplete == true
	local failed = quest.isFailed == true
	local obj = PickObjective(quest.objectives)
	local have, need = ObjectiveNeed(obj)
	local objective
	if type(obj) == "table" and type(obj.text) == "string" and obj.text ~= "" then
		objective = obj.text
	end
	local fill = 0
	local barValid = false
	local progressHidden = false
	if complete then
		barValid = true
		fill = 1
		if have ~= nil and need ~= nil then
			have = need
		end
	elseif failed then
		if have ~= nil and need ~= nil then
			barValid = true
			fill = have / need
			if fill < 0 then
				fill = 0
			end
			if fill > 1 then
				fill = 1
			end
		else
			progressHidden = true
		end
	elseif have ~= nil and need ~= nil then
		barValid = true
		fill = have / need
		if fill < 0 then
			fill = 0
		end
		if fill > 1 then
			fill = 1
		end
	else
		progressHidden = true
	end
	return {
		questId = quest.questId,
		title = title,
		objective = objective,
		have = have,
		need = need,
		fill = fill,
		barValid = barValid,
		complete = complete,
		failed = failed,
		progressHidden = progressHidden,
	}
end

function Character.SummarizeProgress(reputations, quests, completedQuests)
	local factions = {}
	if type(reputations) == "table" then
		local i = 1
		while i <= #reputations do
			local row = BuildFaction(reputations[i])
			if row ~= nil then
				factions[#factions + 1] = row
			end
			i = i + 1
		end
	end
	local captured = #factions
	local log = {}
	if type(quests) == "table" then
		local q = 1
		while q <= #quests do
			local row = BuildQuest(quests[q])
			if row ~= nil then
				log[#log + 1] = row
			end
			q = q + 1
		end
	end
	local completedCount
	local storedCount
	local truncated
	if type(completedQuests) == "table" then
		if type(completedQuests.count) == "number" then
			completedCount = completedQuests.count
		end
		if type(completedQuests.ids) == "table" then
			storedCount = #completedQuests.ids
		end
		truncated = completedQuests.truncated == true
		if truncated ~= true and type(completedCount) == "number" and type(storedCount) == "number" then
			truncated = completedCount > storedCount
		end
	end
	if storedCount == nil and type(completedCount) == "number" then
		storedCount = completedCount
		if storedCount > MAX_COMPLETED_QUESTS then
			storedCount = MAX_COMPLETED_QUESTS
		end
	end
	return {
		reputations = {
			factions = factions,
			captured = captured,
			truncated = captured >= MAX_FACTIONS,
			cap = MAX_FACTIONS,
		},
		quests = {
			questLog = log,
			activeCount = #log,
			completedCount = completedCount,
			storedCount = storedCount,
			truncated = truncated == true,
			cap = MAX_COMPLETED_QUESTS,
			missingCompleted = type(completedQuests) ~= "table",
		},
	}
end

local function LiveCharacter()
	return HuckIdentity.Live()
end

local function SameLivedCharacter(character, live)
	return HuckIdentity.Same(character, live)
end

local function CopyProfessionList(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	local i = 1
	while i <= #list do
		out[i] = list[i]
		i = i + 1
	end
	return out
end

local function SnapshotSummary(snapshot)
	if type(snapshot) ~= "table" then
		return Character.Summarize(nil, nil)
	end
	if type(snapshot.professions) == "table" then
		local exported = snapshot.professions
		local primary = DedupeProfessions(CopyProfessionList(exported.primary))
		local secondary = DedupeProfessions(CopyProfessionList(exported.secondary))
		local scanned, unscanned = CountScanned(primary, secondary)
		return {
			primary = primary,
			secondary = secondary,
			recipeCount = exported.recipeCount,
			otherRecipeCount = exported.otherRecipeCount,
			scanned = scanned,
			unscanned = unscanned,
		}
	end
	return Character.Summarize(snapshot.skills, snapshot.recipes)
end

local function SnapshotProgress(snapshot)
	if type(snapshot) == "table" and type(snapshot.characterProgress) == "table" then
		local exported = snapshot.characterProgress
		local reputations = exported.reputations
		local quests = exported.quests
		local factions
		local questLog
		local captured
		local truncated
		local cap
		if type(reputations) == "table" then
			factions = CopyList(reputations.factions)
			captured = reputations.captured
			truncated = reputations.truncated == true
			cap = reputations.cap
		end
		local activeCount
		local completedCount
		local storedCount
		local questTruncated
		local questCap
		local missingCompleted
		if type(quests) == "table" then
			questLog = CopyList(quests.questLog)
			activeCount = quests.activeCount
			completedCount = quests.completedCount
			storedCount = quests.storedCount
			questTruncated = quests.truncated == true
			questCap = quests.cap
			missingCompleted = quests.missingCompleted == true
		end
		if type(factions) ~= "table" then
			factions = {}
		end
		if type(questLog) ~= "table" then
			questLog = {}
		end
		if type(captured) ~= "number" then
			captured = #factions
		end
		if type(activeCount) ~= "number" then
			activeCount = #questLog
		end
		if type(cap) ~= "number" then
			cap = MAX_FACTIONS
		end
		if type(questCap) ~= "number" then
			questCap = MAX_COMPLETED_QUESTS
		end
		return {
			reputations = {
				factions = factions,
				captured = captured,
				truncated = truncated == true,
				cap = cap,
			},
			quests = {
				questLog = questLog,
				activeCount = activeCount,
				completedCount = completedCount,
				storedCount = storedCount,
				truncated = questTruncated == true,
				cap = questCap,
				missingCompleted = missingCompleted == true,
			},
		}
	end
	if type(snapshot) ~= "table" then
		return Character.SummarizeProgress(nil, nil, nil)
	end
	return Character.SummarizeProgress(snapshot.reputations, snapshot.quests, snapshot.completedQuests)
end

local function RecipeGroupName(recipe)
	if type(recipe) ~= "table" then
		return "Other"
	end
	if type(recipe.profession) == "string" and recipe.profession ~= "" then
		return recipe.profession
	end
	if type(recipe.professionId) == "number" then
		return "Profession " .. tostring(Floor(recipe.professionId))
	end
	return "Other"
end

local function RecipeSortName(recipe)
	if type(recipe) == "table" and type(recipe.name) == "string" then
		return recipe.name
	end
	return ""
end

local function CompareRecipes(a, b)
	local ga = RecipeGroupName(a)
	local gb = RecipeGroupName(b)
	if ga ~= gb then
		return ga < gb
	end
	local na = Lower(RecipeSortName(a)) or ""
	local nb = Lower(RecipeSortName(b)) or ""
	if na ~= nb then
		return na < nb
	end
	local ia = 0
	local ib = 0
	if type(a) == "table" and type(a.recipeId) == "number" then
		ia = a.recipeId
	end
	if type(b) == "table" and type(b.recipeId) == "number" then
		ib = b.recipeId
	end
	return ia < ib
end

local function MatchesFilter(name, filter)
	if type(filter) ~= "string" or filter == "" then
		return true
	end
	if type(name) ~= "string" then
		return false
	end
	return string.find(Lower(name) or "", Lower(filter) or "", 1, true) ~= nil
end

local function SelectedProfession(summary, key)
	if type(key) ~= "string" or type(summary) ~= "table" then
		return nil
	end
	local function find(list)
		local i = 1
		while i <= #list do
			if ProfessionKey(list[i]) == key then
				return list[i]
			end
			i = i + 1
		end
		return nil
	end
	local row = find(summary.primary or {})
	if row ~= nil then
		return row
	end
	return find(summary.secondary or {})
end

local function FilteredRecipes(snapshot, summary, selectedKey, filter)
	local out = {}
	if type(snapshot) ~= "table" or type(snapshot.recipes) ~= "table" then
		return out
	end
	local items = snapshot.recipes.items
	if type(items) ~= "table" then
		return out
	end
	local selected = SelectedProfession(summary, selectedKey)
	local i = 1
	while i <= #items do
		local recipe = items[i]
		if type(recipe) == "table" then
			local ok = true
			if selected ~= nil then
				ok = RecipeMatches(recipe, selected)
			end
			if ok and MatchesFilter(recipe.name, filter) then
				out[#out + 1] = recipe
			end
		end
		i = i + 1
	end
	table.sort(out, CompareRecipes)
	return out
end

local function VisibleRows(recipes)
	local rows = {}
	local lastGroup = nil
	local i = 1
	while i <= #recipes do
		local recipe = recipes[i]
		local group = RecipeGroupName(recipe)
		if group ~= lastGroup then
			rows[#rows + 1] = { kind = "header", name = group }
			lastGroup = group
		end
		rows[#rows + 1] = { kind = "recipe", name = recipe.name or "Recipe", recipe = recipe }
		i = i + 1
	end
	return rows
end

local function AgeSeconds(cachedServerTime, now)
	if type(cachedServerTime) ~= "number" or type(now) ~= "number" then
		return nil
	end
	local delta = now - cachedServerTime
	if delta < 0 then
		return 0
	end
	return delta
end

local function FormatScanAge(seconds)
	local n = Floor(seconds)
	if n == nil then
		return nil
	end
	if n < 60 then
		return "scanned just now"
	end
	if n < 3600 then
		local m = math.floor(n / 60)
		if m <= 1 then
			return "scanned 1m ago"
		end
		return "scanned " .. tostring(m) .. "m ago"
	end
	if n < 86400 then
		local h = math.floor(n / 3600)
		if h <= 1 then
			return "scanned 1h ago"
		end
		return "scanned " .. tostring(h) .. "h ago"
	end
	local d = math.floor(n / 86400)
	if d <= 1 then
		return "scanned 1d ago"
	end
	return "scanned " .. tostring(d) .. "d ago"
end

local function FormatUpdatedAge(seconds)
	local n = Floor(seconds)
	if n == nil then
		return "updated, age unknown"
	end
	if n < 60 then
		return "updated just now"
	end
	if n < 3600 then
		local m = math.floor(n / 60)
		if m <= 1 then
			return "updated 1m ago"
		end
		return "updated " .. tostring(m) .. "m ago"
	end
	if n < 86400 then
		local h = math.floor(n / 3600)
		if h <= 1 then
			return "updated 1h ago"
		end
		return "updated " .. tostring(h) .. "h ago"
	end
	local d = math.floor(n / 86400)
	if d <= 1 then
		return "updated 1d ago"
	end
	return "updated " .. tostring(d) .. "d ago"
end

local function FormatCount(value)
	local n = Floor(value)
	if n == nil then
		return nil
	end
	local sign = ""
	if n < 0 then
		sign = "-"
		n = -n
	end
	local text = tostring(n)
	if #text <= 3 then
		return sign .. text
	end
	local out = ""
	while #text > 3 do
		out = "," .. string.sub(text, -3) .. out
		text = string.sub(text, 1, #text - 3)
	end
	return sign .. text .. out
end

local function StandingColor(reaction)
	if type(reaction) == "number" and type(STANDING_COLOR[reaction]) == "table" then
		return STANDING_COLOR[reaction]
	end
	return MUTED
end

local function StandingText(faction)
	if type(faction) ~= "table" then
		return "—"
	end
	if type(faction.standingLabel) == "string" and faction.standingLabel ~= "" then
		return faction.standingLabel
	end
	if type(faction.standing) == "number" then
		return tostring(Floor(faction.standing) or faction.standing)
	end
	return "—"
end

local function StandingNumbers(faction)
	if type(faction) ~= "table" then
		return ""
	end
	if faction.barValid == true and type(faction.current) == "number" and type(faction.span) == "number" then
		local current = FormatCount(faction.current) or "0"
		local span = FormatCount(faction.span) or "0"
		return current .. " / " .. span
	end
	if type(faction.standing) == "number" then
		return FormatCount(faction.standing) or ""
	end
	return ""
end

function Character.Model(opts)
	opts = opts or {}
	local snapshot
	if HuckCapture ~= nil and HuckCapture.Select ~= nil then
		snapshot = HuckCapture.Select().snapshot
	elseif HuckShots ~= nil and HuckShots.IsDemo() == true then
		snapshot = HuckShots.ViewSnapshot()
	elseif type(HuckDB) == "table" then
		snapshot = HuckDB.latest
		local live = LiveCharacter()
		if type(snapshot) == "table" and not SameLivedCharacter(snapshot.character, live) then
			snapshot = nil
		end
	end
	local summary = SnapshotSummary(snapshot)
	local filter = opts.filter
	if type(filter) ~= "string" then
		filter = Character.filterText
	end
	local selectedKey = opts.selectedKey
	if selectedKey == nil then
		selectedKey = Character.selectedKey
	end
	local selected = SelectedProfession(summary, selectedKey)
	if selected == nil then
		selectedKey = nil
	end
	local now = opts.now
	if type(now) ~= "number" then
		now = HuckIdentity.StoreValue(SafeCall(GetServerTime))
	end
	local recipes = FilteredRecipes(snapshot, summary, selectedKey, filter)
	local rows = VisibleRows(recipes)
	local progress = SnapshotProgress(snapshot)
	local model = {
		primary = summary.primary,
		secondary = summary.secondary,
		recipeCount = summary.recipeCount,
		otherRecipeCount = summary.otherRecipeCount,
		scanned = summary.scanned,
		unscanned = summary.unscanned,
		filter = filter,
		selectedKey = selectedKey,
		selected = selected,
		recipes = recipes,
		rows = rows,
		progress = progress,
		factions = progress.reputations.factions,
		questLog = progress.quests.questLog,
		now = now,
		missingSnapshot = snapshot == nil,
		apiMissing = C_SkillInfo == nil or C_SkillInfo.GetNumSkillLines == nil,
		reputationApiMissing = C_Reputation == nil or C_Reputation.GetNumFactions == nil,
		questApiMissing = C_QuestLog == nil or C_QuestLog.GetNumQuestLogEntries == nil,
		capturedServerTime = nil,
	}
	if type(snapshot) == "table" and type(snapshot.serverTime) == "number" then
		model.capturedServerTime = snapshot.serverTime
	end
	Character.lastModel = model
	return model
end

local function HideRow(row)
	if row == nil or row.parent == nil then
		return
	end
	Theme.ClearHover(row.parent)
	row.parent:Hide()
end

local function ShowRow(row)
	if row == nil or row.parent == nil then
		return
	end
	row.parent:Show()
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

local function PaintBar(row, rank, maxRank)
	if row == nil or row.barFill == nil then
		return
	end
	local fill = 0
	if type(rank) == "number" and type(maxRank) == "number" and maxRank > 0 then
		fill = rank / maxRank
		if fill < 0 then
			fill = 0
		end
		if fill > 1 then
			fill = 1
		end
	end
	local width = math.floor(BAR_W * fill + 0.5)
	if width < 1 and fill > 0 then
		width = 2
	end
	if row.barFill.SetWidth then
		row.barFill:SetWidth(width)
	end
	if width <= 0 then
		if row.barFill.Hide then
			row.barFill:Hide()
		end
		return
	end
	if row.barFill.Show then
		row.barFill:Show()
	end
	local rgb = BAR_BLUE
	if type(rank) == "number" and type(maxRank) == "number" and rank >= maxRank and maxRank > 0 then
		rgb = GOLD
	end
	if row.barFill.SetColorTexture then
		row.barFill:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
	end
end

local function PaintFillBar(row, fill, barValid, width, rgb)
	if row == nil or row.barFill == nil then
		return
	end
	local amount = 0
	if barValid == true and type(fill) == "number" then
		amount = fill
		if amount < 0 then
			amount = 0
		end
		if amount > 1 then
			amount = 1
		end
	end
	local barWidth = 0
	if type(width) == "number" then
		barWidth = math.floor(width * amount + 0.5)
	end
	if barWidth < 1 and amount > 0 then
		barWidth = 2
	end
	if row.barFill.SetWidth then
		row.barFill:SetWidth(barWidth)
	end
	if barWidth <= 0 or barValid ~= true then
		if row.barFill.Hide then
			row.barFill:Hide()
		end
		return
	end
	if row.barFill.Show then
		row.barFill:Show()
	end
	if row.barFill.SetColorTexture and type(rgb) == "table" then
		row.barFill:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
	end
end

local function PaintProfession(row, profession, selectedKey, now)
	if profession == nil then
		HideRow(row)
		return
	end
	ShowRow(row)
	row.key = ProfessionKey(profession)
	SetText(row.name, profession.name or "Profession")
	SetColor(row.name, TEXT)
	local scanned = profession.scanned == true
	if type(profession.rank) == "number" and type(profession.maxRank) == "number" then
		SetText(row.rank, tostring(Floor(profession.rank)) .. " / " .. tostring(Floor(profession.maxRank)))
		if profession.rank >= profession.maxRank and profession.maxRank > 0 then
			SetColor(row.rank, GOLD)
		else
			SetColor(row.rank, TEXT)
		end
		PaintBar(row, profession.rank, profession.maxRank)
	else
		SetText(row.rank, "—")
		SetColor(row.rank, MUTED)
		PaintBar(row, 0, 1)
	end
	local detail
	local detailColor = MUTED
	if scanned then
		local age = FormatScanAge(AgeSeconds(profession.cachedServerTime, now))
		if type(profession.recipeCount) == "number" and profession.recipeCount > 0 then
			local n = Floor(profession.recipeCount) or 0
			local recipes = tostring(n) .. " recipes learned"
			if n == 1 then
				recipes = "1 recipe learned"
			end
			if age ~= nil then
				detail = recipes .. "  " .. age
			else
				detail = recipes .. "  scanned, age unknown"
			end
		elseif age ~= nil then
			detail = age
		else
			detail = "scanned, age unknown"
		end
	else
		detail = "not scanned yet — open it once to capture"
		detailColor = WARN
	end
	local isSelected = row.key ~= nil and row.key == selectedKey
	if isSelected then
		detail = "-> Viewing recipes"
		detailColor = GOLD
	end
	SetText(row.detail, detail)
	SetColor(row.detail, detailColor)
	if row.parent ~= nil and row.parent.SetSelected then
		row.parent:SetSelected(isSelected)
	end
end

local function UpdateScrollRange(views, rowCount)
	local maxScroll = 0
	if type(rowCount) == "number" and rowCount > RECIPE_VIEW_ROWS then
		maxScroll = (rowCount - RECIPE_VIEW_ROWS) * RECIPE_ROW_H
	end
	local slider = views.slider
	if slider ~= nil and slider.SetMinMaxValues then
		slider:SetMinMaxValues(0, maxScroll)
	end
	local cur = Character.scrollOffset
	cur = ClampScroll(cur, 0, maxScroll)
	Character.scrollOffset = cur
	if slider ~= nil and slider.SetValue then
		slider:SetValue(cur)
	end
	if slider ~= nil then
		if maxScroll > 0 then
			if slider.Show then
				slider:Show()
			end
		elseif slider.Hide then
			slider:Hide()
		end
	end
	return cur, maxScroll
end

local function PaintRecipeRows(views, rows, offset)
	local startIndex = 1
	if type(offset) == "number" and RECIPE_ROW_H > 0 then
		startIndex = math.floor(offset / RECIPE_ROW_H) + 1
	end
	if startIndex < 1 then
		startIndex = 1
	end
	local i = 1
	while i <= RECIPE_VIEW_ROWS do
		local row = views.recipeRows[i]
		local item = rows[startIndex + i - 1]
		if item == nil then
			HideRow(row)
		else
			ShowRow(row)
			SetText(row.name, item.name or "")
			if item.kind == "header" then
				SetColor(row.name, GOLD)
				Theme.SetShown(row.dot, false)
			else
				SetColor(row.name, TEXT)
				Theme.SetShown(row.dot, true)
				local dotCol = Theme.POSITIVE
				if item.difficulty == "optimal" then
					dotCol = Theme.NEGATIVE
				elseif item.difficulty == "medium" then
					dotCol = WARN
				elseif item.difficulty == "trivial" then
					dotCol = MUTED
				end
				Theme.SetFill(row.dot, dotCol, 1)
			end
		end
		i = i + 1
	end
end

local function UpdateNamedScroll(slider, offset, rowCount, viewRows, rowH)
	local maxScroll = 0
	if type(rowCount) == "number" and type(viewRows) == "number" and rowCount > viewRows then
		maxScroll = (rowCount - viewRows) * rowH
	end
	if slider ~= nil and slider.SetMinMaxValues then
		slider:SetMinMaxValues(0, maxScroll)
	end
	offset = ClampScroll(offset, 0, maxScroll)
	if slider ~= nil and slider.SetValue then
		slider:SetValue(offset)
	end
	if slider ~= nil then
		if maxScroll > 0 then
			if slider.Show then
				slider:Show()
			end
		elseif slider.Hide then
			slider:Hide()
		end
	end
	return offset, maxScroll
end

local function PaintReputationRow(row, faction)
	if faction == nil then
		HideRow(row)
		return
	end
	ShowRow(row)
	if faction.kind == "header" then
		SetText(row.name, faction.name or "Header")
		SetColor(row.name, MUTED)
		SetText(row.label, "")
		SetText(row.numbers, "")
		if row.barTrack ~= nil and row.barTrack.Hide then
			row.barTrack:Hide()
		end
		PaintFillBar(row, 0, false, REP_BAR_W, BAR_BLUE)
		return
	end
	SetText(row.name, faction.name or "Faction")
	SetColor(row.name, TEXT)
	SetText(row.label, StandingText(faction))
	SetColor(row.label, StandingColor(faction.reaction))
	SetText(row.numbers, StandingNumbers(faction))
	SetColor(row.numbers, MUTED)
	if row.barTrack ~= nil and row.barTrack.Show then
		row.barTrack:Show()
	end
	PaintFillBar(row, faction.fill, faction.barValid, REP_BAR_W, StandingColor(faction.reaction))
end

local function PaintReputationRows(views, factions, offset)
	local startIndex = 1
	if type(offset) == "number" and REP_ROW_H > 0 then
		startIndex = math.floor(offset / REP_ROW_H) + 1
	end
	if startIndex < 1 then
		startIndex = 1
	end
	local i = 1
	while i <= REP_VIEW_ROWS do
		PaintReputationRow(views.repRows[i], factions[startIndex + i - 1])
		i = i + 1
	end
end

local function QuestStatusText(quest)
	if type(quest) ~= "table" then
		return "—"
	end
	if quest.complete == true then
		return "Complete"
	end
	if quest.failed == true then
		return "Failed"
	end
	if quest.progressHidden == true then
		return "—"
	end
	if type(quest.have) == "number" and type(quest.need) == "number" then
		return tostring(Floor(quest.have) or quest.have) .. " / " .. tostring(Floor(quest.need) or quest.need)
	end
	return "—"
end

local function PaintQuestRow(row, quest)
	if quest == nil then
		HideRow(row)
		return
	end
	ShowRow(row)
	SetText(row.title, quest.title or "Quest")
	if quest.complete == true then
		SetColor(row.title, GREEN)
	elseif quest.failed == true then
		SetColor(row.title, RED)
	else
		SetColor(row.title, GOLD)
	end
	local detail = quest.objective
	if quest.progressHidden == true then
		if type(detail) ~= "string" or detail == "" then
			detail = "no objective with a valid total"
		end
	elseif type(detail) ~= "string" or detail == "" then
		detail = ""
	end
	SetText(row.detail, detail)
	SetColor(row.detail, MUTED)
	row.fullTitle = quest.title or "Quest"
	row.hoverLines = { detail }
	Theme.Hover(row.parent, function()
		return row.fullTitle or "Quest"
	end, function()
		return row.hoverLines
	end)
	if quest.progressHidden == true and quest.complete ~= true then
		SetText(row.status, "—")
		SetColor(row.status, MUTED)
		SetText(row.hidden, "progress not shown")
		SetColor(row.hidden, MUTED)
		Theme.SetShown(row.hidden, true)
		if row.barTrack ~= nil and row.barTrack.Hide then
			row.barTrack:Hide()
		end
		PaintFillBar(row, 0, false, COL_QUEST_BAR_W, BAR_BLUE)
		return
	end
	SetText(row.hidden, "")
	Theme.SetShown(row.hidden, false)
	SetText(row.status, QuestStatusText(quest))
	if quest.complete == true then
		SetColor(row.status, GREEN)
	elseif quest.failed == true then
		SetColor(row.status, RED)
	else
		SetColor(row.status, TEXT)
	end
	if row.barTrack ~= nil and row.barTrack.Show then
		row.barTrack:Show()
	end
	local rgb = BAR_BLUE
	if quest.complete == true then
		rgb = GREEN
	elseif quest.failed == true then
		rgb = RED
	end
	PaintFillBar(row, quest.fill, quest.barValid, COL_QUEST_BAR_W, rgb)
end

local function PaintQuestRows(views, quests, offset)
	local startIndex = 1
	if type(offset) == "number" and QUEST_ROW_H > 0 then
		startIndex = math.floor(offset / QUEST_ROW_H) + 1
	end
	if startIndex < 1 then
		startIndex = 1
	end
	local i = 1
	while i <= QUEST_VIEW_ROWS do
		PaintQuestRow(views.questRows[i], quests[startIndex + i - 1])
		i = i + 1
	end
end

local function ShowFrame(frame)
	if frame ~= nil and frame.Show then
		frame:Show()
	end
end

local function HideFrame(frame)
	if frame ~= nil and frame.Hide then
		frame:Hide()
	end
end

function Character.Refresh()
	if Character.views == nil then
		return
	end
	local model = Character.Model()
	local views = Character.views
	if views.filterHint ~= nil then
		if type(model.filter) == "string" and model.filter ~= "" then
			if views.filterHint.Hide then
				views.filterHint:Hide()
			end
		elseif views.filterHint.Show then
			views.filterHint:Show()
		end
	end
	local function paintGroup(header, rows, professions)
		if header ~= nil then
			if type(professions) == "table" and #professions > 0 then
				if header.Show then
					header:Show()
				end
			elseif header.Hide then
				header:Hide()
			end
		end
		local i = 1
		while i <= #rows do
			PaintProfession(rows[i], professions[i], model.selectedKey, model.now)
			i = i + 1
		end
	end
	paintGroup(views.primaryHeader, views.primaryRows, model.primary)
	local primaryShown = #model.primary
	if primaryShown > #views.primaryRows then
		primaryShown = #views.primaryRows
	end
	local secondaryHeaderY = -36
	if primaryShown > 0 then
		secondaryHeaderY = -48 - (primaryShown * PROF_ROW_H) - 4
	end
	if views.secondaryHeader ~= nil and views.secondaryHeader.ClearAllPoints then
		views.secondaryHeader:ClearAllPoints()
		views.secondaryHeader:SetPoint("TOPLEFT", views.left, "TOPLEFT", 12, secondaryHeaderY)
	end
	local secondaryRowY = secondaryHeaderY - GROUP_HEADER_GAP
	local si = 1
	while si <= #views.secondaryRows do
		local row = views.secondaryRows[si]
		if row ~= nil and row.parent ~= nil and row.parent.ClearAllPoints then
			row.parent:ClearAllPoints()
			row.parent:SetPoint("TOPLEFT", views.left, "TOPLEFT", 10, secondaryRowY - ((si - 1) * PROF_ROW_H))
		end
		si = si + 1
	end
	paintGroup(views.secondaryHeader, views.secondaryRows, model.secondary)
	local professionCount = #model.primary + #model.secondary
	if professionCount == 0 then
		if views.empty.Show then
			views.empty:Show()
		end
		if model.apiMissing then
			SetText(views.empty, "Profession APIs are unavailable")
		elseif model.missingSnapshot then
			SetText(views.empty, "No captured professions yet")
		else
			SetText(views.empty, "No professions on this character")
		end
	elseif views.empty.Hide then
		views.empty:Hide()
	end
	local title = "Learned recipes"
	if model.selected ~= nil and type(model.selected.name) == "string" then
		title = model.selected.name
	end
	SetText(views.recipeTitle, title)
	SetText(views.recipeCount, tostring(#model.recipes) .. " shown")
	local offset = UpdateScrollRange(views, #model.rows)
	PaintRecipeRows(views, model.rows, offset)
	if #model.recipes == 0 then
		if views.recipeEmpty.Show then
			views.recipeEmpty:Show()
		end
		if model.selected ~= nil and model.selected.scanned ~= true then
			SetText(views.recipeEmpty, "Open this profession window once to capture recipes")
		elseif type(model.filter) == "string" and model.filter ~= "" then
			SetText(views.recipeEmpty, "No recipes match that filter")
		else
			SetText(views.recipeEmpty, "No learned recipes captured")
		end
	elseif views.recipeEmpty.Hide then
		views.recipeEmpty:Hide()
	end
	local showRecipes = model.selectedKey ~= nil
	if showRecipes then
		ShowFrame(views.recipeCard)
		HideFrame(views.repCard)
	else
		HideFrame(views.recipeCard)
		ShowFrame(views.repCard)
	end
	local factions = model.factions or {}
	local questLog = model.questLog or {}
	Character.repOffset = select(1, UpdateNamedScroll(views.repSlider, Character.repOffset, #factions, REP_VIEW_ROWS, REP_ROW_H))
	PaintReputationRows(views, factions, Character.repOffset)
	if #factions == 0 then
		ShowFrame(views.repEmpty)
		if model.reputationApiMissing then
			SetText(views.repEmpty, "Reputation APIs are unavailable")
		elseif model.missingSnapshot then
			SetText(views.repEmpty, "No captured reputations yet")
		else
			SetText(views.repEmpty, "No reputations on this character")
		end
	else
		HideFrame(views.repEmpty)
	end
	local ageText = FormatUpdatedAge(AgeSeconds(model.capturedServerTime, model.now))
	SetText(views.repAge, ageText)
	local quests = model.progress and model.progress.quests or {}
	local active = quests.activeCount
	if type(active) ~= "number" then
		active = #questLog
	end
	local activeLabel = tostring(Floor(active) or 0) .. " active"
	if active == 1 then
		activeLabel = "1 active"
	end
	SetText(views.questActive, activeLabel)
	local completedChip
	if quests.missingCompleted == true then
		completedChip = "completed IDs unavailable"
	else
		local completed = FormatCount(quests.completedCount) or "0"
		local cap = FormatCount(quests.cap) or FormatCount(MAX_COMPLETED_QUESTS) or "4,000"
		if quests.truncated == true then
			local stored = FormatCount(quests.storedCount) or cap
			completedChip = completed .. " completed  " .. stored .. " IDs stored (cap " .. cap .. ")"
		else
			completedChip = completed .. " completed  IDs stored (cap " .. cap .. ")"
		end
	end
	if views.questCompletedTag ~= nil then
		Theme.PaintTag(views.questCompletedTag, completedChip, MUTED, Theme.WELL)
	else
		SetText(views.questCompleted, completedChip)
	end
	Character.questOffset = select(1, UpdateNamedScroll(views.questSlider, Character.questOffset, #questLog, QUEST_VIEW_ROWS, QUEST_ROW_H))
	PaintQuestRows(views, questLog, Character.questOffset)
	if #questLog == 0 then
		ShowFrame(views.questEmpty)
		if model.questApiMissing then
			SetText(views.questEmpty, "Quest APIs are unavailable")
		elseif model.missingSnapshot then
			SetText(views.questEmpty, "No captured quests yet")
		else
			SetText(views.questEmpty, "No quests in the log")
		end
	else
		HideFrame(views.questEmpty)
	end
end

function Character.SetFilter(text)
	if type(text) ~= "string" then
		text = ""
	end
	Character.filterText = text
	Character.scrollOffset = 0
	Character.Refresh()
end

function Character.Select(key)
	if key == nil or Character.selectedKey == key then
		Character.selectedKey = nil
	else
		Character.selectedKey = key
	end
	Character.scrollOffset = 0
	Character.Refresh()
end

function Character.ResetView()
	Character.filterText = ""
	Character.selectedKey = nil
	Character.scrollOffset = 0
	Character.repOffset = 0
	Character.questOffset = 0
	if Character.views ~= nil and Character.views.filter ~= nil and Character.views.filter.SetText then
		Character.views.filter:SetText("")
	end
end

local function MakeProfessionRow(parent, y, groupRows)
	local btn = Theme.ActionRow(parent, BAR_W + 22, PROF_ROW_H - 2, { alt = (#groupRows % 2) == 1 })
	btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, y)
	local row = { parent = btn, fill = btn.fill }
	row.name = Theme.Text(btn, "title", 12, TEXT, 150)
	row.name:SetPoint("TOPLEFT", btn, "TOPLEFT", 14, -3)
	row.detail = Theme.Text(btn, "body", 10, MUTED, 154)
	row.detail:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
	row.rank = Theme.Label(btn, "number", 11, TEXT)
	row.rank:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -6, -3)
	if row.rank.SetJustifyH then
		row.rank:SetJustifyH("RIGHT")
	end
	row.barTrack = btn:CreateTexture(nil, "ARTWORK")
	row.barTrack:SetPoint("TOPLEFT", btn, "TOPLEFT", 14, -22)
	row.barTrack:SetSize(BAR_W, BAR_H)
	Theme.SetFill(row.barTrack, TRACK, 1)
	row.barFill = btn:CreateTexture(nil, "OVERLAY")
	row.barFill:SetPoint("LEFT", row.barTrack, "LEFT", 0, 0)
	row.barFill:SetSize(1, BAR_H)
	Theme.SetFill(row.barFill, BAR_BLUE, 1)
	btn:SetScript("OnClick", function()
		Character.Select(row.key)
	end)
	groupRows[#groupRows + 1] = row
	return row
end

local function MakeRecipeRow(parent, index)
	local y = -((index - 1) * RECIPE_ROW_H)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	frame:SetSize(424, RECIPE_ROW_H)
	local row = { parent = frame }
	row.dot = Theme.Dot(frame, 6, GREEN)
	row.dot:SetPoint("LEFT", frame, "LEFT", 4, 0)
	row.name = Theme.Text(frame, "body", 12, TEXT, 404)
	row.name:SetPoint("LEFT", row.dot, "RIGHT", 8, 0)
	row.rule = Theme.Hairline(frame, Theme.BORDER_SUBTLE)
	row.rule:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	row.rule:SetSize(424, 1)
	return row
end

local function MakeSlider(parent, height, step)
	local slider = Theme.ThinSlider(parent, height, step)
	return slider, slider.themeThumb
end

local function BindWheel(frame, slider, getOffset, setOffset, step, paint)
	local function OnWheel(_, delta)
		if type(delta) ~= "number" then
			delta = 0
		end
		local cur = getOffset()
		local minV, maxV = 0, 0
		if slider ~= nil and slider.GetMinMaxValues then
			minV, maxV = slider:GetMinMaxValues()
		end
		local nextValue = ClampScroll(cur - (delta * step), minV, maxV)
		if slider ~= nil and slider.SetValue then
			slider:SetValue(nextValue)
		end
	end
	if frame.EnableMouseWheel then
		frame:EnableMouseWheel(true)
	end
	frame:SetScript("OnMouseWheel", OnWheel)
	slider:SetScript("OnValueChanged", function(self, value)
		if type(value) ~= "number" and self.GetValue then
			value = self:GetValue()
		end
		local minV, maxV = 0, 0
		if self.GetMinMaxValues then
			minV, maxV = self:GetMinMaxValues()
		end
		value = ClampScroll(value, minV, maxV)
		setOffset(value)
		paint(value)
	end)
	return OnWheel
end

local function MakeRepRow(parent, index)
	local y = -((index - 1) * REP_ROW_H)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	frame:SetSize(REP_BAR_W + 4, REP_ROW_H)
	local row = { parent = frame }
	row.name = Theme.Text(frame, "body", 12, TEXT, 224)
	row.name:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
	row.label = Theme.Label(frame, "body", 11, MUTED)
	row.label:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -94, -2)
	if row.label.SetJustifyH then
		row.label:SetJustifyH("RIGHT")
	end
	row.numbers = Theme.Label(frame, "number", 11, MUTED)
	row.numbers:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
	if row.numbers.SetJustifyH then
		row.numbers:SetJustifyH("RIGHT")
	end
	row.barTrack = frame:CreateTexture(nil, "ARTWORK")
	row.barTrack:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -22)
	row.barTrack:SetSize(REP_BAR_W, BAR_H)
	Theme.SetFill(row.barTrack, TRACK, 1)
	row.barFill = frame:CreateTexture(nil, "OVERLAY")
	row.barFill:SetPoint("LEFT", row.barTrack, "LEFT", 0, 0)
	row.barFill:SetSize(1, BAR_H)
	Theme.SetFill(row.barFill, BAR_BLUE, 1)
	return row
end

local function MakeQuestRow(parent, index)
	local y = -((index - 1) * QUEST_ROW_H)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	frame:SetSize(GRID_W, QUEST_ROW_H)
	if frame.EnableMouse then
		frame:EnableMouse(true)
	end
	local row = { parent = frame }
	row.title = Theme.Text(frame, "title", 12, GOLD, COL_QUEST_NAME_W - 6)
	row.title:SetPoint("TOPLEFT", frame, "TOPLEFT", COL_QUEST_NAME + 2, -5)
	row.detail = Theme.Text(frame, "body", 11, MUTED, COL_QUEST_NAME_W - 6)
	row.detail:SetPoint("TOPLEFT", frame, "TOPLEFT", COL_QUEST_NAME + 2, -22)
	row.barTrack = frame:CreateTexture(nil, "ARTWORK")
	row.barTrack:SetPoint("LEFT", frame, "LEFT", COL_QUEST_BAR, 0)
	row.barTrack:SetSize(COL_QUEST_BAR_W, BAR_H)
	Theme.SetFill(row.barTrack, TRACK, 1)
	row.barFill = frame:CreateTexture(nil, "OVERLAY")
	row.barFill:SetPoint("LEFT", row.barTrack, "LEFT", 0, 0)
	row.barFill:SetSize(1, BAR_H)
	Theme.SetFill(row.barFill, BAR_BLUE, 1)
	row.hidden = Theme.Text(frame, "body", 11, MUTED, COL_QUEST_BAR_W)
	row.hidden:SetPoint("LEFT", frame, "LEFT", COL_QUEST_BAR, 0)
	row.status = Theme.Label(frame, "number", 11, TEXT)
	row.status:SetPoint("RIGHT", frame, "LEFT", COL_QUEST_COUNT + COL_QUEST_COUNT_W, 0)
	if row.status.SetJustifyH then
		row.status:SetJustifyH("RIGHT")
	end
	if row.status.SetWidth then
		row.status:SetWidth(COL_QUEST_COUNT_W)
	end
	row.rule = Theme.Hairline(frame, Theme.BORDER_SUBTLE)
	row.rule:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	row.rule:SetSize(GRID_W, 1)
	return row
end

function Character.Build(parent)
	if Character.views ~= nil then
		return Character.views
	end
	local views = { root = parent }

	-- Left Column Top: Professions (446 x 262)
	local left = Theme.Card(parent, 16, -12, 446, LEFT_PROF_H)
	views.left = left
	views.title = Theme.Label(left, "title", 12, GOLD)
	views.title:SetPoint("TOPLEFT", left, "TOPLEFT", 12, -10)
	SetText(views.title, "PROFESSIONS")
	local scanHintTag = Theme.Tag(left, "Click a profession for recipes", { height = 20, fontSize = 10 })
	scanHintTag:SetPoint("TOPRIGHT", left, "TOPRIGHT", -10, -7)
	views.scanHint = scanHintTag.label
	views.primaryHeader = Theme.Label(left, "title", 10, MUTED)
	views.primaryHeader:SetPoint("TOPLEFT", left, "TOPLEFT", 12, -34)
	SetText(views.primaryHeader, "PRIMARY")
	views.primaryRows = {}
	local pi = 1
	while pi <= 3 do
		MakeProfessionRow(left, -48 - ((pi - 1) * PROF_ROW_H), views.primaryRows)
		pi = pi + 1
	end
	views.secondaryHeader = Theme.Label(left, "title", 10, MUTED)
	views.secondaryHeader:SetPoint("TOPLEFT", left, "TOPLEFT", 12, -156)
	SetText(views.secondaryHeader, "SECONDARY")
	views.secondaryRows = {}
	local si = 1
	while si <= 4 do
		MakeProfessionRow(left, -170 - ((si - 1) * PROF_ROW_H), views.secondaryRows)
		si = si + 1
	end
	views.empty = Theme.Label(left, "body", 11, MUTED)
	views.empty:SetPoint("TOPLEFT", left, "TOPLEFT", 12, -48)
	SetText(views.empty, "")
	views.empty:Hide()

	-- Left Column Bottom: Quest Log (446 x 214)
	local questCard = Theme.Card(parent, 16, -(LEFT_PROF_H + 22), 446, QUEST_CARD_H)
	views.questCard = questCard
	views.questTitle = Theme.Label(questCard, "title", 12, GOLD)
	views.questTitle:SetPoint("TOPLEFT", questCard, "TOPLEFT", 12, -10)
	SetText(views.questTitle, "QUEST LOG")
	views.questActive = Theme.Label(questCard, "body", 11, MUTED)
	views.questActive:SetPoint("LEFT", views.questTitle, "RIGHT", 8, 0)
	local completedTag = Theme.Tag(questCard, "0 completed", { height = 20, fontSize = 10 })
	completedTag:SetPoint("TOPRIGHT", questCard, "TOPRIGHT", -10, -7)
	views.questCompletedTag = completedTag
	views.questCompleted = completedTag.label

	local questScroll = CreateFrame("ScrollFrame", nil, questCard)
	questScroll:SetPoint("TOPLEFT", questCard, "TOPLEFT", TABLE_PAD, -34)
	questScroll:SetSize(GRID_W, QUEST_VIEW_ROWS * QUEST_ROW_H)
	if questScroll.EnableMouse then
		questScroll:EnableMouse(true)
	end
	local questChild = CreateFrame("Frame", nil, questScroll)
	questChild:SetSize(GRID_W, QUEST_VIEW_ROWS * QUEST_ROW_H)
	questScroll:SetScrollChild(questChild)
	views.questScroll = questScroll
	views.questChild = questChild
	local questSlider = MakeSlider(questCard, QUEST_VIEW_ROWS * QUEST_ROW_H, QUEST_ROW_H)
	questSlider:SetPoint("TOPRIGHT", questCard, "TOPRIGHT", -6, -34)
	views.questSlider = questSlider
	views.questRows = {}
	local qi = 1
	while qi <= QUEST_VIEW_ROWS do
		views.questRows[qi] = MakeQuestRow(questChild, qi)
		qi = qi + 1
	end
	BindWheel(questScroll, questSlider, function()
		return Character.questOffset
	end, function(value)
		Character.questOffset = value
	end, QUEST_ROW_H, function(value)
		if Character.lastModel ~= nil then
			PaintQuestRows(views, Character.lastModel.questLog or {}, value)
		end
	end)
	if questCard.EnableMouseWheel then
		questCard:EnableMouseWheel(true)
	end
	questCard:SetScript("OnMouseWheel", function(_, delta)
		local cur = Character.questOffset
		local minV, maxV = 0, 0
		if questSlider.GetMinMaxValues then
			minV, maxV = questSlider:GetMinMaxValues()
		end
		if type(delta) ~= "number" then
			delta = 0
		end
		questSlider:SetValue(ClampScroll(cur - (delta * QUEST_ROW_H), minV, maxV))
	end)
	views.questEmpty = Theme.Label(questCard, "body", 11, MUTED)
	views.questEmpty:SetPoint("TOPLEFT", questCard, "TOPLEFT", 12, -40)
	SetText(views.questEmpty, "")
	views.questEmpty:Hide()
	views.questNote = Theme.Label(questCard, "body", 11, MUTED)
	views.questNote:SetPoint("BOTTOMLEFT", questCard, "BOTTOMLEFT", 12, 6)
	SetText(views.questNote, "")
	views.questNote:Hide()
	Theme.Hover(questCard, "Quest progress", {
		"Bars only when the game gives a have/need total.",
	})

	-- Right Column (466 x 486): Default Reputations <-> Drill-down Learned Recipes
	local right = CreateFrame("Frame", nil, parent)
	right:SetPoint("TOPLEFT", parent, "TOPLEFT", 474, -12)
	right:SetSize(466, TOP_CARD_H)
	views.right = right

	local recipeCard = Theme.Card(right, 0, 0, 466, TOP_CARD_H)
	views.recipeCard = recipeCard
	views.recipeBack = Theme.Button(recipeCard, "< Reputations", {
		variant = "secondary",
		width = 104,
		height = 24,
		fontSize = 11,
		onClick = function()
			Character.Select(nil)
		end,
	})
	views.recipeBack:SetPoint("TOPLEFT", recipeCard, "TOPLEFT", 12, -8)
	views.recipeTitle = Theme.Text(recipeCard, "title", 12, GOLD, 236)
	views.recipeTitle:SetPoint("LEFT", views.recipeBack, "RIGHT", 10, 0)
	SetText(views.recipeTitle, "Learned recipes")
	views.recipeCount = Theme.Label(recipeCard, "body", 11, MUTED)
	views.recipeCount:SetPoint("TOPRIGHT", recipeCard, "TOPRIGHT", -12, -13)
	if views.recipeCount.SetJustifyH then
		views.recipeCount:SetJustifyH("RIGHT")
	end

	-- P0 fix: construct recipe filter with Theme.TextInput so font, text colour,
	-- insets, focus border, and Escape focus clearing are always applied.
	local filter = CreateFrame("EditBox", nil, recipeCard)
	filter:SetPoint("TOPLEFT", recipeCard, "TOPLEFT", 12, -40)
	filter:SetSize(442, 26)
	Theme.TextInput(filter, { size = 12, placeholder = "Filter recipes..." })
	if filter.SetMaxLetters then
		filter:SetMaxLetters(40)
	end
	if filter.SetText then
		filter:SetText("")
	end
	filter:HookScript("OnTextChanged", function(self)
		local text = self.GetText and (self:GetText() or "") or ""
		Character.SetFilter(text)
	end)
	views.filter = filter
	views.filterHint = filter.placeholder

	local scroll = CreateFrame("ScrollFrame", nil, recipeCard)
	scroll:SetPoint("TOPLEFT", recipeCard, "TOPLEFT", 12, -74)
	scroll:SetSize(424, RECIPE_VIEW_H)
	if scroll.EnableMouse then
		scroll:EnableMouse(true)
	end
	if scroll.EnableMouseWheel then
		scroll:EnableMouseWheel(true)
	end
	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(424, RECIPE_VIEW_H)
	scroll:SetScrollChild(child)
	views.scroll = scroll
	views.scrollChild = child
	local slider, thumb = MakeSlider(recipeCard, RECIPE_VIEW_H, RECIPE_ROW_H)
	slider:SetPoint("TOPRIGHT", recipeCard, "TOPRIGHT", -6, -74)
	views.sliderThumb = thumb
	views.slider = slider
	views.recipeRows = {}
	local ri = 1
	while ri <= RECIPE_VIEW_ROWS do
		views.recipeRows[ri] = MakeRecipeRow(child, ri)
		ri = ri + 1
	end
	BindWheel(scroll, slider, function()
		return Character.scrollOffset
	end, function(value)
		Character.scrollOffset = value
	end, RECIPE_ROW_H, function(value)
		if Character.lastModel ~= nil then
			PaintRecipeRows(views, Character.lastModel.rows or {}, value)
		end
	end)
	if recipeCard.EnableMouseWheel then
		recipeCard:EnableMouseWheel(true)
	end
	recipeCard:SetScript("OnMouseWheel", function(_, delta)
		local cur = Character.scrollOffset
		local minV, maxV = 0, 0
		if slider.GetMinMaxValues then
			minV, maxV = slider:GetMinMaxValues()
		end
		if type(delta) ~= "number" then
			delta = 0
		end
		slider:SetValue(ClampScroll(cur - (delta * RECIPE_ROW_H), minV, maxV))
	end)
	views.recipeEmpty = Theme.Label(recipeCard, "body", 11, MUTED)
	views.recipeEmpty:SetPoint("TOPLEFT", recipeCard, "TOPLEFT", 16, -84)
	SetText(views.recipeEmpty, "")
	views.recipeEmpty:Hide()
	recipeCard:Hide()

	local repCard = Theme.Card(right, 0, 0, 466, TOP_CARD_H)
	views.repCard = repCard
	views.repTitle = Theme.Label(repCard, "title", 12, GOLD)
	views.repTitle:SetPoint("TOPLEFT", repCard, "TOPLEFT", 12, -10)
	SetText(views.repTitle, "REPUTATIONS")
	views.repAge = Theme.Label(repCard, "body", 11, MUTED)
	views.repAge:SetPoint("TOPRIGHT", repCard, "TOPRIGHT", -12, -12)
	if views.repAge.SetJustifyH then
		views.repAge:SetJustifyH("RIGHT")
	end
	local repScroll = CreateFrame("ScrollFrame", nil, repCard)
	repScroll:SetPoint("TOPLEFT", repCard, "TOPLEFT", 12, -36)
	repScroll:SetSize(REP_BAR_W + 4, REP_VIEW_ROWS * REP_ROW_H)
	if repScroll.EnableMouse then
		repScroll:EnableMouse(true)
	end
	local repChild = CreateFrame("Frame", nil, repScroll)
	repChild:SetSize(REP_BAR_W + 4, REP_VIEW_ROWS * REP_ROW_H)
	repScroll:SetScrollChild(repChild)
	views.repScroll = repScroll
	views.repChild = repChild
	local repSlider = MakeSlider(repCard, REP_VIEW_ROWS * REP_ROW_H, REP_ROW_H)
	repSlider:SetPoint("TOPRIGHT", repCard, "TOPRIGHT", -6, -36)
	views.repSlider = repSlider
	views.repRows = {}
	local r = 1
	while r <= REP_VIEW_ROWS do
		views.repRows[r] = MakeRepRow(repChild, r)
		r = r + 1
	end
	BindWheel(repScroll, repSlider, function()
		return Character.repOffset
	end, function(value)
		Character.repOffset = value
	end, REP_ROW_H, function(value)
		if Character.lastModel ~= nil then
			PaintReputationRows(views, Character.lastModel.factions or {}, value)
		end
	end)
	if repCard.EnableMouseWheel then
		repCard:EnableMouseWheel(true)
	end
	repCard:SetScript("OnMouseWheel", function(_, delta)
		local cur = Character.repOffset
		local minV, maxV = 0, 0
		if repSlider.GetMinMaxValues then
			minV, maxV = repSlider:GetMinMaxValues()
		end
		if type(delta) ~= "number" then
			delta = 0
		end
		repSlider:SetValue(ClampScroll(cur - (delta * REP_ROW_H), minV, maxV))
	end)
	views.repEmpty = Theme.Label(repCard, "body", 11, MUTED)
	views.repEmpty:SetPoint("TOPLEFT", repCard, "TOPLEFT", 12, -48)
	SetText(views.repEmpty, "")
	views.repEmpty:Hide()

	Character.views = views
	return views
end

Character.ProfessionGroup = ProfessionGroup
Character.MAX_PROFESSION_ROWS = MAX_PROFESSION_ROWS
Character.RECIPE_VIEW_ROWS = RECIPE_VIEW_ROWS
Character.RECIPE_ROW_H = RECIPE_ROW_H
Character.REP_VIEW_ROWS = REP_VIEW_ROWS
Character.REP_ROW_H = REP_ROW_H
Character.QUEST_VIEW_ROWS = QUEST_VIEW_ROWS
Character.QUEST_ROW_H = QUEST_ROW_H
Character.MAX_FACTIONS = MAX_FACTIONS
Character.StandingColor = StandingColor
Character.GRID = {
	width = GRID_W,
	name = COL_QUEST_NAME,
	nameW = COL_QUEST_NAME_W,
	bar = COL_QUEST_BAR,
	barW = COL_QUEST_BAR_W,
	count = COL_QUEST_COUNT,
	countW = COL_QUEST_COUNT_W,
	tablePad = TABLE_PAD,
	sliderW = Theme.SLIDER_W,
	tableW = 718,
}

HuckCharacter = Character
