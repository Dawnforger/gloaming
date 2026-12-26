-- Gloaming: personal records (per character).
--   * best single hit per attack (keyed by name, so all ranks share one record)
--   * best DPS over any rolling 10-second window
--   * lifetime damage dealt
-- Stored in GloamingStats (SavedVariablesPerCharacter).

local _, ns = ...
local G = ns.G

local WINDOW = 10 -- seconds for the rolling DPS record

G:RegisterEventType("NEW_BEST", { area = "crits", color = { 1, 0.82, 0.1 }, fmt = "New best! {n} {a}", label = "New personal best hit", icon = true })
G:RegisterEventType("NEW_BEST_DPS", { area = "crits", color = { 1, 0.82, 0.1 }, fmt = "New best 10s DPS: {a}", label = "New best 10s DPS", enabled = false })

local statDefaults = {
	since = nil,          -- time() tracking started
	lifetime = 0,         -- total damage dealt
	hits = 0,             -- total damaging hits
	bests = {},           -- [name] = { best=, crit=, target=, when=, icon=, pet=, school= }
	bestDPS = { value = 0, when = nil, zone = nil },
	includePet = true,
	announce = true,      -- show NEW_BEST text when you beat an existing record
}

local stats
local window = {}       -- rolling { t, amount } entries
local head, windowSum = 1, 0

local function prune(now)
	while window[head] and window[head].t < now - WINDOW do
		windowSum = windowSum - window[head].amount
		window[head] = nil
		head = head + 1
	end
	if not window[head] then head, windowSum = 1, 0; wipe(window) end
end

-- Current rolling DPS (damage in the last 10 s divided by 10).
function ns.CurrentDPS()
	prune(GetTime())
	return windowSum / WINDOW
end

function ns.RecordDamage(name, spellId, amount, crit, isPet, school, target, icon)
	if not stats or not amount or amount <= 0 then return end
	if isPet and not stats.includePet then return end

	stats.lifetime = stats.lifetime + amount
	stats.hits = stats.hits + 1

	-- rolling 10s DPS
	local now = GetTime()
	window[#window + 1] = { t = now, amount = amount }
	windowSum = windowSum + amount
	prune(now)
	local dps = windowSum / WINDOW
	if dps > (stats.bestDPS.value or 0) then
		local first = (stats.bestDPS.value or 0) == 0
		stats.bestDPS.value = dps
		stats.bestDPS.when = time()
		stats.bestDPS.zone = GetRealZoneText and GetRealZoneText() or nil
		-- Only announce once per fight-ish: throttle to every 5 s.
		if not first and stats.announce and (not ns.lastDPSAnnounce or now - ns.lastDPSAnnounce > 5) then
			ns.lastDPSAnnounce = now
			G:Emit("NEW_BEST_DPS", { amount = math.floor(dps) })
		end
	end

	-- best hit per attack
	name = name or (MELEE or "Melee")
	local key = isPet and ("Pet: " .. name) or name
	local rec = stats.bests[key]
	if not rec then
		stats.bests[key] = { best = amount, crit = crit and true or nil, target = target, when = time(),
			icon = icon, pet = isPet or nil, school = school }
		ns.statsDirty = true
	elseif amount > rec.best then
		local old = rec.best
		rec.best, rec.crit, rec.target, rec.when = amount, crit and true or nil, target, time()
		rec.icon = icon or rec.icon
		ns.statsDirty = true
		if stats.announce and old > 0 then
			G:Emit("NEW_BEST", { name = key, amount = amount, icon = icon, crit = crit })
		end
	end
end

function ns.ResetBest(key) if stats then stats.bests[key] = nil; ns.statsDirty = true end end
function ns.ResetAllBests() if stats then wipe(stats.bests); ns.statsDirty = true end end
function ns.ResetDPS() if stats then stats.bestDPS = { value = 0 }; ns.statsDirty = true end end
function ns.ResetLifetime() if stats then stats.lifetime, stats.hits, stats.since = 0, 0, time(); ns.statsDirty = true end end
function ns.Stats() return stats end

G:On("GLOAMING_DB_READY", function()
	GloamingStats = ns.merge(GloamingStats or {}, statDefaults)
	stats = GloamingStats
	stats.since = stats.since or time()
end)
