-- WoW Forever only: snapshots of the action bars per character and spec group
-- (spells by ID, so the same rank; macros by name; items by ID). Bars are saved
-- a few seconds after they change, except straight after login/reload or a spec
-- switch: then Luna first compares the bars with the newest snapshot and, if
-- saved slots are now empty, asks whether to put them back. It never restores
-- on its own. Placing actions only works out of combat with an empty cursor.
-- Settings: UIThingsDB.barSaver (enabled, characters[GUID][group] = snapshots).
local _, addon = ...
if not (addon.Client and addon.Client.isForever) then return end
local Saver = {}
addon.BarSaver = Saver

local SLOTS, KEEP, MERGE, SETTLE, DEBOUNCE = 180, 5, 600, 8, 5
local settling, prompting, checkAfterCombat = true, false, false
local generation = 0

local function Changed() if Saver.onChanged then Saver.onChanged() end end
local function Say(text) print("|cff59e6c2Luna|r: " .. text) end
local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function DB()
    if type(UIThingsDB) ~= "table" then return nil end
    UIThingsDB.barSaver = type(UIThingsDB.barSaver) == "table" and UIThingsDB.barSaver or {}
    return UIThingsDB.barSaver
end
function Saver.Enabled()
    local db = DB()
    return db ~= nil and db.enabled ~= false
end
function Saver.SetEnabled(on)
    local db = DB()
    if db then db.enabled = on and true or false end
end

function Saver.Group()
    local group = Try(C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup)
        or Try(GetActiveSpecGroup) or Try(GetActiveTalentGroup)
    return tonumber(group) or 1
end

-- Newest first.
function Saver.Snapshots(group)
    local db = DB()
    local guid = UnitGUID("player")
    if not db or not guid then return {} end
    db.characters = type(db.characters) == "table" and db.characters or {}
    local char = type(db.characters[guid]) == "table" and db.characters[guid] or {}
    db.characters[guid] = char
    group = group or Saver.Group()
    char[group] = type(char[group]) == "table" and char[group] or {}
    return char[group]
end

-- Slots ----------------------------------------------------------------------
local function ReadSlot(slot)
    if not Try(HasAction, slot) then return nil end
    local kind, id, sub = GetActionInfo(slot)
    if kind == "macro" then
        local name = Try(GetActionText, slot)
        return name and { kind = "macro", name = name } or nil
    elseif kind and id then
        return { kind = kind, id = id, sub = sub }
    end
end
local function Same(a, b)
    if not a or not b then return a == b end
    if a.kind ~= b.kind then return false end
    if a.kind == "macro" then return a.name == b.name end
    return a.id == b.id
end

function Saver.Label(entry)
    if entry.kind == "macro" then return "macro " .. entry.name end
    if entry.kind == "spell" then
        local name = Try(C_Spell and C_Spell.GetSpellName, entry.id) or Try(GetSpellInfo, entry.id)
        local rank = Try(C_Spell and C_Spell.GetSpellSubtext, entry.id) or Try(GetSpellSubtext, entry.id)
        if name then return (type(rank) == "string" and rank ~= "") and (name .. " (" .. rank .. ")") or name end
    elseif entry.kind == "item" then
        local name = Try(C_Item and C_Item.GetItemNameByID, entry.id) or Try(GetItemInfo, entry.id)
        if name then return name end
    end
    return entry.kind .. " " .. tostring(entry.id)
end

local function Capture()
    local slots, count = {}, 0
    for slot = 1, SLOTS do
        local entry = ReadSlot(slot)
        if entry then slots[slot], count = entry, count + 1 end
    end
    return slots, count
end

-- empty = saved slots that are empty now; changed = saved slots holding
-- something else; extra = empty in the snapshot but filled now.
function Saver.Compare(snap)
    local empty, changed, extra = {}, {}, {}
    for slot = 1, SLOTS do
        local want, have = snap.slots[slot], ReadSlot(slot)
        if want and not have then empty[#empty + 1] = slot
        elseif want and not Same(want, have) then changed[#changed + 1] = slot
        elseif have and not want then extra[#extra + 1] = slot end
    end
    return empty, changed, extra
end

-- manual: always a new snapshot. Automatic saves replace the newest automatic
-- one when it is under ten minutes old, so a session of tweaks keeps one entry
-- and older snapshots stay to go back to.
function Saver.Save(manual)
    local list = Saver.Snapshots()
    local slots, count = Capture()
    local newest = list[1]
    if not manual and count == 0 then return nil end
    if newest then
        local same = true
        for slot = 1, SLOTS do
            if not Same(newest.slots[slot], slots[slot]) then same = false break end
        end
        if same and not manual then return newest end
    end
    local snap = { time = time(), slots = slots, count = count, manual = manual or nil }
    if not manual and newest and not newest.manual and time() - (newest.time or 0) < MERGE then
        list[1] = snap
    else
        table.insert(list, 1, snap)
    end
    while #list > KEEP do table.remove(list) end
    Changed()
    return snap
end

local function Pickup(entry)
    if entry.kind == "spell" then
        Try(PickupSpell, entry.id)
    elseif entry.kind == "macro" then
        local index = Try(GetMacroIndexByName, entry.name)
        if type(index) == "number" and index > 0 then Try(PickupMacro, index) end
    elseif entry.kind == "item" then
        Try(PickupItem, entry.id)
    end
    return GetCursorInfo() ~= nil
end

-- full = make the bars match the snapshot (also replaces and clears slots);
-- otherwise only empty slots are filled. Returns ok, message.
function Saver.Restore(snap, full)
    if InCombatLockdown() then return false, "Can't change action bars in combat." end
    if GetCursorInfo() then return false, "Put down what's on your cursor first." end
    local placed, cleared, failed = 0, 0, {}
    for slot = 1, SLOTS do
        local want, have = snap.slots[slot], ReadSlot(slot)
        if want and not Same(want, have) and (full or not have) then
            if Pickup(want) then
                PlaceAction(slot)
                ClearCursor()
            end
            if Same(want, ReadSlot(slot)) then placed = placed + 1 else failed[#failed + 1] = Saver.Label(want) end
            ClearCursor()
        elseif full and have and not want then
            PickupAction(slot)
            ClearCursor()
            cleared = cleared + 1
        end
    end
    local message = string.format("restored %d action bar slot%s", placed, placed == 1 and "" or "s")
        .. (cleared > 0 and string.format(", cleared %d", cleared) or "") .. "."
    if #failed > 0 then
        message = message .. " Couldn't place (not known in this spec, or macro missing): " .. table.concat(failed, ", ")
    end
    Say(message)
    Changed()
    return true, message
end

-- Login, reload and spec switches -------------------------------------------
-- Luna's own dialog, not a StaticPopup: addon-shown StaticPopups taint
-- Blizzard's shared popup list.
local dialog
local function Prompt(count, snap)
    if not dialog then
        local f = CreateFrame("Frame", "LunaBarSaverPrompt", UIParent, "BasicFrameTemplateWithInset")
        f:SetSize(340, 140); f:SetFrameStrata("DIALOG"); f:SetToplevel(true)
        f:SetPoint("TOP", 0, -135); f:EnableMouse(true); f:Hide()
        local title = f:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
        title:SetPoint("TOP", 0, -5); title:SetText("Action Bar Saver")
        f.text = f:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
        f.text:SetPoint("TOPLEFT", 16, -34); f.text:SetPoint("TOPRIGHT", -16, -34)
        local yes = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, f, "UIPanelButtonTemplate"))
        yes:SetSize(90, 24); yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 14); yes:SetText("Restore")
        local no = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, f, "UIPanelButtonTemplate"))
        no:SetSize(90, 24); no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 14); no:SetText("Ignore")
        yes:SetScript("OnClick", function()
            f.answered = true
            f:Hide()
            prompting, settling = false, false
            if not Saver.Restore(f.snap, false) then checkAfterCombat = true end
        end)
        -- Ignore, Escape or closing: keep the current bars and save them.
        f:SetScript("OnHide", function()
            if f.answered then return end
            prompting, settling = false, false
            Saver.Save(false)
        end)
        no:SetScript("OnClick", function() f:Hide() end)
        tinsert(UISpecialFrames, "LunaBarSaverPrompt")
        dialog = f
    end
    dialog.snap, dialog.answered = snap, false
    dialog.text:SetText(string.format("%d action bar slot%s saved for this spec %s now empty.\n\nPut them back?",
        count, count == 1 and "" or "s", count == 1 and "is" or "are"))
    dialog:Show()
end
Saver.Prompt = Prompt

local function Check()
    if not Saver.Enabled() then settling = false return end
    if InCombatLockdown() then checkAfterCombat = true return end
    local snap = Saver.Snapshots()[1]
    local empty = snap and Saver.Compare(snap) or {}
    if #empty == 0 then
        settling = false
        Saver.Save(false)
        return
    end
    prompting = true
    local names = {}
    for i = 1, math.min(#empty, 10) do names[i] = Saver.Label(snap.slots[empty[i]]) end
    Say("empty action bar slots that were saved: " .. table.concat(names, ", ") .. (#empty > 10 and ", ..." or ""))
    Prompt(#empty, snap)
end

-- Bars change in bursts while they load; wait for them to settle.
local function Begin()
    settling = true
    generation = generation + 1
    local mine = generation
    C_Timer.After(SETTLE, function() if mine == generation then Check() end end)
end

local function QueueSave()
    if not Saver.Enabled() or settling or prompting then return end
    generation = generation + 1
    local mine, group = generation, Saver.Group()
    C_Timer.After(DEBOUNCE, function()
        if mine ~= generation or settling or prompting or group ~= Saver.Group() then return end
        Saver.Save(false)
    end)
end

local function Valid(event)
    return not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event)
end
local bus = addon.EventBus
bus.Register("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
    if isLogin or isReload then Begin() end
end, "BarSaver")
for _, event in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED" }) do
    if Valid(event) then
        bus.Register(event, function(_, unit)
            if unit == nil or unit == "player" or type(unit) == "number" then Begin() end
        end, "BarSaver")
    end
end
if Valid("ACTIONBAR_SLOT_CHANGED") then bus.Register("ACTIONBAR_SLOT_CHANGED", QueueSave, "BarSaver") end
bus.Register("PLAYER_REGEN_ENABLED", function()
    if checkAfterCombat then
        checkAfterCombat = false
        Check()
    end
end, "BarSaver")

LunaUITweaksAPI.RegisterConfigPanel("barSaver", "Action Bar Saver", "Interface\\Icons\\INV_Misc_Note_01", function(...)
    addon.ConfigSetup.BarSaver(...)
end)
