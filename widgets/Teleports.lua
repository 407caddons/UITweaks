local addonName, addonTable = ...
local Widgets = addonTable.Widgets
local EventBus = addonTable.EventBus

-- Teleport Data
local TELEPORT_DATA = {
    {
        category = "Classic",
        spells = {
            "Teleport: Stormwind", "Teleport: Orgrimmar", "Teleport: Ironforge",
            "Teleport: Undercity", "Teleport: Darnassus", "Teleport: Thunder Bluff",
            "Teleport: Exodar", "Teleport: Silvermoon",
            "Teleport: Theramore", "Teleport: Stonard",
        }
    },
    { category = "TBC",       spells = { "Teleport: Shattrath" } },
    { category = "WotLK",     spells = { "Teleport: Dalaran - Northrend", "Ancient Teleport: Dalaran" } },
    { category = "Cataclysm", spells = { "Teleport: Tol Barad" } },
    { category = "MoP",       spells = { "Teleport: Vale of Eternal Blossoms" } },
    { category = "WoD",       spells = { "Teleport: Stormshield", "Teleport: Warspear" } },
    {
        category = "Legion",
        spells = {
            "Teleport: Dalaran - Broken Isles",
            "Teleport: Hall of the Guardian",
        }
    },
    { category = "BfA",          spells = { "Teleport: Boralus", "Teleport: Dazar'alor" } },
    { category = "Shadowlands",  spells = { "Teleport: Oribos" } },
    { category = "Dragonflight", spells = { "Teleport: Valdrakken" } },
    { category = "TWW",          spells = { "Teleport: Dornogal" } },
}

local PORTAL_DATA = {
    {
        category = "Classic",
        spells = {
            "Portal: Stormwind", "Portal: Orgrimmar", "Portal: Ironforge",
            "Portal: Undercity", "Portal: Darnassus", "Portal: Thunder Bluff",
            "Portal: Exodar", "Portal: Silvermoon",
            "Portal: Theramore", "Portal: Stonard",
        }
    },
    { category = "TBC",          spells = { "Portal: Shattrath" } },
    { category = "WotLK",        spells = { "Portal: Dalaran - Northrend" } },
    { category = "Cataclysm",    spells = { "Portal: Tol Barad" } },
    { category = "MoP",          spells = { "Portal: Vale of Eternal Blossoms" } },
    { category = "WoD",          spells = { "Portal: Stormshield", "Portal: Warspear" } },
    { category = "Legion",       spells = { "Portal: Dalaran - Broken Isles" } },
    { category = "BfA",          spells = { "Portal: Boralus", "Portal: Dazar'alor" } },
    { category = "Shadowlands",  spells = { "Portal: Oribos" } },
    { category = "Dragonflight", spells = { "Portal: Valdrakken" } },
    { category = "TWW",          spells = { "Portal: Dornogal" } },
}

local CLASS_TELEPORTS = {
    { className = "DEATHKNIGHT", spells = { "Death Gate" } },
    { className = "DRUID",       spells = { "Dreamwalk" } },
    { className = "MONK",        spells = { "Zen Pilgrimage" } },
    { className = "SHAMAN",      spells = { "Astral Recall" } },
    { className = "WARLOCK",     spells = { "Demonic Gateway" } },
}

local function IsSpellKnownByName(spellName)
    local info = C_Spell.GetSpellInfo(spellName)
    if info and info.spellID then
        return IsPlayerSpell(info.spellID)
    end
    return false
end

-- Deduplication Sets
local hardcodedSpells = {}
for _, group in ipairs(TELEPORT_DATA) do
    for _, spellName in ipairs(group.spells) do hardcodedSpells[spellName] = true end
end
for _, group in ipairs(PORTAL_DATA) do
    for _, spellName in ipairs(group.spells) do hardcodedSpells[spellName] = true end
end
for _, classData in ipairs(CLASS_TELEPORTS) do
    for _, spellName in ipairs(classData.spells) do hardcodedSpells[spellName] = true end
end

-- Helper to get destination from tooltip
local function GetTeleportDestFromTooltip(spellName)
    local info = C_Spell.GetSpellInfo(spellName)
    if not info or not info.spellID then return nil end

    local tooltipData = C_TooltipInfo.GetSpellByID(info.spellID)
    if not tooltipData then return nil end

    for _, line in ipairs(tooltipData.lines) do
        if line.leftText then
            local dest = line.leftText:match("to (.+)%.?")
            if dest then
                dest = dest:gsub("%.$", "")
                if dest:find("^the entrance to ") then
                    dest = dest:sub(17)
                elseif dest:find("^entrance to ") then
                    dest = dest:sub(13)
                elseif dest:find("^the ") then
                    dest = dest:sub(5)
                end
                return dest
            end
        end
    end
    return nil
end

-- Spellbook scan cache (invalidated on spell changes)
local cachedScanGroups = nil
local cachedScanUngrouped = nil

local function InvalidateTeleportCache()
    cachedScanGroups = nil
    cachedScanUngrouped = nil
end

-- Invalidate cache when spells change (talent swap, level up, etc.) — registered in ApplyEvents

-- Scan Spellbook (results cached until spells change)
local function ScanSpellbookForTeleports()
    if cachedScanGroups and cachedScanUngrouped then
        return cachedScanGroups, cachedScanUngrouped
    end

    local groups = {}
    local ungrouped = {}
    local seen = {}
    local numLines = C_SpellBook.GetNumSpellBookSkillLines()
    for skillLineIdx = 1, numLines do
        local skillLineInfo = C_SpellBook.GetSpellBookSkillLineInfo(skillLineIdx)
        if skillLineInfo then
            local offset = skillLineInfo.itemIndexOffset
            local numEntries = skillLineInfo.numSpellBookItems
            for i = offset + 1, offset + numEntries do
                local bookItemInfo = C_SpellBook.GetSpellBookItemInfo(i, Enum.SpellBookSpellBank.Player)
                if bookItemInfo then
                    if bookItemInfo.itemType == Enum.SpellBookItemType.Flyout and bookItemInfo.actionID then
                        local flyoutID = bookItemInfo.actionID
                        local flyoutName, flyoutDesc, numSlots, isKnownFlyout = GetFlyoutInfo(flyoutID)
                        if flyoutName and (flyoutName:find("Teleport") or flyoutName:find("Dungeon") or flyoutName:find("Path")) then
                            local groupSpells = {}
                            if numSlots and numSlots > 0 then
                                for slot = 1, numSlots do
                                    local spellID, overrideSpellID, isKnown, spellName = GetFlyoutSlotInfo(flyoutID, slot)
                                    if isKnown and spellName and not hardcodedSpells[spellName] and not seen[spellName] then
                                        seen[spellName] = true
                                        table.insert(groupSpells, spellName)
                                    end
                                end
                            end
                            if #groupSpells > 0 then
                                table.insert(groups, { name = flyoutName, spells = groupSpells })
                            end
                        end
                    elseif bookItemInfo.spellID then
                        local spellInfo = C_Spell.GetSpellInfo(bookItemInfo.spellID)
                        if spellInfo and spellInfo.name then
                            local name = spellInfo.name
                            if not hardcodedSpells[name] and not seen[name] then
                                if name:find("^Teleport:") or name:find("^Ancient Teleport:") or name:find("^Portal:") or name:find("^Path of ") or name:find("^Hero's Path:") then
                                    if IsPlayerSpell(bookItemInfo.spellID) then
                                        seen[name] = true
                                        table.insert(ungrouped, name)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    cachedScanGroups = groups
    cachedScanUngrouped = ungrouped
    return groups, ungrouped
end

-- Module Init
table.insert(Widgets.moduleInits, function()
    local teleportFrame = Widgets.CreateWidgetFrame("Teleports", "teleports")
    teleportFrame:RegisterForClicks("AnyUp")

    local function OnSpellsChanged()
        InvalidateTeleportCache()
        if teleportFrame.MarkMenuDirty then teleportFrame.MarkMenuDirty() end
    end
    local function OnCombatStart()
        if teleportFrame.PrimeMenu then teleportFrame.PrimeMenu() end
    end
    teleportFrame.ApplyEvents = function(enabled)
        if enabled then
            EventBus.Register("SPELLS_CHANGED", OnSpellsChanged, "W:Teleports")
            EventBus.Register("PLAYER_TALENT_UPDATE", OnSpellsChanged, "W:Teleports")
            EventBus.Register("PLAYER_REGEN_DISABLED", OnCombatStart, "W:Teleports")
        else
            EventBus.Unregister("SPELLS_CHANGED", OnSpellsChanged)
            EventBus.Unregister("PLAYER_TALENT_UPDATE", OnSpellsChanged)
            EventBus.Unregister("PLAYER_REGEN_DISABLED", OnCombatStart)
        end
    end

    -- ==================== Panels ====================
    -- The panels hold secure spell buttons, so they are protected: in combat
    -- only secure snippets may show or hide them. The whole menu (main panel
    -- plus one sub panel per category) is built out of combat, each time it is
    -- opened and as combat starts if spells changed; in combat the widget's
    -- secure overlay, the category buttons, the close buttons, Escape and the
    -- click-outside catcher only show and hide what was built.
    local function StylePanel(panel)
        panel:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        panel:SetBackdropColor(0.1, 0.1, 0.1, 0.9)
        panel:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        panel:EnableMouse(true)
    end
    local function SecureClose(panel, name)
        local btn = CreateFrame("Button", name, panel, "UIPanelCloseButton,SecureHandlerClickTemplate")
        btn:SetPoint("TOPRIGHT", -2, -2)
        btn:SetSize(20, 20)
        btn:RegisterForClicks("AnyUp")
        btn:SetFrameRef("panel", panel)
        btn:SetAttribute("_onclick", [[ self:GetFrameRef("panel"):Hide() ]])
        return btn
    end

    -- ==================== Main Panel ====================
    local teleportPanel = CreateFrame("Frame", "LunaUITweaksTeleportPanel", UIParent, "BackdropTemplate,SecureHandlerShowHideTemplate")
    teleportPanel:SetSize(220, 200)
    teleportPanel:SetPoint("BOTTOM", teleportFrame, "TOP", 0, 5)
    teleportPanel:SetFrameStrata("DIALOG")
    teleportPanel:SetFrameLevel(100)
    StylePanel(teleportPanel)
    teleportPanel:Hide()

    -- Escape closes it through a secure binding while shown (UISpecialFrames
    -- would Hide it from insecure code, blocked in combat).
    SecureClose(teleportPanel, "LunaUITweaksTeleportClose")
    teleportPanel:SetAttribute("_onshow", [[ self:SetBindingClick(true, "ESCAPE", "LunaUITweaksTeleportClose", "LeftButton") ]])
    teleportPanel:SetAttribute("_onhide", [[ self:ClearBindings() ]])

    -- Click outside to close: a secure child under the panel covering the screen.
    local dismissFrame = CreateFrame("Button", nil, teleportPanel, "SecureHandlerClickTemplate")
    dismissFrame:SetFrameLevel(90)
    dismissFrame:SetAllPoints(UIParent)
    dismissFrame:RegisterForClicks("AnyUp")
    dismissFrame:SetFrameRef("panel", teleportPanel)
    dismissFrame:SetAttribute("_onclick", [[ self:GetFrameRef("panel"):Hide() ]])

    local panelTitle = teleportPanel:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
    panelTitle:SetPoint("TOP", 0, -8)
    panelTitle:SetText("Teleports")

    local contentFrame = CreateFrame("Frame", nil, teleportPanel)
    contentFrame:SetPoint("TOPLEFT", 8, -30)
    contentFrame:SetPoint("TOPRIGHT", -8, -30)

    -- ==================== Submenu Panels ====================
    -- One per category, children of the main panel (they hide with it).
    local subPanels = {}
    local function SubPanel(index)
        local panel = subPanels[index]
        if panel then return panel end
        panel = CreateFrame("Frame", nil, teleportPanel, "BackdropTemplate")
        panel:SetSize(220, 200)
        panel:SetFrameLevel(110) -- Higher than main panel
        panel:SetPoint("TOPLEFT", teleportPanel, "TOPRIGHT", 2, 0)
        StylePanel(panel)
        panel:Hide()
        panel.title = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
        panel.title:SetPoint("TOP", 0, -8)
        SecureClose(panel)
        panel.content = CreateFrame("Frame", nil, panel)
        panel.content:SetPoint("TOPLEFT", 8, -30)
        panel.content:SetPoint("TOPRIGHT", -8, -30)
        panel.buttons = {}
        subPanels[index] = panel
        return panel
    end

    -- Button Pools
    local function HoverScripts(btn)
        btn:SetScript("OnEnter", function(self)
            self:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
            self:SetBackdropColor(0.3, 0.3, 0.6, 0.5)
        end)
        btn:SetScript("OnLeave", function(self)
            self:SetBackdrop(nil)
        end)
    end

    -- Category rows: secure, showing their own sub panel and hiding the others.
    local categoryPool = {}
    local function AcquireCategoryButton(parent)
        local btn = table.remove(categoryPool)
        if not btn then
            btn = CreateFrame("Button", nil, parent, "SecureHandlerClickTemplate, BackdropTemplate")
            btn.isCategory = true
            btn:RegisterForClicks("AnyUp")
            btn.label = btn:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
            btn.label:SetPoint("LEFT", 6, 0)
            btn.arrow = btn:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
            btn.arrow:SetPoint("RIGHT", -6, 0)
            btn:SetAttribute("_onclick", [[
                local mine = self:GetAttribute("sub")
                for i = 1, self:GetAttribute("sub-count") or 0 do
                    local sub = self:GetFrameRef("sub" .. i)
                    if sub then
                        if i == mine and not sub:IsShown() then sub:Show() else sub:Hide() end
                    end
                end
            ]])
            HoverScripts(btn)
        end
        btn:SetParent(parent)
        btn:Show()
        return btn
    end

    local securePool = {}
    local function AcquireSecureButton(parent)
        local btn = table.remove(securePool)
        if not btn then
            btn = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate, BackdropTemplate")
            btn:SetSize(200, 20)
            btn:RegisterForClicks("AnyDown", "AnyUp")
            btn.label = btn:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
            btn.label:SetPoint("LEFT", 6, 0)
            HoverScripts(btn)
        end
        btn:SetParent(parent)
        btn:Show()
        return btn
    end

    local function ReleaseButton(btn)
        btn:Hide()
        btn:SetParent(nil)
        btn:ClearAllPoints()
        if btn.isCategory then
            btn:SetAttribute("sub", nil)
            table.insert(categoryPool, btn)
        else
            btn:SetAttribute("type", nil)
            btn:SetAttribute("spell", nil)
            btn:SetScript("PostClick", nil)
            table.insert(securePool, btn)
        end
    end

    -- After a cast the menu closes (out of combat; in combat it stays open,
    -- closed with its buttons, Escape or a click outside).
    local function CloseAfterCast()
        if not InCombatLockdown() then teleportPanel:Hide() end
    end

    local mainButtons = {}
    local noSpellsText
    local subCount = 0

    local function ClearPanels()
        for _, btn in ipairs(mainButtons) do ReleaseButton(btn) end
        wipe(mainButtons)
        for _, panel in ipairs(subPanels) do
            for _, btn in ipairs(panel.buttons) do ReleaseButton(btn) end
            wipe(panel.buttons)
            panel:Hide()
        end
        subCount = 0
        if noSpellsText then noSpellsText:Hide() end
    end

    -- Fill the next sub panel with a category's spells; returns its index.
    local function BuildSubMenu(categoryName, spells)
        subCount = subCount + 1
        local panel = SubPanel(subCount)
        panel.title:SetText(categoryName)
        local yOffset = 0

        table.sort(spells)
        for _, spellName in ipairs(spells) do
            local displayName = spellName
            if spellName:find("Path of") or spellName:find("Hero's Path") or spellName:find("Ancient Teleport") then
                local tooltipDest = GetTeleportDestFromTooltip(spellName)
                if tooltipDest then
                    displayName = tooltipDest
                else
                    displayName = spellName:gsub("^Hero's Path: ", "")
                end
            else
                displayName = spellName:gsub("^Teleport: ", ""):gsub("^Portal: ", "")
            end

            local btn = AcquireSecureButton(panel.content)
            btn:SetSize(200, 20)
            btn:SetPoint("TOPLEFT", 0, yOffset)
            btn:SetAttribute("type", "spell")
            btn:SetAttribute("spell", spellName)
            btn.label:SetText(displayName)
            btn:SetScript("PostClick", CloseAfterCast)

            table.insert(panel.buttons, btn)
            yOffset = yOffset - 21
        end

        local panelHeight = math.min(math.abs(yOffset) + 40, 500)
        panel:SetSize(220, panelHeight)
        panel.content:SetHeight(math.abs(yOffset) + 10)
        return subCount
    end

    local function AddMenuButton(text, yOffset, categoryName, spells)
        local btn = AcquireCategoryButton(contentFrame)
        btn:SetSize(200, 22)
        btn:SetPoint("TOPLEFT", 0, yOffset)
        btn.label:SetText(text)
        btn.arrow:SetText(">")
        btn:SetAttribute("sub", BuildSubMenu(categoryName, spells))
        table.insert(mainButtons, btn)
        return btn
    end

    local function AddDirectSpellButton(spellName, displayName, yOffset)
        local btn = AcquireSecureButton(contentFrame)
        btn:SetSize(200, 22)
        btn:SetPoint("TOPLEFT", 0, yOffset)
        btn:SetAttribute("type", "spell")
        btn:SetAttribute("spell", spellName)
        btn.label:SetText(displayName)
        btn:SetScript("PostClick", CloseAfterCast)
        table.insert(mainButtons, btn)
        return btn
    end

    -- Secure overlay on the widget: its click opens/closes the main panel (any
    -- time, combat included); a PreClick rebuilds the menu first out of combat.
    local overlay = CreateFrame("Button", nil, teleportFrame, "SecureHandlerClickTemplate")
    overlay:SetAllPoints(teleportFrame)
    overlay:RegisterForClicks("AnyUp")
    overlay:SetFrameRef("panel", teleportPanel)
    overlay:SetAttribute("_onclick", [[
        local panel = self:GetFrameRef("panel")
        if panel:IsShown() then
            panel:Hide()
            return
        end
        for i = 1, self:GetAttribute("sub-count") or 0 do
            local sub = self:GetFrameRef("sub" .. i)
            if sub then sub:Hide() end
        end
        panel:Show()
    ]])
    -- Dragging (widgets unlocked) goes on to the widget frame.
    overlay:RegisterForDrag("LeftButton")
    overlay:SetScript("OnDragStart", function()
        local drag = teleportFrame:GetScript("OnDragStart")
        if drag then drag(teleportFrame) end
    end)
    overlay:SetScript("OnDragStop", function()
        local drag = teleportFrame:GetScript("OnDragStop")
        if drag then drag(teleportFrame) end
    end)

    -- Every category button and the overlay know every sub panel.
    local function ShareSubPanels()
        local holders = { overlay }
        for _, btn in ipairs(mainButtons) do
            if btn.isCategory then holders[#holders + 1] = btn end
        end
        for _, holder in ipairs(holders) do
            for i = 1, subCount do holder:SetFrameRef("sub" .. i, subPanels[i]) end
            holder:SetAttribute("sub-count", subCount)
        end
    end

    local menuDirty = true
    -- Build Main Menu
    local function ShowMainMenu()
        if InCombatLockdown() then return end
        ClearPanels()

        local yOffset = 0
        local _, classFileName = UnitClass("player")
        local isMage = (classFileName == "MAGE")
        local hasAnything = false

        local dungeonGroups, ungrouped = ScanSpellbookForTeleports()

        -- Current Season
        local currentSeasonSpells = {}
        local seasonMaps = C_ChallengeMode.GetMapTable()
        if seasonMaps and #seasonMaps > 0 then
            local mapNames = {}
            for _, mapID in ipairs(seasonMaps) do
                local name = C_ChallengeMode.GetMapUIInfo(mapID)
                if name then
                    mapNames[name] = true
                    if name:find("^The ") then mapNames[name:sub(5)] = true else mapNames["The " .. name] = true end
                end
            end

            local function IsCurrentSeason(spellName)
                local dest = GetTeleportDestFromTooltip(spellName)
                if not dest then
                    dest = spellName:gsub("^Teleport: ", ""):gsub("^Portal: ", ""):gsub("^Hero's Path: ", ""):gsub(
                        "^Ancient Teleport: ", "")
                end
                for mapName in pairs(mapNames) do
                    if dest == mapName or dest:find(mapName, 1, true) or mapName:find(dest, 1, true) then return true end
                end
                return false
            end

            local seenSeason = {}
            for _, group in ipairs(dungeonGroups) do
                for _, spell in ipairs(group.spells) do
                    if not seenSeason[spell] and IsCurrentSeason(spell) then
                        seenSeason[spell] = true
                        table.insert(currentSeasonSpells, spell)
                    end
                end
            end
            for _, spell in ipairs(ungrouped) do
                if not seenSeason[spell] and IsCurrentSeason(spell) then
                    seenSeason[spell] = true
                    table.insert(currentSeasonSpells, spell)
                end
            end
        end

        if #currentSeasonSpells > 0 then
            hasAnything = true
            AddMenuButton("Current Season (" .. #currentSeasonSpells .. ")", yOffset, "Current Season", currentSeasonSpells)
            yOffset = yOffset - 23
        end

        -- Mage Teleports
        if isMage then
            local allTeleports = {}
            for _, group in ipairs(TELEPORT_DATA) do
                for _, spellName in ipairs(group.spells) do
                    if IsSpellKnownByName(spellName) then table.insert(allTeleports, spellName) end
                end
            end
            if #allTeleports > 0 then
                hasAnything = true
                AddMenuButton("Teleports (" .. #allTeleports .. ")", yOffset, "Teleports", allTeleports)
                yOffset = yOffset - 23
            end

            local allPortals = {}
            for _, group in ipairs(PORTAL_DATA) do
                for _, spellName in ipairs(group.spells) do
                    if IsSpellKnownByName(spellName) then table.insert(allPortals, spellName) end
                end
            end
            if #allPortals > 0 then
                hasAnything = true
                AddMenuButton("Portals (" .. #allPortals .. ")", yOffset, "Portals", allPortals)
                yOffset = yOffset - 23
            end
        end

        -- Class Teleports
        for _, classData in ipairs(CLASS_TELEPORTS) do
            for _, spellName in ipairs(classData.spells) do
                if IsSpellKnownByName(spellName) then
                    hasAnything = true
                    AddDirectSpellButton(spellName, spellName, yOffset)
                    yOffset = yOffset - 23
                end
            end
        end

        -- Dungeon Teleports
        for _, group in ipairs(dungeonGroups) do
            hasAnything = true
            local catName = group.name:gsub("^Hero's Path: ", "")
            AddMenuButton(catName .. " (" .. #group.spells .. ")", yOffset, catName, group.spells)
            yOffset = yOffset - 23
        end

        -- Ungrouped
        for _, spellName in ipairs(ungrouped) do
            hasAnything = true
            local displayName = spellName:gsub("^Teleport: ", ""):gsub("^Portal: ", ""):gsub("^Hero's Path: ", "")
            AddDirectSpellButton(spellName, displayName, yOffset)
            yOffset = yOffset - 23
        end

        if not hasAnything then
            noSpellsText = noSpellsText or contentFrame:CreateFontString(nil, "OVERLAY", "LunaFontDisable")
            noSpellsText:SetPoint("TOPLEFT", 6, yOffset)
            noSpellsText:SetText("No teleports available")
            noSpellsText:Show()
            yOffset = yOffset - 20
        end

        local panelHeight = math.min(math.abs(yOffset) + 42, 500)
        teleportPanel:SetSize(220, panelHeight)
        contentFrame:SetHeight(math.abs(yOffset) + 10)
        ShareSubPanels()
        menuDirty = false
    end

    overlay:SetScript("PreClick", function()
        if InCombatLockdown() or teleportPanel:IsShown() then return end
        ShowMainMenu()
        teleportPanel:ClearAllPoints()
        teleportPanel:SetPoint("BOTTOM", teleportFrame, "TOP", 0, 5)
    end)

    -- Combat start (last moment before lockdown): rebuild a stale menu so it
    -- opens in combat with the current spells.
    teleportFrame.MarkMenuDirty = function() menuDirty = true end
    teleportFrame.PrimeMenu = function()
        if not menuDirty or InCombatLockdown() or teleportPanel:IsShown() or not teleportFrame:IsShown() then return end
        ShowMainMenu()
        teleportPanel:ClearAllPoints()
        teleportPanel:SetPoint("BOTTOM", teleportFrame, "TOP", 0, 5)
    end

    teleportFrame.UpdateContent = function(self)
        self.text:SetText("Teleports")
    end
end)
