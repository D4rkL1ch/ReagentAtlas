local addonName, ns = ...

-- Other uses of an item besides profession recipes and class spells: quests
-- that take it (Darkmoon Faire turn-ins, Dire Maul librams, Ahn'Qiraj war
-- effort) and items whose use takes it (Darkmoon card decks, Waylaid
-- Supplies). Data: ns.UseQuests and ns.ItemUses in Data/Uses.lua.
local Uses = ns:RegisterModule("Uses", {})

Uses.KIND_MAKES = 1   -- combining makes the target item
Uses.KIND_USED_BY = 2 -- the target item's use takes this item

local SIDE_NAMES = { A = "Alliance", H = "Horde" }

local cache = {}

function Uses:Has(itemID)
	return itemID ~= nil and ns.ItemUses ~= nil and ns.ItemUses[itemID] ~= nil
end

-- The player's side as "A" / "H", or "" when unknown.
local function PlayerSide()
	return (UnitFactionGroup and UnitFactionGroup("player") or ""):sub(1, 1)
end

-- Quest groups by activity, then item combines:
--   { label, quests = { name, ... }, repeatable, fac, side, classes }
--   { itemID, count, kind }
-- Groups come repeatable first, then by how many quests, then by name. Built
-- once per item; the data is static.
local function Build(itemID)
	local entry = ns.ItemUses[itemID]
	local groups, byLabel = {}, {}
	for _, questID in ipairs(entry.q or {}) do
		local quest = ns.UseQuests and ns.UseQuests[questID]
		if quest then
			local label = quest[2]
			local group = byLabel[label]
			if not group then
				group = { label = label, quests = {}, names = {}, count = 0, sides = {}, allClassed = true, classes = {} }
				byLabel[label] = group
				groups[#groups + 1] = group
			end
			group.count = group.count + 1
			if not group.names[quest[1]] then
				group.names[quest[1]] = true
				group.quests[#group.quests + 1] = quest[1]
			end
			group.repeatable = group.repeatable or quest.r == true
			group.fac = group.fac or quest.fac
			group.sides[quest.side or ""] = true
			if quest.cls then
				for _, class in ipairs(quest.cls) do group.classes[class] = true end
			else
				group.allClassed = false
			end
		end
	end
	for _, group in ipairs(groups) do
		-- One side only when every quest of the activity is for that side.
		group.side = nil
		if not group.sides[""] and not (group.sides.A and group.sides.H) then
			group.side = group.sides.A and "A" or (group.sides.H and "H" or nil)
		end
		group.sides, group.names = nil, nil
		if group.allClassed then
			local list = {}
			for class in pairs(group.classes) do list[#list + 1] = class end
			table.sort(list)
			group.classes = list
		else
			group.classes = nil
		end
		group.allClassed = nil
	end
	table.sort(groups, function(a, b)
		if (a.repeatable or false) ~= (b.repeatable or false) then return a.repeatable == true end
		if a.count ~= b.count then return a.count > b.count end
		return a.label < b.label
	end)
	local combines = {}
	for _, use in ipairs(entry.c or {}) do
		combines[#combines + 1] = { itemID = use[1], count = use[2], kind = use[3] }
	end
	return { groups = groups, combines = combines }
end

-- Quest groups and item combines for an item, or nil when it has neither.
-- Treat the result as read-only.
function Uses:Get(itemID)
	if not self:Has(itemID) then return nil end
	local uses = cache[itemID]
	if not uses then
		uses = Build(itemID)
		cache[itemID] = uses
	end
	if #uses.groups == 0 and #uses.combines == 0 then return nil end
	return uses
end

-- Name of a combine's target item; nil until the client has it cached.
function Uses:GetTargetName(itemID)
	return ns.Browser and ns.Browser.GetItemName and ns.Browser:GetItemName(itemID) or nil
end

-- "Makes Dunes Deck" / "Used by Waylaid Supplies: Mithril Coifs".
function Uses:FormatCombine(combine)
	local name = self:GetTargetName(combine.itemID) or ("Item #" .. combine.itemID)
	return (combine.kind == self.KIND_MAKES and "Makes " or "Used by ") .. name
end

-- Activity labels then combine targets, for one-line summaries:
-- "Dire Maul, Darkmoon Faire +2". nil when the item has no other uses.
function Uses:GetSummaryText(itemID, max)
	local uses = self:Get(itemID)
	if not uses then return nil end
	local labels = {}
	for _, group in ipairs(uses.groups) do labels[#labels + 1] = group.label end
	for _, combine in ipairs(uses.combines) do
		labels[#labels + 1] = self:GetTargetName(combine.itemID) or ("Item #" .. combine.itemID)
	end
	max = max or #labels
	if #labels <= max then return table.concat(labels, ", ") end
	local shown = {}
	for i = 1, max do shown[i] = labels[i] end
	return table.concat(shown, ", ") .. (" +%d"):format(#labels - max)
end

-- Tags for a quest group: "repeatable · Shen'dralar · Horde". The player's
-- own side isn't named. Classes are left to the caller (they're colored).
function Uses:GetTags(group)
	local tags = {}
	if group.repeatable then tags[#tags + 1] = "repeatable" end
	if group.fac then tags[#tags + 1] = group.fac end
	if group.side and group.side ~= PlayerSide() then tags[#tags + 1] = SIDE_NAMES[group.side] end
	return tags
end

-- True if a repeatable quest takes the item and one of the given classes
-- (a set of class tokens) can do it: a reason to keep it even when no
-- profession uses it.
function Uses:HasRepeatableUse(itemID, classes)
	if not self:Has(itemID) then return false end
	for _, questID in ipairs(ns.ItemUses[itemID].q or {}) do
		local quest = ns.UseQuests and ns.UseQuests[questID]
		if quest and quest.r then
			if not quest.cls then return true end
			for _, class in ipairs(quest.cls) do
				if classes[class] then return true end
			end
		end
	end
	return false
end
