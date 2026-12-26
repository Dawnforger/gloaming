-- Gloaming: Hour of Twilight bridge.
--
-- Three ways HoT's custom systems reach the screen:
--   1. Server addon messages (CHAT_MSG_ADDON) speaking the Gloaming wire
--      protocol below -- the server can even *declare* new event types at
--      runtime, so new HoT systems need no addon update.
--   2. Resource watchers: poll UnitPower(unit, index) for repurposed or
--      custom power types and show gains/losses/thresholds.
--   3. Spell map: route specific (custom) spell IDs from the combat log to
--      their own event types, e.g. a HoT proc -> "TWILIGHT" area.
-- Plus a sniffer (/gloam sniff) to discover what the server actually sends.

local _, ns = ...
local G = ns.G

-- Generic HoT event types. Server/user can add more.
G:RegisterEventType("TWILIGHT",       { area = "twilight", color = { 0.62, 0.5, 1 }, fmt = "{n}", label = "HoT notification", icon = true })
G:RegisterEventType("TWILIGHT_PROC",  { area = "twilight", color = { 0.85, 0.6, 1 }, fmt = "{n}!", label = "HoT proc", icon = true })
G:RegisterEventType("TWILIGHT_GAIN",  { area = "twilight", color = { 0.62, 0.5, 1 }, fmt = "+{a} {n}", label = "HoT currency/progress", merge = true })

---------------------------------------------------------------------------
-- 1. Wire protocol
--
-- Message = semicolon-separated key=value pairs. Unknown keys are ignored.
--   Show an event:     e=KEY;a=25;n=Insanity;c=1;col=9f7fff;i=Spell_Shadow_Twilight;ar=twilight;s=32
--   Raw text:          t=Twilight Surge!;col=ff40ff;c=1
--   Declare a type:    def=KEY;ar=twilight;col=9f7fff;f=+{a} {n};l=Insanity gained;m=1
-- Keys: e event key, a amount, n name, c crit (1), st sticky (1), col hex colour,
--       i icon (path or bare icon name), ar area, s school mask, w who,
--       def/f/l/m declare: key / format / label / merge
-- Values may not contain ';' or '='; use %3B / %3D if needed.
---------------------------------------------------------------------------
local function unescape(v) return (v:gsub("%%3[Bb]", ";"):gsub("%%3[Dd]", "=")) end

local function hexColor(h)
	if not h or #h < 6 then return nil end
	local r, g, b = tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16)
	if not (r and g and b) then return nil end
	return { r / 255, g / 255, b / 255 }
end

local function iconPath(i)
	if not i or i == "" then return nil end
	if i:find("\\", 1, true) then return i end
	return "Interface\\Icons\\" .. i
end

local function parseKV(msg)
	local kv = {}
	for pair in msg:gmatch("[^;]+") do
		local k, v = pair:match("^%s*([%w_]+)=(.*)$")
		if k then kv[k] = unescape(v) end
	end
	return kv
end
ns.ParseKV = parseKV

function ns.HandleWire(msg)
	local kv = parseKV(msg)
	if kv.def then
		local key = kv.def:upper()
		G:RegisterEventType(key, {
			area = kv.ar, color = hexColor(kv.col), fmt = kv.f, label = kv.l or key,
			merge = kv.m == "1", icon = true, schoolColor = kv.sc == "1",
		})
		ns.Debug("server declared event type %s", key)
		return true
	end
	if kv.t then
		ns.Display(kv.ar or "twilight", kv.t, hexColor(kv.col) or { 0.62, 0.5, 1 }, kv.c == "1", iconPath(kv.i), kv.st == "1")
		return true
	end
	if kv.e then
		local key = kv.e:upper()
		if not ns.types[key] then
			-- Unknown key: show it in the twilight area instead of dropping it.
			G:RegisterEventType(key, { area = "twilight", color = { 0.62, 0.5, 1 }, fmt = kv.a and "+{a} {n}" or "{n}", label = key })
		end
		G:Emit(key, {
			amount = tonumber(kv.a), name = kv.n, who = kv.w, crit = kv.c == "1",
			color = hexColor(kv.col), icon = iconPath(kv.i), area = kv.ar,
			school = tonumber(kv.s),
		})
		return true
	end
	return false
end

-- Custom handlers for prefixes that use HoT's own format instead.
local msgHandlers = {}
function G:RegisterMessageHandler(prefix, fn) msgHandlers[prefix] = fn end

local function trusted(channel, sender)
	if not ns.db.hot.trustedOnly then return true end
	-- Server-originated addon messages arrive as a whisper "from" yourself
	-- (or with an empty sender). Party/raid/guild could be spoofed by players.
	if channel ~= "WHISPER" then return false end
	return sender == nil or sender == "" or sender == ns.playerName
end

local function isOurPrefix(prefix)
	for _, p in ipairs(ns.db.hot.prefixes) do if p == prefix then return true end end
	return false
end

G:On("CHAT_MSG_ADDON", function(_, prefix, msg, channel, sender)
	if ns.sniff then ns.Print("|cff66ccff[addon]|r %s | %s | %s | %s", tostring(prefix), tostring(msg), tostring(channel), tostring(sender)) end
	local custom = msgHandlers[prefix]
	if not custom and not isOurPrefix(prefix) then return end
	if not trusted(channel, sender) then
		ns.Debug("ignored untrusted %s message from %s via %s", prefix, tostring(sender), tostring(channel))
		return
	end
	if custom then custom(msg, channel, sender) else ns.HandleWire(msg) end
end)

---------------------------------------------------------------------------
-- 2. Resource watchers
-- db.hot.resources[i] = { name="Insanity", power=4, unit="player",
--   color={r,g,b}, gain=true, loss=false, min=1, alert=100 }
---------------------------------------------------------------------------
local watch = CreateFrame("Frame")
local last = {}
local acc = 0

local function resKey(r) return "RES_" .. r.name:upper():gsub("[^%w]", "_") end

function ns.RegisterResourceTypes()
	for _, r in ipairs(ns.db.hot.resources) do
		local key = resKey(r)
		if not ns.types[key] then
			G:RegisterEventType(key, { area = "twilight", color = r.color or { 0.62, 0.5, 1 }, fmt = "{a} {n}", label = r.name .. " (resource)", merge = true })
		end
	end
	wipe(last)
end

watch:SetScript("OnUpdate", function(_, dt)
	acc = acc + dt
	if acc < 0.1 then return end
	acc = 0
	if not ns.db then return end
	for i, r in ipairs(ns.db.hot.resources) do
		local unit = r.unit or "player"
		local v = UnitPower(unit, r.power)
		local prev = last[i]
		last[i] = v
		if prev and v ~= prev then
			local delta = v - prev
			local key = resKey(r)
			if math.abs(delta) >= (r.min or 1) then
				if delta > 0 and r.gain ~= false then
					G:Emit(key, { amount = delta, name = r.name, text = "+" .. delta .. " " .. r.name })
				elseif delta < 0 and r.loss then
					G:Emit(key, { amount = -delta, name = r.name, text = delta .. " " .. r.name })
				end
			end
			if r.alert and prev < r.alert and v >= r.alert then
				ns.Display("crits", r.name .. " " .. v .. "!", r.color or { 0.62, 0.5, 1 }, true)
			end
		end
	end
	-- Sniffer: report changes on power indices the player doesn't normally use.
	if ns.sniff then
		local main = UnitPowerType("player")
		ns.sniffPower = ns.sniffPower or {}
		for idx = 0, 10 do
			if idx ~= main then
				local v = UnitPower("player", idx)
				local p = ns.sniffPower[idx]
				if p and v ~= p then ns.Print("|cff66ccff[power]|r index %d: %d -> %d (max %d)", idx, p, v, UnitPowerMax("player", idx)) end
				ns.sniffPower[idx] = v
			end
		end
	end
end)

---------------------------------------------------------------------------
-- 3. Spell map: send combat-log events for given spell IDs to other types.
---------------------------------------------------------------------------
function G:MapSpell(spellId, key) ns.db.hot.spellMap[spellId] = key end

G:AddEmitHook(function(key, d)
	local id = d.spellId
	if not id or not ns.db then return end
	local to = ns.db.hot.spellMap[id] or ns.db.hot.spellMap[tostring(id)]
	if to and to ~= key and ns.types[to] then return to, d end
end)

-- Sniffer for the combat log: print spell IDs touching you, to build the map.
G:AddCombatHook(function(sub, srcGUID, srcName, srcFlags, dstGUID, dstName, dstFlags, spellId, spellName)
	if not ns.sniff then return end
	if (srcGUID == ns.playerGUID or dstGUID == ns.playerGUID) and type(spellId) == "number" then
		local seen = ns.sniffSeen or {}
		ns.sniffSeen = seen
		local k = sub .. spellId
		if not seen[k] then
			seen[k] = true
			ns.Print("|cff66ccff[spell]|r %s %d %s (%s -> %s)", sub, spellId, tostring(spellName), tostring(srcName), tostring(dstName))
		end
	end
end)

G:On("GLOAMING_DB_READY", function() ns.RegisterResourceTypes() end)
