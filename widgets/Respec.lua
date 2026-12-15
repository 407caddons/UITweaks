-- Forever only: two widgets showing how long until your talent respec cost steps down, one for the
-- talent tree ("respecTalents") and one for the classic legacy talents ("respecLegacy").
-- The game gives addons no respec date, so Luna watches the points you have spent and notes the
-- time when that number falls (a reset). Until you respec once with the addon loaded, a widget
-- reads "no respec seen"; `/lunarespec talents|legacy <days ago>` enters an earlier one by hand.
-- The cost is assumed to step down once per `stepDays` (default 7) after the last respec.
-- Data: UIThingsDB.widgets.<key>.characters[GUID] = respec time (never exported).
local addonName, addonTable = ...
if not (addonTable.Client and addonTable.Client.isForever) then return end
local Widgets = addonTable.Widgets
local Public = addonTable.Secret.IsPublic
local DAY = 86400

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok and Public(value) then return value end
end

local function Group()
    local S = C_SpecializationInfo
    return Call(S and S.GetActiveSpecGroup) or Call(GetActiveSpecGroup) or Call(GetActiveTalentGroup) or 1
end

-- Points spent in the legacy (classic) trees, or nil when that API gives nothing.
local function LegacySpent()
    local tabs = Call(GetNumTalentTabs)
    if type(tabs) ~= "number" or tabs < 1 then return nil end
    local total = 0
    for tab = 1, tabs do
        local count = Call(GetNumTalents, tab)
        if type(count) ~= "number" then return nil end
        for i = 1, count do
            local ok, _, _, _, _, rank = pcall(GetTalentInfo, tab, i)
            if not ok or not Public(rank) then return nil end
            if type(rank) == "number" then total = total + rank end
        end
    end
    return total, "legacy" .. Group()
end

-- Points spent in the active talent tree (trait currencies), or nil when unavailable.
local function TreeSpent()
    local talents, traits = C_ClassTalents, C_Traits
    if not (talents and talents.GetActiveConfigID and traits and traits.GetConfigInfo and traits.GetTreeCurrencyInfo) then return nil end
    local configID = Call(talents.GetActiveConfigID)
    -- Points picked or un-picked in the talent window but not yet committed already change "spent":
    -- reading then would log a respec for an edit that may be cancelled.
    if configID and Call(traits.ConfigHasStagedChanges, configID) then return nil end
    local config = configID and Call(traits.GetConfigInfo, configID)
    if type(config) ~= "table" or type(config.treeIDs) ~= "table" then return nil end
    local total, found = 0, false
    for _, treeID in ipairs(config.treeIDs) do
        local currencies = Call(traits.GetTreeCurrencyInfo, configID, treeID, false)
        for _, currency in ipairs(type(currencies) == "table" and currencies or {}) do
            local spent = type(currency) == "table" and currency.spent
            if Public(spent) and type(spent) == "number" then total, found = total + spent, true end
        end
    end
    if not found then return nil end
    return total, "tree" .. Group() .. ":" .. tostring(configID)
end

local KINDS = {
    { key = "respecTalents", name = "Talents", arg = "talents", spent = TreeSpent },
    { key = "respecLegacy", name = "Legacy talents", arg = "legacy", spent = LegacySpent },
}

local function Duration(seconds)
    seconds = math.max(0, math.floor(seconds))
    local d, h, m = math.floor(seconds / DAY), math.floor(seconds % DAY / 3600), math.floor(seconds % 3600 / 60)
    if d > 0 then return string.format("%dd %dh", d, h) end
    if h > 0 then return string.format("%dh %dm", h, m) end
    return string.format("%dm", m)
end

local function Settings(kind)
    local db = UIThingsDB and UIThingsDB.widgets and UIThingsDB.widgets[kind.key]
    if not db then return nil end
    db.characters = type(db.characters) == "table" and db.characters or {}
    return db
end

local function RespecTime(kind)
    local db, guid = Settings(kind), UnitGUID("player")
    local at = db and guid and db.characters[guid]
    return type(at) == "number" and at or nil, db
end

function Widgets.RespecStepDays(kind)
    local db = Settings(kind)
    return (db and type(db.stepDays) == "number" and db.stepDays > 0 and db.stepDays) or 7
end

-- Seconds until the next step down (and steps so far); nil without a respec date.
function Widgets.RespecStatus(kind, now)
    local at, db = RespecTime(kind)
    if not at then return nil end
    local step = (type(db.stepDays) == "number" and db.stepDays > 0 and db.stepDays or 7) * DAY
    local elapsed = math.max(0, (now or time()) - at)
    return step - elapsed % step, math.floor(elapsed / step), elapsed, at
end

local baselines = {}
local function Watch(kind)
    local spent, key = kind.spent()
    if not spent then return end
    local id = kind.key .. key
    local before = baselines[id]
    baselines[id] = spent
    if before and spent < before then
        local db, guid = Settings(kind), UnitGUID("player")
        if db and guid then db.characters[guid] = time() end
        print(string.format("|cff59e6c2Luna|r: %s respec noted; the cost timer starts now.", kind.name:lower()))
    end
end

local queued
local function Check()
    if queued then return end
    queued = true
    C_Timer.After(0.5, function()
        queued = false
        for _, kind in ipairs(KINDS) do Watch(kind) end
    end)
end

local bus = addonTable.EventBus
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE",
        "TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED", "SPELLS_CHANGED" }) do
    if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
        bus.Register(event, Check, "W:Respec")
    end
end

table.insert(Widgets.moduleInits, function()
    for _, kind in ipairs(KINDS) do
        local frame = Widgets.CreateWidgetFrame("Respec" .. kind.name:gsub("%s.*", ""), kind.key)
        frame:SetScript("OnEnter", function(self)
            if not UIThingsDB.widgets.locked then return end
            if not Widgets.SmartAnchorTooltip(self) then return end
            GameTooltip:SetText("Respec cost: " .. kind.name, 1, .82, 0)
            local untilStep, steps, elapsed, at = Widgets.RespecStatus(kind)
            if untilStep then
                GameTooltip:AddDoubleLine("Last respec:", date("%Y-%m-%d %H:%M", at), 1, 1, 1, .4, .8, 1)
                GameTooltip:AddDoubleLine("Since then:", Duration(elapsed), 1, 1, 1, .4, .8, 1)
                GameTooltip:AddDoubleLine("Cost steps down in:", Duration(untilStep), 1, 1, 1, .4, 1, .4)
                GameTooltip:AddDoubleLine("Steps down so far:", tostring(steps), 1, 1, 1, .4, .8, 1)
                local days = Widgets.RespecStepDays(kind)
                GameTooltip:AddLine(string.format("Assumed rule, not confirmed: the cost steps down every %s days. /lunarespec step <days> changes it.", tostring(days)), .6, .6, .6, true)
            else
                GameTooltip:AddLine("No respec seen yet. Luna notes the time when the points you have spent drop.", .8, .8, .8, true)
                GameTooltip:AddLine("/lunarespec " .. kind.arg .. " <days ago> enters an earlier one.", .6, .6, .6, true)
            end
            GameTooltip:Show()
        end)
        frame:SetScript("OnLeave", GameTooltip_Hide)
        frame.UpdateContent = function(self)
            local untilStep = Widgets.RespecStatus(kind)
            local label = kind.key == "respecLegacy" and "Legacy respec" or "Respec"
            self.text:SetText(untilStep and string.format("%s: %s", label, Duration(untilStep)) or (label .. ": -"))
        end
    end
end)

SLASH_LUNARESPEC1 = "/lunarespec"
SlashCmdList["LUNARESPEC"] = function(msg)
    local which, days = (msg or ""):lower():match("^%s*(%a+)%s*(%d*%.?%d*)")
    if which == "step" then
        local n = tonumber(days)
        if not n or n <= 0 then
            print("|cff59e6c2Luna|r: /lunarespec step <days>: days between cost step downs (now " .. Widgets.RespecStepDays(KINDS[1]) .. ").")
            return
        end
        for _, kind in ipairs(KINDS) do
            local db = Settings(kind)
            if db then db.stepDays = n end
        end
        print("|cff59e6c2Luna|r: respec cost step set to " .. days .. " days.")
        return
    end
    for _, kind in ipairs(KINDS) do
        if kind.arg == which then
            local db, guid = Settings(kind), UnitGUID("player")
            if not (db and guid) then return end
            local n = tonumber(days)
            if not n then
                print("|cff59e6c2Luna|r: /lunarespec " .. kind.arg .. " <days ago>")
                return
            end
            db.characters[guid] = time() - n * DAY
            print(string.format("|cff59e6c2Luna|r: %s respec set to %s days ago.", kind.name:lower(), days))
            return
        end
    end
    print("|cff59e6c2Luna|r: /lunarespec talents <days ago>, /lunarespec legacy <days ago> or /lunarespec step <days>")
end
