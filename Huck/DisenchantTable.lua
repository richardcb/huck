local SCHEMA_VERSION = 1
local TABLE_VERSION = "2"
local DISENCHANT_SPELL_ID = 13262
local ENCHANTING_SKILL_ID = 333
local QUALITY_UNCOMMON = 2
local QUALITY_RARE = 3
local QUALITY_EPIC = 4
local QUALITY_MIN = QUALITY_UNCOMMON
local QUALITY_MAX = QUALITY_EPIC
local CLASS_WEAPON = 2
local CLASS_ARMOR = 4
local FOREVER_INTERFACE = 16001
local FOREVER_BUILD = "1.60.1"

local MAT = {
	LESSER_MAGIC_ESSENCE = 10938,
	GREATER_MAGIC_ESSENCE = 10939,
	STRANGE_DUST = 10940,
	SMALL_GLIMMERING_SHARD = 10978,
	LESSER_ASTRAL_ESSENCE = 10998,
	GREATER_ASTRAL_ESSENCE = 11082,
	SOUL_DUST = 11083,
	LARGE_GLIMMERING_SHARD = 11084,
	LESSER_MYSTIC_ESSENCE = 11134,
	GREATER_MYSTIC_ESSENCE = 11135,
	VISION_DUST = 11137,
	SMALL_GLOWING_SHARD = 11138,
	LARGE_GLOWING_SHARD = 11139,
	LESSER_NETHER_ESSENCE = 11174,
	GREATER_NETHER_ESSENCE = 11175,
	DREAM_DUST = 11176,
	SMALL_RADIANT_SHARD = 11177,
	LARGE_RADIANT_SHARD = 11178,
	SMALL_BRILLIANT_SHARD = 14343,
	LARGE_BRILLIANT_SHARD = 14344,
	LESSER_ETERNAL_ESSENCE = 16202,
	GREATER_ETERNAL_ESSENCE = 16203,
	ILLUSION_DUST = 16204,
	NEXUS_CRYSTAL = 20725,
}

local CLASS_IDS = {
	[CLASS_WEAPON] = true,
	[CLASS_ARMOR] = true,
}

local SKILL_BANDS = {
	{ itemLevelMin = 1, itemLevelMax = 20, skillRequired = 1, status = "candidate" },
	{ itemLevelMin = 21, itemLevelMax = 25, skillRequired = 25, status = "candidate" },
	{ itemLevelMin = 26, itemLevelMax = 30, skillRequired = 50, status = "candidate" },
	{ itemLevelMin = 31, itemLevelMax = 35, skillRequired = 75, status = "candidate" },
	{ itemLevelMin = 36, itemLevelMax = 40, skillRequired = 100, status = "candidate" },
	{ itemLevelMin = 41, itemLevelMax = 45, skillRequired = 125, status = "candidate" },
	{ itemLevelMin = 46, itemLevelMax = 50, skillRequired = 150, status = "candidate" },
	{ itemLevelMin = 51, itemLevelMax = 55, skillRequired = 175, status = "candidate" },
	{ itemLevelMin = 56, itemLevelMax = 60, skillRequired = 200, status = "candidate" },
}

local YIELD_BANDS = {
	{ itemLevelMin = 6, itemLevelMax = 15, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.STRANGE_DUST, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.LESSER_MAGIC_ESSENCE, chance = 0.8, min = 1, max = 2 },
	} },
	{ itemLevelMin = 16, itemLevelMax = 20, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.STRANGE_DUST, chance = 0.2, min = 2, max = 3 },
		{ itemId = MAT.GREATER_MAGIC_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.SMALL_GLIMMERING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 21, itemLevelMax = 25, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.STRANGE_DUST, chance = 0.15, min = 4, max = 6 },
		{ itemId = MAT.LESSER_ASTRAL_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.SMALL_GLIMMERING_SHARD, chance = 0.1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 26, itemLevelMax = 30, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SOUL_DUST, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.GREATER_ASTRAL_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.LARGE_GLIMMERING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 31, itemLevelMax = 35, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SOUL_DUST, chance = 0.2, min = 2, max = 5 },
		{ itemId = MAT.LESSER_MYSTIC_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.SMALL_GLOWING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 36, itemLevelMax = 40, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.VISION_DUST, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.GREATER_MYSTIC_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.LARGE_GLOWING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 41, itemLevelMax = 45, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.VISION_DUST, chance = 0.2, min = 2, max = 5 },
		{ itemId = MAT.LESSER_NETHER_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.SMALL_RADIANT_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 46, itemLevelMax = 50, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.DREAM_DUST, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.GREATER_NETHER_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.LARGE_RADIANT_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 51, itemLevelMax = 55, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.DREAM_DUST, chance = 0.22, min = 2, max = 5 },
		{ itemId = MAT.LESSER_ETERNAL_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.SMALL_BRILLIANT_SHARD, chance = 0.03, min = 1, max = 1 },
	} },
	{ itemLevelMin = 56, itemLevelMax = 60, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.ILLUSION_DUST, chance = 0.22, min = 1, max = 2 },
		{ itemId = MAT.GREATER_ETERNAL_ESSENCE, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.LARGE_BRILLIANT_SHARD, chance = 0.03, min = 1, max = 1 },
	} },
	{ itemLevelMin = 61, itemLevelMax = 65, quality = QUALITY_UNCOMMON, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.ILLUSION_DUST, chance = 0.22, min = 2, max = 5 },
		{ itemId = MAT.GREATER_ETERNAL_ESSENCE, chance = 0.75, min = 2, max = 3 },
		{ itemId = MAT.LARGE_BRILLIANT_SHARD, chance = 0.03, min = 1, max = 1 },
	} },
	{ itemLevelMin = 5, itemLevelMax = 15, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.STRANGE_DUST, chance = 0.8, min = 1, max = 2 },
		{ itemId = MAT.LESSER_MAGIC_ESSENCE, chance = 0.2, min = 1, max = 2 },
	} },
	{ itemLevelMin = 16, itemLevelMax = 20, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.STRANGE_DUST, chance = 0.75, min = 2, max = 3 },
		{ itemId = MAT.GREATER_MAGIC_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.SMALL_GLIMMERING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 21, itemLevelMax = 25, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.STRANGE_DUST, chance = 0.75, min = 4, max = 6 },
		{ itemId = MAT.LESSER_ASTRAL_ESSENCE, chance = 0.15, min = 1, max = 2 },
		{ itemId = MAT.SMALL_GLIMMERING_SHARD, chance = 0.1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 26, itemLevelMax = 30, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SOUL_DUST, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.GREATER_ASTRAL_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.LARGE_GLIMMERING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 31, itemLevelMax = 35, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SOUL_DUST, chance = 0.75, min = 2, max = 5 },
		{ itemId = MAT.LESSER_MYSTIC_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.SMALL_GLOWING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 36, itemLevelMax = 40, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.VISION_DUST, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.GREATER_MYSTIC_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.LARGE_GLOWING_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 41, itemLevelMax = 45, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.VISION_DUST, chance = 0.75, min = 2, max = 5 },
		{ itemId = MAT.LESSER_NETHER_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.SMALL_RADIANT_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 46, itemLevelMax = 50, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.DREAM_DUST, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.GREATER_NETHER_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.LARGE_RADIANT_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 51, itemLevelMax = 55, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.DREAM_DUST, chance = 0.75, min = 2, max = 5 },
		{ itemId = MAT.LESSER_ETERNAL_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.SMALL_BRILLIANT_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 56, itemLevelMax = 60, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.ILLUSION_DUST, chance = 0.75, min = 1, max = 2 },
		{ itemId = MAT.GREATER_ETERNAL_ESSENCE, chance = 0.2, min = 1, max = 2 },
		{ itemId = MAT.LARGE_BRILLIANT_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 61, itemLevelMax = 65, quality = QUALITY_UNCOMMON, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.ILLUSION_DUST, chance = 0.75, min = 2, max = 5 },
		{ itemId = MAT.GREATER_ETERNAL_ESSENCE, chance = 0.2, min = 2, max = 3 },
		{ itemId = MAT.LARGE_BRILLIANT_SHARD, chance = 0.05, min = 1, max = 1 },
	} },
	{ itemLevelMin = 11, itemLevelMax = 25, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_GLIMMERING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 26, itemLevelMax = 30, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_GLIMMERING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 31, itemLevelMax = 35, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_GLOWING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 36, itemLevelMax = 40, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_GLOWING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 41, itemLevelMax = 45, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_RADIANT_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 46, itemLevelMax = 50, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_RADIANT_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 51, itemLevelMax = 55, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_BRILLIANT_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 56, itemLevelMax = 65, quality = QUALITY_RARE, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_BRILLIANT_SHARD, chance = 0.995, min = 1, max = 1 },
		{ itemId = MAT.NEXUS_CRYSTAL, chance = 0.005, min = 1, max = 1 },
	} },
	{ itemLevelMin = 11, itemLevelMax = 25, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_GLIMMERING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 26, itemLevelMax = 30, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_GLIMMERING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 31, itemLevelMax = 35, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_GLOWING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 36, itemLevelMax = 40, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_GLOWING_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 41, itemLevelMax = 45, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_RADIANT_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 46, itemLevelMax = 50, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_RADIANT_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 51, itemLevelMax = 55, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_BRILLIANT_SHARD, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 56, itemLevelMax = 65, quality = QUALITY_RARE, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_BRILLIANT_SHARD, chance = 0.995, min = 1, max = 1 },
		{ itemId = MAT.NEXUS_CRYSTAL, chance = 0.005, min = 1, max = 1 },
	} },
	{ itemLevelMin = 40, itemLevelMax = 45, quality = QUALITY_EPIC, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_RADIANT_SHARD, chance = 1, min = 2, max = 4 },
	} },
	{ itemLevelMin = 46, itemLevelMax = 50, quality = QUALITY_EPIC, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_RADIANT_SHARD, chance = 1, min = 2, max = 4 },
	} },
	{ itemLevelMin = 51, itemLevelMax = 55, quality = QUALITY_EPIC, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_BRILLIANT_SHARD, chance = 1, min = 2, max = 4 },
	} },
	{ itemLevelMin = 56, itemLevelMax = 60, quality = QUALITY_EPIC, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.NEXUS_CRYSTAL, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 61, itemLevelMax = 80, quality = QUALITY_EPIC, classId = CLASS_WEAPON, status = "likely", outcomes = {
		{ itemId = MAT.NEXUS_CRYSTAL, chance = 1, min = 1, max = 2 },
	} },
	{ itemLevelMin = 40, itemLevelMax = 45, quality = QUALITY_EPIC, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_RADIANT_SHARD, chance = 1, min = 2, max = 4 },
	} },
	{ itemLevelMin = 46, itemLevelMax = 50, quality = QUALITY_EPIC, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.LARGE_RADIANT_SHARD, chance = 1, min = 2, max = 4 },
	} },
	{ itemLevelMin = 51, itemLevelMax = 55, quality = QUALITY_EPIC, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.SMALL_BRILLIANT_SHARD, chance = 1, min = 2, max = 4 },
	} },
	{ itemLevelMin = 56, itemLevelMax = 60, quality = QUALITY_EPIC, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.NEXUS_CRYSTAL, chance = 1, min = 1, max = 1 },
	} },
	{ itemLevelMin = 61, itemLevelMax = 80, quality = QUALITY_EPIC, classId = CLASS_ARMOR, status = "likely", outcomes = {
		{ itemId = MAT.NEXUS_CRYSTAL, chance = 1, min = 1, max = 2 },
	} },
}

local TABLE = {
	schemaVersion = SCHEMA_VERSION,
	tableVersion = TABLE_VERSION,
	client = {
		game = "forever",
		interface = FOREVER_INTERFACE,
		buildVersion = FOREVER_BUILD,
	},
	provenance = {
		source = "warcraft.wiki.gg Disenchanting tables, checked against Auctionator's Classic data",
		status = "likely",
		notes = "Public Classic-era yield table, not yet observed on Forever. Skill bands are public breakpoints pending Forever validation.",
	},
	eligibility = {
		qualityMin = QUALITY_MIN,
		qualityMax = QUALITY_MAX,
		classIds = { CLASS_WEAPON, CLASS_ARMOR },
		requireItemLevel = true,
		boundAllowed = true,
	},
	skillBands = SKILL_BANDS,
	yieldBands = YIELD_BANDS,
}

local function CopyList(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	local i = 1
	while i <= #list do
		local row = list[i]
		if type(row) == "table" then
			local copy = {}
			local k, v = next(row)
			while k ~= nil do
				copy[k] = v
				k, v = next(row, k)
			end
			out[i] = copy
		else
			out[i] = row
		end
		i = i + 1
	end
	return out
end

local function UseTable(override)
	if type(override) == "table" then
		return override
	end
	return TABLE
end

local function SchemaOk(tbl)
	if type(tbl) ~= "table" then
		return false
	end
	return tbl.schemaVersion == SCHEMA_VERSION
end

local function VersionOk(tbl)
	if type(tbl) ~= "table" then
		return false
	end
	return tbl.tableVersion == TABLE_VERSION
end

local function ClientOk(tbl, client)
	if type(client) ~= "table" then
		return true
	end
	local expected = tbl.client
	if type(expected) ~= "table" then
		return true
	end
	if type(client.interface) == "number" and type(expected.interface) == "number" then
		return client.interface == expected.interface
	end
	if type(client.buildVersion) == "string" and type(expected.buildVersion) == "string" then
		return client.buildVersion == expected.buildVersion
	end
	return true
end

local function RulesetOk(tbl, ruleset)
	local allowed = tbl.rulesets
	if type(allowed) ~= "table" then
		return true
	end
	if type(ruleset) ~= "string" or ruleset == "" then
		return false
	end
	return allowed[ruleset] == true
end

local function Compatible(client, ruleset, override)
	local tbl = UseTable(override)
	if not SchemaOk(tbl) then
		return false, "version_mismatch"
	end
	if not VersionOk(tbl) then
		return false, "version_mismatch"
	end
	if not ClientOk(tbl, client) then
		return false, "unsupported_client"
	end
	if not RulesetOk(tbl, ruleset) then
		return false, "unsupported_ruleset"
	end
	return true, nil
end

local function FindSkillBand(itemLevel, tbl)
	if type(itemLevel) ~= "number" then
		return nil
	end
	local bands = tbl.skillBands
	if type(bands) ~= "table" then
		return nil
	end
	local i = 1
	while i <= #bands do
		local band = bands[i]
		if type(band) == "table" then
			local lo = band.itemLevelMin
			local hi = band.itemLevelMax
			if type(lo) == "number" and type(hi) == "number" and itemLevel >= lo and itemLevel <= hi then
				return band
			end
		end
		i = i + 1
	end
	return nil
end

local function SkillRequired(itemLevel, override)
	local band = FindSkillBand(itemLevel, UseTable(override))
	if type(band) ~= "table" then
		return nil
	end
	if type(band.skillRequired) == "number" then
		return band.skillRequired, band.status
	end
	return nil
end

local function CopyOutcomes(outcomes)
	local out = {}
	if type(outcomes) ~= "table" then
		return out
	end
	local i = 1
	while i <= #outcomes do
		local row = outcomes[i]
		if type(row) == "table" and type(row.itemId) == "number" and type(row.chance) == "number" then
			if row.chance >= 0 and row.chance <= 1 then
				local minQty = row.min
				local maxQty = row.max
				if type(minQty) ~= "number" then
					minQty = 1
				end
				if type(maxQty) ~= "number" then
					maxQty = minQty
				end
				if minQty >= 0 and maxQty >= minQty then
					out[#out + 1] = {
						itemId = row.itemId,
						min = minQty,
						max = maxQty,
						chance = row.chance,
					}
				end
			end
		end
		i = i + 1
	end
	return out
end

local function FindYieldBand(meta, tbl)
	if type(meta) ~= "table" then
		return nil
	end
	local bands = tbl.yieldBands
	if type(bands) ~= "table" then
		return nil
	end
	local quality = meta.quality
	local classID = meta.classID
	local itemLevel = meta.itemLevel
	if type(quality) ~= "number" or type(classID) ~= "number" or type(itemLevel) ~= "number" then
		return nil
	end
	local i = 1
	while i <= #bands do
		local band = bands[i]
		if type(band) == "table" then
			local lo = band.itemLevelMin
			local hi = band.itemLevelMax
			local qualityMatch = band.quality == quality
			local classMatch = band.classId == classID
			local levelMatch = type(lo) == "number" and type(hi) == "number" and itemLevel >= lo and itemLevel <= hi
			if qualityMatch and classMatch and levelMatch then
				return band
			end
		end
		i = i + 1
	end
	return nil
end

local function EligibilityShape(tbl)
	local qualityMin = QUALITY_MIN
	local qualityMax = QUALITY_MAX
	local classIds = CLASS_IDS
	if type(tbl) == "table" and type(tbl.eligibility) == "table" then
		if type(tbl.eligibility.qualityMin) == "number" then
			qualityMin = tbl.eligibility.qualityMin
		end
		if type(tbl.eligibility.qualityMax) == "number" then
			qualityMax = tbl.eligibility.qualityMax
		end
		if type(tbl.eligibility.classIds) == "table" then
			local mapped = {}
			local i = 1
			while i <= #tbl.eligibility.classIds do
				local classId = tbl.eligibility.classIds[i]
				if type(classId) == "number" then
					mapped[classId] = true
				end
				i = i + 1
			end
			if next(mapped) ~= nil then
				classIds = mapped
			end
		end
	end
	return qualityMin, qualityMax, classIds
end

local function Classify(meta, override, client, ruleset)
	local tbl = UseTable(override)
	local result = {
		eligibility = "blocked",
		reason = "ineligible",
		requiredSkill = nil,
		skillStatus = nil,
		yieldStatus = "unavailable",
		yields = {},
		tableValidated = false,
	}
	if type(tbl) == "table" and type(tbl.provenance) == "table" and tbl.provenance.status == "validated" then
		result.tableValidated = true
	end
	if type(meta) ~= "table" then
		result.reason = "failed_invalid_meta"
		result.eligibility = "failed"
		return result
	end
	if meta.failed == true then
		result.eligibility = "failed"
		if type(meta.failReason) == "string" and meta.failReason ~= "" then
			result.reason = meta.failReason
		else
			result.reason = "failed_item_data"
		end
		return result
	end
	if meta.ready ~= true then
		result.reason = "pending"
		result.eligibility = "pending"
		return result
	end
	local ok, why = Compatible(client, ruleset, tbl)
	if not ok then
		result.reason = why
		return result
	end
	if not SchemaOk(tbl) or not VersionOk(tbl) then
		result.reason = "version_mismatch"
		return result
	end
	local qualityMin, qualityMax, classIds = EligibilityShape(tbl)
	local quality = meta.quality
	if type(quality) ~= "number" or quality < qualityMin or quality > qualityMax then
		result.reason = "ineligible_quality"
		return result
	end
	local classID = meta.classID
	if type(classID) ~= "number" or classIds[classID] ~= true then
		result.reason = "ineligible_class"
		return result
	end
	local itemLevel = meta.itemLevel
	if type(itemLevel) ~= "number" then
		result.reason = "ineligible_no_item_level"
		return result
	end
	local required, skillStatus = SkillRequired(itemLevel, tbl)
	result.requiredSkill = required
	result.skillStatus = skillStatus
	local band = FindYieldBand(meta, tbl)
	if type(band) ~= "table" then
		result.reason = "no_coverage"
		result.eligibility = "candidate"
		result.yieldStatus = "no_coverage"
		return result
	end
	if band.status ~= "validated" and band.status ~= "likely" then
		result.reason = "candidate_unvalidated"
		result.eligibility = "candidate"
		result.yieldStatus = "unvalidated"
		return result
	end
	local yields = CopyOutcomes(band.outcomes)
	if #yields == 0 then
		result.reason = "no_coverage"
		result.eligibility = "candidate"
		result.yieldStatus = "no_coverage"
		return result
	end
	result.yields = yields
	result.yieldStatus = band.status
	if type(required) == "number" and type(meta.enchantingSkill) == "number" and meta.enchantingSkill < required then
		result.reason = "skill_gated"
		result.eligibility = "blocked"
		return result
	end
	result.reason = "eligible"
	result.eligibility = "eligible"
	return result
end

local function Yields(meta, override, client, ruleset)
	local classified = Classify(meta, override, client, ruleset)
	if classified.yieldStatus == "validated" or classified.yieldStatus == "likely" then
		return classified.yields
	end
	return {}
end

local function Describe(override)
	local tbl = UseTable(override)
	return {
		schemaVersion = tbl.schemaVersion,
		tableVersion = tbl.tableVersion,
		client = {
			game = tbl.client and tbl.client.game,
			interface = tbl.client and tbl.client.interface,
			buildVersion = tbl.client and tbl.client.buildVersion,
		},
		provenance = {
			source = tbl.provenance and tbl.provenance.source,
			status = tbl.provenance and tbl.provenance.status,
			notes = tbl.provenance and tbl.provenance.notes,
		},
		eligibility = {
			qualityMin = QUALITY_MIN,
			qualityMax = QUALITY_MAX,
			classIds = { CLASS_WEAPON, CLASS_ARMOR },
			requireItemLevel = true,
			boundAllowed = true,
		},
		skillBands = CopyList(tbl.skillBands),
		yieldBandCount = type(tbl.yieldBands) == "table" and #tbl.yieldBands or 0,
	}
end

local function MaterialIds(ownedItems, override, client, ruleset)
	local seen = {}
	local out = {}
	if type(ownedItems) ~= "table" then
		return out
	end
	local i = 1
	while i <= #ownedItems do
		local item = ownedItems[i]
		if type(item) == "table" then
			local classID = item.classID
			if type(classID) ~= "number" then
				classID = item.classId
			end
			local classified = Classify({
				quality = item.quality,
				itemLevel = item.itemLevel,
				classID = classID,
				bound = item.bound,
				ready = item.ready ~= false and item.readiness ~= "pending" and item.failed ~= true,
				failed = item.failed == true,
			}, override, client, ruleset)
			local usable = type(classified) == "table"
				and (classified.yieldStatus == "validated" or classified.yieldStatus == "likely")
			if usable and type(classified.yields) == "table" then
				local y = 1
				while y <= #classified.yields do
					local row = classified.yields[y]
					if type(row) == "table" and type(row.itemId) == "number" and seen[row.itemId] ~= true then
						seen[row.itemId] = true
						out[#out + 1] = row.itemId
					end
					y = y + 1
				end
			end
		end
		i = i + 1
	end
	return out
end

HuckDisenchantTable = {
	SCHEMA_VERSION = SCHEMA_VERSION,
	TABLE_VERSION = TABLE_VERSION,
	DISENCHANT_SPELL_ID = DISENCHANT_SPELL_ID,
	ENCHANTING_SKILL_ID = ENCHANTING_SKILL_ID,
	QUALITY_MIN = QUALITY_MIN,
	QUALITY_MAX = QUALITY_MAX,
	CLASS_WEAPON = CLASS_WEAPON,
	CLASS_ARMOR = CLASS_ARMOR,
	Describe = Describe,
	Classify = Classify,
	SkillRequired = SkillRequired,
	Yields = Yields,
	Compatible = Compatible,
	MaterialIds = MaterialIds,
}
