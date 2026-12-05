-- Blocked actions: every ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN the game
-- reports against Luna (main addon or a LunaUITweaks_* companion), with a count
-- and first/last time, so taint shows up without BugGrabber. One chat line the
-- first time each one appears in a session; `/luit blocked` lists them,
-- `/luit blocked clear` empties the list. Saved in UIThingsDB.blockedActions
-- (newest 50).
local addonName, addon = ...
local Blocked = {}
addon.BlockedActions = Blocked

local MAX = 50
local announced = {}

local function Ours(name)
    return type(name) == "string" and (name == addonName or name:find("^LunaUITweaks") ~= nil)
end

local function List()
    if not UIThingsDB then return nil end
    UIThingsDB.blockedActions = type(UIThingsDB.blockedActions) == "table" and UIThingsDB.blockedActions or {}
    return UIThingsDB.blockedActions
end

-- Newest first; the config page (Addon Versions) lists these too and sets
-- Blocked.onChanged to refresh while it is open.
function Blocked.Entries() return List() or {} end
local function Changed() if Blocked.onChanged then Blocked.onChanged() end end
function Blocked.Clear()
    local list = List()
    if list then wipe(list) end
    wipe(announced)
    Changed()
end

function Blocked.Record(event, who, func)
    if not Ours(who) then return end
    local list = List()
    if not list then return end
    local kind = event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked"
    local key = kind .. "|" .. who .. "|" .. tostring(func)
    local now = date("%Y-%m-%d %H:%M:%S")
    local entry
    for i, e in ipairs(list) do
        if e.key == key then
            entry = table.remove(list, i)
            break
        end
    end
    entry = entry or { key = key, kind = kind, addon = who, func = tostring(func), count = 0, first = now }
    entry.count = entry.count + 1
    entry.last = now
    entry.combat = InCombatLockdown() or nil
    table.insert(list, 1, entry)
    while #list > MAX do table.remove(list) end
    Changed()
    if not announced[key] then
        announced[key] = true
        print(string.format("|cff59e6c2Luna|r: %s action %s by %s (%s). |cffaaaaaa/luit blocked to list.|r",
            kind, entry.func, who, entry.combat and "in combat" or "out of combat"))
    end
end

function Blocked.Print(arg)
    local list = List()
    if not list then return end
    if arg == "clear" then
        Blocked.Clear()
        print("|cff59e6c2Luna|r: blocked-action list cleared.")
        return
    end
    if #list == 0 then
        print("|cff59e6c2Luna|r: no blocked actions recorded.")
        return
    end
    print("|cff59e6c2Luna|r: blocked actions, newest first (/luit blocked clear to empty):")
    for _, e in ipairs(list) do
        print(string.format("  %s x%d  %s  %s  |cffaaaaaa(first %s, last %s%s)|r",
            e.kind, e.count, e.func, e.addon, e.first or "?", e.last or "?", e.combat and ", in combat" or ""))
    end
end

addon.EventBus.Register("ADDON_ACTION_BLOCKED", function(event, who, func) Blocked.Record(event, who, func) end, "BlockedActions")
addon.EventBus.Register("ADDON_ACTION_FORBIDDEN", function(event, who, func) Blocked.Record(event, who, func) end, "BlockedActions")

-- Taint log reminder: a small red note at the top of the screen while the
-- taintLog console variable is on (it slows the game and grows Logs/taint.log).
local noteFrame
local function TaintLogOn()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local value = get and get("taintLog")
    return value ~= nil and value ~= "0" and value ~= 0
end
function Blocked.UpdateTaintNote()
    local on = TaintLogOn()
    if not on and not noteFrame then return end
    if not noteFrame then
        noteFrame = CreateFrame("Frame", nil, UIParent)
        noteFrame:SetSize(200, 16)
        noteFrame:SetPoint("TOP", UIParent, "TOP", 0, -34)
        noteFrame:SetFrameStrata("HIGH")
        local text = noteFrame:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
        text:SetPoint("CENTER")
        text:SetText("|cffff5555TAINT LOG ON|r  |cff999999/console taintLog 0|r")
        noteFrame:SetWidth(text:GetStringWidth() + 8)
    end
    noteFrame:SetShown(on)
end
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "CVAR_UPDATE", "PLAYER_REGEN_ENABLED" }) do
    if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
        addon.EventBus.Register(event, Blocked.UpdateTaintNote, "BlockedActions")
    end
end
