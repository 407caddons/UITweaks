-- Forever only: profession cooldowns (Mooncloth, transmutes and any other recipe with one), for this
-- character and your alts, so a ready one isn't missed.
-- The game only reliably reports a recipe's cooldown while that profession window is open, so it is
-- read then (and right after you craft one) and saved as a clock time; each character has to open the
-- profession once before it shows up. The spell cooldown is also tried at login.
-- Data: UIThingsDB.widgets.professionCooldowns.characters["Name - Realm"][recipeID] =
--       { name = , ready = time() it can be crafted again, estimate = true until the game confirms it }
local _, addonTable = ...
if not (addonTable.Client and addonTable.Client.isForever) then return end
local Widgets = addonTable.Widgets
local Public = addonTable.Secret.IsPublic
local bus = addonTable.EventBus
local DAY = 86400
local KEY = "professionCooldowns"
local MOONCLOTH = 18560
local MAX_COOLDOWN = 30 * DAY
-- GetTime is a 32-bit millisecond count: a cooldown started before a PC restart comes back this much late.
local WRAP = 2 ^ 32 / 1000

-- Recipes known to have a cooldown, so they are listed as soon as they are seen, even when ready.
-- The number is the guess used after crafting one, until the game gives the real time.
-- Anything else that reports a cooldown in an open profession window is picked up too.
local KNOWN = {
    [MOONCLOTH] = 4 * DAY,
    [11479] = DAY, [11480] = DAY, [17187] = DAY, [1317279] = DAY, -- transmutes: iron, mithril, arcanite, legionite
    [17559] = DAY, [17560] = DAY, [17561] = DAY, [17562] = DAY,   -- elemental transmutes
    [17563] = DAY, [17564] = DAY, [17565] = DAY, [17566] = DAY,
}
local SHARED = { [17187] = 1317279, [1317279] = 17187 } -- Arcanite and Legionite share one cooldown

local function Number(value)
    if Public(value) and type(value) == "number" then return value end
end

local function Settings()
    local db = UIThingsDB and UIThingsDB.widgets and UIThingsDB.widgets[KEY]
    if not db then return nil end
    db.characters = type(db.characters) == "table" and db.characters or {}
    return db
end

local function Me() return addonTable.Core.GetCharacterKey() end

local function Mine(create)
    local db = Settings()
    if not db then return nil end
    local key = Me()
    if not db.characters[key] and create then
        db.characters[key] = {}
        local _, class = UnitClass("player")
        if addonTable.Core.CharacterRegistry then addonTable.Core.CharacterRegistry.Register(key, class) end
    end
    return db.characters[key]
end

local function RecipeName(id)
    local name
    if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(id)
    elseif GetSpellInfo then name = GetSpellInfo(id) end
    if Public(name) and type(name) == "string" then return name end
    return id == MOONCLOTH and "Mooncloth" or ("Recipe " .. id)
end

-- Saves that recipe id can be crafted again in `left` seconds (0 = now).
local function Store(id, left, estimate)
    if left > MAX_COOLDOWN then return end
    local mine = Mine(true)
    if not mine then return end
    local entry = mine[id] or {}
    entry.name = RecipeName(id)
    entry.ready = time() + math.floor(left)
    entry.estimate = estimate or nil
    mine[id] = entry
    return entry
end

local function SpellCooldownLeft(id)
    local start, duration
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, id)
        if ok and Public(info) and type(info) == "table" then start, duration = info.startTime, info.duration end
    elseif GetSpellCooldown then
        local ok, s, d = pcall(GetSpellCooldown, id)
        if ok then start, duration = s, d end
    end
    start, duration = Number(start), Number(duration)
    -- 2 seconds or less is the global cooldown
    if not (start and duration and start > 0 and duration > 2) then return nil end
    local now = GetTime()
    if start - now > WRAP / 2 then start = start - WRAP end
    local left = start + duration - now
    if left > 0 then return left end
end

local function ReadSpells()
    local mine = Mine(false)
    local ids = {}
    for id in pairs(KNOWN) do ids[id] = true end
    for id in pairs(mine or {}) do ids[id] = true end
    for id in pairs(ids) do
        local left = SpellCooldownLeft(id)
        if left then Store(id, left) end
    end
end

-- Reads every recipe of the profession window that is open now.
local function ReadProfession()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeCooldown) then return end
    -- Someone else's linked or guild profession is not your cooldown.
    for _, other in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
        if T[other] and T[other]() then return end
    end
    local ok, ids = pcall(T.GetAllRecipeIDs)
    if not ok or type(ids) ~= "table" then return end
    local mine = Mine(false)
    for _, id in ipairs(ids) do
        local fine, cd, _, charges, maxCharges = pcall(T.GetRecipeCooldown, id)
        if fine then
            local left = Number(cd) or 0
            if (Number(maxCharges) or 0) > 0 and (Number(charges) or 0) > 0 then left = 0 end
            local entry = mine and mine[id]
            if left > 0 then
                Store(id, left)
                mine = Mine(false)
            elseif entry then
                -- Just crafted: the game takes a moment to report the new cooldown.
                local fresh = entry.castAt and time() - entry.castAt < 5
                if not fresh and (entry.ready > time() or entry.estimate) then Store(id, 0) end
            elseif KNOWN[id] then
                local got, info = pcall(T.GetRecipeInfo or error, id)
                if got and type(info) == "table" and info.learned then
                    Store(id, 0)
                    mine = Mine(false)
                end
            end
        end
    end
end

local queued
local function QueueRead()
    if queued then return end
    queued = true
    C_Timer.After(0.5, function()
        queued = false
        ReadProfession()
    end)
end

local function OnCast(_, unit, _, spellID)
    if unit ~= "player" then return end
    local id = Number(spellID)
    local mine = id and Mine(false)
    if not id or not (KNOWN[id] or (mine and mine[id])) then return end
    local guess = KNOWN[id] or DAY
    for _, recipe in ipairs({ id, SHARED[id] }) do
        -- the partner only if you have it
        if recipe == id or (mine and mine[recipe]) then
            local entry = Store(recipe, guess, true)
            if entry then entry.castAt = time() end
        end
    end
    C_Timer.After(1, function() ReadSpells() ReadProfession() end)
    C_Timer.After(6, function() ReadSpells() ReadProfession() end)
end

local function Valid(event) return not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) end
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE" }) do
    if Valid(event) then bus.Register(event, QueueRead, "W:ProfessionCooldowns") end
end
bus.RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", OnCast, "W:ProfessionCooldowns")
bus.Register("PLAYER_ENTERING_WORLD", function() C_Timer.After(5, ReadSpells) end, "W:ProfessionCooldowns")

local function Duration(seconds)
    seconds = math.max(0, math.floor(seconds))
    local d, h, m = math.floor(seconds / DAY), math.floor(seconds % DAY / 3600), math.floor(seconds % 3600 / 60)
    if d > 0 then return string.format("%dd %dh", d, h) end
    if h > 0 then return string.format("%dh %dm", h, m) end
    return string.format("%dm", math.max(1, m))
end

-- Every saved cooldown of every character: { character, mine, id, name, left, estimate }.
function Widgets.ProfessionCooldownList()
    local db, list = Settings(), {}
    if not db then return list end
    local me, now = Me(), time()
    for character, recipes in pairs(db.characters) do
        for id, entry in pairs(recipes) do
            if type(entry) == "table" and type(entry.ready) == "number" then
                list[#list + 1] = { character = character, mine = character == me, id = id, name = entry.name or RecipeName(id),
                    left = math.max(0, entry.ready - now), estimate = entry.estimate }
            end
        end
    end
    -- This character first, then by name; Mooncloth at the top of each.
    table.sort(list, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        if a.character ~= b.character then return a.character < b.character end
        if (a.id == MOONCLOTH) ~= (b.id == MOONCLOTH) then return a.id == MOONCLOTH end
        return a.name < b.name
    end)
    return list
end

-- The widget's text: a ready one if there is any (Mooncloth first), else Mooncloth's countdown,
-- else whichever is ready soonest.
function Widgets.ProfessionCooldownText()
    local best, ready = nil, 0
    local function Rank(e)
        if e.left == 0 then return e.id == MOONCLOTH and 1 or 2 end
        return e.id == MOONCLOTH and 3 or 4
    end
    for _, e in ipairs(Widgets.ProfessionCooldownList()) do
        if e.left == 0 then ready = ready + 1 end
        -- ties keep the list order, so this character wins
        if not best or Rank(e) < Rank(best) or (Rank(e) == Rank(best) and e.left < best.left) then best = e end
    end
    if not best then return "Cooldowns: -" end
    local who = best.mine and "" or (" (" .. (best.character:match("^(.-) %- ") or best.character) .. ")")
    if best.left > 0 then return string.format("%s: %s%s", best.name, Duration(best.left), who) end
    local more = ready > 1 and (" +" .. (ready - 1)) or ""
    return string.format("|cff66ff66%s ready%s|r%s", best.name, who, more)
end

table.insert(Widgets.moduleInits, function()
    local frame = Widgets.CreateWidgetFrame("ProfessionCooldowns", KEY)
    frame:SetScript("OnEnter", function(self)
        if not UIThingsDB.widgets.locked then return end
        if not Widgets.SmartAnchorTooltip(self) then return end
        GameTooltip:SetText("Profession cooldowns", 1, .82, 0)
        local list, last = Widgets.ProfessionCooldownList(), nil
        local registry = LunaUITweaks_CharacterData and LunaUITweaks_CharacterData.characters or {}
        for _, e in ipairs(list) do
            if e.character ~= last then
                last = e.character
                local class = registry[e.character] and registry[e.character].class
                local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(e.character, color and color.r or 1, color and color.g or 1, color and color.b or 1)
            end
            if e.left == 0 then
                GameTooltip:AddDoubleLine("  " .. e.name, "Ready", 1, 1, 1, .4, 1, .4)
            else
                GameTooltip:AddDoubleLine("  " .. e.name, (e.estimate and "about " or "") .. Duration(e.left), 1, 1, 1, .4, .8, 1)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Open the profession window once on each character to add it here.", .6, .6, .6, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
    frame.UpdateContent = function(self) self.text:SetText(Widgets.ProfessionCooldownText()) end
end)
