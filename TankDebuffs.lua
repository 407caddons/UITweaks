-- Blizzard owns aura enumeration, filtering, duration and stack rendering.
-- Never inspect the aura data, protected child visibility, or displayed values.
local _, addon = ...
local Tanks = {}
addon.TankDebuffs = Tanks
local displays = {}
local pending, unavailable = false, nil
local settingsDirty = false
local function DB() return UIThingsDB and UIThingsDB.tankDebuffs end
local function Editing() return addon.LayoutMode and addon.LayoutMode.IsActive() end
function Tanks.GetStatus() return unavailable end
function Tanks.FindCoTank()
    if not IsInRaid() then return end
    for i = 1, GetNumGroupMembers() do
        local unit = "raid" .. i
        if not UnitIsUnit(unit, "player") and UnitGroupRolesAssigned(unit) == "TANK" then return unit end
    end
end

local StyleAura, InitializeAura
StyleAura = function(aura, settings)
    aura:SetSize(settings.iconSize, settings.iconSize)
    if aura.lunaCount then
        aura.lunaCount:SetFont(LunaUITweaksAPI.Style.Font(), settings.fontSize, "OUTLINE")
        aura.lunaDuration:SetFont(LunaUITweaksAPI.Style.Font(), settings.fontSize, "OUTLINE")
    end
end
-- Shared with TankExternals: binds a Blizzard-managed icon, swipe, stacks and
-- duration text to an addon-created aura frame using explicit settings.
local function InitializeAuraWith(aura, settings)
    aura:EnableMouse(true)
    local icon = aura:CreateTexture(nil, "BACKGROUND")
    icon:SetAllPoints()
    aura:SetIcon(icon)
    local cooldown = CreateFrame("Cooldown", nil, aura, "CooldownFrameTemplate")
    cooldown:SetAllPoints()
    cooldown:SetReverse(true)
    cooldown:SetDrawEdge(false)
    cooldown:SetHideCountdownNumbers(true)
    aura:SetDurationCooldown(cooldown)
    local overlay = CreateFrame("Frame", nil, aura)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(cooldown:GetFrameLevel() + 1)
    local count = overlay:CreateFontString(nil, "OVERLAY")
    -- Binding can immediately set text; initialize fonts before handing them to Blizzard.
    count:SetFont(LunaUITweaksAPI.Style.Font(), settings.fontSize, "OUTLINE")
    count:SetPoint("BOTTOMRIGHT", -2, 2)
    aura:SetApplicationCount(count)
    local duration = overlay:CreateFontString(nil, "OVERLAY")
    duration:SetFont(LunaUITweaksAPI.Style.Font(), settings.fontSize, "OUTLINE")
    duration:SetPoint("CENTER")
    aura:SetDurationText(duration)
    aura.lunaCount = count
    aura.lunaDuration = duration
    StyleAura(aura, settings)
end
InitializeAura = function(aura, key) InitializeAuraWith(aura, DB()[key]) end
Tanks.InitializeAura, Tanks.StyleAura = InitializeAuraWith, StyleAura
local function CreateDisplay(key)
    local frame = CreateFrame("Frame", "LunaTankDebuffs_" .. key, UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame.title = frame:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    frame.title:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, 4)
    local ok, container = pcall(CreateFrame, "AuraContainer", nil, frame, "CustomAuraContainerTemplate")
    if not ok then
        frame:Hide()
        unavailable = "Requires Blizzard's 12.1 AuraContainer API."
        return
    end
    container:SetEnabled(false)
    container:SetPoint("TOPLEFT", frame, "TOPLEFT")
    container:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal)
    container:SetFlowLayoutAnchorPoint("TOPLEFT")
    container:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Down)
    container:AddAuraGroup("debuffs", "HARMFUL", {
        maxFrameCount = DB()[key].maxIcons,
        initializeFrame = function(aura) InitializeAura(aura, key) end,
        sortMethod = Enum.UnitAuraSortRule.ExpirationOnly,
        sortDirection = Enum.UnitAuraSortDirection.Normal,
        candidateFilters = DB().bossOnly and {isBossOrRoleAura = true} or {},
        layout = {elementWidth = DB()[key].iconSize, elementHeight = DB()[key].iconSize, elementSpacing = 4},
    })
    frame.container = container
    displays[key] = frame
    return frame
end
local function UpdateUnits()
    if not DB() then return end
    local _, instanceType = IsInInstance()
    local enabled = DB().enabled and (IsInRaid() or instanceType == "party") and
        (not DB().onlyTanking or UnitGroupRolesAssigned("player") == "TANK")
    local coTank = enabled and Tanks.FindCoTank() or nil
    for key, frame in pairs(displays) do
        local unit = key == "player" and "player" or coTank
        local show = enabled and unit ~= nil and DB()[key].enabled
        -- Unit and enabled setters are the supported inbound container interface.
        if frame.unit ~= unit then
            frame.container:SetEnabled(false)
            if unit then frame.container:SetUnit(unit) end
            frame.unit = unit
        end
        frame.container:SetEnabled(not not show and not Editing())
        frame:SetShown(show or (Editing() and DB().enabled and DB()[key].enabled))
        frame.title:SetText(key == "player" and "Your tank debuffs" or
            (coTank and ("Co-tank: " .. addon.Secret.SafeUnitName(coTank, "Unknown")) or "Co-tank raid debuffs"))
    end
end
Tanks.RefreshUnits = UpdateUnits
function Tanks.UpdateSettings()
    if not DB() then return end
    if InCombatLockdown() then
        pending = true
        settingsDirty = true
        return
    end
    pending = false
    if DB().enabled and not unavailable then
        for _, key in ipairs({"player", "other"}) do if not displays[key] then CreateDisplay(key) end end
    end
    for key, frame in pairs(displays) do
        local s = DB()[key]
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "CENTER", s.x, s.y)
        frame:SetSize(s.maxIcons * s.iconSize + (s.maxIcons - 1) * 4, s.iconSize)
        frame.container:SetAuraGroupMaxFrameCount("debuffs", s.maxIcons)
        frame.container:SetAuraGroupCandidateFilters("debuffs", DB().bossOnly and {isBossOrRoleAura = true} or {})
        frame.container:SetAuraGroupLayout("debuffs", {elementWidth = s.iconSize, elementHeight = s.iconSize, elementSpacing = 4})
        for i = 1, frame.container:GetAuraGroupFrameCount("debuffs") do
            local aura = frame.container:GetAuraGroupFrame("debuffs", i)
            if aura:CanBeAccessedInContext() then StyleAura(aura, s) else settingsDirty = true end
        end
    end
    UpdateUnits()
end
for _, key in ipairs({"player", "other"}) do
    addon.LayoutMode.RegisterTarget(key == "player" and "Your tank debuffs" or "Co-tank raid debuffs",
        function() return displays[key] end,
        function() return DB() and DB().enabled and DB()[key].enabled end,
        function(frame)
            local x, y = frame:GetLeft(), frame:GetTop()
            local cx, cy = UIParent:GetCenter()
            DB()[key].x = math.floor(x - cx + .5)
            DB()[key].y = math.floor(y - cy + .5)
            Tanks.UpdateSettings()
        end)
end
addon.EventBus.Register("PLAYER_LOGIN", Tanks.UpdateSettings, "TankDebuffs")
addon.EventBus.Register("PLAYER_REGEN_ENABLED", function()
    if pending or settingsDirty then
        settingsDirty = false
        Tanks.UpdateSettings()
    else
        UpdateUnits()
    end
end, "TankDebuffs")
for _, event in ipairs({"GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_ENTERING_WORLD", "PLAYER_SPECIALIZATION_CHANGED"}) do
    addon.EventBus.Register(event, function()
        if not InCombatLockdown() and DB() and DB().enabled and not displays.player then Tanks.UpdateSettings()
        else UpdateUnits() end
    end, "TankDebuffs")
end

-- Layout Mode integration: when combat forces a lock, resume live auras now;
-- geometry waits for the deferred apply after combat.
addon.LayoutMode.RegisterModule("TankDebuffs", {
    apply = function() Tanks.UpdateSettings() end,
    combatLocked = function() Tanks.RefreshUnits() end,
})
