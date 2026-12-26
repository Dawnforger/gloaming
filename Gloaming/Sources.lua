-- Gloaming: non-combat-log sources (combat state, XP, honor, rep, money,
-- skills, low health/mana, combo points). Parsing uses GlobalStrings so it
-- works on any client locale.

local _, ns = ...
local G = ns.G

G:On("PLAYER_REGEN_DISABLED", function() G:Emit("COMBAT_ENTER") end)
G:On("PLAYER_REGEN_ENABLED",  function() G:Emit("COMBAT_LEAVE") end)

---------------------------------------------------------------------------
-- Experience: delta of UnitXP (handles level-ups), no string parsing needed.
---------------------------------------------------------------------------
local lastXP, lastMax, lastLevel
local function snapshotXP() lastXP, lastMax, lastLevel = UnitXP("player"), UnitXPMax("player"), UnitLevel("player") end

G:On("PLAYER_XP_UPDATE", function(_, unit)
	if unit and unit ~= "player" then return end
	local xp, lvl = UnitXP("player"), UnitLevel("player")
	if lastXP then
		local gained
		if lvl > lastLevel then gained = (lastMax - lastXP) + xp else gained = xp - lastXP end
		if gained > 0 then G:Emit("XP_GAIN", { amount = gained }) end
	end
	snapshotXP()
end)

---------------------------------------------------------------------------
-- Money: PLAYER_MONEY delta (gains only).
---------------------------------------------------------------------------
local lastMoney
local function coins(c)
	local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	local out = {}
	if g > 0 then out[#out + 1] = g .. "|cffffd700g|r" end
	if s > 0 then out[#out + 1] = s .. "|cffc7c7cfs|r" end
	if cp > 0 then out[#out + 1] = cp .. "|cffeda55fc|r" end
	return table.concat(out, " ")
end
ns.Coins = coins

G:On("PLAYER_MONEY", function()
	local m = GetMoney()
	if lastMoney and m > lastMoney then G:Emit("MONEY", { name = coins(m - lastMoney), amount = m - lastMoney }) end
	lastMoney = m
end)

---------------------------------------------------------------------------
-- Honor / reputation / skills via GlobalStrings patterns.
---------------------------------------------------------------------------
local REP_UP   = ns.FormatToPattern(FACTION_STANDING_INCREASED)
local REP_DOWN = ns.FormatToPattern(FACTION_STANDING_DECREASED)
local SKILL_UP = ns.FormatToPattern(SKILL_RANK_UP)

G:On("CHAT_MSG_COMBAT_FACTION_CHANGE", function(_, msg)
	local f, n
	if REP_UP then f, n = msg:match(REP_UP) end
	if f then return G:Emit("REP_GAIN", { name = f, amount = tonumber(n) }) end
	if REP_DOWN then f, n = msg:match(REP_DOWN) end
	if f then return G:Emit("REP_LOSS", { name = f, amount = tonumber(n) }) end
end)

G:On("CHAT_MSG_COMBAT_HONOR_GAIN", function(_, msg)
	-- Both "awarded N honor" and honorable-kill lines end with the honor value.
	local n = msg:match("(%d+)%D*$")
	if n then G:Emit("HONOR_GAIN", { amount = tonumber(n) }) end
end)

G:On("CHAT_MSG_SKILL", function(_, msg)
	local s, n
	if SKILL_UP then s, n = msg:match(SKILL_UP) end
	if s then G:Emit("SKILL_GAIN", { name = s, amount = tonumber(n) }) end
end)

---------------------------------------------------------------------------
-- Low health / low mana warnings, with hysteresis so they don't spam.
---------------------------------------------------------------------------
local warnedHP, warnedMP = false, false

G:On("UNIT_HEALTH", function(_, unit)
	if unit ~= "player" then return end
	local th = ns.db.lowHealth or 0
	if th <= 0 then return end
	local maxHP = UnitHealthMax("player")
	if maxHP == 0 or UnitIsDeadOrGhost("player") then return end
	local f = UnitHealth("player") / maxHP
	if not warnedHP and f < th then warnedHP = true; G:Emit("LOW_HEALTH")
	elseif warnedHP and f > th + 0.10 then warnedHP = false end
end)

-- 3.3.5 has per-power events (UNIT_MANA etc.), not UNIT_POWER.
G:On("UNIT_MANA", function(_, unit)
	if unit ~= "player" or UnitPowerType("player") ~= 0 then return end
	local th = ns.db.lowMana or 0
	if th <= 0 then return end
	local maxMP = UnitManaMax("player")
	if maxMP == 0 then return end
	local f = UnitMana("player") / maxMP
	if not warnedMP and f < th then warnedMP = true; G:Emit("LOW_MANA")
	elseif warnedMP and f > th + 0.10 then warnedMP = false end
end)

---------------------------------------------------------------------------
-- Combo points (event name differs between 3.x builds; register both).
---------------------------------------------------------------------------
local lastCP = 0
local function comboUpdate()
	local unit = (UnitHasVehicleUI and UnitHasVehicleUI("player")) and "vehicle" or "player"
	local cp = GetComboPoints(unit, "target") or 0
	if cp > lastCP then G:Emit("COMBO_POINTS", { amount = cp }) end
	lastCP = cp
end
G:On("UNIT_COMBO_POINTS", comboUpdate)
G:On("PLAYER_COMBO_POINTS", comboUpdate)

G:On("GLOAMING_READY", function()
	snapshotXP()
	lastMoney = GetMoney()
end)
