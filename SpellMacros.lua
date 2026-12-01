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
local Try, SpellName, RankOf = addon.Spellbook.Try, addon.Spellbook.Name, addon.Spellbook.Rank
function Macros.Icon(id)
    return id and (Try(C_Spell and C_Spell.GetSpellTexture, id) or Try(GetSpellTexture, id)) or 134400
end

-- Returns book[name] = {name, tab, id (highest rank), maxRank, ids[rank]} and
-- tabs = {{name, spells = {names, sorted}}}, active spells only.
local function Scan()
    local book, tabs, byIndex = {}, {}, {}
    addon.Spellbook.Each(function(id, _, bookTab)
        local name = SpellName(id)
        if not name then return end
        local tab = byIndex[bookTab.index]
        if not tab then
            tab = { name = bookTab.name, spells = {} }
            byIndex[bookTab.index] = tab
            tabs[#tabs + 1] = tab
        end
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
    end)
    for _, tab in ipairs(tabs) do table.sort(tab.spells) end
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

-- Cat Form (spell 768): its name and its shapeshift form number, for "[noform:N]". nil if you don't have it.
function Macros.CatForm()
    local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(768)) or (GetSpellInfo and (GetSpellInfo(768)))
    if not name or not GetShapeshiftFormInfo then return nil end
    for i = 1, GetNumShapeshiftForms() or 0 do
        local a, b, c, d = GetShapeshiftFormInfo(i)
        if a == name or b == name or d == 768 or c == 768 then return name, i end
    end
end

-- Situations a rule can wait for ("When ..."), as {value = macro condition, label}.
-- Forms are listed only for what this character has.
local function FormName(i)
    local a, b, c, d = GetShapeshiftFormInfo(i)
    if type(b) == "string" then return b end
    local id = type(d) == "number" and d or nil
    return id and SpellName(id) or nil
end
function Macros.WhenChoices()
    local list = {
        { value = "stealth", label = "I'm stealthed" },
        { value = "nostealth", label = "I'm not stealthed" },
        { value = "harm,nodead", label = "My target is an enemy" },
        { value = "help,nodead", label = "My target is a friend" },
        { value = "help,dead", label = "My target is a dead friend" },
        { value = "combat", label = "I'm in combat" },
        { value = "nocombat", label = "I'm out of combat" },
        { value = "mounted", label = "I'm mounted" },
        { value = "nomounted", label = "I'm not mounted" },
    }
    if GetNumShapeshiftForms and GetShapeshiftFormInfo then
        for i = 1, GetNumShapeshiftForms() or 0 do
            local name = FormName(i)
            if name then
                list[#list + 1] = { value = "form:" .. i, label = "I'm in " .. name }
                list[#list + 1] = { value = "noform:" .. i, label = "I'm not in " .. name }
            end
        end
    end
    for _, mod in ipairs({ "Shift", "Ctrl", "Alt" }) do
        list[#list + 1] = { value = "mod:" .. mod:lower(), label = "I'm holding " .. mod }
    end
    return list
end
function Macros.WhenLabel(value)
    for _, choice in ipairs(Macros.WhenChoices()) do if choice.value == value then return choice.label end end
    return value
end

-- Adds a rule's own condition to every target group, e.g. "[@mouseover,harm][]" + "stealth".
local function WithWhen(conditions, when)
    if not when or when == "" then return conditions end
    if conditions == "" then return "[" .. when .. "]" end
    return (conditions:gsub("%[(.-)%]", function(inner)
        return "[" .. when .. (inner ~= "" and ("," .. inner) or "") .. "]"
    end))
end

-- A macro of several spells: "/cast [stealth] Ambush; Sinister Strike". Rules are tried in order and the
-- first whose "when" fits is cast; a rule without "when" (the last one) is the fallback. A rule is a spell
-- entry (name, kind, mouseover...) plus "when".
function Macros.BuildCombo(e)
    local clauses = {}
    for _, rule in ipairs(e.rules or {}) do
        if rule.name then
            local rank = Macros.EffectiveRank(rule)
            local spell = rank and string.format("%s(%s %d)", rule.name, RANK or "Rank", rank) or rule.name
            local conditions = WithWhen(Macros.Conditions(rule), rule.when)
            clauses[#clauses + 1] = (conditions ~= "" and (conditions .. " ") or "") .. spell
        end
    end
    if #clauses == 0 then return "#showtooltip" end
    return "#showtooltip\n/cast " .. table.concat(clauses, "; ")
end

-- Plain-English reading of a combo, e.g. "If I'm stealthed: Ambush. Otherwise: Sinister Strike."
function Macros.Describe(e)
    local parts = {}
    for _, rule in ipairs(e.rules or {}) do
        if rule.name then
            local lead = rule.when and ("If " .. Macros.WhenLabel(rule.when) .. ": ") or (#parts > 0 and "Otherwise: " or "Always: ")
            parts[#parts + 1] = lead .. rule.name .. "."
        end
    end
    return table.concat(parts, " ")
end

function Macros.Build(e, rank)
    if e.combo then return Macros.BuildCombo(e) end
    local spell = rank and string.format("%s(%s %d)", e.name, RANK or "Rank", rank) or e.name
    local lines = { "#showtooltip " .. spell }
    if e.stopcasting then lines[#lines + 1] = "/stopcasting" end
    if e.cancelform then lines[#lines + 1] = "/cancelform" end
    if e.catform then
        -- Shifting costs the global cooldown, so the first press shifts and the next casts.
        local formName, form = Macros.CatForm()
        if formName then lines[#lines + 1] = string.format("/cast [noform:%d] %s", form, formName) end
    end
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

-- A new multi-spell macro with two rules to start from: one conditional, one fallback.
function Macros.AddCombo(title)
    title = Trim(strtrim(title or ""), 40)
    if title == "" then title = "New macro" end
    local macro = NewMacroName(title)
    if not macro then return nil, "No free macro name." end
    local e = { combo = true, name = title, macro = macro, rules = { { when = "stealth" }, {} } }
    local spells = Macros.Spells()
    spells[#spells + 1] = e
    table.sort(spells, function(a, b) return a.name < b.name end)
    local ok, message = Write(e, true)
    Changed()
    return e, not ok and message or nil
end

-- Picks the spell of a rule: its target type and mouseover default are detected like for a single spell.
function Macros.SetRuleSpell(rule, name)
    local spell = Macros.Spellbook()[name]
    rule.name = name
    rule.kind = Macros.DetectKind(spell and spell.id, name)
    rule.mouseover = rule.kind ~= "none" or nil
end

function Macros.Rename(e, text)
    text = strtrim(text or "")
    if text == "" then return false, "Enter a name." end
    if text == e.name then return true end
    if InCombatLockdown() then return false, "Can't rename in combat." end
    local old = e.macro
    local new = Trim(PREFIX .. text, MAX_NAME) == old and old or (function()
        e.macro = nil
        local name = NewMacroName(text)
        e.macro = old
        return name
    end)()
    if not new then return false, "No free macro name." end
    local index = FindMacro(old)
    if index and new ~= old and not pcall(EditMacro, index, new, ICON, Try(GetMacroBody, index) or Macros.Build(e)) then
        return false, "Could not rename the macro."
    end
    e.name, e.macro = text, new
    local spells = Macros.Spells()
    table.sort(spells, function(a, b) return a.name < b.name end)
    Changed()
    return true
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
