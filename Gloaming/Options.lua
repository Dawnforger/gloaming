-- Gloaming: options window (/gloam). Plain 3.3.5 templates, no libraries.
-- Tabs: General, Events, Areas, Twilight, Stats.

local _, ns = ...
local G = ns.G

local frame
local pages, tabs = {}, {}
local uid = 0
local function name(prefix) uid = uid + 1; return "GloamingOpt" .. prefix .. uid end

local function commas(n)
	local s = tostring(math.floor((n or 0) + 0.5))
	local k
	repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
	return s
end
ns.Commas = commas

local function sortedAreas()
	local t = {}
	for k in pairs(ns.db.areas) do t[#t + 1] = k end
	table.sort(t)
	return t
end

---------------------------------------------------------------------------
-- Widget helpers. Every control gets :refresh() to pull values from the db.
---------------------------------------------------------------------------
local function track(page, c) page.controls[#page.controls + 1] = c; return c end

local function label(parent, text, x, y, font)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
	fs:SetPoint("TOPLEFT", x, y)
	fs:SetJustifyH("LEFT")
	fs:SetText(text)
	return fs
end

local function check(page, text, x, y, get, set)
	local cb = CreateFrame("CheckButton", name("Check"), page, "UICheckButtonTemplate")
	cb:SetPoint("TOPLEFT", x, y)
	cb:SetWidth(26); cb:SetHeight(26)
	_G[cb:GetName() .. "Text"]:SetText(text)
	cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
	cb.refresh = function() cb:SetChecked(get() and true or false) end
	return track(page, cb)
end

local function slider(page, text, x, y, lo, hi, step, fmt, get, set)
	local n = name("Slider")
	local s = CreateFrame("Slider", n, page, "OptionsSliderTemplate")
	s:SetPoint("TOPLEFT", x, y)
	s:SetWidth(220)
	s:SetMinMaxValues(lo, hi)
	s:SetValueStep(step)
	_G[n .. "Low"]:SetText(string.format(fmt, lo))
	_G[n .. "High"]:SetText(string.format(fmt, hi))
	local function show(v) _G[n .. "Text"]:SetText(text .. ": " .. string.format(fmt, v)) end
	s:SetScript("OnValueChanged", function(self, v)
		v = math.floor(v / step + 0.5) * step
		show(v)
		if not s.loading then set(v) end
	end)
	s.refresh = function() s.loading = true; s:SetValue(get()); show(get()); s.loading = false end
	return track(page, s)
end

local function button(parent, text, w, x, y, onClick)
	local b = CreateFrame("Button", name("Button"), parent, "UIPanelButtonTemplate")
	b:SetWidth(w); b:SetHeight(22)
	b:SetPoint("TOPLEFT", x, y)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

-- Click to step through values (right-click steps back).
local function cycle(parent, w, x, y, values, get, set, labelFn)
	local b = button(parent, "", w, x, y, nil)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.refresh = function() local v = get(); b:SetText(labelFn and labelFn(v) or tostring(v)) end
	b:SetScript("OnClick", function(self, mouse)
		local list = type(values) == "function" and values() or values
		local cur, idx = get(), 1
		for i, v in ipairs(list) do if v == cur then idx = i end end
		idx = idx + (mouse == "RightButton" and -1 or 1)
		if idx > #list then idx = 1 elseif idx < 1 then idx = #list end
		set(list[idx])
		b.refresh()
	end)
	return b
end

local function editbox(parent, w, x, y)
	local e = CreateFrame("EditBox", name("Edit"), parent, "InputBoxTemplate")
	e:SetAutoFocus(false)
	e:SetWidth(w); e:SetHeight(20)
	e:SetPoint("TOPLEFT", x, y)
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	return e
end

local function pickColor(c, onChange)
	ColorPickerFrame:Hide()
	ColorPickerFrame.hasOpacity = false
	ColorPickerFrame.opacityFunc = nil
	ColorPickerFrame.previousValues = { c[1], c[2], c[3] }
	ColorPickerFrame.func = function() local r, g, b = ColorPickerFrame:GetColorRGB(); onChange(r, g, b) end
	ColorPickerFrame.cancelFunc = function(prev) prev = prev or ColorPickerFrame.previousValues; onChange(prev[1], prev[2], prev[3]) end
	ColorPickerFrame:SetColorRGB(c[1], c[2], c[3])
	ColorPickerFrame:Show()
end

local function swatch(parent, size)
	local b = CreateFrame("Button", nil, parent)
	b:SetWidth(size); b:SetHeight(size)
	local border = b:CreateTexture(nil, "BACKGROUND")
	border:SetAllPoints(b)
	border:SetTexture(0, 0, 0, 1)
	b.tex = b:CreateTexture(nil, "ARTWORK")
	b.tex:SetPoint("TOPLEFT", 1, -1); b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
	return b
end

-- Generic scrolling list built on FauxScrollFrame.
--   build(row) creates the row's widgets once; fill(row, item) shows an item.
local function scrollList(parent, x, y, w, rows, rowH, getItems, build, fill)
	local n = name("Scroll")
	local sf = CreateFrame("ScrollFrame", n, parent, "FauxScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", x, y)
	sf:SetWidth(w - 26); sf:SetHeight(rows * rowH)
	local bg = parent:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", sf, "TOPLEFT", -4, 4)
	bg:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 26, -4)
	bg:SetTexture(0, 0, 0, 0.35)
	sf.rows = {}
	for i = 1, rows do
		local r = CreateFrame("Frame", nil, parent)
		r:SetWidth(w - 26); r:SetHeight(rowH)
		r:SetPoint("TOPLEFT", sf, "TOPLEFT", 0, -(i - 1) * rowH)
		if i % 2 == 0 then
			local z = r:CreateTexture(nil, "BACKGROUND")
			z:SetAllPoints(r); z:SetTexture(1, 1, 1, 0.04)
		end
		build(r)
		sf.rows[i] = r
	end
	function sf.update()
		local items = getItems()
		FauxScrollFrame_Update(sf, #items, rows, rowH)
		local off = FauxScrollFrame_GetOffset(sf)
		for i = 1, rows do
			local item = items[i + off]
			local r = sf.rows[i]
			if item then fill(r, item); r:Show() else r:Hide() end
		end
	end
	sf:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, rowH, sf.update)
	end)
	sf.refresh = sf.update
	return sf
end

StaticPopupDialogs["GLOAMING_CONFIRM"] = {
	text = "%s", button1 = YES or "Yes", button2 = NO or "No",
	OnAccept = function(self, data) if data then data() end end,
	timeout = 0, whileDead = 1, hideOnEscape = 1,
}
local function confirm(text, fn) StaticPopup_Show("GLOAMING_CONFIRM", text, nil, fn) end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local builders = {}

builders.General = function(p)
	local db = ns.db
	label(p, "Display", 16, -10)
	check(p, "Enable combat text", 16, -30, function() return db.enabled end, function(v) db.enabled = v end)
	check(p, "Hide Blizzard combat text", 16, -56, function() return db.hideBlizzard end,
		function(v) db.hideBlizzard = v; SetCVar("enableCombatText", v and "0" or "1") end)
	check(p, "Spell icons", 16, -82, function() return db.icons end, function(v) db.icons = v end)
	check(p, "Colour damage by spell school", 16, -108, function() return db.schoolColors end, function(v) db.schoolColors = v end)
	check(p, "Abbreviate big numbers (12.3k)", 16, -134, function() return db.abbreviate end, function(v) db.abbreviate = v end)
	check(p, "Show overhealing", 16, -160, function() return db.showOverheal end, function(v) db.showOverheal = v end)
	check(p, "Show average on combined AoE hits", 16, -186, function() return db.mergeAverage end, function(v) db.mergeAverage = v end)
	check(p, "Combine crits into AoE lines", 16, -212, function() return db.mergeCrits end, function(v) db.mergeCrits = v end)

	slider(p, "Font size", 320, -40, 8, 40, 1, "%d", function() return db.fontSize end, function(v) db.fontSize = v end)
	slider(p, "Crit size", 320, -90, 1, 2.5, 0.05, "%.2fx", function() return db.critScale end, function(v) db.critScale = v end)
	slider(p, "AoE combine window", 320, -140, 0, 1, 0.05, "%.2fs", function() return db.mergeWindow end, function(v) db.mergeWindow = v end)
	slider(p, "Low health warning", 320, -190, 0, 0.6, 0.05, "%.2f", function() return db.lowHealth end, function(v) db.lowHealth = v end)
	slider(p, "Low mana warning", 320, -240, 0, 0.6, 0.05, "%.2f", function() return db.lowMana end, function(v) db.lowMana = v end)

	label(p, "Hide numbers below", 16, -246, "GameFontHighlightSmall")
	local minD = editbox(p, 70, 22, -262)
	local minH = editbox(p, 70, 140, -262)
	label(p, "damage", 96, -266, "GameFontHighlightSmall")
	label(p, "healing", 214, -266, "GameFontHighlightSmall")
	minD:SetScript("OnTextChanged", function(self) db.minDamage = tonumber(self:GetText()) or 0 end)
	minH:SetScript("OnTextChanged", function(self) db.minHeal = tonumber(self:GetText()) or 0 end)
	track(p, { refresh = function() minD:SetText(tostring(db.minDamage or 0)); minH:SetText(tostring(db.minHeal or 0)) end })

	button(p, "Test", 100, 16, -310, function() SlashCmdList.GLOAMING("test") end)
	local unlock = button(p, "Unlock areas", 120, 124, -310, nil)
	unlock:SetScript("OnClick", function(self)
		ns.SetUnlocked(not ns.unlocked)
		self:SetText(ns.unlocked and "Lock areas" or "Unlock areas")
	end)
	track(p, { refresh = function() unlock:SetText(ns.unlocked and "Lock areas" or "Unlock areas") end })
end

builders.Events = function(p)
	label(p, "Enabled, event type, scroll area (click / right-click), colour", 16, -10, "GameFontHighlightSmall")
	local list = scrollList(p, 16, -30, 580, 13, 26, function() return ns.typeOrder end,
		function(r)
			r.cb = CreateFrame("CheckButton", name("RowCheck"), r, "UICheckButtonTemplate")
			r.cb:SetWidth(24); r.cb:SetHeight(24)
			r.cb:SetPoint("LEFT", 0, 0)
			r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			r.text:SetPoint("LEFT", 28, 0)
			r.text:SetWidth(280); r.text:SetJustifyH("LEFT")
			r.area = cycle(r, 110, 0, 0, sortedAreas,
				function() return ns.Setting(r.key, "area") end,
				function(v) ns.db.events[r.key] = ns.db.events[r.key] or {}; ns.db.events[r.key].area = v end)
			r.area:ClearAllPoints(); r.area:SetPoint("LEFT", 320, 0)
			r.sw = swatch(r, 18)
			r.sw:SetPoint("LEFT", 450, 0)
			r.cb:SetScript("OnClick", function(self)
				ns.db.events[r.key] = ns.db.events[r.key] or {}
				ns.db.events[r.key].enabled = self:GetChecked() and true or false
			end)
			r.sw:SetScript("OnClick", function()
				pickColor(ns.Setting(r.key, "color") or { 1, 1, 1 }, function(cr, cg, cb)
					ns.db.events[r.key] = ns.db.events[r.key] or {}
					ns.db.events[r.key].color = { cr, cg, cb }
					r.sw.tex:SetTexture(cr, cg, cb)
				end)
			end)
		end,
		function(r, key)
			r.key = key
			local t = ns.types[key]
			r.cb:SetChecked(ns.IsEnabled(key))
			r.text:SetText((t.label or key) .. "  |cff777777" .. key .. "|r")
			r.area.refresh()
			local c = ns.Setting(key, "color") or { 1, 1, 1 }
			r.sw.tex:SetTexture(c[1], c[2], c[3])
		end)
	track(p, list)
end

builders.Areas = function(p)
	local db = ns.db
	local sel = "notify"
	local function cfg() return db.areas[sel] or db.areas.notify end
	local controls = {}

	label(p, "Area", 16, -14)
	local pick = cycle(p, 140, 60, -10, sortedAreas, function() return sel end,
		function(v) sel = v; for _, c in ipairs(controls) do c.refresh() end end)
	track(p, pick)

	label(p, "Style", 16, -50)
	controls[#controls + 1] = track(p, cycle(p, 140, 60, -46, { "up", "down", "arcleft", "arcright", "static" },
		function() return cfg().style end, function(v) cfg().style = v end))
	label(p, "Align", 16, -84)
	controls[#controls + 1] = track(p, cycle(p, 140, 60, -80, { "LEFT", "CENTER", "RIGHT" },
		function() return cfg().align end, function(v) cfg().align = v end))

	controls[#controls + 1] = slider(p, "Width", 320, -20, 50, 800, 10, "%d", function() return cfg().w end, function(v) cfg().w = v; ns.LayoutAreas() end)
	controls[#controls + 1] = slider(p, "Height", 320, -70, 30, 600, 10, "%d", function() return cfg().h end, function(v) cfg().h = v; ns.LayoutAreas() end)
	controls[#controls + 1] = slider(p, "Scroll time", 320, -120, 0.5, 6, 0.1, "%.1fs", function() return cfg().duration end, function(v) cfg().duration = v end)

	local unlock = button(p, "Unlock areas", 140, 16, -130, nil)
	unlock:SetScript("OnClick", function(self)
		ns.SetUnlocked(not ns.unlocked)
		self:SetText(ns.unlocked and "Lock areas" or "Unlock areas")
	end)
	track(p, { refresh = function() unlock:SetText(ns.unlocked and "Lock areas" or "Unlock areas") end })

	label(p, "New area name", 16, -190, "GameFontHighlightSmall")
	local nameBox = editbox(p, 140, 22, -206)
	button(p, "Add", 70, 170, -205, function()
		local n = nameBox:GetText():gsub("%s", "")
		if n == "" then return end
		SlashCmdList.GLOAMING("area add " .. n)
		sel = n; nameBox:SetText("")
		for _, c in ipairs(controls) do c.refresh() end
		pick.refresh()
	end)
	button(p, "Remove selected", 140, 16, -240, function()
		if sel == "notify" then return ns.Print("The notify area can't be removed.") end
		confirm("Remove scroll area '" .. sel .. "'?", function()
			SlashCmdList.GLOAMING("area remove " .. sel)
			sel = "notify"; pick.refresh()
			for _, c in ipairs(controls) do c.refresh() end
		end)
	end)
	label(p, "Drag unlocked areas to move them. Events are routed to areas on the Events tab.", 16, -300, "GameFontHighlightSmall")
end

builders.Twilight = function(p)
	local hot = ns.db.hot
	label(p, "Hour of Twilight bridge", 16, -10)
	check(p, "Only accept server messages from the server / yourself", 16, -30,
		function() return hot.trustedOnly end, function(v) hot.trustedOnly = v end)

	local sniff = button(p, "", 160, 16, -62, function(self) SlashCmdList.GLOAMING("sniff"); self.refresh() end)
	sniff.refresh = function() sniff:SetText(ns.sniff and "Stop sniffer" or "Start sniffer") end
	track(p, sniff)

	label(p, "Message prefixes (comma separated)", 200, -58, "GameFontHighlightSmall")
	local pre = editbox(p, 180, 206, -72)
	pre:SetScript("OnEnterPressed", function(self)
		wipe(hot.prefixes)
		for v in self:GetText():gmatch("[^,%s]+") do hot.prefixes[#hot.prefixes + 1] = v end
		self:ClearFocus()
	end)
	track(p, { refresh = function() pre:SetText(table.concat(hot.prefixes, ", ")) end })

	-- Spell map
	label(p, "Spell routing", 16, -104)
	local function spellItems()
		local t = {}
		for id, key in pairs(hot.spellMap) do t[#t + 1] = { id = id, key = key } end
		table.sort(t, function(a, b) return tonumber(a.id) < tonumber(b.id) end)
		return t
	end
	local spells
	spells = scrollList(p, 16, -124, 290, 6, 22, spellItems,
		function(r)
			r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.text:SetPoint("LEFT", 4, 0); r.text:SetWidth(220); r.text:SetJustifyH("LEFT")
			r.x = button(r, "x", 22, 0, 0, function() hot.spellMap[r.item.id] = nil; spells.update() end)
			r.x:ClearAllPoints(); r.x:SetPoint("RIGHT", 0, 0)
		end,
		function(r, item)
			r.item = item
			local n = GetSpellInfo(tonumber(item.id))
			r.text:SetText(item.id .. " " .. (n or "?") .. " -> " .. item.key)
		end)
	track(p, spells)
	local sid = editbox(p, 60, 22, -270)
	local skey = "TWILIGHT_PROC"
	local keyBtn = cycle(p, 140, 90, -269, function() return ns.typeOrder end, function() return skey end, function(v) skey = v end)
	track(p, keyBtn)
	button(p, "Add", 50, 236, -269, function()
		local id = tonumber(sid:GetText())
		if id then hot.spellMap[id] = skey; sid:SetText(""); spells.update() end
	end)

	-- Resources
	label(p, "Resource watchers", 330, -104)
	local res
	res = scrollList(p, 330, -124, 270, 6, 22, function() return hot.resources end,
		function(r)
			r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.text:SetPoint("LEFT", 4, 0); r.text:SetWidth(200); r.text:SetJustifyH("LEFT")
			r.x = button(r, "x", 22, 0, 0, function()
				for i, v in ipairs(hot.resources) do if v == r.item then table.remove(hot.resources, i) break end end
				ns.RegisterResourceTypes(); res.update()
			end)
			r.x:ClearAllPoints(); r.x:SetPoint("RIGHT", 0, 0)
		end,
		function(r, item)
			r.item = item
			r.text:SetText(string.format("%s (power %d)%s", item.name, item.power, item.loss and ", shows losses" or ""))
		end)
	track(p, res)
	local ridx = editbox(p, 36, 336, -270)
	local rname = editbox(p, 120, 380, -270)
	button(p, "Add", 50, 508, -269, function()
		local i, n = tonumber(ridx:GetText()), rname:GetText()
		if i and n ~= "" then SlashCmdList.GLOAMING("resource add " .. i .. " " .. n); ridx:SetText(""); rname:SetText(""); res.update() end
	end)
	label(p, "index", 338, -292, "GameFontDisableSmall")
	label(p, "name", 382, -292, "GameFontDisableSmall")
end

builders.Stats = function(p)
	local function S() return ns.Stats() end
	local life = label(p, "", 16, -10, "GameFontHighlight")
	local dps = label(p, "", 16, -30, "GameFontHighlight")
	local cur = label(p, "", 16, -50, "GameFontHighlightSmall")

	check(p, "Count pet damage", 330, -6, function() return S().includePet end, function(v) S().includePet = v end)
	check(p, "Announce new bests", 330, -30, function() return S().announce end, function(v) S().announce = v end)

	local sortBy = "best"
	local SORTS = { "best", "name", "recent" }
	local SORT_LABEL = { best = "Sort: best hit", name = "Sort: name", recent = "Sort: most recent" }

	local function items()
		local t = {}
		for k, v in pairs(S().bests) do t[#t + 1] = { key = k, rec = v } end
		if sortBy == "name" then table.sort(t, function(a, b) return a.key < b.key end)
		elseif sortBy == "recent" then table.sort(t, function(a, b) return (a.rec.when or 0) > (b.rec.when or 0) end)
		else table.sort(t, function(a, b) return a.rec.best > b.rec.best end) end
		return t
	end

	label(p, "Attack", 40, -80, "GameFontNormalSmall")
	label(p, "Best hit", 250, -80, "GameFontNormalSmall")
	label(p, "Target", 340, -80, "GameFontNormalSmall")
	label(p, "When", 470, -80, "GameFontNormalSmall")

	local list
	list = scrollList(p, 16, -96, 600, 9, 24, items,
		function(r)
			r.icon = r:CreateTexture(nil, "ARTWORK")
			r.icon:SetWidth(20); r.icon:SetHeight(20)
			r.icon:SetPoint("LEFT", 2, 0)
			r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			local function col(x, w, font)
				local fs = r:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
				fs:SetPoint("LEFT", x, 0); fs:SetWidth(w); fs:SetJustifyH("LEFT")
				return fs
			end
			r.name = col(26, 200, "GameFontHighlight")
			r.best = col(234, 90, "GameFontHighlight")
			r.target = col(324, 125)
			r.when = col(454, 90)
			r.x = button(r, "x", 22, 0, 0, function()
				local key = r.item.key
				confirm("Reset your best hit for " .. key .. "?", function() ns.ResetBest(key); list.update() end)
			end)
			r.x:ClearAllPoints(); r.x:SetPoint("RIGHT", 0, 0)
		end,
		function(r, item)
			r.item = item
			local rec = item.rec
			r.icon:SetTexture(rec.icon or "Interface\\Icons\\INV_Sword_04")
			r.name:SetText(item.key)
			local c = rec.school and ns.SchoolColor(rec.school)
			r.name:SetTextColor(c and c[1] or 1, c and c[2] or 1, c and c[3] or 1)
			r.best:SetText(commas(rec.best) .. (rec.crit and " |cffffd100crit|r" or ""))
			r.target:SetText(rec.target or "")
			r.when:SetText(rec.when and date("%Y-%m-%d", rec.when) or "")
		end)
	track(p, list)

	local sortBtn = cycle(p, 140, 16, -324, SORTS, function() return sortBy end,
		function(v) sortBy = v; list.update() end, function(v) return SORT_LABEL[v] end)
	track(p, sortBtn)
	button(p, "Reset all bests", 130, 166, -324, function()
		confirm("Reset ALL personal best hits for this character?", function() ns.ResetAllBests(); list.update() end)
	end)
	button(p, "Reset best DPS", 130, 306, -324, function()
		confirm("Reset your best 10 second DPS?", function() ns.ResetDPS(); p.refresh() end)
	end)
	button(p, "Reset lifetime", 130, 446, -324, function()
		confirm("Reset lifetime damage dealt?", function() ns.ResetLifetime(); p.refresh() end)
	end)

	local function header()
		local s = S()
		life:SetText(string.format("Lifetime damage: |cffffffff%s|r  (%s hits since %s)",
			commas(s.lifetime), commas(s.hits), s.since and date("%Y-%m-%d", s.since) or "?"))
		local b = s.bestDPS
		if b.value and b.value > 0 then
			dps:SetText(string.format("Best 10s DPS: |cffffd100%s|r  %s%s", commas(b.value),
				b.when and date("%Y-%m-%d %H:%M", b.when) or "", b.zone and (" in " .. b.zone) or ""))
		else
			dps:SetText("Best 10s DPS: |cff888888none yet|r")
		end
		cur:SetText("Current 10s DPS: " .. commas(ns.CurrentDPS()))
	end
	track(p, { refresh = header })

	-- Live-update while the Stats tab is open.
	local acc = 0
	p:SetScript("OnUpdate", function(_, dt)
		acc = acc + dt
		if acc < 0.5 then return end
		acc = 0
		header()
		if ns.statsDirty then ns.statsDirty = false; list.update() end
	end)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local TAB_ORDER = { "General", "Events", "Areas", "Twilight", "Stats" }

local function selectTab(which)
	for _, n in ipairs(TAB_ORDER) do
		local pg = pages[n]
		if n == which then
			pg:Show(); tabs[n]:LockHighlight()
			pg.refresh()
		else
			pg:Hide(); tabs[n]:UnlockHighlight()
		end
	end
	frame.current = which
end

local function build()
	frame = CreateFrame("Frame", "GloamingOptions", UIParent)
	frame:SetWidth(660); frame:SetHeight(460)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	tinsert(UISpecialFrames, "GloamingOptions")

	local hdr = frame:CreateTexture(nil, "ARTWORK")
	hdr:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
	hdr:SetWidth(320); hdr:SetHeight(64)
	hdr:SetPoint("TOP", 0, 12)
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOP", hdr, "TOP", 0, -14)
	title:SetText("Gloaming Combat Text  |cff888888v" .. tostring(G.version) .. "|r")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)

	for i, n in ipairs(TAB_ORDER) do
		local t = button(frame, n, 100, 24 + (i - 1) * 104, -30, function() selectTab(n) end)
		tabs[n] = t
		local pg = CreateFrame("Frame", nil, frame)
		pg:SetPoint("TOPLEFT", 16, -60)
		pg:SetPoint("BOTTOMRIGHT", -16, 16)
		pg.controls = {}
		pg.refresh = function() for _, c in ipairs(pg.controls) do c.refresh() end end
		pg:Hide()
		pages[n] = pg
		builders[n](pg)
	end

	frame:SetScript("OnHide", function() if ns.unlocked then ns.SetUnlocked(false) end end)
end

function ns.OpenOptions(tab)
	if not frame then build() end
	frame:Show()
	selectTab(tab or frame.current or "General")
end

function ns.ToggleOptions(tab)
	if frame and frame:IsShown() and (not tab or frame.current == tab) then frame:Hide() else ns.OpenOptions(tab) end
end

-- Stub in Interface > AddOns that opens the real window.
G:On("GLOAMING_READY", function()
	if not InterfaceOptions_AddCategory then return end
	local panel = CreateFrame("Frame")
	panel.name = "Gloaming"
	local t = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	t:SetPoint("TOPLEFT", 16, -16)
	t:SetText("Gloaming Combat Text")
	local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	b:SetWidth(180); b:SetHeight(24)
	b:SetPoint("TOPLEFT", 16, -50)
	b:SetText("Open options")
	b:SetScript("OnClick", function()
		if InterfaceOptionsFrame then HideUIPanel(InterfaceOptionsFrame) end
		if GameMenuFrame then HideUIPanel(GameMenuFrame) end
		ns.OpenOptions()
	end)
	InterfaceOptions_AddCategory(panel)
end)
