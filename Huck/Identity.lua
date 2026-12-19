-- Shared live-character matching. Forever saves GetRealmName (spaces) and
-- GetNormalizedRealmName (no spaces). UI modules must treat those as one realm.
-- Binding labels live here because Identity.lua is the first TOC file. Forever
-- discovers Bindings.xml independently of the TOC and looks these globals up
-- when it builds the keybindings list. Event registration also lives here so
-- later files can skip unknown client events without aborting load.

_G.HEADER_HUCK = "Huck"
_G.BINDING_HEADER_HUCK = "Huck"
_G.BINDING_NAME_TOGGLEHUCKDASHBOARD = "Toggle Huck dashboard"
_G.BINDING_NAME_TOGGLEHUCKLIVEPANEL = "Toggle Huck live panel"
_G.BINDING_NAME_HUCKCAPTURESCREENSHOT = "Capture Huck live screenshot"

local PLAYER = "player"

local Identity = {}

function Identity.IsSecret(value)
	if issecretvalue == nil then
		return false
	end
	local ok, result = pcall(issecretvalue, value)
	return ok and result == true
end

function Identity.CanAccess(value)
	if canaccessvalue == nil then
		return not Identity.IsSecret(value)
	end
	local ok, result = pcall(canaccessvalue, value)
	if not ok then
		return not Identity.IsSecret(value)
	end
	return result == true
end

function Identity.CanAccessTable(tbl)
	if type(tbl) ~= "table" then
		return false
	end
	if issecrettable ~= nil then
		local ok, result = pcall(issecrettable, tbl)
		if ok and result == true then
			return false
		end
	end
	if canaccesstable ~= nil then
		local ok, result = pcall(canaccesstable, tbl)
		if ok then
			return result == true
		end
	end
	return Identity.CanAccess(tbl)
end

function Identity.StoreValue(value)
	if value == nil then
		return nil
	end
	if Identity.IsSecret(value) or not Identity.CanAccess(value) then
		return nil
	end
	local valueType = type(value)
	if valueType == "number" or valueType == "boolean" or valueType == "string" then
		return value
	end
	return nil
end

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

function Identity.NonEmpty(value)
	if type(value) ~= "string" or value == "" then
		return nil
	end
	return value
end

function Identity.StripSpaces(value)
	if type(value) ~= "string" then
		return nil
	end
	local stripped = string.gsub(value, "%s+", "")
	if stripped == "" then
		return nil
	end
	return stripped
end

function Identity.ApplyRealmFallback(character)
	if type(character) ~= "table" then
		return character
	end
	local unit = Identity.NonEmpty(character.unitRealm)
	if unit == nil then
		return character
	end
	if Identity.NonEmpty(character.realm) == nil then
		character.realm = unit
	end
	if Identity.NonEmpty(character.normalizedRealm) == nil then
		character.normalizedRealm = Identity.StripSpaces(unit) or unit
	end
	return character
end

function Identity.RealmForms(character)
	local forms = {}
	local seen = {}
	local function add(value)
		if type(value) ~= "string" or value == "" then
			return
		end
		if seen[value] ~= true then
			seen[value] = true
			forms[#forms + 1] = value
		end
		local stripped = Identity.StripSpaces(value)
		if stripped ~= nil and seen[stripped] ~= true then
			seen[stripped] = true
			forms[#forms + 1] = stripped
		end
	end
	if type(character) == "table" then
		add(character.realm)
		add(character.normalizedRealm)
		add(character.unitRealm)
	end
	return forms
end

local function RealmKeys(character)
	local keys = {}
	local forms = Identity.RealmForms(character)
	local i = 1
	while i <= #forms do
		local stripped = Identity.StripSpaces(forms[i])
		if stripped ~= nil then
			keys[stripped] = true
		end
		i = i + 1
	end
	return keys
end

function Identity.RegisterEvent(frame, event)
	if type(event) ~= "string" or event == "" then
		return false
	end
	if frame == nil then
		return false
	end
	if C_EventUtils ~= nil and type(C_EventUtils.IsEventValid) == "function" then
		local okValid, valid = pcall(C_EventUtils.IsEventValid, event)
		if okValid and valid == false then
			return false
		end
	end
	local register = frame.RegisterEvent
	if type(register) ~= "function" then
		return false
	end
	local ok = pcall(register, frame, event)
	return ok == true
end

function Identity.Live()
	local name, unitRealm = SafeCall(UnitName, PLAYER)
	return Identity.ApplyRealmFallback({
		name = Identity.StoreValue(name),
		realm = Identity.StoreValue(SafeCall(GetRealmName)),
		normalizedRealm = Identity.StoreValue(SafeCall(GetNormalizedRealmName)),
		unitRealm = Identity.StoreValue(unitRealm),
	})
end

function Identity.Same(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	if type(a.name) ~= "string" or type(b.name) ~= "string" then
		return false
	end
	if a.name ~= b.name then
		return false
	end
	local aKeys = RealmKeys(a)
	local bForms = Identity.RealmForms(b)
	local i = 1
	while i <= #bForms do
		local stripped = Identity.StripSpaces(bForms[i])
		if stripped ~= nil and aKeys[stripped] == true then
			return true
		end
		i = i + 1
	end
	return false
end

HuckIdentity = Identity
