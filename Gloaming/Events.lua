-- Gloaming: event-type registry, spell schools, and the Emit pipeline
-- (filter -> merge -> format -> display).

local _, ns = ...
local G = ns.G

---------------------------------------------------------------------------
-- Spell schools (3.3.5 bitmasks). HoT can add its own with G:RegisterSchool.
---------------------------------------------------------------------------
ns.schools = {
	[1]   = { name = "Physical", color = { 1.00, 1.00, 1.00 } },
	[2]   = { name = "Holy",     color = { 1.00, 0.90, 0.50 } },
	[4]   = { name = "Fire",     color = { 1.00, 0.50, 0.00 } },
	[8]   = { name = "Nature",   color = { 0.30, 1.00, 0.30 } },
	[16]  = { name = "Frost",    color = { 0.50, 1.00, 1.00 } },
	[32]  = { name = "Shadow",   color = { 0.60, 0.40, 1.00 } },
	[64]  = { name = "Arcane",   color = { 1.00, 0.50, 1.00 } },
	[20]  = { name = "Frostfire",   color = { 0.80, 0.70, 1.00 } },
	[36]  = { name = "Shadowflame", color = { 0.85, 0.30, 0.60 } },
	[48]  = { name = "Shadowfrost", color = { 0.45, 0.60, 1.00 } },
	[127] = { name = "Chaos",       color = { 1.00, 0.20, 0.20 } },
}

function G:RegisterSchool(mask, name, r, g, b)
	ns.schools[mask] = { name = name, color = { r or 1, g or 1, b or 1 } }
end

function ns.SchoolColor(mask)
	local s = mask and ns.schools[mask]
	if s then return s.color end
	-- Unknown multi-school: use the lowest set bit's colour.
	if mask then
		local bit = 1
		while bit <= 64 do
			if mask % (bit * 2) >= bit and ns.schools[bit] then return ns.schools[bit].color end
			bit = bit * 2
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Event types
---------------------------------------------------------------------------
-- fmt tokens: {a} amount, {n} name (spell/aura/faction...), {s} source/target name
ns.types = {}
local order = {}
ns.typeOrder = order

function G:RegisterEventType(key, def)
	def.key = key
	def.area = def.area or "notify"
	def.color = def.color or { 1, 1, 1 }
	def.fmt = def.fmt or "{n}"
	if not ns.types[key] then order[#order + 1] = key end
	ns.types[key] = def
end

local R = function(k, d) G:RegisterEventType(k, d) end

-- Incoming (to you / your vehicle)
R("IN_MELEE",      { area = "incoming", color = { 1, 0.2, 0.2 }, fmt = "-{a}", label = "Incoming melee", merge = true, schoolColor = true })
R("IN_SPELL",      { area = "incoming", color = { 1, 0.2, 0.2 }, fmt = "-{a}", label = "Incoming spells", merge = true, schoolColor = true })
R("IN_DOT",        { area = "incoming", color = { 1, 0.3, 0.3 }, fmt = "-{a}", label = "Incoming DoTs", merge = true, schoolColor = true })
R("IN_MISS",       { area = "incoming", color = { 0.6, 0.6, 1 }, fmt = "{n}",  label = "Incoming avoids" })
R("IN_HEAL",       { area = "incoming", color = { 0.1, 1, 0.1 }, fmt = "+{a}", label = "Incoming heals", merge = true })
R("IN_HOT",        { area = "incoming", color = { 0.1, 0.8, 0.1 }, fmt = "+{a}", label = "Incoming HoTs", merge = true })
R("IN_ENVIRONMENT",{ area = "incoming", color = { 1, 0.5, 0 },  fmt = "-{a} {n}", label = "Environmental" })

-- Outgoing (from you / your vehicle)
R("OUT_MELEE",     { area = "outgoing", color = { 1, 1, 1 },     fmt = "{a}", label = "Outgoing melee", merge = true })
R("OUT_SPELL",     { area = "outgoing", color = { 1, 1, 0 },     fmt = "{a}", label = "Outgoing spells", merge = true, schoolColor = true })
R("OUT_DOT",       { area = "outgoing", color = { 1, 0.9, 0.3 }, fmt = "{a}", label = "Outgoing DoTs", merge = true, schoolColor = true })
R("OUT_MISS",      { area = "outgoing", color = { 0.7, 0.7, 0.7 }, fmt = "{n}", label = "Outgoing misses" })
R("OUT_HEAL",      { area = "outgoing", color = { 0.2, 1, 0.4 }, fmt = "+{a}", label = "Outgoing heals", merge = true })
R("OUT_HOT",       { area = "outgoing", color = { 0.2, 0.8, 0.4 }, fmt = "+{a}", label = "Outgoing HoTs", merge = true })
R("PET_OUT",       { area = "outgoing", color = { 1, 0.65, 0.3 }, fmt = "{a}", label = "Pet / guardian damage", merge = true })
R("PET_IN",        { area = "incoming", color = { 1, 0.4, 0.2 }, fmt = "Pet -{a}", label = "Damage to pet", merge = true })

-- Notifications
R("BUFF_GAIN",     { color = { 0.7, 0.7, 1 },  fmt = "[{n}]",  label = "Buff gained", icon = true })
R("BUFF_FADE",     { color = { 0.5, 0.5, 0.6 }, fmt = "-[{n}]", label = "Buff faded", enabled = false })
R("DEBUFF_GAIN",   { color = { 1, 0.4, 0.4 },  fmt = "[{n}]",  label = "Debuff gained", icon = true })
R("DEBUFF_FADE",   { color = { 0.6, 0.4, 0.4 }, fmt = "-[{n}]", label = "Debuff faded", enabled = false })
R("POWER_GAIN",    { color = { 0.4, 0.6, 1 },  fmt = "+{a} {n}", label = "Power gains", merge = true, enabled = false })
R("COMBAT_ENTER",  { color = { 1, 0.3, 0.3 },  fmt = "+Combat", label = "Entering combat" })
R("COMBAT_LEAVE",  { color = { 0.3, 1, 0.3 },  fmt = "-Combat", label = "Leaving combat" })
R("KILLING_BLOW",  { area = "crits", color = { 1, 0.1, 0.1 }, fmt = "Killing Blow! {s}", label = "Killing blows" })
R("INTERRUPT",     { color = { 1, 0.6, 0.2 },  fmt = "Interrupted {n}", label = "Your interrupts" })
R("DISPEL",        { color = { 0.9, 0.9, 0.3 }, fmt = "Dispelled {n}", label = "Your dispels" })
R("XP_GAIN",       { color = { 0.7, 0.4, 1 },  fmt = "+{a} XP", label = "Experience", merge = true })
R("HONOR_GAIN",    { color = { 0.9, 0.7, 0.2 }, fmt = "+{a} Honor", label = "Honor" })
R("REP_GAIN",      { color = { 0.4, 0.6, 1 },  fmt = "+{a} {n}", label = "Reputation gained" })
R("REP_LOSS",      { color = { 0.8, 0.3, 0.3 }, fmt = "-{a} {n}", label = "Reputation lost" })
R("SKILL_GAIN",    { color = { 0.4, 0.6, 1 },  fmt = "{n}: {a}", label = "Skill ups" })
R("MONEY",         { color = { 1, 0.85, 0 },   fmt = "+{n}", label = "Money looted" })
R("LOW_HEALTH",    { area = "crits", color = { 1, 0.1, 0.1 }, fmt = "Low Health!", label = "Low health warning", sound = "RaidWarning" })
R("LOW_MANA",      { area = "crits", color = { 0.2, 0.4, 1 }, fmt = "Low Mana!", label = "Low mana warning" })
R("COMBO_POINTS",  { color = { 1, 0.9, 0.2 },  fmt = "{a} CP", label = "Combo points", enabled = false })
R("EXTRA_ATTACKS", { color = { 1, 1, 1 },      fmt = "{n} +{a}", label = "Extra attacks" })

---------------------------------------------------------------------------
-- Per-event settings resolved against saved overrides.
---------------------------------------------------------------------------
function ns.Setting(key, field)
	local o = ns.db and ns.db.events[key]
	if o and o[field] ~= nil then return o[field] end
	local t = ns.types[key]
	return t and t[field]
end

function ns.IsEnabled(key)
	local v = ns.Setting(key, "enabled")
	return v ~= false
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------
local function format(t, d)
	if d.text then return d.text end
	local amt = d.amount and ns.Abbrev(d.amount) or ""
	local s = (ns.Setting(t.key, "fmt") or t.fmt)
	local function esc(v) return (tostring(v or ""):gsub("%%", "%%%%")) end
	s = s:gsub("{a}", esc(amt)):gsub("{n}", esc(d.name)):gsub("{s}", esc(d.who))
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	if d.count and d.count > 1 then
		-- Combined line, e.g. "10000 (10 Hits, 3 Crits, AVG 1000)". A partial
		-- (blocked/absorbed) belongs to one hit only, so it's dropped here.
		local parts = { d.count .. " Hits" }
		if d.crits and d.crits > 0 then parts[#parts + 1] = d.crits .. (d.crits == 1 and " Crit" or " Crits") end
		if ns.db.mergeAverage and d.amount then
			parts[#parts + 1] = "AVG " .. ns.Abbrev(math.floor(d.amount / d.count + 0.5))
		end
		return s .. " (" .. table.concat(parts, ", ") .. ")"
	end
	if d.partial then s = s .. " " .. d.partial end
	if d.crit then s = s .. "!" end
	return s
end
ns.FormatEvent = format

local function resolveColor(t, d)
	if d.color then return d.color end
	local c = ns.Setting(t.key, "color")
	if t.schoolColor and ns.db.schoolColors and d.school and d.school ~= 1 then
		c = ns.SchoolColor(d.school) or c
	end
	return c
end

---------------------------------------------------------------------------
-- Combining: hits of the same spell inside mergeWindow (an AoE like Howling
-- Blast or Cone of Cold landing on many targets, or fast repeats) become one
-- line: "10000 (10 Hits, AVG 1000)". Crits join the line unless mergeCrits
-- is off; a line containing a crit pops like a crit.
---------------------------------------------------------------------------
local pending = {}
local pendingCount = 0
local mergeFrame = CreateFrame("Frame")
mergeFrame:Hide()

local function show(t, d)
	if t.sound and ns.Setting(t.key, "sound") then PlaySound(ns.Setting(t.key, "sound")) end
	local area = d.area or ns.Setting(t.key, "area") or "notify"
	local icon = nil
	if ns.db.icons and d.icon and (t.area ~= "notify" or t.icon) then icon = d.icon end
	ns.Display(area, format(t, d), resolveColor(t, d), d.crit, icon, ns.Setting(t.key, "sticky"))
end

mergeFrame:SetScript("OnUpdate", function(self)
	local now = GetTime()
	for k, entry in pairs(pending) do
		if now >= entry.flush then
			pending[k] = nil
			pendingCount = pendingCount - 1
			show(entry.t, entry.d)
		end
	end
	if pendingCount <= 0 then pendingCount = 0; self:Hide() end
end)

---------------------------------------------------------------------------
-- Emit: the single entry point every source (combat log, chat, HoT) uses.
-- d = { amount, name, who, icon, crit, school, partial, text, color, area }
---------------------------------------------------------------------------
function G:Emit(key, d)
	if not ns.db or not ns.db.enabled then return end
	local t = ns.types[key]
	if not t then ns.Debug("unknown event type %s", tostring(key)); return end
	if not ns.IsEnabled(key) then return end
	d = d or {}

	-- Let hooks transform or swallow events (HoT uses this for spell remaps).
	if ns.emitHooks then
		for i = 1, #ns.emitHooks do
			local nk, nd = ns.emitHooks[i](key, d)
			if nk == false then return end
			if nk and nk ~= key then return G:Emit(nk, nd or d) end
		end
	end

	local window = ns.db.mergeWindow or 0
	if t.merge and d.amount and window > 0 and (not d.crit or ns.db.mergeCrits) then
		local mk = key .. "\001" .. (d.name or "")
		local e = pending[mk]
		if e then
			local m = e.d
			m.amount = m.amount + d.amount
			m.count = (m.count or 1) + 1
			if d.crit then m.crits = (m.crits or 0) + 1; m.crit = true end
		else
			d.count = 1
			d.crits = d.crit and 1 or 0
			pending[mk] = { t = t, d = d, flush = GetTime() + window }
			pendingCount = pendingCount + 1
			mergeFrame:Show()
		end
		return
	end
	show(t, d)
end

-- Hooks: fn(key, data) -> nil (pass), false (swallow), or newKey[, newData]
function G:AddEmitHook(fn)
	ns.emitHooks = ns.emitHooks or {}
	ns.emitHooks[#ns.emitHooks + 1] = fn
end
