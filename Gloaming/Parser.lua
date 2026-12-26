-- Gloaming: COMBAT_LOG_EVENT_UNFILTERED parser for 3.3.5a.
-- 3.3.5 passes CLEU fields as event args (no CombatLogGetCurrentEventInfo,
-- no hideCaster, no raid flags):
--   timestamp, subevent, srcGUID, srcName, srcFlags, dstGUID, dstName, dstFlags, ...

local _, ns = ...
local G = ns.G

local band = bit.band
local MINE     = COMBATLOG_OBJECT_AFFILIATION_MINE or 0x00000001
local PET      = COMBATLOG_OBJECT_TYPE_PET or 0x00001000
local GUARDIAN = COMBATLOG_OBJECT_TYPE_GUARDIAN or 0x00002000

local MISS_TEXT = {
	MISS = MISS or "Miss", DODGE = DODGE or "Dodge", PARRY = PARRY or "Parry",
	BLOCK = BLOCK or "Block", ABSORB = ABSORB or "Absorb", RESIST = RESIST or "Resist",
	IMMUNE = IMMUNE or "Immune", EVADE = EVADE or "Evade", DEFLECT = DEFLECT or "Deflect",
	REFLECT = REFLECT or "Reflect",
}

local ENV_TEXT = {
	DROWNING = "Drowning", FALLING = "Falling", FATIGUE = "Fatigue",
	FIRE = "Fire", LAVA = "Lava", SLIME = "Slime",
}

local iconCache = {}
local function spellIcon(id)
	if not id then return nil end
	local ic = iconCache[id]
	if ic == nil then
		local _, _, tex = GetSpellInfo(id)
		ic = tex or false
		iconCache[id] = ic
	end
	return ic or nil
end
ns.SpellIcon = spellIcon

local function partials(resisted, blocked, absorbed, glancing, crushing, overkill)
	local s
	local function add(v) s = s and (s .. " " .. v) or v end
	if resisted and resisted > 0 then add("(" .. ns.Abbrev(resisted) .. " resisted)") end
	if blocked and blocked > 0 then add("(" .. ns.Abbrev(blocked) .. " blocked)") end
	if absorbed and absorbed > 0 then add("(" .. ns.Abbrev(absorbed) .. " absorbed)") end
	if glancing then add("(glancing)") end
	if crushing then add("(crushing)") end
	return s
end

-- Who is "me"? The player, or the vehicle the player is driving.
local function isMe(guid)
	if guid == ns.playerGUID then return true end
	if UnitHasVehicleUI and UnitHasVehicleUI("player") and guid == UnitGUID("vehicle") then return true end
	return false
end

local function isMyPet(guid, flags)
	if not flags or band(flags, MINE) == 0 then return false end
	if band(flags, PET + GUARDIAN) == 0 then return false end
	return guid ~= ns.playerGUID
end

-- Combat-log hooks for HoT modules: fn(sub, src, dst, ...) -> true to swallow.
ns.combatHooks = {}
function G:AddCombatHook(fn) ns.combatHooks[#ns.combatHooks + 1] = fn end

local function damage(sub, fromMe, toMe, fromPet, toPet, spellId, spellName, school, amount, overkill, dmgSchool, resisted, blocked, absorbed, critical, glancing, crushing, dstName)
	local db = ns.db
	if (fromMe or fromPet) and not toMe and ns.RecordDamage then
		-- pcall: a stats problem must never cost you the combat text itself
		local ok, err = pcall(ns.RecordDamage, spellName or (sub == "SWING_DAMAGE" and (MELEE or "Melee")) or nil, spellId, amount,
			critical, fromPet and not fromMe, dmgSchool or school, dstName, spellIcon(spellId))
		if not ok then ns.Debug("stats error: %s", tostring(err)) end
	end
	if amount and amount < (db.minDamage or 0) and not critical then return end
	local periodic = sub == "SPELL_PERIODIC_DAMAGE"
	local melee = sub == "SWING_DAMAGE"
	local d = {
		amount = amount, crit = critical, school = dmgSchool or school,
		name = spellName, icon = spellIcon(spellId), spellId = spellId,
		partial = partials(resisted, blocked, absorbed, glancing, crushing, overkill),
		who = dstName,
	}
	if toMe then
		G:Emit(melee and "IN_MELEE" or (periodic and "IN_DOT" or "IN_SPELL"), d)
	elseif fromMe then
		G:Emit(melee and "OUT_MELEE" or (periodic and "OUT_DOT" or "OUT_SPELL"), d)
	elseif fromPet then
		G:Emit("PET_OUT", d)
	elseif toPet then
		G:Emit("PET_IN", d)
	end
end

local function missed(fromMe, toMe, spellId, spellName, missType, amountMissed)
	local d = { name = MISS_TEXT[missType] or missType, icon = spellIcon(spellId), spellId = spellId }
	if missType == "ABSORB" and amountMissed and amountMissed > 0 then
		d.name = d.name .. " " .. ns.Abbrev(amountMissed)
	end
	if toMe then G:Emit("IN_MISS", d) elseif fromMe then G:Emit("OUT_MISS", d) end
end

G:On("COMBAT_LOG_EVENT_UNFILTERED", function(_, timestamp, sub, srcGUID, srcName, srcFlags, dstGUID, dstName, dstFlags, ...)
	if not ns.playerGUID then return end
	for i = 1, #ns.combatHooks do
		if ns.combatHooks[i](sub, srcGUID, srcName, srcFlags, dstGUID, dstName, dstFlags, ...) then return end
	end

	local fromMe, toMe = isMe(srcGUID), isMe(dstGUID)
	local fromPet, toPet = isMyPet(srcGUID, srcFlags), isMyPet(dstGUID, dstFlags)
	if not (fromMe or toMe or fromPet or toPet) then return end

	if sub == "SWING_DAMAGE" then
		local amount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing = ...
		damage(sub, fromMe, toMe, fromPet, toPet, nil, nil, 1, amount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing, dstName)

	elseif sub == "SPELL_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE" or sub == "RANGE_DAMAGE"
		or sub == "DAMAGE_SHIELD" or sub == "DAMAGE_SPLIT" then
		local spellId, spellName, spellSchool, amount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing = ...
		damage(sub, fromMe, toMe, fromPet, toPet, spellId, spellName, spellSchool, amount, overkill, school, resisted, blocked, absorbed, critical, glancing, crushing, dstName)

	elseif sub == "SWING_MISSED" then
		local missType, amountMissed = ...
		missed(fromMe, toMe, nil, nil, missType, amountMissed)

	elseif sub == "SPELL_MISSED" or sub == "SPELL_PERIODIC_MISSED" or sub == "RANGE_MISSED" or sub == "DAMAGE_SHIELD_MISSED" then
		local spellId, spellName, _, missType, amountMissed = ...
		missed(fromMe, toMe, spellId, spellName, missType, amountMissed)

	elseif sub == "SPELL_HEAL" or sub == "SPELL_PERIODIC_HEAL" then
		local spellId, spellName, school, amount, overheal, absorbed, critical = ...
		local eff = amount - (overheal or 0)
		if eff < (ns.db.minHeal or 0) and not critical then return end
		if eff <= 0 and not ns.db.showOverheal then return end
		local periodic = sub == "SPELL_PERIODIC_HEAL"
		local d = { amount = ns.db.showOverheal and amount or eff, crit = critical, name = spellName,
			icon = spellIcon(spellId), spellId = spellId, who = dstName }
		if ns.db.showOverheal and overheal and overheal > 0 then
			d.partial = "(" .. ns.Abbrev(overheal) .. " over)"
		end
		if toMe then
			-- self-heals land in incoming so you see them where your health is
			G:Emit(periodic and "IN_HOT" or "IN_HEAL", d)
		elseif fromMe then
			G:Emit(periodic and "OUT_HOT" or "OUT_HEAL", d)
		end

	elseif sub == "SPELL_ENERGIZE" or sub == "SPELL_PERIODIC_ENERGIZE" then
		local spellId, spellName, _, amount, powerType = ...
		if toMe and amount and amount > 0 then
			G:Emit("POWER_GAIN", { amount = amount, name = ns.PowerName(powerType), icon = spellIcon(spellId), spellId = spellId })
		end

	elseif sub == "SPELL_AURA_APPLIED" or sub == "SPELL_AURA_REMOVED" or sub == "SPELL_AURA_APPLIED_DOSE" then
		if not toMe then return end
		local spellId, spellName, _, auraType, stacks = ...
		local gain = sub ~= "SPELL_AURA_REMOVED"
		local key = (auraType == "DEBUFF") and (gain and "DEBUFF_GAIN" or "DEBUFF_FADE") or (gain and "BUFF_GAIN" or "BUFF_FADE")
		local name = spellName
		if sub == "SPELL_AURA_APPLIED_DOSE" and stacks then name = name .. " (" .. stacks .. ")" end
		G:Emit(key, { name = name, icon = spellIcon(spellId), spellId = spellId })

	elseif sub == "ENVIRONMENTAL_DAMAGE" then
		if not toMe then return end
		local envType, amount = ...
		G:Emit("IN_ENVIRONMENT", { amount = amount, name = ENV_TEXT[envType] or envType })

	elseif sub == "SPELL_INTERRUPT" then
		if not (fromMe or fromPet) then return end
		local spellId, _, _, extraId, extraName = ...
		G:Emit("INTERRUPT", { name = extraName, icon = spellIcon(extraId) or spellIcon(spellId), spellId = spellId })

	elseif sub == "SPELL_DISPEL" or sub == "SPELL_STOLEN" then
		if not (fromMe or fromPet) then return end
		local spellId, _, _, extraId, extraName = ...
		G:Emit("DISPEL", { name = extraName, icon = spellIcon(extraId), spellId = spellId })

	elseif sub == "PARTY_KILL" then
		if fromMe then G:Emit("KILLING_BLOW", { who = dstName }) end

	elseif sub == "SPELL_EXTRA_ATTACKS" then
		if not fromMe then return end
		local spellId, spellName, _, amount = ...
		G:Emit("EXTRA_ATTACKS", { name = spellName, amount = amount, icon = spellIcon(spellId), spellId = spellId })
	end
end)

-- 3.3.5 power type indices. HoT can rename/extend these (custom resources).
ns.powerNames = {
	[0] = MANA or "Mana", [1] = RAGE or "Rage", [2] = FOCUS or "Focus",
	[3] = ENERGY or "Energy", [4] = HAPPINESS or "Happiness", [5] = RUNES or "Runes",
	[6] = RUNIC_POWER or "Runic Power",
}
function ns.PowerName(t) return ns.powerNames[t] or ("Power " .. tostring(t)) end
function G:RegisterPowerName(index, name) ns.powerNames[index] = name end
