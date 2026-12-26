-- Gloaming: scroll areas and the line animator.
-- One OnUpdate drives every area. Lines are pooled frames (FontString + icon).
-- New lines "bump" older ones along the path so text never overlaps.

local _, ns = ...
local G = ns.G

local areas = {}      -- name -> area frame
ns.areas = areas
local pool = {}
local MAX_LINES = 30
local CRIT_POP = 0.15 -- seconds of crit "pop" scale-in
local sin, pi, max, min = math.sin, math.pi, math.max, math.min

---------------------------------------------------------------------------
-- Lines
---------------------------------------------------------------------------
local function acquire()
	local f = table.remove(pool)
	if not f then
		f = CreateFrame("Frame", nil, UIParent)
		f:SetFrameStrata("HIGH")
		f.text = f:CreateFontString(nil, "OVERLAY")
		f.icon = f:CreateTexture(nil, "OVERLAY")
		f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	f:SetScale(1)
	f:SetAlpha(1)
	f:Show()
	return f
end

local function release(f)
	f:Hide()
	f:ClearAllPoints()
	pool[#pool + 1] = f
end

local function layoutLine(f, area, text, color, icon, scale)
	local db = ns.db
	local fs, ic = f.text, f.icon
	fs:SetFont(db.font, db.fontSize, db.outline)
	fs:SetText(text)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:ClearAllPoints()
	ic:ClearAllPoints()
	local size = db.fontSize
	local w = fs:GetStringWidth()
	if icon then
		ic:SetTexture(icon)
		ic:SetWidth(size); ic:SetHeight(size)
		ic:Show()
		if area.cfg.align == "RIGHT" then
			fs:SetPoint("RIGHT", f, "RIGHT", -(size + 3), 0)
			ic:SetPoint("RIGHT", f, "RIGHT", 0, 0)
		else
			ic:SetPoint("LEFT", f, "LEFT", 0, 0)
			fs:SetPoint("LEFT", ic, "RIGHT", 3, 0)
		end
		w = w + size + 3
	else
		ic:Hide()
		fs:SetPoint("CENTER", f, "CENTER", 0, 0)
	end
	f:SetWidth(max(w, 1))
	f:SetHeight(size + 2)
	f.baseScale = scale
	f.spacing = (size + 4) * scale
end

---------------------------------------------------------------------------
-- Areas
---------------------------------------------------------------------------
local function createArea(name)
	local a = CreateFrame("Frame", "GloamingArea_" .. name, UIParent)
	a.name = name
	a.lines = {} -- newest first
	a:SetMovable(true)
	a:SetClampedToScreen(true)
	a.label = a:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	a.label:SetPoint("TOP", a, "TOP", 0, -4)
	a.label:SetText(name)
	a.bg = a:CreateTexture(nil, "BACKGROUND")
	a.bg:SetAllPoints(a)
	a.bg:SetTexture(0.35, 0.2, 0.6, 0.35)
	a.bg:Hide(); a.label:Hide()
	a:SetScript("OnMouseDown", function(self) self:StartMoving() end)
	a:SetScript("OnMouseUp", function(self)
		self:StopMovingOrSizing()
		local cx, cy = self:GetCenter()
		local ux, uy = UIParent:GetCenter()
		local s = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
		self.cfg.x = math.floor(cx * s - ux + 0.5)
		self.cfg.y = math.floor(cy * s - uy + 0.5)
		ns.LayoutAreas()
	end)
	areas[name] = a
	return a
end

function ns.LayoutAreas()
	for name, cfg in pairs(ns.db.areas) do
		local a = areas[name] or createArea(name)
		a.cfg = cfg
		a:ClearAllPoints()
		a:SetPoint("CENTER", UIParent, "CENTER", cfg.x or 0, cfg.y or 0)
		a:SetWidth(cfg.w or 200)
		a:SetHeight(cfg.h or 200)
		a:Show()
	end
	for name, a in pairs(areas) do
		if not ns.db.areas[name] then a:Hide() end
	end
end

function ns.SetUnlocked(on)
	ns.unlocked = on
	for _, a in pairs(areas) do
		a:EnableMouse(on)
		if on then a.bg:Show(); a.label:Show() else a.bg:Hide(); a.label:Hide() end
	end
end

---------------------------------------------------------------------------
-- Public: put a line of text into an area
---------------------------------------------------------------------------
function ns.Display(areaName, text, color, crit, icon, sticky)
	if not text or text == "" then return end
	local db = ns.db
	if sticky and db.areas.crits then areaName = "crits" end
	local a = areas[areaName] or areas.notify
	if not a then return end
	color = color or { 1, 1, 1 }

	local f = acquire()
	local scale = crit and (db.critScale or 1.4) or 1
	layoutLine(f, a, text, color, icon, scale)
	f.area = a
	f.elapsed = 0
	f.duration = a.cfg.duration or 2.5
	f.pos = 0
	f.crit = crit

	-- Bump older lines forward so nothing overlaps.
	local prev, prevSpacing = 0, f.spacing
	for i = 1, #a.lines do
		local l = a.lines[i]
		local need = prev + (prevSpacing + l.spacing) * 0.5
		if l.pos < need then l.pos = need end
		prev, prevSpacing = l.pos, l.spacing
	end
	table.insert(a.lines, 1, f)
	if #a.lines > MAX_LINES then release(table.remove(a.lines)) end
end

---------------------------------------------------------------------------
-- Animator
---------------------------------------------------------------------------
local function place(l, a, p)
	local cfg = a.cfg
	local style, w, h = cfg.style or "up", cfg.w or 200, cfg.h or 200
	local x, y = 0, 0
	if style == "down" then
		y = h / 2 - l.pos
	elseif style == "static" then
		y = l.pos           -- stacks upward from the centre, no travel
	else                    -- up, arcleft, arcright
		y = -h / 2 + l.pos
	end
	if style == "arcleft" or style == "arcright" then
		local dir = (style == "arcleft") and -1 or 1
		local prog = min(l.pos / h, 1)
		x = dir * (w / 2) * sin(prog * pi)
	end

	local point = "CENTER"
	if cfg.align == "LEFT" then point = "LEFT"; x = x - w / 2
	elseif cfg.align == "RIGHT" then point = "RIGHT"; x = x + w / 2 end

	-- Crit pop: scale in from larger, settle at baseScale.
	local s = l.baseScale
	if l.crit and l.elapsed < CRIT_POP then
		s = s * (1 + 0.6 * (1 - l.elapsed / CRIT_POP))
	end
	l:SetScale(s)
	l:ClearAllPoints()
	l:SetPoint(point, a, "CENTER", x / s, y / s)
end

local animator = CreateFrame("Frame")
animator:SetScript("OnUpdate", function(_, dt)
	for _, a in pairs(areas) do
		local lines = a.lines
		if #lines > 0 then
			local cfg = a.cfg
			local static = cfg.style == "static"
			local speed = (cfg.h or 200) / (cfg.duration or 2.5)
			for i = #lines, 1, -1 do
				local l = lines[i]
				l.elapsed = l.elapsed + dt
				if not static then l.pos = l.pos + speed * dt end
				local p = l.elapsed / l.duration
				local over = (not static) and (l.pos > (cfg.h or 200))
				if p >= 1 or (over and l.pos > (cfg.h or 200) + l.spacing * 2) then
					table.remove(lines, i)
					release(l)
				else
					local alpha = 1
					if p > 0.75 then alpha = (1 - p) / 0.25 end
					if over then alpha = min(alpha, 1 - (l.pos - cfg.h) / (l.spacing * 2)) end
					l:SetAlpha(max(alpha, 0))
					place(l, a, p)
				end
			end
		end
	end
end)

G:On("GLOAMING_DB_READY", function() ns.LayoutAreas() end)
