local addonName, addonTable = ...

addonTable.Widgets = {}
local Widgets = addonTable.Widgets

local frames = {}
local updateInterval = 1.0
local widgetTicker = nil
local layoutDirty = true
local function SetTracking(frame, enabled)
    if frame.trackingEnabled == enabled then return end
    frame.trackingEnabled = enabled
    if frame.ApplyEvents then frame.ApplyEvents(enabled) end
end
Widgets.moduleInits = {}

-- Estimate M+ score for a timed run at a given key level
-- Community-known formula: base score ≈ 37.5 + (level * 7.5)
function Widgets.EstimateTimedScore(keystoneLevel)
    if not keystoneLevel or keystoneLevel < 2 then return 0 end
    return math.floor(37.5 + (keystoneLevel * 7.5))
end

-- Estimate rating gain from timing a key at a given level for a specific dungeon
-- Returns: estimatedGain, estimatedScore, currentBest
function Widgets.EstimateRatingGain(mapID, keystoneLevel)
    if not mapID or not keystoneLevel then return 0, 0, 0 end
    local estimatedScore = Widgets.EstimateTimedScore(keystoneLevel)
    local currentBest = 0
    -- GetSeasonBestForMap returns (intimeInfo, overtimeInfo) as MapSeasonBestInfo tables
    -- Try to get overall dungeon score via GetMapScoreInfo first, fallback to season best
    local intimeInfo, overtimeInfo = C_MythicPlus.GetSeasonBestForMap(mapID)
    if intimeInfo and intimeInfo.dungeonScore then
        currentBest = intimeInfo.dungeonScore
    end
    if overtimeInfo and overtimeInfo.dungeonScore and overtimeInfo.dungeonScore > currentBest then
        currentBest = overtimeInfo.dungeonScore
    end
    local gain = math.max(0, estimatedScore - currentBest)
    return gain, estimatedScore, currentBest
end

-- Helper to create a widget frame
function Widgets.CreateWidgetFrame(name, configKey)
    local f = CreateFrame("Button", "LunaUITweaks_Widget_" .. name, UIParent)
    f:SetSize(100, 20)
    if addonTable.LayoutMode then
        addonTable.LayoutMode.RegisterTarget("Widget: " .. name, function() return f end, function()
            local db=UIThingsDB.widgets
            if addonTable.Client and not addonTable.Client.SupportsWidget(configKey) then return false end
            if not db or not db.enabled or not db[configKey] or not db[configKey].enabled then return false end
            local anchorName=db[configKey].anchor
            if anchorName and UIThingsDB.frames and UIThingsDB.frames.enabled then
                for i,data in ipairs(UIThingsDB.frames.list or {}) do
                    if data.isAnchor and data.name==anchorName and _G["UIThingsCustomFrame"..i] then return false end
                end
            end
            return true
        end)
    end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not UIThingsDB.widgets.locked then
            self:StartMoving()
            self.isMoving = true
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self.isMoving = false

        -- Calculate relative directly
        local cx, cy = self:GetCenter()
        local pcx, pcy = UIParent:GetCenter()
        if not cx or not pcx then return end

        local x = cx - pcx
        local y = cy - pcy

        -- Re-anchor to CENTER
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "CENTER", x, y)

        UIThingsDB.widgets[configKey].point = "CENTER"
        UIThingsDB.widgets[configKey].relPoint = "CENTER"
        UIThingsDB.widgets[configKey].x = x
        UIThingsDB.widgets[configKey].y = y
        self.coords:SetText(string.format("(%.0f, %.0f)", x, y))
    end)

    f.text = f:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
    f.text:SetPoint("CENTER")

    -- Background for dragging visibility
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 1, 0, 0.3)
    f.bg:Hide()

    -- Coordinates text (hidden by default)
    f.coords = f:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    f.coords:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 2)
    f.coords:Hide()

    local function UpdateDrag(self)
        if self.isMoving then
            local cx, cy = self:GetCenter()
            local pcx, pcy = UIParent:GetCenter()
            if cx and pcx then
                local x = cx - pcx
                local y = cy - pcy
                self.coords:SetText(string.format("(%.0f, %.0f)", x, y))
            end
        end
    end
    f:HookScript("OnDragStart", function(self)
        if self.isMoving then self:SetScript("OnUpdate", UpdateDrag) end
    end)
    f:HookScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    f.UpdateDrag = UpdateDrag

    frames[configKey] = f
    return f
end

function Widgets.ShowStatTooltip(frame)
    if not Widgets.SmartAnchorTooltip(frame) then return end
    GameTooltip:SetText("Secondary Stats", 1, 0.82, 0)
    local haste = GetHaste()
    local crit = GetCritChance()
    local mastery = GetMasteryEffect()
    local vers = GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_DONE) or 0
    local versMit = vers / 2
    GameTooltip:AddDoubleLine("Haste:",       haste   and string.format("%.2f%%", haste)   or "-", 1,1,1, 1,0.8,0.4)
    GameTooltip:AddDoubleLine("Crit:",        crit    and string.format("%.2f%%", crit)    or "-", 1,1,1, 1,0.4,0.4)
    GameTooltip:AddDoubleLine("Mastery:",     mastery and string.format("%.2f%%", mastery) or "-", 1,1,1, 0.4,0.8,1)
    GameTooltip:AddDoubleLine("Versatility:", vers    > 0 and string.format("%.2f%%", vers)   or "-", 1,1,1, 0.5,1,0.5)
    if vers > 0 then
        GameTooltip:AddDoubleLine("  Mitigation:", string.format("%.2f%%", versMit), 0.8,0.8,0.8, 0.5,1,0.5)
    end
    GameTooltip:Show()
end

-- Returns true if the tooltip is ready for content, false if GameTooltip is
-- forbidden (another addon's secure code has locked it). Callers MUST gate
-- their subsequent GameTooltip:* calls on the return value to avoid taint.
function Widgets.SmartAnchorTooltip(owner)
    if GameTooltip:IsForbidden() then return false end
    GameTooltip:SetOwner(owner, "ANCHOR_NONE")
    local _, cy = owner:GetCenter()
    local screenHeight = UIParent:GetHeight()

    if cy and cy < (screenHeight / 2) then
        GameTooltip:SetPoint("BOTTOM", owner, "TOP", 0, 5)
    else
        GameTooltip:SetPoint("TOP", owner, "BOTTOM", 0, -5)
    end
    return true
end

local function StartWidgetTicker()
    if widgetTicker then return end
    widgetTicker = addonTable.Core.NewTicker(updateInterval, function()
        Widgets.UpdateContent()
    end)
end

local function StopWidgetTicker()
    if widgetTicker then
        widgetTicker:Cancel()
        widgetTicker = nil
    end
end

function Widgets.Initialize()
    -- Only Layout Mode unlocks widget positions.
    if UIThingsDB.widgets then
        UIThingsDB.widgets.locked = not addonTable.LayoutMode.IsActive()
    end

    -- Initialize all registered modules
    for _, initFunc in ipairs(Widgets.moduleInits) do
        initFunc()
    end

    Widgets.UpdateVisuals()
    Widgets.UpdateContent()

    -- Start ticker if widgets are enabled
    if UIThingsDB.widgets and UIThingsDB.widgets.enabled then
        StartWidgetTicker()
    end
end

-- Cached anchor lookup tables, rebuilt only when frames change
local cachedAnchorLookup = {}
local cachedAnchorData = {}
local anchorCacheDirty = true

function Widgets.InvalidateAnchorCache()
    anchorCacheDirty = true
    layoutDirty = true
end

local function RebuildAnchorCache()
    wipe(cachedAnchorLookup)
    wipe(cachedAnchorData)
    if UIThingsDB.frames and UIThingsDB.frames.list then
        for i, data in ipairs(UIThingsDB.frames.list) do
            if data.isAnchor then
                local f = _G["UIThingsCustomFrame" .. i]
                if f then
                    cachedAnchorLookup[data.name] = f
                    cachedAnchorData[data.name] = data
                end
            end
        end
    end
    anchorCacheDirty = false
end

local function UpdateAnchoredLayouts()
    local db = UIThingsDB.widgets
    if not db or not db.enabled then return end
    if InCombatLockdown() then return end

    -- Detect geometry changes without rebuilding groups or reanchoring.
    for key, frame in pairs(frames) do
        if frame:IsShown() and db[key] and db[key].anchor then
            local width, height = frame.text:GetStringWidth(), frame:GetHeight()
            if frame.layoutWidth ~= width or frame.layoutHeight ~= height then
                frame.layoutWidth, frame.layoutHeight = width, height
                layoutDirty = true
            end
        end
    end
    for _, anchor in pairs(cachedAnchorLookup) do
        local width, height = anchor:GetWidth(), anchor:GetHeight()
        if anchor.widgetLayoutWidth ~= width or anchor.widgetLayoutHeight ~= height then
            anchor.widgetLayoutWidth, anchor.widgetLayoutHeight = width, height
            layoutDirty = true
        end
    end
    if not layoutDirty and not anchorCacheDirty then return end
    layoutDirty = false

    if anchorCacheDirty then
        RebuildAnchorCache()
    end

    local anchoredWidgets = {}
    for key, frame in pairs(frames) do
        if frame:IsShown() and db[key] then
            local anchorName = db[key].anchor
            if anchorName and cachedAnchorLookup[anchorName] then
                if not anchoredWidgets[anchorName] then anchoredWidgets[anchorName] = {} end
                table.insert(anchoredWidgets[anchorName], { key = key, frame = frame })
            end
        end
    end

    for anchorName, items in pairs(anchoredWidgets) do
        local anchorFrame = cachedAnchorLookup[anchorName]

        table.sort(items, function(a, b)
            local orderA = db[a.key].order or 0
            local orderB = db[b.key].order or 0
            if orderA ~= orderB then
                return orderA < orderB
            end
            return a.key < b.key
        end)

        if anchorFrame then
            local count = #items
            if count > 0 then
                local direction = cachedAnchorData[anchorName] and cachedAnchorData[anchorName].dockDirection or
                    "horizontal"
                local isVertical = (direction == "vertical")

                -- Measure content size along the dock axis
                local totalContentSize = 0
                for _, item in ipairs(items) do
                    local f = item.frame
                    local textWidth = f.text:GetStringWidth()
                    local w = textWidth + 10
                    f:SetWidth(w)
                    if isVertical then
                        totalContentSize = totalContentSize + f:GetHeight()
                    else
                        totalContentSize = totalContentSize + w
                    end
                end

                local axisLength = isVertical and anchorFrame:GetHeight() or anchorFrame:GetWidth()
                local gapSize = (axisLength - totalContentSize) / (count + 1)
                local currentOffset = gapSize

                for _, item in ipairs(items) do
                    local f = item.frame
                    f:ClearAllPoints()
                    if isVertical then
                        f:SetPoint("TOP", anchorFrame, "TOP", 0, -currentOffset)
                        currentOffset = currentOffset + f:GetHeight() + gapSize
                    else
                        f:SetPoint("LEFT", anchorFrame, "LEFT", currentOffset, 0)
                        currentOffset = currentOffset + f:GetWidth() + gapSize
                    end
                    f:SetFrameLevel(anchorFrame:GetFrameLevel() + 10)
                end
            end
        end
    end
end

function Widgets.UpdateVisuals()
    if InCombatLockdown() then return end
    local db = UIThingsDB.widgets
    if not db then
        StopWidgetTicker()
        return
    end
    layoutDirty = true

    -- Manage ticker lifecycle based on enabled state
    if db.enabled then
        StartWidgetTicker()
    else
        StopWidgetTicker()
    end

    -- Build Anchor Lookup
    local anchorLookup = {}
    if UIThingsDB.frames and UIThingsDB.frames.list then
        for i, data in ipairs(UIThingsDB.frames.list) do
            if data.isAnchor then
                local f = _G["UIThingsCustomFrame" .. i]
                if f then anchorLookup[data.name] = f end
            end
        end
    end

    -- Group Widgets
    local anchoredWidgets = {} -- name -> { widgetFrame... }
    local unanchoredWidgets = {}

    for key, frame in pairs(frames) do
        if db.enabled and db[key] and db[key].enabled and (not addonTable.Client or addonTable.Client.SupportsWidget(key)) then
            frame:Show()
            SetTracking(frame, true)

            -- Apply Common Styles
            local fontName = db.font
            local fontSize = db.fontSize
            local fontFlags = db.fontFlags or "OUTLINE"
            if frame.text then frame.text:SetFont(LunaUITweaksAPI.Style.Font(), fontSize, fontFlags) end

            local c = db.fontColor
            if frame.text then frame.text:SetTextColor(c.r, c.g, c.b, c.a) end

            frame:SetFrameStrata(db.strata)

            -- Check Anchor
            local anchorName = db[key].anchor
            local anchorFrame = anchorLookup[anchorName]

            if anchorFrame then
                if not anchoredWidgets[anchorName] then anchoredWidgets[anchorName] = {} end
                table.insert(anchoredWidgets[anchorName], { key = key, frame = frame })
            else
                table.insert(unanchoredWidgets, { key = key, frame = frame })
            end
        else
            frame:Hide()
            SetTracking(frame, false)
        end
    end

    -- Position Unanchored
    for _, item in ipairs(unanchoredWidgets) do
        local key = item.key
        local frame = item.frame

        frame:ClearAllPoints()

        -- Check if this is first time enabling (widget at default position)
        -- New widgets (keystone, weeklyReset) default to CENTER with negative Y offsets
        -- If position hasn't been customized yet, center them instead
        local isNewWidget = (key == "keystone" or key == "weeklyReset")
        local isDefaultPos = (db[key].point == "CENTER" and (db[key].x == 0) and
            (db[key].y == -200 or db[key].y == -220))

        if isNewWidget and isDefaultPos and not frame.hasBeenPositioned then
            -- First time showing this widget - center it
            frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
            db[key].point = "CENTER"
            db[key].relPoint = "CENTER"
            db[key].x = 0
            db[key].y = 0
            frame.hasBeenPositioned = true
        elseif db[key].point then
            frame:SetPoint(db[key].point, UIParent, db[key].relPoint or db[key].point, db[key].x, db[key].y)
        else
            frame:SetPoint("CENTER", 0, 0)
        end

        -- Unlock highlighting
        if not db.locked then
            frame.bg:Show()
            frame:EnableMouse(true)
            frame.coords:Show()
            local x = db[key].x or 0
            local y = db[key].y or 0
            frame.coords:SetText(string.format("(%.0f, %.0f)", x, y))
            frame:SetMovable(true)
        else
            frame.bg:Hide()
            frame.coords:Hide()
            frame:SetMovable(false)
            frame:EnableMouse(not db[key].clickthrough)
        end
    end

    -- Force locked state on anchored widgets (layout handled by UpdateAnchoredLayouts)
    for anchorName, items in pairs(anchoredWidgets) do
        for _, item in ipairs(items) do
            item.frame.bg:Hide()
            item.frame.coords:Hide()
            item.frame:SetMovable(false)
            item.frame:EnableMouse(not (db[item.key] and db[item.key].clickthrough))
        end
    end

    -- Position anchored widgets
    UpdateAnchoredLayouts()

    -- Apply per-widget visibility conditions on top of enabled state
    Widgets.UpdateConditions()
end

function Widgets.UpdateContent()
    if not UIThingsDB.widgets.enabled then return end

    local needsLayoutUpdate = false

    for key, frame in pairs(frames) do
        if frame:IsShown() and frame.UpdateContent then
            if not frame.usesOwnTicker then frame:UpdateContent() end

            if UIThingsDB.widgets[key] and UIThingsDB.widgets[key].anchor then
                needsLayoutUpdate = true
            end
        end
    end

    if needsLayoutUpdate and not InCombatLockdown() then
        UpdateAnchoredLayouts()
    end
end

-- ============================================================
-- Visibility Conditions
-- ============================================================

-- Evaluate whether a condition string is currently satisfied.
-- Returns true if the widget should be visible.
local function EvaluateCondition(condition)
    if not condition or condition == "always" then
        return true
    end
    if condition == "combat" then
        return UnitAffectingCombat("player") == true
    elseif condition == "nocombat" then
        return not UnitAffectingCombat("player")
    elseif condition == "group" then
        return IsInGroup() or IsInRaid()
    elseif condition == "solo" then
        return not IsInGroup() and not IsInRaid()
    elseif condition == "instance" then
        local _, instanceType = GetInstanceInfo()
        return instanceType ~= "none"
    elseif condition == "world" then
        local _, instanceType = GetInstanceInfo()
        return instanceType == "none"
    end
    return true
end

-- Widgets with secure buttons (Hearthstone, Teleports, Keystone…) cannot be
-- shown or hidden by addon code in combat. For those with a combat/no-combat
-- condition, the game flips them itself through a secure state snippet; the
-- list is rebuilt out of combat (frame refs and attributes are locked in combat).
local combatDriver = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
combatDriver:SetAttribute("_onstate-combat", [[
    local inCombat = newstate == "combat"
    for i = 1, self:GetAttribute("count") or 0 do
        local widget = self:GetFrameRef("widget" .. i)
        if widget then
            if (self:GetAttribute("mode" .. i) == "combat") == inCombat then widget:Show() else widget:Hide() end
        end
    end
]])
RegisterStateDriver(combatDriver, "combat", "[combat] combat; peace")

local function SyncCombatDriver(db)
    if InCombatLockdown() then return end
    local count = 0
    if db and db.enabled and not addonTable.LayoutMode.IsActive() then
        for key, frame in pairs(frames) do
            local condition = db[key] and db[key].enabled and db[key].condition
            if (condition == "combat" or condition == "nocombat") and frame:IsProtected() then
                count = count + 1
                combatDriver:SetFrameRef("widget" .. count, frame)
                combatDriver:SetAttribute("mode" .. count, condition)
            end
        end
    end
    combatDriver:SetAttribute("count", count)
end

-- Show/hide each enabled widget frame based on its saved condition.
-- Does NOT change the enabled flag — only the frame visibility.
function Widgets.UpdateConditions()
    local db = UIThingsDB.widgets
    SyncCombatDriver(db)
    if not db or not db.enabled then return end

    for key, frame in pairs(frames) do
        if db[key] and db[key].enabled and not (InCombatLockdown() and frame:IsProtected()) then
            local condition = db[key].condition
            if addonTable.LayoutMode.IsActive() or EvaluateCondition(condition) then
                if not frame:IsShown() then
                    frame:Show()
                    layoutDirty = true
                end
            else
                if frame:IsShown() then
                    frame:Hide()
                    layoutDirty = true
                end
            end
        end
    end
end

-- Single handler for all state transitions relevant to widget conditions.
local function OnConditionEvent(event)
    if UIThingsDB and UIThingsDB.widgets then
        if event == "PLAYER_REGEN_ENABLED" then
            Widgets.UpdateVisuals()
        end
        Widgets.UpdateConditions()
    end
end

local EventBus = addonTable.EventBus
EventBus.Register("PLAYER_REGEN_DISABLED", OnConditionEvent, "W:Widgets")
EventBus.Register("PLAYER_REGEN_ENABLED", OnConditionEvent, "W:Widgets")
EventBus.Register("GROUP_JOINED", OnConditionEvent, "W:Widgets")
EventBus.Register("GROUP_LEFT", OnConditionEvent, "W:Widgets")
EventBus.Register("GROUP_ROSTER_UPDATE", OnConditionEvent, "W:Widgets")
EventBus.Register("RAID_ROSTER_UPDATE", OnConditionEvent, "W:Widgets")
EventBus.Register("PLAYER_ENTERING_WORLD", OnConditionEvent, "W:Widgets")
EventBus.Register("ZONE_CHANGED_NEW_AREA", OnConditionEvent, "W:Widgets")

-- Layout Mode integration (per-widget handles are registered with each widget)
addonTable.LayoutMode.RegisterModule("Widgets", {
    setLocked = function(locked)
        if UIThingsDB.widgets then UIThingsDB.widgets.locked = locked end
    end,
    apply = function() Widgets.UpdateVisuals() end,
})
