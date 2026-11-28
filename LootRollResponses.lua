local _, addon = ...
-- Who has picked Need / Greed / Pass, on a strip beside each of Blizzard's group
-- loot roll windows (GroupLootFrame1-4), so the loot chat need not be read.
--   * C_LootHistory (Retail and Forever), which Blizzard fills in as players
--     choose (exact, including who is still deciding).
--   * When that has nothing: Blizzard's own loot chat lines
--     ("Bo has selected Greed for: [Sword]"), matched with patterns built from the
--     client's format strings (any language). "Waiting" is then the group size
--     minus the responses so far.
-- Party: names in class colours. Raid (more than 5): counts, names on hover.
-- The strip is Luna's own frame, a child of the roll window (so it hides with it);
-- only OnShow post-hooks are installed on Blizzard's frames, nothing is replaced.
local Responses = {}
addon.LootRollResponses = Responses

local function Enabled()
    return UIThingsDB and UIThingsDB.loot and UIThingsDB.loot.rollResponses ~= false
end
local function Public(value) return not (issecretvalue and issecretvalue(value)) end
local function ItemID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end
local function ItemKey(link) return ItemID(link) or link end

-- Choices in display order.
local CHOICES = {
    {key = "need", label = "Need", icon = "|TInterface\\Buttons\\UI-GroupLoot-Dice-Up:16:16|t"},
    {key = "transmog", label = "Transmog", icon = "|A:lootroll-toast-icon-transmog-up:16:16|a"},
    {key = "greed", label = "Greed", icon = "|TInterface\\Buttons\\UI-GroupLoot-Coin-Up:16:16|t"},
    {key = "disenchant", label = "Disenchant", icon = "|TInterface\\Buttons\\UI-GroupLoot-DE-Up:16:16|t"},
    {key = "pass", label = "Pass", icon = "|TInterface\\Buttons\\UI-GroupLoot-Pass-Up:16:16|t"},
}

-- ============================================================
-- Retail: C_LootHistory
-- ============================================================
-- The unresolved drop for this item: an exact link match first, then the newest.
function Responses.FindDrop(link)
    local history = C_LootHistory
    if not (history and history.GetAllEncounterInfos and history.GetSortedDropsForEncounter) then return end
    if type(link) ~= "string" or not Public(link) then return end
    local id = ItemID(link)
    local best, bestExact, bestEncounter
    for _, encounter in ipairs(history.GetAllEncounterInfos() or {}) do
        for _, drop in ipairs(history.GetSortedDropsForEncounter(encounter.encounterID) or {}) do
            local dropLink = drop.itemHyperlink
            if not drop.winner and not drop.allPassed and Public(dropLink) then
                local exact = dropLink == link
                if exact or (id and ItemID(dropLink) == id) then
                    local newer = not best or (drop.startTime or 0) > (best.startTime or 0)
                    if not best or (exact and not bestExact) or (exact == bestExact and newer) then
                        best, bestExact, bestEncounter = drop, exact, encounter.encounterID
                    end
                end
            end
        end
    end
    -- The drop's key is lootListID on some clients and lootListKey on others (Forever).
    local listKey = best and (best.lootListKey or best.lootListID)
    if listKey and history.GetSortedInfoForDrop then
        local ok, sorted = pcall(history.GetSortedInfoForDrop, bestEncounter, listKey)
        if ok and type(sorted) == "table" and sorted.rollInfos then return sorted end
    end
    return best
end

local function ClassText(name, class)
    local color = RAID_CLASS_COLORS and Public(class) and class and RAID_CLASS_COLORS[class]
    return color and color:WrapTextInColorCode(name) or name
end

local function HistoryResult(drop)
    local states = Enum and Enum.EncounterLootDropRollState
    if not states or not drop or type(drop.rollInfos) ~= "table" then return end
    local keys = {
        [states.NeedMainSpec or -1] = "need", [states.NeedOffSpec or -2] = "need",
        [states.Transmog or -3] = "transmog", [states.Greed or -4] = "greed",
        [states.Pass or -5] = "pass", [states.NoRoll or -6] = "waiting",
    }
    local result = {lists = {}, waitingNames = {}, waiting = 0, count = 0}
    for _, roll in ipairs(drop.rollInfos) do
        local name, state = roll.playerName, roll.state
        local key = Public(name) and Public(state) and type(name) == "string" and keys[state]
        if key then
            local text = ClassText(name, roll.playerClass)
            if state == states.NeedOffSpec then text = text .. " (off-spec)" end
            if key == "waiting" then
                result.waiting = result.waiting + 1
                result.waitingNames[#result.waitingNames + 1] = text
            else
                result.lists[key] = result.lists[key] or {}
                table.insert(result.lists[key], text)
                result.count = result.count + 1
            end
        end
    end
    if result.count + result.waiting > 0 then return result end
end

-- ============================================================
-- Forever (and fallback): loot chat
-- ============================================================
-- {global format string, choice, name argument (or "self"), item argument}.
-- Order matters: specific strings first ("Everyone passed on" / "You passed on"
-- also match the general "%s passed on" pattern).
local CHAT_FORMATS = {
    {"LOOT_ROLL_ALL_PASSED", "done", nil, 1}, {"LOOT_ROLL_YOU_WON", "done", nil, 1}, {"LOOT_ROLL_WON", "done", nil, 2},
    {"LOOT_ROLL_PASSED_AUTO", "pass", 1, 2}, {"LOOT_ROLL_PASSED_AUTO_FEMALE", "pass", 1, 2},
    {"LOOT_ROLL_PASSED_SELF_AUTO", "pass", "self", 1},
    {"LOOT_ROLL_NEED_SELF", "need", "self", 1}, {"LOOT_ROLL_GREED_SELF", "greed", "self", 1},
    {"LOOT_ROLL_TRANSMOG_SELF", "transmog", "self", 1}, {"LOOT_ROLL_DISENCHANT_SELF", "disenchant", "self", 1},
    {"LOOT_ROLL_PASSED_SELF", "pass", "self", 1},
    {"LOOT_ROLL_NEED", "need", 1, 2}, {"LOOT_ROLL_GREED", "greed", 1, 2},
    {"LOOT_ROLL_TRANSMOG", "transmog", 1, 2}, {"LOOT_ROLL_DISENCHANT", "disenchant", 1, 2},
    {"LOOT_ROLL_PASSED", "pass", 1, 2},
}
local MAGIC = "[%(%)%.%%%+%-%*%?%[%]%^%$]"
-- "%s has selected Need for: %s" -> "^(.-) has selected Need for: (.-)$" plus the
-- argument index of each capture (supports positional "%2$s").
local function Pattern(format)
    local parts, args, cursor, nextArg = {"^"}, {}, 1, 1
    while true do
        local first, last, position, kind = format:find("%%(%d*)%$?([sd])", cursor)
        if not first then
            parts[#parts + 1] = (format:sub(cursor):gsub(MAGIC, "%%%0"))
            break
        end
        parts[#parts + 1] = (format:sub(cursor, first - 1):gsub(MAGIC, "%%%0"))
        parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
        args[#args + 1] = tonumber(position) or nextArg
        nextArg = nextArg + 1
        cursor = last + 1
    end
    parts[#parts + 1] = "$"
    return table.concat(parts), args
end
local chatPatterns
local function ChatPatterns()
    if chatPatterns then return chatPatterns end
    chatPatterns = {}
    for _, spec in ipairs(CHAT_FORMATS) do
        local format = _G[spec[1]]
        if type(format) == "string" and format ~= "" then
            local pattern, args = Pattern(format)
            chatPatterns[#chatPatterns + 1] = {pattern = pattern, args = args, state = spec[2], name = spec[3], item = spec[4]}
        end
    end
    return chatPatterns
end

-- chatRolls[itemKey] = { done = bool, order = {name, ...}, states = {[name] = choice} }
local chatRolls = {}
-- Returns true when a choice was recorded or a roll ended.
function Responses.ParseChat(message)
    if type(message) ~= "string" or not Public(message) then return end
    for _, spec in ipairs(ChatPatterns()) do
        local captures = {message:match(spec.pattern)}
        if #captures > 0 then
            local values = {}
            for i, arg in ipairs(spec.args) do values[arg] = captures[i] end
            local link = values[spec.item]
            if not link then return end
            local key = ItemKey(link)
            local entry = chatRolls[key]
            if spec.state == "done" then
                if entry then entry.done = true end
                return entry ~= nil
            end
            if not entry or entry.done then
                entry = {order = {}, states = {}}
                chatRolls[key] = entry
            end
            local name = spec.name == "self" and UnitName("player") or values[spec.name]
            if type(name) ~= "string" or not Public(name) then return end
            if not entry.states[name] then entry.order[#entry.order + 1] = name end
            entry.states[name] = spec.state
            return true
        end
    end
end

local function GroupUnits()
    local units = {"player"}
    local count = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid and IsInRaid() then
        units = {}
        for i = 1, count do units[#units + 1] = "raid" .. i end
    else
        for i = 1, count - 1 do units[#units + 1] = "party" .. i end
    end
    return units
end

-- Class colour for a name from chat: "Bo", "Bo-Realm" (Retail) or "Bo Surname" (Forever).
local function ChatClassText(name)
    for _, unit in ipairs(GroupUnits()) do
        local unitName, second = UnitName(unit)
        if Public(unitName) and Public(second) and unitName and (unitName == name
            or (second and second ~= "" and (unitName .. "-" .. second == name or unitName .. " " .. second == name))) then
            local _, class = UnitClass(unit)
            return ClassText(name, class)
        end
    end
    return name
end

local function ChatResult(link)
    local entry = type(link) == "string" and Public(link) and chatRolls[ItemKey(link)]
    if not entry then return end
    if entry.done then return false end -- the roll has ended
    local result = {lists = {}, waitingNames = {}, count = 0}
    for _, name in ipairs(entry.order) do
        local key = entry.states[name]
        result.lists[key] = result.lists[key] or {}
        table.insert(result.lists[key], ChatClassText(name))
        result.count = result.count + 1
    end
    return result
end

-- Everyone's choices for the item on this roll, or nil when nothing is known yet.
-- result = { lists = {[choice] = {coloured name, ...}}, count, waiting, waitingNames }
function Responses.Collect(link)
    local result = HistoryResult(Responses.FindDrop(link))
    if result then return result end
    result = ChatResult(link)
    if result == false then return end
    result = result or {lists = {}, waitingNames = {}, count = 0}
    local size = GetNumGroupMembers and GetNumGroupMembers() or 0
    result.waiting = math.max(size - result.count, 0)
    if result.count + result.waiting > 0 then return result end
end

-- One line: icon + names (party) or icon + count (raid, or compact), then waiting.
function Responses.Format(result, compact)
    if not result then return "" end
    local parts = {}
    for _, choice in ipairs(CHOICES) do
        local list = result.lists[choice.key]
        if list and #list > 0 then
            parts[#parts + 1] = choice.icon .. " " .. (compact and tostring(#list) or table.concat(list, ", "))
        end
    end
    if result.waiting and result.waiting > 0 then
        parts[#parts + 1] = "|cff999999" .. result.waiting .. " waiting|r"
    end
    return table.concat(parts, "   ")
end

-- ============================================================
-- Strips beside the roll windows
-- ============================================================
local strips = {}

local function ShowTooltip(strip)
    local result = strip.result
    if not result then return end
    GameTooltip:SetOwner(strip, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Group rolls", .35, .9, .76)
    for _, choice in ipairs(CHOICES) do
        local list = result.lists[choice.key]
        if list and #list > 0 then
            GameTooltip:AddLine(choice.icon .. " " .. choice.label .. ": " .. table.concat(list, ", "), 1, 1, 1, true)
        end
    end
    if #result.waitingNames > 0 then
        GameTooltip:AddLine("Waiting on: " .. table.concat(result.waitingNames, ", "), .6, .6, .6, true)
    elseif result.waiting and result.waiting > 0 then
        GameTooltip:AddLine(result.waiting .. " not chosen yet (or not eligible)", .6, .6, .6, true)
    end
    GameTooltip:Show()
end

local function Strip(frame)
    local strip = strips[frame]
    if strip then return strip end
    strip = CreateFrame("Frame", nil, frame)
    strip:SetPoint("LEFT", frame, "RIGHT", 6, 0)
    strip:SetHeight(24)
    strip.bg = strip:CreateTexture(nil, "BACKGROUND")
    strip.bg:SetAllPoints()
    strip.bg:SetColorTexture(.055, .075, .095, .85)
    strip.text = strip:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
    strip.text:SetPoint("LEFT", 8, 0)
    strip:EnableMouse(true)
    strip:SetScript("OnEnter", ShowTooltip)
    strip:SetScript("OnLeave", GameTooltip_Hide)
    strip:Hide()
    strips[frame] = strip
    return strip
end

function Responses.Update(frame)
    local strip = strips[frame]
    local rollID = frame.rollID
    if not Enabled() or not frame:IsShown() or not rollID or not GetLootRollItemLink then
        if strip then strip:Hide() end
        return
    end
    local ok, link = pcall(GetLootRollItemLink, rollID)
    local result = ok and Responses.Collect(link) or nil
    local compact = (GetNumGroupMembers and GetNumGroupMembers() or 0) > 5
    local text = Responses.Format(result, compact)
    if text == "" then
        if strip then strip:Hide() end
        return
    end
    strip = Strip(frame)
    strip.result = result
    strip.text:SetText(text)
    strip:SetWidth(strip.text:GetStringWidth() + 16)
    strip:Show()
    if GameTooltip:IsOwned(strip) then ShowTooltip(strip) end
end

local hooked = {}
function Responses.UpdateAll()
    for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            if not hooked[frame] then
                hooked[frame] = true
                frame:HookScript("OnShow", function(self) Responses.Update(self) end)
            end
            Responses.Update(frame)
        end
    end
end

-- A new roll on an item starts that item's chat record afresh (choices for it only
-- arrive after the roll starts). The window is filled in after this event, so the
-- strips are refreshed on the next frame.
local function OnStartLootRoll(_, rollID)
    local ok, link = pcall(GetLootRollItemLink, rollID)
    if ok and type(link) == "string" and Public(link) then chatRolls[ItemKey(link)] = nil end
    if Enabled() then C_Timer.After(0, Responses.UpdateAll) end
end

addon.EventBus.Register("PLAYER_LOGIN", Responses.UpdateAll, "LootRollResponses")
addon.EventBus.Register("START_LOOT_ROLL", OnStartLootRoll, "LootRollResponses")
addon.EventBus.Register("LOOT_HISTORY_UPDATE_DROP", function() Responses.UpdateAll() end, "LootRollResponses")
addon.EventBus.Register("GROUP_ROSTER_UPDATE", function() Responses.UpdateAll() end, "LootRollResponses")
-- Parsed even when the strip is off, so turning it on mid-roll shows the choices so far.
addon.EventBus.Register("CHAT_MSG_LOOT", function(_, message)
    if Responses.ParseChat(message) then Responses.UpdateAll() end
end, "LootRollResponses")
