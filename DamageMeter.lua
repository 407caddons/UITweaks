-- DamageMeter.lua
-- Custom damage meter using the C_DamageMeter API (WoW 12.0+).
-- Data is pulled from Blizzard's built-in combat session store — no combat log parsing.

local addonName, addonTable = ...
addonTable.DamageMeter = {}

local EventBus  = addonTable.EventBus
local SafeAfter = addonTable.Core.SafeAfter

-- ============================================================
-- Constants
-- ============================================================

local METER_TYPES = {
    "damage", "healing", "interrupts", "deaths", "dispels", "damageTaken", "enemyDamageTaken", "avoidableDamageTaken",
    "threat",
}

local TYPE_LABEL = {
    damage      = "Damage",
    healing     = "Healing",
    interrupts  = "Interrupts",
    deaths      = "Deaths",
    dispels     = "Dispels",
    damageTaken = "Dmg Taken",
    enemyDamageTaken = "Enemy Damage Taken",
    avoidableDamageTaken = "Avoidable Damage Taken",
    threat      = "Threat",
}

local SESSION_LABELS = {
    segment = "Seg",
    current = "Cur",
    overall = "All",
    fight   = "Seg",   -- legacy alias
}

local SESSION_FULL = {
    segment = "Segment",
    current = "Current",
    overall = "All",
    fight   = "Segment",
}

-- Maps our keys to Enum.DamageMeterType field names
local ENUM_NAMES = {
    damage      = "DamageDone",
    healing     = "HealingDone",
    damageTaken = "DamageTaken",
    enemyDamageTaken = "EnemyDamageTaken",
    avoidableDamageTaken = "AvoidableDamageTaken",
    interrupts  = "Interrupts",
    dispels     = "Dispels",
    deaths      = "Deaths",
}

-- ============================================================
-- Data Layer (C_DamageMeter API)
-- ============================================================

-- Keep the native session's totals, rates and duration together. Never reconstruct
-- Overall from the bounded historical list or time it with PLAYER_REGEN events.
local entryCache = {}
-- Set when a native update arrives in combat; the throttled OnUpdate renders.
local combatRenderPending = false
local CACHE_TTL = 0.5
local sessionDurationByID, sessionNameByID = {}, {}
local DPS_TYPES = { damage=true, healing=true, damageTaken=true, enemyDamageTaken=true, avoidableDamageTaken=true }
local COUNT_TYPES = { interrupts=true, deaths=true, dispels=true }
local Public = addonTable.Secret.IsPublic
local function Present(value) return not Public(value) or value ~= nil end
-- Native abbreviation accepts secret combat numbers. Only these public,
-- static breakpoints are inspected in Lua; the result goes to native text sinks.
local numberOptions
local function CompactNumber(value)
    if not numberOptions then
        local breakpoints={
            {breakpoint=1000000000000,abbreviation="t",significandDivisor=100000000000,fractionDivisor=10,abbreviationIsGlobal=false},
            {breakpoint=1000000000,abbreviation="b",significandDivisor=100000000,fractionDivisor=10,abbreviationIsGlobal=false},
            {breakpoint=1000000,abbreviation="m",significandDivisor=100000,fractionDivisor=10,abbreviationIsGlobal=false},
            {breakpoint=1000,abbreviation="k",significandDivisor=100,fractionDivisor=10,abbreviationIsGlobal=false},
            {breakpoint=1,abbreviation="",significandDivisor=1,fractionDivisor=1,abbreviationIsGlobal=false},
        }
        -- Forever restricts abbreviation below ten thousand.
        if addonTable.Client and addonTable.Client.isForever then breakpoints[4].breakpoint=10000 end
        numberOptions=CreateAbbreviateConfig and {config=CreateAbbreviateConfig(breakpoints)} or {breakpointData=breakpoints}
    end
    return AbbreviateNumbers(value,numberOptions)
end
local function GetEnumType(mtype)
    return Enum.DamageMeterType and Enum.DamageMeterType[ENUM_NAMES[mtype]]
end
local function GetSessions()
    local ok, list = pcall(C_DamageMeter.GetAvailableCombatSessions)
    if not ok or type(list) ~= "table" then return {} end
    local result = {}
    for _, session in ipairs(list) do
        local id = session.sessionID
        if Public(id) and type(id) == "number" then
            result[#result+1] = session
            if Public(session.durationSeconds) and type(session.durationSeconds) == "number" then
                sessionDurationByID[id] = session.durationSeconds
            end
            if Public(session.name) and type(session.name) == "string" then sessionNameByID[id] = session.name end
        end
    end
    table.sort(result, function(a,b) return a.sessionID < b.sessionID end)
    return result
end
local function ResolveSession(key)
    if type(key) == "number" then return nil, key end
    if key == "segment" or key == "fight" then
        local sessions = GetSessions()
        return nil, sessions[#sessions] and sessions[#sessions].sessionID
    end
    local types = Enum.DamageMeterSessionType
    if key == "overall" then return types and types.Overall or 0 end
    return types and types.Current or 1
end
local function ReadSession(key, mtype, source)
    local meterType = GetEnumType(mtype)
    if not meterType then return end
    local sessionType, id = ResolveSession(key)
    local ok, data
    if source then
        if sessionType ~= nil then
            ok, data = pcall(C_DamageMeter.GetCombatSessionSourceFromType, sessionType, meterType, source.guid, source.creatureID)
        elseif id then
            ok, data = pcall(C_DamageMeter.GetCombatSessionSourceFromID, id, meterType, source.guid, source.creatureID)
        end
    elseif sessionType ~= nil then
        ok, data = pcall(C_DamageMeter.GetCombatSessionFromType, sessionType, meterType)
    elseif id then
        ok, data = pcall(C_DamageMeter.GetCombatSessionFromID, id, meterType)
    end
    if ok then return data end
end
local function FetchEntries(sessKey, mtype)
    local key = tostring(sessKey) .. "|" .. mtype
    local cached = entryCache[key]
    if cached and (not InCombatLockdown() or GetTime() < cached.expiry) then return cached.entries, cached.max end
    local data = ReadSession(sessKey, mtype)
    local entries = {}
    if data then
        for _, src in ipairs(data.combatSources or {}) do
            -- Preserve Blizzard's order and identity, including creature-only sources.
            local death = mtype == "deaths" and src.deathRecapID and src.deathRecapID ~= 0
            entries[#entries+1] = {
                guid=src.sourceGUID, creatureID=src.sourceCreatureID, name=src.name,
                class=src.classFilename, isLocalPlayer=src.isLocalPlayer,
                total=death and 1 or src.totalAmount, rate=src.amountPerSecond,
                deathRecapID=death and src.deathRecapID or nil,
                max=death and 1 or data.maxAmount,
            }
        end
    end
    local maximum = data and data.maxAmount or 1
    entryCache[key] = {entries=entries,max=maximum,expiry=GetTime()+CACHE_TTL}
    return entries, maximum
end
-- Threat is not a combat session: it is read live for the group against your target (or, when you
-- target a friend, whatever they are targeting). The game can hide the numbers from addons, so they
-- only ever go to status bars and text, and rows are sorted only when every number is readable.
local function ThreatMob()
    for _, unit in ipairs({"target", "targettarget"}) do
        if UnitExists(unit) then
            local attackable = UnitCanAttack("player", unit)
            if not Public(attackable) or attackable then return unit end
        end
    end
end
local function ThreatUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units+1] = "raid"..i; units[#units+1] = "raidpet"..i end
    else
        units[1], units[2] = "player", "pet"
        for i = 1, 4 do units[#units+1] = "party"..i; units[#units+1] = "partypet"..i end
    end
    return units
end
local function FetchThreat()
    local entries = {}
    local mob = UnitDetailedThreatSituation and ThreatMob()
    if not mob then return entries, 100 end
    local sortable = true
    for _, unit in ipairs(ThreatUnits()) do
        if UnitExists(unit) then
            local ok, _, _, percent = pcall(UnitDetailedThreatSituation, unit, mob)
            if ok and Present(percent) then
                local name = UnitName(unit)
                local _, class = UnitClass(unit)
                local mine = unit == "player"
                if not mine and unit:match("^raid%d") then
                    local same = UnitIsUnit(unit, "player")
                    mine = Public(same) and same and true or false
                end
                if not Public(percent) then sortable = false end
                entries[#entries+1] = {name=name, class=class, isLocalPlayer=mine, total=percent, max=100}
            end
        end
    end
    if sortable then table.sort(entries, function(a, b) return a.total > b.total end) end
    return entries, 100, mob
end
local function FetchSpellEntries(sessKey, mtype, guid, creatureID)
    local data = ReadSession(sessKey, mtype, {guid=guid,creatureID=creatureID})
    local entries = {}
    if data then
        for _, spell in ipairs(data.combatSpells or {}) do
            local name
            if Present(spell.spellID) and C_Spell and C_Spell.GetSpellName then
                local ok, value = pcall(C_Spell.GetSpellName, spell.spellID)
                if ok then name=value end
            end
            if not Present(name) then name="Unknown ability" end
            entries[#entries+1] = {spellId=spell.spellID,name=name,total=spell.totalAmount,
                rate=spell.amountPerSecond,max=data.maxAmount}
        end
    end
    return entries, data and data.maxAmount or 1
end
-- EnemyDamageTaken detail records identify the units that damaged this enemy.
-- Never aggregate live/secret data: names become keys and amounts are summed/sorted.
local function FetchEnemyContributors(sessKey, guid, creatureID)
    if InCombatLockdown() or not Public(guid) or not Public(creatureID) then return end
    local data = ReadSession(sessKey, "enemyDamageTaken", {guid=guid, creatureID=creatureID})
    if not Public(data) or type(data) ~= "table" then return end
    local spells = data.combatSpells
    if not Public(spells) or type(spells) ~= "table" then return end
    local byName, entries = {}, {}
    for _, spell in ipairs(spells) do
        if not Public(spell) or type(spell) ~= "table" then return end
        local detail = spell.combatSpellDetails
        if not Public(detail) or type(detail) ~= "table" then return end
        local name, amount = detail.unitName, detail.amount
        if not Public(name) or not Public(amount) or not Public(detail.isMob)
            or not Public(detail.isPet) or not Public(detail.unitClassFilename) then return end
        if type(name) == "string" and name ~= "" and type(amount) == "number"
            and amount > 0 and not detail.isMob and not detail.isPet then
            local entry = byName[name]
            if not entry then
                entry = {name=name, total=0, class=detail.unitClassFilename}
                byName[name] = entry
                entries[#entries+1] = entry
            end
            entry.total = entry.total + amount
        end
    end
    table.sort(entries, function(a,b)
        if a.total == b.total then return a.name < b.name end
        return a.total > b.total
    end)
    return entries
end

local GetClassColor
local function ApplyEnemyTooltip(row, guid, displayName, sessKey, creatureID)
    row:SetScript("OnEnter", function(self)
        if InCombatLockdown() then return end
        local context = self.context
        local guid, displayName, sessKey, creatureID = guid, displayName, sessKey, creatureID
        if context then
            guid, displayName = context.guid, context.name
            sessKey, creatureID = context.session, context.creatureID
        end
        if not UIThingsDB.damageMeter.showTooltip or InCombatLockdown() then return end
        if not Public(displayName) or not Public(guid) or not Public(creatureID) then return end
        if not Present(guid) and not Present(creatureID) then return end
        local entries = FetchEnemyContributors(sessKey, guid, creatureID)
        if not entries or #entries == 0 then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine((displayName or "Unknown") .. " — Top 5 Players", 1, 1, 1)
        for i = 1, math.min(5, #entries) do
            local entry = entries[i]
            local r, g, b = GetClassColor(entry.class)
            GameTooltip:AddDoubleLine(i .. ". " .. entry.name, CompactNumber(entry.total), r, g, b, 1, .82, 0)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

end

-- Rates are fractional API values. Bound their display precision without doing
-- arithmetic or comparisons on secret combat numbers.
local function FormatRate(value)
    if not Present(value) then return "—" end
    if Public(value) then return CompactNumber(math.floor(value + 0.5)) end
    return CompactNumber(value)
end

local function FormatVal(val, mtype)
    if not Present(val) then return "—" end
    if COUNT_TYPES[mtype] then return string.format("%d", val) end
    return CompactNumber(val)
end

-- Class Color
-- ============================================================

GetClassColor = function(class)
    if Public(class) and class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then
        local c = RAID_CLASS_COLORS[class]
        return c.r, c.g, c.b
    end
    return 0.6, 0.6, 0.6
end

-- ============================================================
-- Row Icon / Tooltip Helpers
-- ============================================================

-- mode: "none", "class" (data=classFilename), "player" (self spec), "spell" (data=spellID)
-- classFilename may be secret during live combat — avoid using it as a table key in that case.
local function ApplyRowIcon(row, mode, data)
    local s        = UIThingsDB.damageMeter
    local barH     = s.barHeight or 18
    local iconSize = math.max(12, barH - 2)

    local function anchorNoIcon()
        row.icon:Hide()
        row.nameFS:ClearAllPoints()
        row.nameFS:SetPoint("LEFT",  row.bar, "LEFT",  4, 0)
        row.nameFS:SetPoint("RIGHT", row.bar, "RIGHT", -50, 0)
    end

    if not s.showIcons or mode == "none" then
        anchorNoIcon()
        return
    end

    row.icon:SetSize(iconSize, iconSize)
    local shown = false

    if mode == "player" then
        local specIdx = GetSpecialization and GetSpecialization()
        if specIdx then
            local _, _, _, ic = GetSpecializationInfo(specIdx)
            if ic then
                row.icon:SetTexture(ic)
                row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                shown = true
            end
        end
    elseif mode == "class" and data and type(data) == "string"
            and not (issecretvalue and issecretvalue(data))
            and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[data] then
        row.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
        local l, r, t, b = unpack(CLASS_ICON_TCOORDS[data])
        row.icon:SetTexCoord(l, r, t, b)
        shown = true
    elseif mode == "spell" and data then
        local ic = GetSpellTexture and GetSpellTexture(data)
        if not ic and C_Spell and C_Spell.GetSpellTexture then
            ic = C_Spell.GetSpellTexture(data)
        end
        if ic then
            row.icon:SetTexture(ic)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            shown = true
        end
    end

    if shown then
        row.icon:Show()
        row.nameFS:ClearAllPoints()
        row.nameFS:SetPoint("LEFT",  row.icon, "RIGHT", 4, 0)
        row.nameFS:SetPoint("RIGHT", row.bar,  "RIGHT", -50, 0)
    else
        anchorNoIcon()
    end
end

-- Attach a GameTooltip showing the top 5 abilities for the source at `guid`.
-- Skipped during combat to avoid secret-value arithmetic/sort failures.
local function ApplyRowTooltip(row, guid, displayName, mtype, sessKey, creatureID)
    row:SetScript("OnEnter", function(self)
        if InCombatLockdown() then return end
        local context = self.context
        local guid, displayName, sessKey, creatureID = guid, displayName, sessKey, creatureID
        if context then
            guid, displayName = context.guid, context.name
            sessKey, creatureID = context.session, context.creatureID
        end
        local mtype = context and context.mtype or mtype
        if not UIThingsDB.damageMeter.showTooltip then return end
        if InCombatLockdown() then return end
        if not Present(guid) and not Present(creatureID) then return end
        if not Public(displayName) then return end

        local spells = FetchSpellEntries(sessKey, mtype, guid, creatureID)
        if not spells or #spells == 0 then return end

        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine((displayName or "?") .. " — Top Abilities", 1, 1, 1)
        local n = math.min(5, #spells)
        for i = 1, n do
            local sp = spells[i]
            if not Public(sp.name) or not Public(sp.total) then GameTooltip:Hide(); return end
            local valText = COUNT_TYPES[mtype] and tostring(sp.total) or CompactNumber(sp.total)
            GameTooltip:AddDoubleLine(i .. ". " .. (sp.name or "?"), valText, 0.9, 0.9, 0.9, 1, 0.82, 0)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function ApplyDeathTooltip(row, entry)
    row:SetScript("OnEnter", function(self)
        local entry = self.context and self.context.entry or entry
        if not UIThingsDB.damageMeter.showTooltip then return end
        if InCombatLockdown() or not Public(entry.name) then return end
        local recapID = entry.deathRecapID
        if not recapID or not C_DeathRecap.HasRecapEvents(recapID) then return end
        local events = C_DeathRecap.GetRecapEvents(recapID)
        if not events or #events == 0 then return end
        local maxHealth = C_DeathRecap.GetRecapMaxHealth(recapID)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local title = (entry.name or "?")
        if entry.total > 1 then title = title .. " (" .. entry.total .. " deaths)" end
        GameTooltip:AddLine(title, 1, 0.4, 0.4)
        local n = math.min(8, #events)
        for i = 1, n do
            local ev = events[i]
            local isHeal = ev.event and ev.event:find("HEAL")
            local spellStr = ev.spellName or ev.event or "?"
            local caster = (not ev.hideCaster and ev.sourceName and ev.sourceName ~= "") and ev.sourceName or nil
            local leftText = i == 1 and ("|cffff4444[!]|r " .. spellStr) or spellStr
            if caster then leftText = leftText .. " |cffaaaaaa(" .. caster .. ")|r" end
            local rightText = ""
            if ev.amount then
                local amt = CompactNumber(ev.amount)
                rightText = isHeal and ("|cff44ff44+" .. amt .. "|r") or ("|cffff7777-" .. amt .. "|r")
            end
            if ev.currentHP and maxHealth and maxHealth > 0 then
                local pct = math.floor(ev.currentHP / maxHealth * 100)
                rightText = rightText ~= "" and (rightText .. "  |cff888888" .. pct .. "%|r") or ("|cff888888" .. pct .. "%|r")
            end
            GameTooltip:AddDoubleLine(leftText, rightText, 0.9, 0.9, 0.9, 1, 1, 1)
        end
        if #events > n then
            GameTooltip:AddLine("|cff888888+" .. (#events - n) .. " earlier events|r")
        end
        GameTooltip:AddLine("|cff888888Click to open full death recap|r")
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- ============================================================
-- UI State
-- ============================================================

local mainFrame   = nil
local panes       = {}
local drilldown   = {}   -- drilldown[idx] = { guid, name } or nil
local initialized = false
local dockTicker  = nil

local HEADER_H = 26

-- ============================================================
-- Row Pool (per pane)
-- ============================================================

local function AcquireRow(pool, parent, index)
    local existing = pool[index]
    if existing then
        if not existing:IsShown() then existing:Show() end
        return existing
    end
    local row = CreateFrame("Button", nil, parent)
    row:SetScript("OnHide", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    row.bg  = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    -- StatusBar lets us use SetMinMaxValues/SetValue with secret numbers (no Lua arithmetic needed)
    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetStatusBarTexture("Interface/Buttons/WHITE8x8")
    row.bar:SetPoint("TOPLEFT")
    row.bar:SetPoint("BOTTOMRIGHT")
    row.icon = row.bar:CreateTexture(nil, "OVERLAY")
    row.icon:SetPoint("LEFT", row.bar, "LEFT", 2, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon:Hide()
    row.nameFS = row.bar:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    row.nameFS:SetPoint("LEFT",  row.bar, "LEFT",  4, 0)
    row.nameFS:SetPoint("RIGHT", row.bar, "RIGHT", -50, 0)
    row.nameFS:SetJustifyH("LEFT")
    row.nameFS:SetWordWrap(false)
    row.valFS = row.bar:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    row.valFS:SetPoint("RIGHT", row.bar, "RIGHT", -4, 0)
    row.valFS:SetJustifyH("RIGHT")
    row.dpsFS = row.bar:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    row.dpsFS:SetPoint("BOTTOMRIGHT", row.bar, "BOTTOMRIGHT", -4, 2)
    row.dpsFS:SetJustifyH("RIGHT")
    row.dpsFS:Hide()
    pool[#pool + 1] = row
    return row
end

local function HideUnusedRows(pool, used)
    for index = used + 1, #pool do
        local row = pool[index]
        row.context = nil
        if row:IsShown() then row:Hide() end
    end
end

-- ============================================================
-- Render Pane
-- ============================================================

local function RenderPane(idx)
    local pane = panes[idx]
    if not pane then return end
    if pane.RefreshBtnLabels then pane.RefreshBtnLabels() end
    if not pane.frame:IsShown() then return end
    local s = UIThingsDB.damageMeter
    local cfg = idx == 1 and s.meter1 or s.meter2
    local mtype, sess, dd = cfg.type, cfg.session, drilldown[idx]
    local threat = mtype == "threat"
    local threatEntries, threatMax, mob
    if threat then
        dd, drilldown[idx] = nil, nil
        threatEntries, threatMax, mob = FetchThreat()
    end
    if pane.sessBtn then pane.sessBtn:SetShown(not threat) end -- threat has no past segments
    if threat then
        local mobName = mob and UnitName(mob)
        if mob and Present(mobName) then pane.titleFS:SetFormattedText("Threat: %s", mobName)
        else pane.titleFS:SetText("Threat  [no enemy target]") end
    elseif dd then
        pane.titleFS:SetFormattedText("%s: %s", TYPE_LABEL[mtype] or mtype, dd.name)
    else
        local label = SESSION_FULL[sess] or "Segment"
        if type(sess) == "number" then
            GetSessions()
            label = sessionNameByID[sess] or "Segment"
            local seconds = sessionDurationByID[sess]
            if seconds then label = label .. string.format(" [%02d:%02d]", math.floor(seconds / 60), math.floor(seconds % 60)) end
        end
        pane.titleFS:SetText((TYPE_LABEL[mtype] or mtype) .. "  [" .. label .. "]")
    end
    pane.backBtn:SetShown(dd ~= nil)
    local entries, maximum
    if threat then entries, maximum = threatEntries, threatMax
    elseif dd then entries, maximum = FetchSpellEntries(sess, mtype, dd.guid, dd.creatureID)
    else entries, maximum = FetchEntries(sess, mtype) end
    local barH = s.barHeight or 18
    local barCol = s.barColor or {r=.2,g=.5,b=.9,a=1}
    local bg = s.barBgColor or {r=.12,g=.12,b=.12,a=1}
    local txt = s.barTextColor or {r=1,g=1,b=1,a=1}
    local width = pane.scrollFrame:GetWidth()
    if not width or width <= 0 then width = 200 end
    local order = {}
    if s.pinSelf and not dd then
        for i, entry in ipairs(entries) do if entry.isLocalPlayer then order[#order+1] = i end end
    end
    for i, entry in ipairs(entries) do
        if dd or not s.pinSelf or not entry.isLocalPlayer then order[#order+1] = i end
    end
    local y = 0
    for rowIndex, rank in ipairs(order) do
        local entry = entries[rank]
        local row = AcquireRow(pane.rowPool, pane.scrollContent, rowIndex)
        row:SetPoint("TOPLEFT", pane.scrollContent, "TOPLEFT", 0, -y)
        row:SetSize(width, barH)
        row.bg:SetColorTexture(bg.r, bg.g, bg.b, bg.a or 1)
        row.bar:SetMinMaxValues(0, entry.max or maximum)
        row.bar:SetValue(entry.total)
        if s.useClassColors and not dd then
            local r, g, b = GetClassColor(entry.class)
            row.bar:SetStatusBarColor(r, g, b, .65)
        else row.bar:SetStatusBarColor(barCol.r, barCol.g, barCol.b, barCol.a or 1) end
        local name = entry.name
        if not Present(name) then name = "Unknown" end
        if s.showRank and not dd then row.nameFS:SetFormattedText("%d. %s", rank, name)
        else row.nameFS:SetText(name) end
        row.nameFS:SetTextColor(txt.r, txt.g, txt.b, txt.a or 1)
        local amount = not threat and FormatVal(entry.total, mtype)
        if threat then row.valFS:SetFormattedText("%.0f%%", entry.total) -- 100% pulls aggro
        elseif DPS_TYPES[mtype] and not dd and Present(entry.rate) then
            row.valFS:SetFormattedText("%s  |cffaaaaaa%s/s|r", amount, FormatRate(entry.rate))
        else row.valFS:SetText(amount) end
        row.valFS:SetTextColor(txt.r, txt.g, txt.b, txt.a or 1)
        row.dpsFS:Hide()
        if mtype == "enemyDamageTaken" then ApplyRowIcon(row, "none")
        elseif dd then ApplyRowIcon(row, "spell", entry.spellId)
        elseif entry.isLocalPlayer then ApplyRowIcon(row, "player")
        else ApplyRowIcon(row, "class", entry.class) end
        row.nameFS:SetPoint("RIGHT", row.valFS, "LEFT", -8, 0)
        local previous = row.context
        -- Never compare secret source identities in Lua. Combat already suppresses
        -- breakdowns; outside combat close a tooltip if this row changes source.
        if GameTooltip:IsOwned(row) then
            local changed = InCombatLockdown() or not previous
            if not changed then
                for _, pair in ipairs({{previous.guid,entry.guid},{previous.creatureID,entry.creatureID},
                    {previous.name,name},{previous.session,sess},{previous.mtype,mtype},
                    {previous.deathRecapID,entry.deathRecapID}}) do
                    if not Public(pair[1]) or not Public(pair[2]) or pair[1] ~= pair[2] then changed=true; break end
                end
                if previous.drilldown ~= (dd ~= nil) then changed=true end
            end
            if changed then GameTooltip:Hide() end
        end
        row.context = {guid=entry.guid, creatureID=entry.creatureID, name=name, mtype=mtype,
            session=sess, drilldown=dd ~= nil, entry=entry, deathRecapID=entry.deathRecapID}
        local mode = (dd or threat) and "none" or (entry.deathRecapID and "death" or mtype)
        if row.tooltipMode ~= mode then
            row.tooltipMode = mode
            if mode == "none" then
                row:SetScript("OnEnter", nil)
                row:SetScript("OnLeave", nil)
            elseif mode == "enemyDamageTaken" then ApplyEnemyTooltip(row, nil, nil, nil, nil)
            elseif mode == "death" then ApplyDeathTooltip(row, nil)
            else ApplyRowTooltip(row, nil, nil, nil, nil, nil) end
        end
        if not row.clickBound then
            row.clickBound = true
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row:SetScript("OnClick", function(self, button)
                local context = self.context
                if not context then return end
                if button == "RightButton" then drilldown[idx] = nil
                elseif button == "LeftButton" and not context.drilldown then
                    if context.mtype == "enemyDamageTaken" or context.mtype == "threat" then return end
                    if context.deathRecapID then OpenDeathRecapUI(context.deathRecapID); return end
                    drilldown[idx] = {guid=context.guid, creatureID=context.creatureID, name=context.name}
                else return end
                RenderPane(idx)
            end)
        end
        y = y + barH + 1
    end
    if #entries == 0 then
        local row = AcquireRow(pane.rowPool, pane.scrollContent, 1)
        row:SetPoint("TOPLEFT", pane.scrollContent, "TOPLEFT", 0, 0)
        row:SetSize(width, barH)
        if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
        row.context = nil
        row.tooltipMode = "none"
        row:SetScript("OnEnter", nil)
        row:SetScript("OnLeave", nil)
        row.bg:SetColorTexture(0, 0, 0, 0)
        row.bar:SetMinMaxValues(0, 1)
        row.bar:SetValue(0)
        row.bar:SetStatusBarColor(0, 0, 0, 0)
        row.nameFS:SetText("|cff555555No data|r")
        row.valFS:SetText("")
        row.dpsFS:Hide()
        ApplyRowIcon(row, "none")
        y = barH
    end
    HideUnusedRows(pane.rowPool, math.max(1, #entries))
    -- Do not inspect secret status-bar geometry through the scroll template.
    if not InCombatLockdown() then pane.scrollContent:SetSize(width, math.max(y + 4, 20)) end
end

local function RenderAllPanes()
    local n = UIThingsDB.damageMeter.numMeters or 1
    for i = 1, n do RenderPane(i) end
end

-- ============================================================
-- Session Context Menu
-- ============================================================

local sessMenuFrame   = nil
local sessMenuBtnPool = {}

local RADIO_ON  = "*"
local RADIO_OFF = "-"

local function AcquireSessMenuBtn()
    for _, btn in ipairs(sessMenuBtnPool) do
        if not btn:IsShown() then
            btn:Show()
            return btn
        end
    end
    local btn = CreateFrame("Button", nil, sessMenuFrame)
    btn:SetHeight(22)
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    local dot = btn:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    dot:SetPoint("LEFT", 4, 0)
    dot:SetWidth(14)
    dot:SetJustifyH("LEFT")
    btn.dot = dot
    local fs = btn:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    fs:SetPoint("LEFT", dot, "RIGHT", 2, 0)
    fs:SetPoint("RIGHT", -4, 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    btn.fs = fs
    sessMenuBtnPool[#sessMenuBtnPool + 1] = btn
    return btn
end

local function SetupSessBtn(btn, sessionVal, label, isSelected, menuW, setting)
    btn:SetWidth(menuW)
    btn.dot:SetText(isSelected and RADIO_ON or RADIO_OFF)
    btn.dot:SetTextColor(isSelected and 1 or 0.45, isSelected and 0.8 or 0.45, isSelected and 0 or 0.45)
    btn.fs:SetText(label)
    btn.fs:SetTextColor(isSelected and 1 or 0.85, isSelected and 0.85 or 0.85, isSelected and 0.85 or 0.85)
    btn:SetScript("OnClick", function()
        local pidx = sessMenuFrame.paneIdx
        local cfg = (pidx == 1) and UIThingsDB.damageMeter.meter1 or UIThingsDB.damageMeter.meter2
        cfg[setting or "session"] = sessionVal
        drilldown[pidx] = nil
        entryCache = {}
        RenderPane(pidx)
        sessMenuFrame:Hide()
    end)
end

local function RebuildSessionMenu(paneIdx)
    for _, btn in ipairs(sessMenuBtnPool) do btn:Hide() end

    local cfg         = (paneIdx == 1) and UIThingsDB.damageMeter.meter1 or UIThingsDB.damageMeter.meter2
    local currentSess = cfg.session
    local menuW       = sessMenuFrame:GetWidth() - 6
    local sessions    = GetSessions()
    local yOff        = 3
    local count       = 0

    -- Past sessions, newest first
    for i = #sessions, 1, -1 do
        local sess = sessions[i]
        local sid  = sess.sessionID
        -- Try reading a name from the session object itself
        local rawName = sess.name
        if rawName and issecretvalue and issecretvalue(rawName) then rawName = nil end
        local dur    = sessionDurationByID[sid]
        local durStr = dur and string.format(" [%02d:%02d]", math.floor(dur / 60), math.floor(dur % 60)) or " [--:--]"
        local name   = (rawName and rawName ~= "") and rawName
                       or sessionNameByID[sid]
                       or ("Combat " .. count + 1)
        local btn = AcquireSessMenuBtn()
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", 3, -yOff)
        SetupSessBtn(btn, sid, name .. durStr, currentSess == sid, menuW)
        yOff  = yOff + 23
        count = count + 1
    end

    -- Divider
    if count > 0 then
        sessMenuFrame.divider:ClearAllPoints()
        sessMenuFrame.divider:SetPoint("TOPLEFT",  4, -(yOff + 2))
        sessMenuFrame.divider:SetPoint("TOPRIGHT", -4, -(yOff + 2))
        sessMenuFrame.divider:Show()
        yOff = yOff + 7
    else
        sessMenuFrame.divider:Hide()
    end

    -- "Current Segment"
    local curBtn = AcquireSessMenuBtn()
    curBtn:ClearAllPoints()
    curBtn:SetPoint("TOPLEFT", 3, -yOff)
    SetupSessBtn(curBtn, "current", "Current Segment", currentSess == "current", menuW)
    yOff = yOff + 23

    -- "Overall"
    local allBtn = AcquireSessMenuBtn()
    allBtn:ClearAllPoints()
    allBtn:SetPoint("TOPLEFT", 3, -yOff)
    SetupSessBtn(allBtn, "overall", "Overall", currentSess == "overall", menuW)
    yOff = yOff + 23

    sessMenuFrame:SetHeight(yOff + 3)
end

local function RebuildTypeMenu(paneIdx)
    for _, btn in ipairs(sessMenuBtnPool) do btn:Hide() end
    sessMenuFrame.divider:Hide()
    local cfg = paneIdx == 1 and UIThingsDB.damageMeter.meter1 or UIThingsDB.damageMeter.meter2
    local menuW = sessMenuFrame:GetWidth() - 6
    local yOff = 3
    for _, mtype in ipairs(METER_TYPES) do
        local btn = AcquireSessMenuBtn()
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", 3, -yOff)
        SetupSessBtn(btn, mtype, TYPE_LABEL[mtype] or mtype, cfg.type == mtype, menuW, "type")
        yOff = yOff + 23
    end
    sessMenuFrame:SetHeight(yOff + 3)
end

local function ShowSessionMenu(paneIdx, anchorBtn, isTypeMenu)
    if not sessMenuFrame then
        local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        menu:SetWidth(190)
        menu:SetHeight(74)
        menu:SetFrameStrata("TOOLTIP")
        menu:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, tileSize = 0, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        menu:SetBackdropColor(0.08, 0.08, 0.08, 0.96)
        menu:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        local div = menu:CreateTexture(nil, "OVERLAY")
        div:SetHeight(1)
        div:SetColorTexture(0.35, 0.35, 0.35, 0.8)
        div:Hide()
        menu.divider = div
        menu:Hide()
        sessMenuFrame = menu
    end

    -- Toggle: hide if already showing for this pane
    if sessMenuFrame:IsShown() and sessMenuFrame.paneIdx == paneIdx and sessMenuFrame.isTypeMenu == isTypeMenu then
        sessMenuFrame:Hide()
        return
    end

    sessMenuFrame.paneIdx = paneIdx
    sessMenuFrame.isTypeMenu = isTypeMenu
    sessMenuFrame:SetWidth(isTypeMenu and 230 or 190)
    if isTypeMenu then RebuildTypeMenu(paneIdx)
    else RebuildSessionMenu(paneIdx) end
    sessMenuFrame:ClearAllPoints()
    sessMenuFrame:SetPoint("TOPRIGHT", anchorBtn, "BOTTOMRIGHT", 0, -2)
    sessMenuFrame:Show()
end

-- ============================================================
-- Build Pane
-- ============================================================

local function BuildPane(idx, parent)
    local pane = { rowPool = {} }
    panes[idx]  = pane

    local f = CreateFrame("Frame", nil, parent)
    pane.frame = f
    f:SetScript("OnHide", function()
        if sessMenuFrame and sessMenuFrame.paneIdx == idx then sessMenuFrame:Hide() end
    end)

    -- Header strip
    local hdr = CreateFrame("Frame", nil, f, "BackdropTemplate")
    hdr:SetPoint("TOPLEFT")
    hdr:SetPoint("TOPRIGHT")
    hdr:SetHeight(HEADER_H)
    pane.header = hdr

    -- Title fontstring
    local tfs = hdr:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    tfs:SetPoint("LEFT", 4, 0)
    tfs:SetPoint("RIGHT", -108, 0)
    tfs:SetJustifyH("LEFT")
    tfs:SetWordWrap(false)
    pane.titleFS = tfs

    -- Session toggle button
    local sessBtn = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, hdr, "UIPanelButtonTemplate"))
    sessBtn:SetSize(52, 20)
    sessBtn:SetPoint("RIGHT", -2, 0)
    local ci3 = idx
    sessBtn:SetScript("OnClick", function(self)
        ShowSessionMenu(ci3, self)
    end)
    pane.sessBtn = sessBtn

    -- Type selection menu, sharing the session menu's style and selected marker.
    local typeBtn = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, hdr, "UIPanelButtonTemplate"))
    typeBtn:SetSize(52, 20)
    typeBtn:SetPoint("RIGHT", sessBtn, "LEFT", -2, 0)
    local ci2 = idx
    typeBtn:SetScript("OnClick", function(self)
        ShowSessionMenu(ci2, self, true)
    end)
    pane.typeBtn = typeBtn

    -- Back button (drilldown return)
    local backBtn = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, hdr, "UIPanelButtonTemplate"))
    backBtn:SetSize(44, 20)
    backBtn:SetPoint("LEFT", 2, 0)
    backBtn:SetText("< Bk")
    local ci1 = idx
    backBtn:SetScript("OnClick", function()
        drilldown[ci1] = nil
        RenderPane(ci1)
    end)
    backBtn:Hide()
    pane.backBtn = backBtn

    -- Scroll frame
    local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT",     0, -HEADER_H)
    sf:SetPoint("BOTTOMRIGHT", -20, 0)
    pane.scrollFrame = sf

    local sc = CreateFrame("Frame", nil, sf)
    sc:SetWidth(200)
    sc:SetHeight(1)
    sf:SetScrollChild(sc)
    pane.scrollContent = sc

    pane.RefreshBtnLabels = function()
        local cfg = (idx == 1) and UIThingsDB.damageMeter.meter1 or UIThingsDB.damageMeter.meter2
        if not cfg then return end
        local lbl = TYPE_LABEL[cfg.type] or cfg.type
        typeBtn:SetText(string.sub(lbl, 1, 5))
        local sl
        if type(cfg.session) == "number" then
            sl = "Seg"
        elseif cfg.session == "current" then
            sl = "Cur"
        else
            sl = "All"
        end
        sessBtn:SetText(sl)
    end
    pane.RefreshBtnLabels()

    return pane
end

-- ============================================================
-- Backdrop / Colors
-- ============================================================

local function ApplyBackdrop()
    if not mainFrame then return end
    local s  = UIThingsDB.damageMeter
    local bg = s.bgColor
    local bc = s.borderColor
    local bs = s.borderSize or 1
    mainFrame:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        tile     = false, tileSize = 0, edgeSize = bs,
        insets   = { left = bs, right = bs, top = bs, bottom = bs },
    })
    mainFrame:SetBackdropColor(bg.r, bg.g, bg.b, bg.a)
    mainFrame:SetBackdropBorderColor(bc.r, bc.g, bc.b, bc.a)

    local tc = s.titleBgColor   or { r = 0.1, g = 0.1, b = 0.1, a = 1 }
    local tt = s.titleTextColor or { r = 1, g = 1, b = 1, a = 1 }
    for _, pane in ipairs(panes) do
        if pane.header then
            pane.header:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                tile   = false, tileSize = 0, edgeSize = 0,
                insets = { left = 0, right = 0, top = 0, bottom = 0 },
            })
            pane.header:SetBackdropColor(tc.r, tc.g, tc.b, tc.a)
        end
        if pane.titleFS then
            pane.titleFS:SetTextColor(tt.r, tt.g, tt.b, tt.a)
        end
    end
end

-- ============================================================
-- Layout Panes inside the main frame
-- ============================================================

local function LayoutPanes()
    if not mainFrame then return end
    local s  = UIThingsDB.damageMeter
    local n  = s.numMeters or 1
    local bs = s.borderSize or 1
    local mw = mainFrame:GetWidth()
    local mh = mainFrame:GetHeight()

    local function FixScrollWidth(pane)
        local sfW = pane.scrollFrame:GetWidth()
        if sfW and sfW > 0 then
            pane.scrollContent:SetWidth(sfW)
        end
    end

    if n == 1 then
        local p = panes[1]
        if p then
            p.frame:ClearAllPoints()
            p.frame:SetPoint("TOPLEFT",     mainFrame, "TOPLEFT",     bs,  -bs)
            p.frame:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -bs,  bs)
            p.frame:Show()
            FixScrollWidth(p)
        end
        if panes[2] then panes[2].frame:Hide() end
    else
        local halfW = math.floor(mw / 2) - bs - 1
        local fullH = mh - bs * 2
        for i = 1, 2 do
            local p = panes[i]
            if p then
                p.frame:ClearAllPoints()
                p.frame:SetSize(halfW, fullH)
                if i == 1 then
                    p.frame:SetPoint("TOPLEFT",  mainFrame, "TOPLEFT",  bs,  -bs)
                else
                    p.frame:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -bs, -bs)
                end
                p.frame:Show()
                FixScrollWidth(p)
            end
        end
    end
end

-- ============================================================
-- Position / Dock
-- ============================================================

local function StopDockTicker()
    if dockTicker then dockTicker:Cancel(); dockTicker = nil end
end

local function SyncDocked()
    if not mainFrame then return end
    if InCombatLockdown() then return end
    local dockIdx = UIThingsDB.damageMeter.dockToFrame or 0
    if dockIdx == 0 then return end
    local target = _G["UIThingsCustomFrame" .. dockIdx]
    if not target or not target:IsShown() then return end
    local w        = target:GetWidth()
    local h        = target:GetHeight()
    local cx, cy   = target:GetCenter()
    local pcx, pcy = UIParent:GetCenter()
    if not cx or not pcx then return end
    mainFrame:SetSize(math.max(w, 10), math.max(h, 10))
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint("CENTER", UIParent, "CENTER", cx - pcx, cy - pcy)
    LayoutPanes()
end

local function ApplyPositionAndSize()
    if not mainFrame then return end
    if InCombatLockdown() then return end
    local s    = UIThingsDB.damageMeter
    local dock = s.dockToFrame or 0
    if dock > 0 then
        SyncDocked()
        if not dockTicker then
            dockTicker = C_Timer.NewTicker(1.0, function()
                if UIThingsDB.damageMeter and UIThingsDB.damageMeter.enabled then
                    SyncDocked()
                else
                    StopDockTicker()
                end
            end)
        end
    else
        StopDockTicker()
        local x = s.pos.x or 0
        local y = s.pos.y or 0
        local w = s.width  or 280
        local h = s.height or 400
        mainFrame:SetSize(w, h)
        mainFrame:ClearAllPoints()
        mainFrame:SetPoint("CENTER", UIParent, "CENTER", x, y)
        LayoutPanes()
    end
end

-- ============================================================
-- Create Main Frame
-- ============================================================

local function CreateMainFrame()
    if initialized then return end
    initialized = true

    mainFrame = CreateFrame("Frame", "LunaUITweaks_DamageMeterMain", UIParent, "BackdropTemplate")
    mainFrame:SetFrameStrata(UIThingsDB.damageMeter.frameStrata or "MEDIUM")
    mainFrame:SetMovable(true)
    mainFrame:RegisterForDrag("LeftButton")
    mainFrame:SetScript("OnDragStart", function(self)
        if not UIThingsDB.damageMeter.locked
                and (UIThingsDB.damageMeter.dockToFrame or 0) == 0 then
            self:StartMoving()
        end
    end)
    mainFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local cx, cy   = self:GetCenter()
        local pcx, pcy = UIParent:GetCenter()
        if cx and pcx then
            UIThingsDB.damageMeter.pos.x = math.floor(cx - pcx + 0.5)
            UIThingsDB.damageMeter.pos.y = math.floor(cy - pcy + 0.5)
        end
        if addonTable.DamageMeter.RefreshPosSliders then
            addonTable.DamageMeter.RefreshPosSliders()
        end
    end)

    BuildPane(1, mainFrame)
    BuildPane(2, mainFrame)
end

-- ============================================================
-- Public API
-- ============================================================

local RegisterEvents, UnregisterEvents  -- forward declarations (defined in Events section below)

-- Live numbers refresh every 0.75 s in combat only (combat start to end); out
-- of combat the session events render directly, so nothing runs per frame.
local combatTicker
local function StopCombatRender()
    if combatTicker then combatTicker:Cancel(); combatTicker = nil end
end
local function StartCombatRender()
    if combatTicker then return end
    combatTicker = addonTable.Core.NewTicker(0.75, function()
        if not (UIThingsDB.damageMeter and UIThingsDB.damageMeter.enabled) then StopCombatRender(); return end
        if not (mainFrame and mainFrame:IsShown()) then return end
        combatRenderPending = false
        for i = 1, UIThingsDB.damageMeter.numMeters or 1 do RenderPane(i) end
    end)
end

function addonTable.DamageMeter.Initialize()
    if not UIThingsDB.damageMeter.enabled then
        if mainFrame then mainFrame:Hide() end
        StopDockTicker()
        UnregisterEvents()
        return
    end
    RegisterEvents()
    CreateMainFrame()
    ApplyBackdrop()
    ApplyPositionAndSize()
    mainFrame:EnableMouse(not UIThingsDB.damageMeter.locked)
    mainFrame:Show()
    RenderAllPanes()
    if InCombatLockdown() then StartCombatRender() end -- a /reload in combat
end

function addonTable.DamageMeter.UpdateSettings()
    if not UIThingsDB.damageMeter.enabled then
        if mainFrame then mainFrame:Hide() end
        StopDockTicker()
        UnregisterEvents()
        return
    end
    RegisterEvents()
    CreateMainFrame()
    mainFrame:Show()
    ApplyBackdrop()
    ApplyPositionAndSize()
    mainFrame:EnableMouse(not UIThingsDB.damageMeter.locked)
    RenderAllPanes()
end

function addonTable.DamageMeter.SetLocked(locked)
    UIThingsDB.damageMeter.locked = locked
    if mainFrame then mainFrame:EnableMouse(not locked) end
end

local function ClearSessionState()
    entryCache = {}
    sessionDurationByID, sessionNameByID = {}, {}
    for i = 1, 2 do
        drilldown[i] = nil
        local cfg = i == 1 and UIThingsDB.damageMeter.meter1 or UIThingsDB.damageMeter.meter2
        if cfg and type(cfg.session) == "number" then cfg.session = "current" end
    end
    if mainFrame and mainFrame:IsShown() then RenderAllPanes() end
end

function addonTable.DamageMeter.ResetData()
    if InCombatLockdown() then
        print("Luna damage meter: reset is unavailable during combat.")
        return false
    end
    local ok = pcall(C_DamageMeter.ResetAllCombatSessions)
    if not ok then
        print("Luna damage meter: Blizzard could not reset the session data.")
        return false
    end
    ClearSessionState()
    return true
end

function addonTable.DamageMeter.GetFrame() return mainFrame end
function addonTable.DamageMeter.GetMeterTypes() return METER_TYPES end
function addonTable.DamageMeter.GetMeterTypeLabel(key) return TYPE_LABEL[key] or key end
function addonTable.DamageMeter.GetTypeLabel(t) return TYPE_LABEL[t] or t end

-- Coalesce the paired Overall/Current notifications into one refresh.
local eventsRegistered = false
local refreshPending = false
local function OnSessionUpdated(_, meterType)
    if meterType ~= nil then
        local s = UIThingsDB.damageMeter
        if meterType ~= GetEnumType(s.meter1.type) and meterType ~= GetEnumType(s.meter2.type) then return end
    end
    entryCache = {}
    -- In combat the 0.75 s OnUpdate refresh renders; rendering on every native
    -- notification would bypass that throttle.
    if InCombatLockdown() then combatRenderPending = true; return end
    if refreshPending then return end
    refreshPending = true
    SafeAfter(0, function()
        refreshPending = false
        if eventsRegistered and mainFrame and mainFrame:IsShown() then RenderAllPanes() end
    end)
end

local function OnCurrentSessionUpdated()
    for i = 1, 2 do
        local cfg = i == 1 and UIThingsDB.damageMeter.meter1 or UIThingsDB.damageMeter.meter2
        if cfg and cfg.session ~= "overall" then drilldown[i] = nil end
    end
    OnSessionUpdated()
end

local lastInstance
local pendingResetInstance
local function InstanceKey()
    local inside = IsInInstance()
    if not inside then return nil end
    local _, kind, _, _, _, _, _, id = GetInstanceInfo()
    return tostring(kind) .. ":" .. tostring(id)
end
local function ShouldPromptForReset()
    local settings = UIThingsDB.damageMeter
    return eventsRegistered and settings and settings.enabled and settings.clearOnInstance
end

-- Luna's own dialog (Style.Confirm), not StaticPopup: showing/hiding a StaticPopup
-- from addon code taints Blizzard's shared popup list, and later secure
-- StaticPopup_Hide calls (e.g. Guild Control UI on leaving an instance) are blocked.
local RESET_PROMPT = "LunaDamageMeterResetPrompt"
local function HideResetPrompt()
    LunaUITweaksAPI.Style.HideConfirm(RESET_PROMPT)
end

local function ShowPendingResetPrompt()
    if not pendingResetInstance then return end
    if not ShouldPromptForReset() or pendingResetInstance ~= InstanceKey() then
        pendingResetInstance = nil
        return
    end
    -- ResetData cannot run in combat; wait until the player can answer and reset.
    if InCombatLockdown() then return end
    LunaUITweaksAPI.Style.Confirm{ key = RESET_PROMPT, title = "Damage Meter", accept = YES or "Yes", cancel = NO or "No",
        text = "Clear damage meter history for this instance?\n\nThis clears shared Luna and Blizzard damage meter history.",
        data = pendingResetInstance, onAccept = function(instance)
            if ShouldPromptForReset() and instance == InstanceKey() and not InCombatLockdown() then
                addonTable.DamageMeter.ResetData()
            end
        end }
    pendingResetInstance = nil
end
local function OnZoneChanged()
    local nextInstance = InstanceKey()
    local changed = nextInstance ~= lastInstance
    lastInstance = nextInstance
    if changed then
        pendingResetInstance = nil
        HideResetPrompt()
        if nextInstance and ShouldPromptForReset() then
            pendingResetInstance = nextInstance
        end
    end
    ShowPendingResetPrompt()
end
local function OnEnteringWorld()
    entryCache = {}
    -- Both events can fire for one entry. Share the transition check so only one
    -- prompt appears, and don't overwrite the previous instance before checking.
    OnZoneChanged()
    SafeAfter(1, addonTable.DamageMeter.Initialize)
end

-- A new target means a different threat table: don't wait for the next tick.
local function OnTargetChanged()
    if not (mainFrame and mainFrame:IsShown()) then return end
    local s = UIThingsDB.damageMeter
    for i = 1, s.numMeters or 1 do
        local cfg = i == 1 and s.meter1 or s.meter2
        if cfg and cfg.type == "threat" then RenderPane(i) end
    end
end

local handlers = {
    PLAYER_TARGET_CHANGED = OnTargetChanged,
    PLAYER_REGEN_ENABLED = function()
        StopCombatRender()
        -- Flush an update that arrived after the last in-combat render.
        combatRenderPending = false
        OnSessionUpdated()
        ShowPendingResetPrompt()
    end,
    PLAYER_REGEN_DISABLED = function()
        -- A breakdown opened before combat must not remain visible as live data changes.
        if GameTooltip then
            for _, pane in pairs(panes) do
                for _, row in ipairs(pane.rowPool) do
                    if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
                end
            end
        end
        StartCombatRender()
        OnSessionUpdated()
    end,
    DAMAGE_METER_COMBAT_SESSION_UPDATED = OnSessionUpdated,
    DAMAGE_METER_CURRENT_SESSION_UPDATED = OnCurrentSessionUpdated,
    DAMAGE_METER_RESET = ClearSessionState,
    ADDON_RESTRICTION_STATE_CHANGED = function() OnSessionUpdated() end,
    PLAYER_ENTERING_WORLD = OnEnteringWorld,
    ZONE_CHANGED_NEW_AREA = OnZoneChanged,
}
RegisterEvents = function()
    if eventsRegistered then return end
    eventsRegistered = true
    lastInstance = InstanceKey()
    for event, handler in pairs(handlers) do EventBus.Register(event, handler, "DamageMeter") end
end
UnregisterEvents = function()
    pendingResetInstance = nil
    HideResetPrompt()
    StopCombatRender()
    if not eventsRegistered then return end
    eventsRegistered = false
    for event, handler in pairs(handlers) do EventBus.Unregister(event, handler) end
end

-- Layout Mode integration
addonTable.LayoutMode.RegisterModule("DamageMeter", {
    setLocked = function(locked)
        if UIThingsDB.damageMeter then UIThingsDB.damageMeter.locked = locked end
    end,
    apply = function() addonTable.DamageMeter.UpdateSettings() end,
})
-- Docked meters follow their frame, so only the undocked meter gets a handle.
addonTable.LayoutMode.RegisterTarget("Damage meter", function() return _G.LunaUITweaks_DamageMeterMain end, function()
    local db = UIThingsDB.damageMeter
    return db and db.enabled and (db.dockToFrame or 0) == 0
end)
