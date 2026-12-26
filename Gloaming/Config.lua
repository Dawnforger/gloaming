-- Gloaming: slash commands.

local _, ns = ...
local G = ns.G

local function findType(name)
	if not name then return nil end
	name = name:upper()
	return ns.types[name] and name or nil
end

local function override(key)
	ns.db.events[key] = ns.db.events[key] or {}
	return ns.db.events[key]
end

local STYLES = { up = true, down = true, arcleft = true, arcright = true, static = true }

local commands = {}
local help = {}
local function cmd(name, usage, fn) commands[name] = fn; help[#help + 1] = { name, usage } end

cmd("unlock", "show areas so you can drag them", function() ns.SetUnlocked(true); ns.Print("Areas unlocked. Drag them, then /gloam lock.") end)
cmd("lock", "hide area frames", function() ns.SetUnlocked(false); ns.Print("Areas locked.") end)

cmd("toggle", "on|off all text", function(arg)
	ns.db.enabled = (arg == "on") or (arg ~= "off" and not ns.db.enabled)
	ns.Print("Combat text %s.", ns.db.enabled and "enabled" or "disabled")
end)

cmd("list", "list event types and their state", function()
	for _, k in ipairs(ns.typeOrder) do
		local t = ns.types[k]
		ns.Print("%s%s|r  %s  -> %s", ns.IsEnabled(k) and "|cff40ff40" or "|cffff4040", k, t.label or "", ns.Setting(k, "area") or "?")
	end
end)

cmd("event", "<KEY> on|off  -- toggle one event type", function(arg)
	local k, v = arg:match("^(%S+)%s*(%S*)")
	k = findType(k)
	if not k then return ns.Print("Unknown event. See /gloam list.") end
	local o = override(k)
	if v == "on" then o.enabled = true elseif v == "off" then o.enabled = false else o.enabled = not ns.IsEnabled(k) end
	ns.Print("%s %s.", k, ns.IsEnabled(k) and "on" or "off")
end)

cmd("route", "<KEY> <area>  -- send an event type to an area", function(arg)
	local k, a = arg:match("^(%S+)%s+(%S+)")
	k = findType(k)
	if not k or not ns.db.areas[a or ""] then return ns.Print("Usage: /gloam route <KEY> <area>") end
	override(k).area = a
	ns.Print("%s -> %s", k, a)
end)

cmd("color", "<KEY> <rrggbb>", function(arg)
	local k, h = arg:match("^(%S+)%s+(%x%x%x%x%x%x)")
	k = findType(k)
	if not k then return ns.Print("Usage: /gloam color <KEY> ff8800") end
	override(k).color = { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end)

cmd("style", "<area> up|down|arcleft|arcright|static", function(arg)
	local a, s = arg:match("^(%S+)%s+(%S+)")
	if not a or not ns.db.areas[a] or not STYLES[s or ""] then return ns.Print("Usage: /gloam style <area> up|down|arcleft|arcright|static") end
	ns.db.areas[a].style = s
	ns.LayoutAreas()
end)

cmd("area", "add|remove <name>  -- custom scroll areas", function(arg)
	local op, a = arg:match("^(%S+)%s+(%S+)")
	if op == "add" and a then
		ns.db.areas[a] = ns.db.areas[a] or { x = 0, y = 0, w = 200, h = 160, style = "up", align = "CENTER", duration = 2.5 }
		ns.LayoutAreas(); ns.SetUnlocked(true)
		ns.Print("Area %s added and unlocked; drag it into place.", a)
	elseif op == "remove" and a and a ~= "notify" then
		ns.db.areas[a] = nil; ns.LayoutAreas()
	else
		ns.Print("Usage: /gloam area add|remove <name>")
	end
end)

cmd("size", "<n>  -- font size", function(arg)
	local n = tonumber(arg); if n then ns.db.fontSize = math.max(8, math.min(48, n)) end
	ns.Print("Font size %d.", ns.db.fontSize)
end)

cmd("blizzard", "on|off  -- Blizzard's own combat text", function(arg)
	ns.db.hideBlizzard = arg ~= "on"
	SetCVar("enableCombatText", ns.db.hideBlizzard and "0" or "1")
	ns.Print("Blizzard combat text %s.", ns.db.hideBlizzard and "hidden" or "shown")
end)

cmd("merge", "<seconds> | avg on|off | crits on|off  -- AoE combining", function(arg)
	local opt, v = arg:match("^(%a+)%s*(%a*)")
	if opt == "avg" then ns.db.mergeAverage = v ~= "off"; return ns.Print("Average on combined hits %s.", ns.db.mergeAverage and "on" or "off") end
	if opt == "crits" then ns.db.mergeCrits = v ~= "off"; return ns.Print("Crits in combined lines %s.", ns.db.mergeCrits and "on" or "off") end
	local n = tonumber(arg); if n then ns.db.mergeWindow = math.max(0, n) end
	ns.Print("Combine window %.2fs.", ns.db.mergeWindow)
end)

-- HoT bridge commands
cmd("sniff", "log addon messages, spare power types and spell IDs (discovery)", function()
	ns.sniff = not ns.sniff
	ns.sniffSeen, ns.sniffPower = nil, nil
	ns.Print("Sniffer %s.", ns.sniff and "|cff40ff40on|r -- play normally and watch chat" or "off")
end)

cmd("spell", "<spellId> <KEY>|clear  -- route a spell to an event type", function(arg)
	local id, k = arg:match("^(%d+)%s+(%S+)")
	id = tonumber(id)
	if not id then return ns.Print("Usage: /gloam spell 12345 TWILIGHT_PROC") end
	if k == "clear" then ns.db.hot.spellMap[id] = nil; return ns.Print("Cleared %d.", id) end
	k = findType(k)
	if not k then return ns.Print("Unknown event. See /gloam list.") end
	ns.db.hot.spellMap[id] = k
	ns.Print("Spell %d -> %s", id, k)
end)

cmd("resource", "add <powerIndex> <name> | remove <name> | list", function(arg)
	local op, rest = arg:match("^(%S+)%s*(.*)$")
	local res = ns.db.hot.resources
	if op == "add" then
		local idx, name = rest:match("^(%d+)%s+(.+)$")
		if not idx then return ns.Print("Usage: /gloam resource add 4 Insanity") end
		res[#res + 1] = { name = name, power = tonumber(idx), gain = true, loss = false, min = 1 }
		ns.RegisterResourceTypes()
		ns.Print("Watching power index %s as %s.", idx, name)
	elseif op == "remove" then
		for i = #res, 1, -1 do if res[i].name:lower() == rest:lower() then table.remove(res, i) end end
		ns.RegisterResourceTypes()
	else
		for _, r in ipairs(res) do ns.Print("%s: power %d gain=%s loss=%s", r.name, r.power, tostring(r.gain ~= false), tostring(r.loss and true)) end
		if #res == 0 then ns.Print("No resources watched.") end
	end
end)

cmd("wire", "<message>  -- feed a wire-protocol message locally (testing)", function(arg)
	if not ns.HandleWire(arg) then ns.Print("Not a valid wire message.") end
end)

cmd("test", "show sample text in every area", function()
	local icon = "Interface\\Icons\\Spell_Shadow_Twilight"
	G:Emit("OUT_SPELL", { amount = 4821, name = "Shadow Bolt", school = 32, icon = "Interface\\Icons\\Spell_Shadow_ShadowBolt" })
	G:Emit("OUT_SPELL", { amount = 11240, crit = true, name = "Shadow Bolt", school = 32, icon = "Interface\\Icons\\Spell_Shadow_ShadowBolt" })
	G:Emit("OUT_MELEE", { amount = 1530 })
	G:Emit("IN_MELEE", { amount = 2210, partial = "(450 blocked)" })
	G:Emit("IN_SPELL", { amount = 3800, school = 4, name = "Fireball" })
	G:Emit("IN_HEAL", { amount = 5200, crit = true, name = "Flash Heal" })
	G:Emit("IN_MISS", { name = "Dodge" })
	G:Emit("BUFF_GAIN", { name = "Twilight Ward", icon = icon })
	G:Emit("XP_GAIN", { amount = 1240 })
	G:Emit("TWILIGHT_PROC", { name = "Twilight Surge", icon = icon })
	G:Emit("TWILIGHT_GAIN", { amount = 25, name = "Twilight Essence" })
	G:Emit("KILLING_BLOW", { who = "Twilight Drake" })
end)

cmd("help", "list commands", function() SlashCmdList.GLOAMING("?") end)
cmd("debug", "toggle debug output", function() ns.debug = not ns.debug; ns.Print("Debug %s.", ns.debug and "on" or "off") end)

cmd("reset", "reset all settings (reloads UI)", function()
	GloamingDB = nil -- settings only; personal records live in GloamingStats
	ReloadUI()
end)

SLASH_GLOAMING1 = "/gloam"
SLASH_GLOAMING2 = "/gloaming"
SlashCmdList.GLOAMING = function(input)
	local c, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
	c = (c or ""):lower()
	local fn = commands[c]
	if fn then return fn(arg or "") end
	if c == "" or c == "options" or c == "config" then return ns.ToggleOptions() end
	if c == "stats" then return ns.ToggleOptions("Stats") end
	ns.Print("v%s commands (/gloam alone opens options, /gloam stats opens records):", G.version)
	for _, h in ipairs(help) do ns.Print("  /gloam %s  |cff888888%s|r", h[1], h[2]) end
end
