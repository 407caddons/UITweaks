-- Per-character macros for chosen spells, written and owned by Luna (Retail and
-- Forever). Each spell gets a character macro named "L:<spell>" built from the
-- targeting options on the Spell Macros config page (mouseover, focus, self...).
-- Forever only: a chosen rank; "Max" (the default) leaves the rank out so newly
-- learned ranks are cast automatically, and a spell can switch to max rank in
-- group instances. Retail has no ranks, so those options are hidden there.
-- Macros can only be written out of combat: changes made in combat are written
-- when it ends. Settings: UIThingsDB.spellMacros.characters[playerGUID].spells.
local _, addon = ...
local Macros = {}
addon.SpellMacros = Macros
local HAS_RANKS = (addon.Client and addon.Client.isForever) and true or false
Macros.hasRanks = HAS_RANKS

local PREFIX, ICON, MAX_NAME, MAX_BODY = "L:", "INV_MISC_QUESTIONMARK", 16, 255
local pending = {}
local inGroupInstance = false

local function Changed() if Macros.onChanged then Macros.onChanged() end end
local function Say(text) print("|cff59e6c2Luna|r: " .. text) end

function Macros.Spells()
    if type(UIThingsDB) ~= "table" then return {} end
    local db = type(UIThingsDB.spellMacros) == "table" and UIThingsDB.spellMacros or {}
    UIThingsDB.spellMacros = db
    db.characters = type(db.characters) == "table" and db.characters or {}
    local key = UnitGUID("player")
    if not key then return {} end
    local char = type(db.characters[key]) == "table" and db.characters[key] or {}
    db.characters[key] = char
    char.spells = type(char.spells) == "table" and char.spells or {}
    return char.spells
end

-- Spellbook ------------------------------------------------------------------
local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end
local function SpellName(id)
    return Try(C_Spell and C_Spell.GetSpellName, id) or Try(GetSpellInfo, id)
end
local function RankOf(id)
    local text = Try(C_Spell and C_Spell.GetSpellSubtext, id) or Try(GetSpellSubtext, id)
    return type(text) == "string" and tonumber(text:match("(%d+)")) or nil
end
function Macros.Icon(id)
    return id and (Try(C_Spell and C_Spell.GetSpellTexture, id) or Try(GetSpellTexture, id)) or 134400
end

-- Returns book[name] = {name, tab, id (highest rank), maxRank, ids[rank]} and
-- tabs = {{name, spells = {names, sorted}}}, active spells only.
local function Scan()
    local book, tabs = {}, {}
    local function Consider(id, tab)
        local name = id and SpellName(id)
        if not name then return end
        local spell = book[name]
        if not spell then
            spell = { name = name, tab = tab.name, id = id, ids = {} }
            book[name] = spell
            tab.spells[#tab.spells + 1] = name
        end
        local rank = HAS_RANKS and RankOf(id)
        if rank then
            spell.ids[rank] = id
            if not spell.maxRank or rank > spell.maxRank then spell.maxRank, spell.id = rank, id end
        end
    end
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemInfo then
        local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        -- Retail lists not-yet-learned spells and flyouts (e.g. portals) in the book too.
        local types = Enum.SpellBookItemType or {}
        local skip = {}
        if types.FutureSpell then skip[types.FutureSpell] = true end
        if types.Flyout then skip[types.Flyout] = true end
        for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
            if info and not info.offSpecID then
                local tab = { name = info.name or ("Tab " .. line), spells = {} }
                tabs[#tabs + 1] = tab
                for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                    local item = C_SpellBook.GetSpellBookItemInfo(i, bank)
                    if item and not item.isPassive and not item.isOffSpec and not skip[item.itemType] then
                        Consider(item.spellID or item.actionID, tab)
                    end
                end
            end
        end
    elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemInfo then
        for t = 1, GetNumSpellTabs() do
            local name, _, offset, count = GetSpellTabInfo(t)
            local tab = { name = name or ("Tab " .. t), spells = {} }
            tabs[#tabs + 1] = tab
            for i = offset + 1, offset + count do
                local kind, id = GetSpellBookItemInfo(i, BOOKTYPE_SPELL or "spell")
                if kind == "SPELL" and not Try(IsPassiveSpell, id) then Consider(id, tab) end
            end
        end
    end
    for i = #tabs, 1, -1 do
        if #tabs[i].spells == 0 then table.remove(tabs, i) else table.sort(tabs[i].spells) end
    end
    return book, tabs
end
function Macros.Spellbook()
    local ok, book, tabs = pcall(Scan)
    if not ok then return {}, {} end
    return book, tabs
end

-- "harm", "help", "both" or "none" (self buffs, PBAoE, ground spells).
function Macros.DetectKind(id, name)
    local harm = Try(C_Spell and C_Spell.IsSpellHarmful, id) or Try(IsHarmfulSpell, name)
    local help = Try(C_Spell and C_Spell.IsSpellHelpful, id) or Try(IsHelpfulSpell, name)
    if harm and help then return "both" end
    return harm and "harm" or help and "help" or "none"
end

-- Cost text for one rank's spell ID, e.g. "180 Mana", or nil.
function Macros.Cost(id)
    local costs = id and (Try(C_Spell and C_Spell.GetSpellPowerCost, id) or Try(GetSpellPowerCost, id))
    if type(costs) ~= "table" then return nil end
    for _, cost in ipairs(costs) do
        if type(cost) == "table" and type(cost.cost) == "number" and cost.cost > 0 then
            local power = cost.name and _G[cost.name] or cost.name or ""
            return (cost.cost .. " " .. power):gsub("%s+$", "")
        end
    end
end

-- Macro text -----------------------------------------------------------------
-- Conditions tried left to right; the first match picks the unit.
function Macros.Conditions(e)
    local prefix = e.nochanneling and "nochanneling," or ""
    local out = {}
    local function Add(text) out[#out + 1] = "[" .. prefix .. text .. "]" end
    if e.cursor then
        Add("@cursor")
        return table.concat(out)
    end
    local kind = e.kind or "none"
    local harm, help = kind == "harm" or kind == "both", kind == "help" or kind == "both"
    local life = (help and e.dead) and "dead" or "nodead"
    if e.mouseover and harm then Add("@mouseover,harm,nodead") end
    if e.mouseover and help then Add("@mouseover,help," .. life) end
    if e.focus and harm then Add("@focus,harm,nodead") end
    if e.focus and help then Add("@focus,help," .. life) end
    if e.pet and kind == "help" then Add("@pet,nodead") end
    if kind == "harm" and e.targettarget then
        Add("harm,nodead")
        Add("@targettarget,harm,nodead")
    elseif kind == "help" and (e.targettarget or e.self) then
        Add("help," .. life)
        if e.targettarget then Add("@targettarget,help," .. life) end
        if e.self then Add("@player") end
    end
    if not (kind == "help" and e.self) and (#out > 0 or prefix ~= "") then
        out[#out + 1] = prefix ~= "" and "[nochanneling]" or "[]"
    end
    return table.concat(out)
end

function Macros.Build(e, rank)
    local spell = rank and string.format("%s(%s %d)", e.name, RANK or "Rank", rank) or e.name
    local lines = { "#showtooltip " .. spell }
    if e.stopcasting then lines[#lines + 1] = "/stopcasting" end
    if e.cancelform then lines[#lines + 1] = "/cancelform" end
    local conditions = Macros.Conditions(e)
    lines[#lines + 1] = "/cast " .. (conditions ~= "" and conditions .. " " or "") .. spell
    return table.concat(lines, "\n")
end

-- nil means max rank (no rank in the macro).
function Macros.EffectiveRank(e)
    if not HAS_RANKS or not e.rank or (e.instanceMax and inGroupInstance) then return nil end
    return e.rank
end

-- Macros ---------------------------------------------------------------------
local function FindMacro(name)
    local index = name and Try(GetMacroIndexByName, name)
    if type(index) ~= "number" or index == 0 then return nil end
    if MAX_ACCOUNT_MACROS and index <= MAX_ACCOUNT_MACROS then return nil end
    return index
end

-- Cut to n bytes without splitting a UTF-8 character.
local function Trim(text, n)
    if #text <= n then return text end
    local start = n
    while start > 1 and text:byte(start) >= 128 and text:byte(start) < 192 do start = start - 1 end
    local lead = text:byte(start)
    local size = lead >= 240 and 4 or lead >= 224 and 3 or lead >= 192 and 2 or 1
    return text:sub(1, start + size - 1 <= n and n or start - 1)
end

local function NewMacroName(spell)
    local used = {}
    for _, e in ipairs(Macros.Spells()) do used[e.macro or ""] = true end
    for n = 1, 99 do
        local suffix = n == 1 and "" or tostring(n)
        local name = Trim(PREFIX .. spell, MAX_NAME - #suffix) .. suffix
        local existing = Try(GetMacroIndexByName, name)
        if not used[name] and (not existing or existing == 0) then return name end
    end
end

function Macros.Exists(e) return FindMacro(e.macro) ~= nil end

-- Writes e's macro; create = also create it when missing. Returns ok, message.
local function Write(e, create)
    if e.locked then return true end
    if InCombatLockdown() then
        pending[e] = pending[e] or create or false
        return false, "Saved; the macro updates when combat ends."
    end
    local body = Macros.Build(e, Macros.EffectiveRank(e))
    if #body > MAX_BODY then return false, "Macro text is over 255 characters; untick some options." end
    local index = FindMacro(e.macro)
    if index then
        if Try(GetMacroBody, index) == body then return true end
        if pcall(EditMacro, index, e.macro, ICON, body) then return true end
        return false, "Could not edit the macro."
    end
    if not create then return false, "Macro missing: change any option to recreate it." end
    local _, perCharacter = GetNumMacros()
    if perCharacter and perCharacter >= (MAX_CHARACTER_MACROS or 30) then
        return false, "Your character macro slots are full."
    end
    if pcall(CreateMacro, e.macro, ICON, body, true) and FindMacro(e.macro) then return true end
    return false, "Could not create the macro."
end

function Macros.Update(e)
    local ok, message = Write(e, true)
    Changed()
    return ok, message
end

function Macros.Add(name)
    local spells = Macros.Spells()
    for _, e in ipairs(spells) do if e.name == name then return e end end
    local book = Macros.Spellbook()
    local spell = book[name]
    local kind = Macros.DetectKind(spell and spell.id, name)
    local macro = NewMacroName(name)
    if not macro then return nil, "No free macro name." end
    local e = { name = name, macro = macro, kind = kind, mouseover = kind ~= "none" }
    spells[#spells + 1] = e
    table.sort(spells, function(a, b) return a.name < b.name end)
    local ok, message = Write(e, true)
    Changed()
    return e, not ok and message or nil
end

function Macros.Remove(e)
    if InCombatLockdown() then return false, "Can't delete macros in combat." end
    local index = FindMacro(e.macro)
    if index and not pcall(DeleteMacro, index) then return false, "Could not delete the macro." end
    local spells = Macros.Spells()
    for i = #spells, 1, -1 do if spells[i] == e then table.remove(spells, i) end end
    pending[e] = nil
    Changed()
    return true
end

-- Puts the macro on the cursor to drop on an action bar.
function Macros.Pickup(e)
    if InCombatLockdown() then return end
    local index = FindMacro(e.macro)
    if index then PickupMacro(index) end
end

-- Group instances ------------------------------------------------------------
local function InGroupInstance()
    local inside, kind = IsInInstance()
    local grouped = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 0)
    return (inside and kind ~= "none" and grouped) and true or false
end
function Macros.InGroupInstance() return inGroupInstance end

local function CheckInstance()
    local now = InGroupInstance()
    if now == inGroupInstance then return end
    inGroupInstance = now
    local count = 0
    for _, e in ipairs(Macros.Spells()) do
        if e.instanceMax and e.rank and not e.locked then
            count = count + 1
            Write(e, false)
        end
    end
    if count > 0 then
        Say(now and string.format("group instance - %d spell macro%s set to max rank.", count, count == 1 and "" or "s")
            or string.format("left group instance - %d spell macro%s back to chosen ranks.", count, count == 1 and "" or "s"))
    end
    Changed()
end

local function SyncAll()
    if InCombatLockdown() then return end
    for _, e in ipairs(Macros.Spells()) do Write(e, false) end
    Changed()
end

local function Valid(event)
    return not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event)
end
local bus = addon.EventBus
bus.Register("PLAYER_ENTERING_WORLD", function()
    -- Macros and the spellbook settle a moment after entering the world.
    C_Timer.After(2, function()
        if HAS_RANKS then CheckInstance() end
        SyncAll()
    end)
end, "SpellMacros")
-- Group-instance max rank is the only reason to watch zones and the roster.
if HAS_RANKS then
    for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE" }) do
        if Valid(event) then bus.Register(event, CheckInstance, "SpellMacros") end
    end
end
bus.Register("PLAYER_REGEN_ENABLED", function()
    if not next(pending) then return end
    local queued = pending
    pending = {}
    for e, create in pairs(queued) do Write(e, create) end
    Changed()
end, "SpellMacros")
if Valid("SPELLS_CHANGED") then bus.Register("SPELLS_CHANGED", Changed, "SpellMacros") end

LunaUITweaksAPI.RegisterConfigPanel("spellMacros", "Spell Macros", "Interface\\Icons\\INV_Misc_Book_09", function(...)
    addon.ConfigSetup.SpellMacros(...)
end)
