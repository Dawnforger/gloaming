-- Offline test harness: stubs enough of the 3.3.5 API to load Gloaming,
-- feed combat-log events, build the options window and check stats.
-- Run: luajit tests/harness.lua Gloaming
local dir = arg[1] or "Gloaming"
bit = require("bit")
local now = 100
function GetTime() return now end
local frames = {}
local function newObj()
	local mt = { __index = function(t, k)
		return function(self, ...)
			if k == "GetStringWidth" then return 50 end
			if k == "GetCenter" then return 0, 0 end
			if k == "GetEffectiveScale" then return 1 end
			if k == "GetName" then return rawget(self, "_name") end
			if k == "GetChecked" then return rawget(self, "_checked") end
			if k == "SetChecked" then rawset(self, "_checked", (...)) end
			if k == "GetText" then return rawget(self, "_text") or "" end
			if k == "IsShown" then return rawget(self, "_shown") end
			if k == "Show" then rawset(self, "_shown", true) end
			if k == "Hide" then rawset(self, "_shown", false) end
			if k == "CreateFontString" or k == "CreateTexture" then return newObj() end
			if k == "SetScript" then local name, fn = ...; rawset(self, "_" .. name, fn) end
			if k == "GetScript" then return rawget(self, "_" .. (...)) end
			if k == "SetText" then rawset(self, "_text", ...) end
		end
	end }
	return setmetatable({}, mt)
end
function CreateFrame(_, name)
	local f = newObj(); frames[#frames + 1] = f
	rawset(f, "_name", name)
	if name then _G[name] = f; for _, c in ipairs({ "Text", "Low", "High" }) do _G[name .. c] = newObj() end end
	return f
end
UIParent = newObj()
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print("CHAT", m) end }
function GetAddOnMetadata() return "test" end
function SetCVar(k, v) print("CVAR", k, v) end
function UnitGUID(u) return ({ player = "0xPLAYER", pet = "0xPET" })[u] end
function UnitName() return "Tester" end
function UnitHasVehicleUI() return false end
function GetSpellInfo(id) return "Spell" .. id, nil, "Interface\\Icons\\S" .. id end
local power = { [0] = 1000, [4] = 0 }
function UnitPower(_, i) return power[i] or 0 end
function UnitPowerMax() return 100 end
function UnitPowerType() return 0 end
function UnitXP() return 500 end
function UnitXPMax() return 1000 end
function UnitLevel() return 10 end
function GetMoney() return 0 end
function PlaySound() end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function FauxScrollFrame_Update() end
function FauxScrollFrame_GetOffset() return 0 end
function FauxScrollFrame_OnVerticalScroll() end
StaticPopupDialogs = {}
function StaticPopup_Show(which, text, _, data) print("POPUP", text); StaticPopupDialogs[which].OnAccept(nil, data) end
ColorPickerFrame = newObj()
UISpecialFrames = {}
tinsert = table.insert
function InterfaceOptions_AddCategory(p) print("IOPANEL", p.name) end
function HideUIPanel() end
function GetRealZoneText() return "Twilight Highlands" end
MELEE = "Melee"
time, date = os.time, os.date
FACTION_STANDING_INCREASED = "Your reputation with %s has increased by %d."
FACTION_STANDING_DECREASED = "Your reputation with %s has decreased by %d."
SKILL_RANK_UP = "Your skill in %s has increased to %d."
SlashCmdList = {}

local ns = {}
for _, f in ipairs({ "Core", "Events", "Display", "Parser", "Sources", "HoT", "Stats", "Config", "Options" }) do
	assert(loadfile(dir .. "/" .. f .. ".lua"))("Gloaming", ns)
end
local G = ns.G
local shown = {}
local realDisplay = ns.Display
ns.Display = function(area, text, color, crit, icon, sticky)
	shown[#shown + 1] = string.format("[%s] %s%s%s", area, text, crit and " (CRIT)" or "", icon and " +icon" or "")
	return realDisplay(area, text, color, crit, icon, sticky)
end
local onEvent = rawget(G, "_OnEvent")
local function ev(...) onEvent(G, ...) end
local function tick(dt)
	now = now + dt
	for _, f in ipairs(frames) do local u = rawget(f, "_OnUpdate"); if u then u(f, dt) end end
end
local fails = 0
local function expect(cond, what) if not cond then fails = fails + 1; print("FAIL", what) else print("ok  ", what) end end

ev("ADDON_LOADED", "Gloaming")
ev("PLAYER_LOGIN")

local ME, MOB, PET = "0xPLAYER", "0xMOB", "0xPET"
local CL = "COMBAT_LOG_EVENT_UNFILTERED"
-- combat text basics
ev(CL, 1, "SWING_DAMAGE", ME, "Tester", 0x511, MOB, "Drake", 0xa48, 1530, 0, 1)
ev(CL, 1, "SWING_DAMAGE", MOB, "Drake", 0xa48, ME, "Tester", 0x511, 2210, 0, 1, nil, 450)
ev(CL, 1, "SWING_DAMAGE", "0xOTHER", "Rando", 0x514, MOB, "Drake", 0xa48, 999, 0, 1)
ev("CHAT_MSG_ADDON", "HOT", "e=INSANITY;a=9999", "PARTY", "Griefer")
ev("CHAT_MSG_ADDON", "HOT", "t=Hour of Twilight!;c=1", "WHISPER", "")
tick(1)
local joined = table.concat(shown, "\n")
expect(joined:find("%[outgoing%] 1530"), "outgoing melee shown")
expect(joined:find("%-2210 %(450 blocked%)"), "incoming melee with partial")
expect(not joined:find("999"), "other players ignored")
expect(joined:find("Hour of Twilight!"), "trusted wire message shown")

-- stats: three Shadow Bolts 1s apart (last one a crit), lower-rank bolt, pet hit
for i = 1, 3 do
	ev(CL, 1, "SPELL_DAMAGE", ME, "Tester", 0x511, MOB, "Drake", 0xa48, 686, "Shadow Bolt", 32, 5000 + i * 1000, 0, 32, nil, nil, nil, i == 3 and 1 or nil)
	tick(1)
end
ev(CL, 1, "SPELL_DAMAGE", ME, "Tester", 0x511, MOB, "Drake", 0xa48, 47809, "Shadow Bolt", 32, 3000, 0, 32)
ev(CL, 1, "SWING_DAMAGE", PET, "Imp", 0x1111, MOB, "Drake", 0xa48, 200, 0, 1)
local st = GloamingStats
expect(st.lifetime == 1530 + 6000 + 7000 + 8000 + 3000 + 200, "lifetime total = " .. st.lifetime)
expect(st.bests["Shadow Bolt"].best == 8000 and st.bests["Shadow Bolt"].crit, "best Shadow Bolt 8000 crit, ranks merged")
expect(st.bests["Melee"].best == 1530, "melee best")
expect(st.bests["Pet: Melee"] and st.bests["Pet: Melee"].best == 200, "pet best tracked separately")
expect(math.abs(st.bestDPS.value - 2573) < 1, "best 10s DPS = " .. st.bestDPS.value)
expect(st.bestDPS.zone == "Twilight Highlands", "best DPS zone recorded")
local joined2 = table.concat(shown, "\n")
expect(joined2:find("New best! Shadow Bolt 7000"), "new-best announcement")
tick(11)
expect(ns.CurrentDPS() == 0, "rolling window empties after 10s")

-- options window: open every tab and run the stats live update
SlashCmdList.GLOAMING("")
for _, t in ipairs({ "General", "Events", "Areas", "Twilight", "Stats" }) do ns.OpenOptions(t) end
expect(GloamingOptions and GloamingOptions:IsShown(), "options window opens on every tab")
tick(1)
ns.ResetBest("Pet: Melee"); ns.ResetDPS(); ns.ResetLifetime()
expect(st.lifetime == 0 and st.bestDPS.value == 0 and not st.bests["Pet: Melee"] and st.bests["Shadow Bolt"], "resets clear only their target")


-- AoE combining: Howling Blast hits 10 targets for 1000 each, 3 crits
local function aoe(spell, n, crits)
	wipe(shown)
	for i = 1, n do
		ev(CL, 1, "SPELL_DAMAGE", ME, "Tester", 0x511, "0xMOB" .. i, "Ghoul", 0xa48, 49184, spell, 16, 1000, 0, 16, nil, nil, nil, i <= crits and 1 or nil)
	end
	tick(0.5)
	return table.concat(shown, "\n")
end
GloamingDB.abbreviate = false
local out = aoe("Howling Blast", 10, 3)
expect(out:find("10000 %(10 Hits, 3 Crits, AVG 1000%) %(CRIT%)"), "AoE line with crits + avg: " .. out)
out = aoe("Cone of Cold", 10, 0)
expect(out == "[outgoing] 10000 (10 Hits, AVG 1000) +icon", "AoE line without crits: " .. out)
GloamingDB.mergeAverage = false
out = aoe("Cone of Cold", 4, 0)
expect(out:find("4000 %(4 Hits%)"), "average optional: " .. out)
GloamingDB.mergeAverage, GloamingDB.mergeCrits = true, false
out = aoe("Howling Blast", 5, 2)
local _, critLines = out:gsub("1000! %(CRIT%)", "")
expect(critLines == 2 and out:find("3000 %(3 Hits, AVG 1000%)"), "crits get own lines when mergeCrits off: " .. out:gsub("\n", " | "))
GloamingDB.mergeCrits = true
out = aoe("Frost Strike", 1, 1)
expect(out:find("1000! %(CRIT%)") or out:find("1000!"), "single hit unchanged: " .. out)
GloamingDB.abbreviate = true
out = aoe("Howling Blast", 10, 0)
expect(out:find("10.0k %(10 Hits, AVG 1000%)"), "abbreviated total: " .. out)

print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
