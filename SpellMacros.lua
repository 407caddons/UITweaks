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

-- This character's saved table (nil before login data exists).
local function Char()
    if type(UIThingsDB) ~= "table" then return nil end
    local db = type(UIThingsDB.spellMacros) == "table" and UIThingsDB.spellMacros or {}
    UIThingsDB.spellMacros = db
    db.characters = type(db.characters) == "table" and db.characters or {}
    local key = UnitGUID("player")
    if not key then return nil end
    local char = type(db.characters[key]) == "table" and db.characters[key] or {}
    db.characters[key] = char
    char.spells = type(char.spells) == "table" and char.spells or {}
    return char
end

function Macros.Spells()
    local char = Char()
    return char and char.spells or {}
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

-- Equipment slots a macro can also use ("/use 13"): trinkets, weapons and any other on-use gear.
Macros.UseSlots = {
    {13, "Trinket 1"}, {14, "Trinket 2"}, {16, "Main hand"}, {17, "Off hand"}, {18, "Ranged"},
    {1, "Head"}, {2, "Neck"}, {3, "Shoulders"}, {15, "Back"}, {5, "Chest"}, {9, "Wrists"}, {10, "Hands"},
    {6, "Waist"}, {7, "Legs"}, {8, "Feet"}, {11, "Ring 1"}, {12, "Ring 2"},
}

-- Name of the item worn in a slot, or nil.
function Macros.SlotItemName(slot)
    local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
    return type(link) == "string" and link:match("%[(.-)%]") or nil
end

-- Racial abilities a macro can also cast ("/cast Blood Fury"), by English spell name. The macro editor
-- offers the ones this character's spellbook has; e.use["racial:<name>"] ticks one.
Macros.Racials = {
    "Blood Fury", "Berserking", "Arcane Torrent", "Fireblood", "Lights Judgment", "Ancestral Call", "Bag of Tricks",
    "War Stomp", "Stoneform", "Will of the Forsaken", "Shadowmeld", "Escape Artist", "Every Man for Himself",
    "Gift of the Naaru", "Perception", "Cannibalize", "Quaking Palm", "Darkflight", "Rocket Jump", "Regeneratin'",
}
-- Racials in this character's spellbook, in the order of Macros.Racials.
function Macros.KnownRacials(book)
    book = book or Macros.Spellbook()
    local out = {}
    for _, name in ipairs(Macros.Racials) do
        if book[name] then out[#out + 1] = name end
    end
    return out
end

-- "/use <slot>" and "/cast <racial>" lines for what e.use ticks: slots in the order of UseSlots, then racials.
local function UseLines(e)
    local lines = {}
    if type(e.use) ~= "table" then return lines end
    for _, slot in ipairs(Macros.UseSlots) do
        if e.use[slot[1]] then lines[#lines + 1] = "/use " .. slot[1] end
    end
    for _, name in ipairs(Macros.Racials) do
        if e.use["racial:" .. name] then lines[#lines + 1] = "/cast " .. name end
    end
    return lines
end

-- Button text, e.g. "Also use: Trinket 1, Trinket 2".
function Macros.UseLabel(e)
    local names = {}
    for _, slot in ipairs(Macros.UseSlots) do
        if type(e.use) == "table" and e.use[slot[1]] then names[#names + 1] = slot[2] end
    end
    for _, name in ipairs(Macros.Racials) do
        if type(e.use) == "table" and e.use["racial:" .. name] then names[#names + 1] = name end
    end
    if #names == 0 then return "Also use: nothing" end
    if #names > 3 then return "Also use: " .. #names .. " extras" end
    return "Also use: " .. table.concat(names, ", ")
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
        { value = "swimming", label = "I'm swimming" },
        { value = "indoors", label = "I'm indoors" },
        { value = "outdoors", label = "I'm outdoors" },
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
    local lines = { "#showtooltip" }
    if #clauses > 0 then lines[2] = "/cast " .. table.concat(clauses, "; ") end
    for _, line in ipairs(UseLines(e)) do lines[#lines + 1] = line end
    return table.concat(lines, "\n")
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

-- Sequences ------------------------------------------------------------------
-- "/castsequence reset=combat A, B, C": each press does the next step. Item steps can be limited to
-- what is in your bags, so the macro is rewritten (out of combat) as items are used up.
Macros.Resets = {
    { value = "combat", label = "Combat ends" },
    { value = "target", label = "Target changes" },
    { value = "combat/target", label = "Combat ends or target changes" },
    { value = "none", label = "Never" },
}
-- Conjured mana gems, best first: item ID and its English name (the name is looked up when added).
Macros.ManaGems = { {22044, "Mana Emerald"}, {8008, "Mana Ruby"}, {8007, "Mana Citrine"}, {5513, "Mana Jade"}, {5514, "Mana Agate"} }

function Macros.ItemCount(name)
    local count = Try((C_Item and C_Item.GetItemCount) or GetItemCount, name)
    return type(count) == "number" and count or 0
end

-- Names of the steps that go in the macro now (item steps need a stack in the bags when bagsOnly).
function Macros.SequenceSteps(e)
    local out = {}
    for _, step in ipairs(e.steps or {}) do
        if step.name and not (step.item and e.bagsOnly and Macros.ItemCount(step.name) == 0) then out[#out + 1] = step.name end
    end
    return out
end

function Macros.BuildSequence(e)
    local lines = { "#showtooltip" }
    local steps = Macros.SequenceSteps(e)
    if #steps > 0 then
        local reset = e.reset == nil and "combat" or e.reset
        if reset == "none" then reset = nil end
        -- resetSeconds: also start over after that long without a press (reset=5/combat).
        local seconds = math.floor(tonumber(e.resetSeconds) or 0)
        if seconds > 0 then reset = reset and (seconds .. "/" .. reset) or tostring(seconds) end
        lines[2] = "/castsequence " .. (reset and ("reset=" .. reset .. " ") or "") .. table.concat(steps, ", ")
    end
    for _, line in ipairs(UseLines(e)) do lines[#lines + 1] = line end
    return table.concat(lines, "\n")
end

function Macros.ItemName(id, fallback)
    local name = (C_Item and C_Item.GetItemNameByID and Try(C_Item.GetItemNameByID, id)) or (GetItemInfo and Try(GetItemInfo, id))
    return type(name) == "string" and name or fallback
end

function Macros.StepIcon(step, book)
    if not step then return 134400 end
    if step.item then
        local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        local ok, _, _, _, _, icon = pcall(instant or error, step.name)
        return ok and icon or 134400
    end
    local spell = (book or Macros.Spellbook())[step.name]
    return Macros.Icon(spell and spell.id)
end

function Macros.Build(e, rank)
    if e.sequence then return Macros.BuildSequence(e) end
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
    for _, line in ipairs(UseLines(e)) do lines[#lines + 1] = line end
    return table.concat(lines, "\n")
end

-- Rank presets (Forever): the active preset (solo/group/raid) can give each spell its own
-- rank, e.presets[name] = rank, or 0 for max; a spell without one keeps its plain rank.
Macros.Presets = { "solo", "group", "raid" }
function Macros.ActivePreset()
    local char = HAS_RANKS and Char()
    return char and char.preset or nil
end

-- The rank chosen for e under the active preset; nil means max.
function Macros.ChosenRank(e)
    local preset = Macros.ActivePreset()
    local value = preset and e.presets and e.presets[preset]
    if value == 0 then return nil end
    return value or e.rank
end

-- Stores a rank (nil = max) for the active preset, or as the plain rank with none active.
function Macros.SetChosenRank(e, rank)
    local preset = Macros.ActivePreset()
    if not preset then e.rank = rank; return end
    e.presets = e.presets or {}
    e.presets[preset] = rank or 0
end

-- nil means max rank (no rank in the macro).
function Macros.EffectiveRank(e)
    local rank = Macros.ChosenRank(e)
    if not HAS_RANKS or not rank or (e.instanceMax and inGroupInstance) then return nil end
    return rank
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

-- Druid forms macro: Aquatic Form when swimming, Cat Form indoors or in combat, Cheetah Form (else
-- Travel Form) outdoors, otherwise Cat Form. Forms the character does not know are left out.
function Macros.AddDruidForms()
    local _, class = UnitClass("player")
    if class ~= "DRUID" then return nil, "This macro is for druids." end
    local book = Macros.Spellbook()
    local function Known(name) return book[name] and name or nil end
    local cat = Known("Cat Form")
    if not cat then return nil, "You have not learned Cat Form." end
    local aquatic, fast = Known("Aquatic Form"), Known("Cheetah Form") or Known("Travel Form")
    local rules = {}
    if aquatic then rules[#rules + 1] = { when = "swimming", name = aquatic, kind = "none" } end
    rules[#rules + 1] = { when = "indoors", name = cat, kind = "none" }
    rules[#rules + 1] = { when = "combat", name = cat, kind = "none" }
    if fast then rules[#rules + 1] = { when = "outdoors", name = fast, kind = "none" } end
    rules[#rules + 1] = { name = cat, kind = "none" }
    local macro = NewMacroName("Druid forms")
    if not macro then return nil, "No free macro name." end
    local e = { combo = true, name = "Druid forms", macro = macro, rules = rules }
    local spells = Macros.Spells()
    spells[#spells + 1] = e
    table.sort(spells, function(a, b) return a.name < b.name end)
    local ok, message = Write(e, true)
    Changed()
    return e, not ok and message or nil
end

-- A new sequence macro (castsequence), empty, starting over when combat ends.
function Macros.AddSequence(title)
    title = Trim(strtrim(title or ""), 40)
    if title == "" then title = "New sequence" end
    local macro = NewMacroName(title)
    if not macro then return nil, "No free macro name." end
    local e = { sequence = true, name = title, macro = macro, steps = {}, reset = "combat", bagsOnly = true }
    local spells = Macros.Spells()
    spells[#spells + 1] = e
    table.sort(spells, function(a, b) return a.name < b.name end)
    local ok, message = Write(e, true)
    Changed()
    return e, not ok and message or nil
end

local MAX_STEPS = 12
Macros.MaxSteps = MAX_STEPS
-- Adds a spell (item = false) or an item step; returns ok, message.
function Macros.AddStep(e, name, item, id)
    name = strtrim(name or "")
    if name == "" or name:find(",", 1, true) then return false, "Enter one name, without commas." end
    e.steps = e.steps or {}
    if #e.steps >= MAX_STEPS then return false, "A sequence holds up to " .. MAX_STEPS .. " steps." end
    e.steps[#e.steps + 1] = { name = name, item = item and true or nil, id = id }
    return true
end

-- Adds every conjured mana gem not yet in the sequence, best first.
function Macros.AddManaGems(e)
    local have = {}
    for _, step in ipairs(e.steps or {}) do have[step.name] = true end
    local added = 0
    for _, gem in ipairs(Macros.ManaGems) do
        local name = Macros.ItemName(gem[1], gem[2])
        if not have[name] and Macros.AddStep(e, name, true, gem[1]) then added = added + 1 end
    end
    e.bagsOnly = true
    return added
end

-- Rewrites sequences that list items only while they are in the bags (out of combat).
local refreshQueued = false
function Macros.RefreshSequences()
    if InCombatLockdown() then return end
    for _, e in ipairs(Macros.Spells()) do
        if e.sequence and e.bagsOnly and not e.locked then
            for _, step in ipairs(e.steps or {}) do
                if step.item then Write(e, false); break end
            end
        end
    end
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
        if e.instanceMax and Macros.ChosenRank(e) and not e.locked then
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

-- Switches every macro to a preset's ranks (nil clears the preset). Returns ok, message.
function Macros.SetPreset(name)
    if not HAS_RANKS then return false, "Rank presets are Forever only." end
    local char = Char()
    if not char then return false end
    if name ~= nil then
        local known
        for _, p in ipairs(Macros.Presets) do if p == name then known = true end end
        if not known then return false, "Unknown preset." end
    end
    char.preset = name
    for _, e in ipairs(char.spells) do Write(e, false) end
    if Macros.onPresetChanged then Macros.onPresetChanged() end
    Changed()
    return true, name and ("Rank preset: " .. name .. ".") or "Rank preset cleared."
end

SLASH_LUNARANKS1 = "/lunaranks"
SlashCmdList["LUNARANKS"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(%S*)")
    if msg == "" then
        Say("rank preset: " .. (Macros.ActivePreset() or "none") .. ". Use /lunaranks solo, group, raid or none.")
        return
    end
    local ok, message = Macros.SetPreset(msg ~= "none" and msg or nil)
    Say(message or "Not available yet.")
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
    if next(pending) then
        local queued = pending
        pending = {}
        for e, create in pairs(queued) do Write(e, create) end
        Changed()
    end
    Macros.RefreshSequences()
end, "SpellMacros")
-- Bags changed: drop used-up items from sequences (batched; never in combat).
if Valid("BAG_UPDATE_DELAYED") then
    bus.Register("BAG_UPDATE_DELAYED", function()
        if refreshQueued then return end
        refreshQueued = true
        C_Timer.After(0.5, function()
            refreshQueued = false
            Macros.RefreshSequences()
            Changed()
        end)
    end, "SpellMacros")
end
if Valid("SPELLS_CHANGED") then bus.Register("SPELLS_CHANGED", Changed, "SpellMacros") end

LunaUITweaksAPI.RegisterConfigPanel("spellMacros", "Spell Macros", "Interface\\Icons\\INV_Misc_Book_09", function(...)
    addon.ConfigSetup.SpellMacros(...)
end)
