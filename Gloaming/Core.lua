-- Gloaming: core namespace, saved variables, event dispatch.
-- Target client: 3.3.5a (Interface 30300, Lua 5.1).

local ADDON, ns = ...

local G = CreateFrame("Frame", "GloamingEventFrame", UIParent)
ns.G = G
_G.Gloaming = G -- public API for other addons / HoT modules

G.version = GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version") or "dev"

---------------------------------------------------------------------------
-- Defaults
---------------------------------------------------------------------------
ns.defaults = {
	enabled = true,
	hideBlizzard = true,       -- turn off Blizzard's own floating combat text
	font = "Fonts\\FRIZQT__.TTF",
	fontSize = 18,
	critScale = 1.45,          -- crits are drawn this much larger
	outline = "OUTLINE",
	icons = true,              -- show spell icons next to text
	schoolColors = true,       -- colour damage by spell school
	mergeWindow = 0.30,        -- seconds to combine hits of one spell (AoE) into a line
	mergeAverage = true,       -- combined lines show "AVG n"
	mergeCrits = true,         -- crits join combined lines instead of their own line
	minDamage = 0,             -- hide outgoing/incoming numbers below this
	minHeal = 0,
	showOverheal = false,
	lowHealth = 0.35,          -- fraction; 0 disables
	lowMana = 0.25,
	abbreviate = true,         -- 12.3k instead of 12345

	areas = {
		incoming = { x = -260, y = -20, w = 140, h = 280, style = "down",     align = "RIGHT",  duration = 2.4 },
		outgoing = { x =  260, y = -20, w = 140, h = 280, style = "up",       align = "LEFT",   duration = 2.4 },
		notify   = { x =    0, y = 170, w = 420, h = 130, style = "up",       align = "CENTER", duration = 3.0 },
		crits    = { x =    0, y = 320, w = 300, h =  90, style = "static",   align = "CENTER", duration = 2.0 },
		twilight = { x =    0, y = -170, w = 300, h = 110, style = "down",    align = "CENTER", duration = 2.6 },
	},

	-- Per-event overrides: [KEY] = { enabled=bool, area="name", color={r,g,b}, sticky=bool }
	events = {},

	-- Hour of Twilight bridge settings (see HoT.lua)
	hot = {
		prefixes = { "HOT", "HOTSBT" }, -- addon-message prefixes the server may use
		trustedOnly = true,             -- only accept addon messages sent by the server / yourself
		resources = {},                 -- custom resource watchers
		spellMap = {},                  -- [spellId] = "EVENT_KEY"
	},
}

local function merge(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			-- Only deep-merge keyed tables; array-like defaults (prefixes) are copied once.
			if #v > 0 and next(dst[k]) ~= nil then
				-- user already has a list: keep it
			else
				merge(dst[k], v)
			end
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end
ns.merge = merge

---------------------------------------------------------------------------
-- Event dispatch: many handlers per game event, plus internal messages.
---------------------------------------------------------------------------
local handlers = {}

function G:On(event, fn)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
		-- Unknown events raise an error on some builds; never let that kill load.
		pcall(self.RegisterEvent, self, event)
	end
	list[#list + 1] = fn
end

function G:Fire(event, ...)
	local list = handlers[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], event, ...)
		if not ok then ns.Debug("handler error in %s: %s", event, tostring(err)) end
	end
end

G:SetScript("OnEvent", function(self, event, ...) self:Fire(event, ...) end)

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
ns.debug = false

function ns.Print(fmt, ...)
	DEFAULT_CHAT_FRAME:AddMessage("|cff9f7fffGloaming|r: " .. string.format(fmt, ...))
end

function ns.Debug(fmt, ...)
	if ns.debug then ns.Print("|cff888888" .. fmt .. "|r", ...) end
end

-- Turn a GlobalStrings format ("Your reputation with %s has increased by %d.")
-- into a Lua pattern with captures. Keeps parsing locale-independent.
function ns.FormatToPattern(fmt)
	if not fmt then return nil end
	local p = fmt:gsub("%%%d?%$?", "%%") -- strip positional args (%1$s)
	p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	p = p:gsub("%%s", "(.+)")
	p = p:gsub("%%d", "(%%d+)")
	return "^" .. p .. "$"
end

function ns.Abbrev(n)
	if not n then return "" end
	if not ns.db or not ns.db.abbreviate then return tostring(n) end
	local a = math.abs(n)
	if a >= 1e6 then return string.format("%.1fm", n / 1e6)
	elseif a >= 1e4 then return string.format("%.1fk", n / 1e3) end
	return tostring(n)
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
G:On("ADDON_LOADED", function(_, name)
	if name ~= ADDON then return end
	GloamingDB = merge(GloamingDB or {}, ns.defaults)
	ns.db = GloamingDB
	G:Fire("GLOAMING_DB_READY")
end)

G:On("PLAYER_LOGIN", function()
	ns.playerGUID = UnitGUID("player")
	ns.playerName = UnitName("player")
	if ns.db.hideBlizzard then SetCVar("enableCombatText", "0") end
	G:Fire("GLOAMING_READY")
end)
