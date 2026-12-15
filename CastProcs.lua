-- Forever only: sound when a proc that speeds up a spell reaches a stack count (Heating Up: each stack
-- makes Pyroblast cast 25% faster, so 3 stacks = 3rd stack). In combat the client hides your buffs from
-- addons, but a spell's cast time is still readable, so the proc is read from that: the spell's cast time
-- compared with spells the proc doesn't touch (haste speeds up all of them, so it never counts).
-- Rule: { spell, refs = {names}, step = 0.25, stacks = 3, sound, enabled }.
local _, addon = ...
if not (addon.Client and addon.Client.isForever) then return end
local CastProcs = {}
addon.CastProcs = CastProcs
local bus = addon.EventBus
local Public = addon.Secret.IsPublic

local THRESHOLD = 0.9 -- below this share of its usual cast time the proc counts as up
local state = {}      -- rule -> { base = {refID = highest ratio seen}, stacks = n, target = id }
local registered, pendingCheck = false, false

local function DB() return UIThingsDB and UIThingsDB.castProcs end

-- name -> spell ID; the lookup allocates, so it is cached until the spellbook changes (SPELLS_CHANGED).
local idCache = {}
local function ResolveID(name)
    if type(name) ~= "string" or name == "" then return nil end
    if idCache[name] then return idCache[name] end
    local id
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        id = ok and type(info) == "table" and info.spellID or nil
    end
    if type(id) == "number" then idCache[name] = id return id end
end

local function CastTime(id)
    if not (id and C_Spell and C_Spell.GetSpellInfo) then return nil end
    local ok, info = pcall(C_Spell.GetSpellInfo, id)
    local ct = ok and type(info) == "table" and info.castTime or nil
    if type(ct) == "number" and Public(ct) then return ct end
end

-- How many stacks a cast-time ratio means, each stack taking "step" off. Stacks may add up
-- (3 x 25% = 0.25) or multiply (0.75^3 = 0.42): both are tried and the closer whole number wins.
function CastProcs.StacksFromRatio(rel, step)
    local nAdd = math.floor((1 - rel) / step + 0.5)
    if rel <= 0 or step >= 1 then return nAdd end
    local nMul = math.floor(math.log(rel) / math.log(1 - step) + 0.5)
    local errAdd = math.abs((1 - nAdd * step) - rel)
    local errMul = math.abs((1 - step) ^ nMul - rel)
    return errMul < errAdd and nMul or nAdd
end

-- Current stacks for a rule: a number (0 = not up), or nil when it can't be read right now.
-- Second result: a text describing the readings (for /castprocs).
function CastProcs.Read(rule)
    local m = state[rule]
    if not m then m = { base = {}, stacks = 0 }; state[rule] = m end
    local tId = ResolveID(rule.spell)
    local tct = CastTime(tId)
    if not tct then return nil, "cannot read the cast time of " .. tostring(rule.spell) end
    -- The usual ratio is saved with the rule (rule.base[reference name]), so a proc that is already up
    -- at login is not mistaken for the normal cast time.
    rule.base = type(rule.base) == "table" and rule.base or {}
    if m.target ~= tId then
        m.target, m.base = tId, {}
        for name, ratio in pairs(rule.base) do
            local rid = ResolveID(name)
            if rid and type(ratio) == "number" then m.base[rid] = ratio end
        end
    end
    local maxStacks = math.max(1, math.ceil(1 / rule.step) - 1)
    local used, topRel, below, detail = 0, nil, true, {}
    for _, refName in ipairs(rule.refs or {}) do
        local id = ResolveID(refName)
        local rct = CastTime(id)
        if rct and rct > 0 and tct > 0 then
            local ratio = tct / rct
            local base = m.base[id]
            if not base or ratio > base then base = ratio; m.base[id] = ratio; rule.base[refName] = ratio end
            local rel = ratio / base
            used = used + 1
            if not topRel or rel > topRel then topRel = rel end
            if rel >= THRESHOLD then below = false end
            detail[#detail + 1] = string.format("%s %d ms (%s %d ms, ratio %.2f, usual %.2f)", rule.spell, tct, refName, rct, ratio, base)
            if used >= 2 then break end
        elseif rct and rct > 0 and tct <= 0 and next(m.base) then
            return maxStacks, string.format("%s is instant while %s takes %d ms", rule.spell, refName, rct)
        end
    end
    if used == 0 then return nil, "nothing to compare " .. tostring(rule.spell) .. " with (cast times: " .. tct .. ")" end
    if below then
        local stacks = math.max(1, math.min(maxStacks, CastProcs.StacksFromRatio(topRel, rule.step)))
        return stacks, table.concat(detail, "; ")
    end
    return 0, table.concat(detail, "; ")
end

local function Play(rule)
    local db = DB()
    local file = addon.BuffAlerts.ResolveSound(rule.sound)
    if file then pcall(PlaySoundFile, file, db and db.outputChannel or "Master") end
end

local function Check()
    pendingCheck = false
    local db = DB()
    if not db or not db.enabled then return end
    for _, rule in ipairs(db.rules or {}) do
        if rule.enabled ~= false then
            local stacks = CastProcs.Read(rule)
            local m = state[rule]
            if stacks and m then
                if stacks >= (rule.stacks or 1) and (m.stacks or 0) < (rule.stacks or 1) then Play(rule) end
                m.stacks = stacks
            end
        end
    end
end

-- Buff changes come in bursts (several auras at once): read once shortly after the first.
local function OnAura(_, unit)
    if unit and unit ~= "player" then return end
    if pendingCheck then return end
    pendingCheck = true
    C_Timer.After(0.05, Check)
end

local function OnSpellsChanged() wipe(idCache) wipe(state) end

function CastProcs.UpdateSettings()
    local db = DB()
    local needed = db and db.enabled and db.rules and #db.rules > 0
    wipe(state)
    wipe(idCache)
    if needed and not registered then
        bus.RegisterUnitEvent("UNIT_AURA", "player", OnAura, "CastProcs")
        bus.Register("SPELLS_CHANGED", OnSpellsChanged, "CastProcs")
        registered = true
    elseif not needed and registered then
        bus.Unregister("UNIT_AURA", OnAura)
        bus.Unregister("SPELLS_CHANGED", OnSpellsChanged)
        registered = false
    end
    if needed then C_Timer.After(0.5, Check) end
end

function CastProcs.SaveRule(spell, refs, percent, stacks, sound)
    spell = type(spell) == "string" and strtrim(spell) or ""
    local step = (tonumber(percent) or 0) / 100
    stacks = tonumber(stacks)
    if spell == "" then return false, "Enter the spell the proc speeds up." end
    if step <= 0 or step >= 1 then return false, "Enter how much faster each stack makes it, between 1 and 99 percent." end
    if not stacks or stacks < 1 or stacks ~= math.floor(stacks) then return false, "Stacks must be a whole number of 1 or more." end
    if not addon.BuffAlerts.ResolveSound(sound) then return false, "Choose a sound first." end
    local list = {}
    for ref in (refs or ""):gmatch("[^,]+") do
        ref = strtrim(ref)
        if ref ~= "" then list[#list + 1] = ref end
    end
    if #list == 0 then return false, "Enter at least one spell the proc does not change." end
    local db = DB()
    db.rules = db.rules or {}
    local rule
    for _, existing in ipairs(db.rules) do if type(existing.spell) == "string" and existing.spell:lower() == spell:lower() then rule = existing end end
    if not rule then rule = {}; db.rules[#db.rules + 1] = rule end
    rule.spell, rule.refs, rule.step, rule.stacks, rule.sound, rule.enabled = spell, list, step, stacks, {preset = sound.preset}, true
    rule.base = nil -- the usual cast-time ratio is learned again for the changed rule
    CastProcs.UpdateSettings()
    return true
end

function CastProcs.RemoveRule(index)
    local db = DB()
    if db and db.rules and db.rules[index] then table.remove(db.rules, index) end
    CastProcs.UpdateSettings()
end

function CastProcs.TestSound(sound)
    local file = addon.BuffAlerts.ResolveSound(sound)
    if not file then return false, "Choose a valid sound first." end
    local ok, played = pcall(PlaySoundFile, file, (DB() and DB().outputChannel) or "Master")
    return ok and not not played, (not ok or not played) and "Sound could not be played." or nil
end

-- /castprocs: what each rule reads right now (works in or out of combat).
SLASH_LUNACASTPROCS1 = "/castprocs"
SlashCmdList["LUNACASTPROCS"] = function()
    local db = DB()
    print(string.format("CastProcs: enabled=%s rules=%d combat=%s", tostring(db and db.enabled), db and db.rules and #db.rules or 0, tostring(InCombatLockdown())))
    for _, rule in ipairs(db and db.rules or {}) do
        local stacks, detail = CastProcs.Read(rule)
        print(string.format("  %s: stacks=%s, alert at %d - %s", rule.spell, stacks == nil and "unreadable" or tostring(stacks), rule.stacks or 1, detail or ""))
    end
end

bus.Register("PLAYER_LOGIN", CastProcs.UpdateSettings, "CastProcs")
bus.Register("PLAYER_ENTERING_WORLD", function() wipe(state) end, "CastProcs")
LunaUITweaksAPI.RegisterConfigPanel("castProcs", "Cast-Time Procs", "Interface\\Icons\\Spell_Fire_Fireball02", function(...)
    addon.ConfigSetup.CastProcs(...)
end)
