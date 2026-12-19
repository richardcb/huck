local TextureFit = {}

local DEFAULTS = {
	floor = { 512, 512 },
	banner = { 1024, 256 },
	corner = { 256, 256 },
	railH = { 512, 32 },
	railBot = { 512, 32 },
	railV = { 32, 512 },
	railR = { 32, 512 },
	rowCue = { 64, 64 },
}

-- Painted clasp rect (texW, texH, x0, y0, x1, y1). Un'Goro v 0-0.844; others from alpha.
local CORNER_USE = {
	elwynn = { 128, 64, 0, 0, 128, 56 },
	ungoro = { 256, 256, 0, 0, 256, 216 },
	blackrock = { 256, 256, 0, 0, 256, 220 },
	northrend = { 256, 256, 0, 0, 256, 230 },
	stranglethorn = { 256, 256, 0, 0, 256, 189 },
	ashenvale = { 256, 256, 0, 0, 256, 163 },
}

local cachedCaps

local function yn(on)
	if on then
		return "yes"
	end
	return "no"
end

function TextureFit.Cover(texW, texH, w, h, ax, ay)
	if not (texW > 0 and texH > 0 and w > 0 and h > 0) then
		return 0, 1, 0, 1
	end
	ax, ay = ax or 0.5, ay or 0.5
	local u, v = 1, 1
	if w / h > texW / texH then
		v = (texW / texH) / (w / h)
	else
		u = (w / h) / (texW / texH)
	end
	local l, t = (1 - u) * ax, (1 - v) * ay
	return l, l + u, t, t + v
end

function TextureFit.Tile(w, h, cellW, cellH)
	if not (cellW > 0 and cellH > 0) then
		return 0, 1, 0, 1
	end
	return 0, w / cellW, 0, h / cellH
end

function TextureFit.StripX(w, t, texW, texH)
	if not (texW > 0 and texH > 0 and t > 0) then
		return 0, 1, 0, 1
	end
	return 0, w / (texW * t / texH), 0, 1
end

function TextureFit.StripY(h, t, texW, texH)
	if not (texW > 0 and texH > 0 and t > 0) then
		return 0, 1, 0, 1
	end
	return 0, 1, 0, h / (texH * t / texW)
end

function TextureFit.Rect(texW, texH, x0, y0, x1, y1)
	if not (texW > 0 and texH > 0) then
		return 0, 1, 0, 1
	end
	return (x0 or 0) / texW, (x1 or texW) / texW, (y0 or 0) / texH, (y1 or texH) / texH
end

function TextureFit.Dims(cfg, themeId)
	local over = type(cfg) == "table" and cfg.dims or nil
	local function pair(key)
		local src = (over and over[key]) or DEFAULTS[key]
		return { src[1], src[2] }
	end
	local dims = {
		floor = pair("floor"),
		banner = pair("banner"),
		corner = pair("corner"),
		railH = pair("railH"),
		railBot = pair("railBot"),
		railV = pair("railV"),
		railR = pair("railR"),
		rowCue = pair("rowCue"),
	}
	local use = CORNER_USE[themeId or ""] or CORNER_USE.ungoro
	if themeId == "elwynn" then
		dims.corner = { use[1], use[2] }
	end
	if type(cfg) == "table" and type(cfg.floorTile) == "string" then
		dims.floor = { 1024, 1024 }
	end
	dims.cornerUse = use
	return dims
end

function TextureFit.ResetCaps()
	cachedCaps = nil
end

function TextureFit.Detect(tex)
	local caps = { wrap = false, horizTile = false, vertTile = false, sliceMargins = false, tex1024 = false, floorCell = 512 }
	if type(tex) ~= "table" then
		cachedCaps = caps
		return caps
	end
	local path = tex.texture
	if type(path) ~= "string" then
		path = "Interface\\Buttons\\WHITE8X8"
	end
	if type(tex.SetTexture) == "function" then
		caps.wrap = pcall(tex.SetTexture, tex, path, "REPEAT", "REPEAT")
		pcall(tex.SetTexture, tex, path)
	end
	if type(tex.SetHorizTile) == "function" then
		caps.horizTile = pcall(tex.SetHorizTile, tex, true)
	end
	if type(tex.SetVertTile) == "function" then
		caps.vertTile = pcall(tex.SetVertTile, tex, true)
	end
	caps.sliceMargins = type(tex.SetTextureSliceMargins) == "function" and type(tex.SetTextureSliceMode) == "function"
	if type(tex.GetTextureFileWidth) == "function" then
		local ok, value = pcall(tex.GetTextureFileWidth, tex)
		if ok and type(value) == "number" and value >= 1024 then
			caps.tex1024 = true
		end
	end
	cachedCaps = caps
	return caps
end

function TextureFit.Probe()
	local parent = UIParent
	if type(parent) ~= "table" or type(parent.CreateTexture) ~= "function" then
		return TextureFit.Detect(nil)
	end
	local tex = parent:CreateTexture(nil, "BACKGROUND")
	if type(tex) == "table" and type(tex.SetTexture) == "function" then
		tex:SetTexture("Interface\\AddOns\\Huck\\Media\\UnGoro\\Banner")
	end
	local caps = TextureFit.Detect(tex)
	if type(tex) == "table" and tex.Hide then
		tex:Hide()
	end
	return caps
end

function TextureFit.Caps()
	return cachedCaps or TextureFit.Probe()
end

function TextureFit.FloorCell(cfg)
	if type(cfg) == "table" and type(cfg.floorCell) == "number" and cfg.floorCell > 0 then
		return cfg.floorCell
	end
	return 512
end

function TextureFit.FloorPath(cfg)
	if type(cfg) == "table" and type(cfg.floorTile) == "string" then
		return cfg.floorTile, true
	end
	if type(cfg) == "table" and type(cfg.floor) == "string" then
		return cfg.floor, false
	end
	return nil, false
end

function TextureFit.ApplyWrap(tex, path)
	if type(tex) ~= "table" or type(tex.SetTexture) ~= "function" or type(path) ~= "string" then
		return TextureFit.Caps()
	end
	local caps = TextureFit.Caps()
	if caps.wrap == true then
		tex:SetTexture(path, "REPEAT", "REPEAT")
	else
		tex:SetTexture(path)
	end
	if caps.horizTile == true then
		pcall(tex.SetHorizTile, tex, true)
	end
	if caps.vertTile == true then
		pcall(tex.SetVertTile, tex, true)
	end
	return caps
end

function TextureFit.FloorCoords(w, h, cfg, caps)
	local cell = TextureFit.FloorCell(cfg)
	local isTile = type(cfg) == "table" and type(cfg.floorTile) == "string"
	if isTile and type(caps) == "table" and (caps.wrap == true or caps.horizTile == true or caps.vertTile == true) then
		return TextureFit.Tile(w, h, cell, cell)
	end
	return TextureFit.Cover(cell, cell, w, h, 0.5, 0.5)
end

function TextureFit.DebugLine(caps)
	local c = caps or cachedCaps or { tex1024 = false, wrap = false, horizTile = false, vertTile = false, sliceMargins = false, floorCell = 512 }
	return "Huck debug: tex1024=" .. yn(c.tex1024) .. " wrap=" .. yn(c.wrap)
		.. " horizTile=" .. yn(c.horizTile) .. " vertTile=" .. yn(c.vertTile)
		.. " slice=" .. yn(c.sliceMargins) .. " floorCell=" .. tostring(c.floorCell or 512)
end

HuckTextureFit = TextureFit
