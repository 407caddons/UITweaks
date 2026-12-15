local _, Bars = ...
local snapshots = {}
local function Capture(region, geometry)
    if not region then return end
    local state = snapshots[region]
    if not state then
        state = {alpha = region:GetAlpha()}
        snapshots[region] = state
    end
    if geometry and not state.points then
        state.points = {}
        for i = 1, region:GetNumPoints() do state.points[i] = {region:GetPoint(i)} end
        if region:IsObjectType("Texture") then state.coords = {region:GetTexCoord()} end
    end
end
local function Alpha(region, value)
    if not region then return end
    Capture(region)
    if region:GetAlpha() ~= value then region:SetAlpha(value) end
end
local function RestoreRegion(region)
    local state = snapshots[region]
    if not state then return end
    region:SetAlpha(state.alpha)
    if state.points then
        region:ClearAllPoints()
        for _, point in ipairs(state.points) do region:SetPoint(unpack(point)) end
    end
    if state.coords then region:SetTexCoord(unpack(state.coords)) end
    snapshots[region] = nil
end
local masked = {}
-- Bars.Apply runs every second out of combat to self-heal, so skinning only
-- writes when a getter shows something drifted, and allocates nothing per call.
local ART_KEYS = {"NormalTexture", "SlotArt", "SlotBackground", "Border"}
local RESTORE_KEYS = {"Name", "NormalTexture", "SlotArt", "SlotBackground", "Border"}
local function IconSquared(icon, button)
    if icon:GetNumPoints() ~= 2 then return false end
    local p1, r1, rp1, x1, y1 = icon:GetPoint(1)
    local p2, r2, rp2, x2, y2 = icon:GetPoint(2)
    if r1 ~= button or r2 ~= button or x1 ~= 0 or y1 ~= 0 or x2 ~= 0 or y2 ~= 0 then return false end
    if not ((p1 == "TOPLEFT" and p2 == "BOTTOMRIGHT") or (p1 == "BOTTOMRIGHT" and p2 == "TOPLEFT")) then return false end
    if rp1 ~= p1 or rp2 ~= p2 then return false end
    local ulx, uly, _, _, _, _, lrx, lry = icon:GetTexCoord()
    return math.abs(ulx - .07) < .001 and math.abs(uly - .07) < .001
        and math.abs(lrx - .93) < .001 and math.abs(lry - .93) < .001
end
function Bars.Skin(button, s)
    if InCombatLockdown() then return end
    local overlay = button.TextOverlayContainer
    Alpha(button.HotKey or (overlay and overlay.HotKey), s.hideBindings and 0 or 1)
    Alpha(button.Name, s.hideMacros and 0 or 1)
    if s.square then
        for _, key in ipairs(ART_KEYS) do Alpha(button[key], 0) end
        local icon = button.icon or button.Icon
        if icon then
            Capture(icon, true)
            if not IconSquared(icon, button) then
                icon:ClearAllPoints()
                icon:SetAllPoints(button)
                icon:SetTexCoord(.07, .93, .07, .93)
            end
            if button.IconMask and icon.RemoveMaskTexture and not masked[icon] then
                icon:RemoveMaskTexture(button.IconMask)
                masked[icon] = button.IconMask
            end
            -- Cooldowns keep their native anchors and handlers. Never enter
            -- their layout callbacks from addon execution.
        end
    else
        Bars.RestoreButton(button)
        Alpha(button.HotKey or (overlay and overlay.HotKey), s.hideBindings and 0 or 1)
        Alpha(button.Name, s.hideMacros and 0 or 1)
    end
end
function Bars.RestoreButton(button)
    if InCombatLockdown() then return end
    local overlay = button.TextOverlayContainer
    RestoreRegion(button.HotKey or (overlay and overlay.HotKey))
    for _, key in ipairs(RESTORE_KEYS) do RestoreRegion(button[key]) end
    local icon = button.icon or button.Icon
    if icon and masked[icon] then
        icon:AddMaskTexture(masked[icon])
        masked[icon] = nil
    end
    RestoreRegion(icon)
end
function Bars.CreateBorder(bar)
    -- No scripts, secure attributes, or addon fields are installed on Blizzard frames.
    local frame = CreateFrame("Frame", nil, bar)
    frame:SetFrameLevel(bar:GetFrameLevel() + 1)
    frame.lines = {}
    for _, side in ipairs({"TOP", "BOTTOM", "LEFT", "RIGHT"}) do
        local line = frame:CreateTexture(nil, "OVERLAY")
        line:SetColorTexture(.05, .05, .05, 1)
        frame.lines[side] = line
    end
    return frame
end
function Bars.DrawBorder(frame, width, height, show)
    local pixel = PixelUtil.GetNearestPixelSize(1, frame:GetEffectiveScale(), 1)
    -- Only re-lay out when the size or pixel scale changed (Apply runs every second).
    if frame.drawnWidth == width and frame.drawnHeight == height and frame.drawnPixel == pixel then
        if frame:IsShown() ~= not not show then frame:SetShown(show) end
        return
    end
    frame.drawnWidth, frame.drawnHeight, frame.drawnPixel = width, height, pixel
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", frame:GetParent(), "TOPLEFT", -pixel, pixel)
    frame:SetSize(width + 2 * pixel, height + 2 * pixel)
    for side, line in pairs(frame.lines) do
        line:ClearAllPoints()
        if side == "TOP" or side == "BOTTOM" then
            line:SetPoint(side .. "LEFT")
            line:SetPoint(side .. "RIGHT")
            line:SetHeight(pixel)
        else
            line:SetPoint("TOP" .. side)
            line:SetPoint("BOTTOM" .. side)
            line:SetWidth(pixel)
        end
    end
    frame:SetShown(show)
end

function Bars.RestoreBarArt(state)
    for region in pairs(state.artRegions or {}) do RestoreRegion(region) end
    state.artRegions = {}
end
local DIVIDER_POOLS = {"HorizontalDividersPool", "VerticalDividersPool"}
local function Suppress(state, region)
    if region then
        state.artRegions[region] = true
        Alpha(region, 0)
    end
end
function Bars.SkinBarArt(state, s)
    if not s.square then
        if state.artRegions and next(state.artRegions) then Bars.RestoreBarArt(state) end
        return
    end
    state.artRegions = state.artRegions or {}
    Suppress(state, state.bar.BorderArt)
    Suppress(state, state.bar.EndCaps)
    local textures = state.bar.BackgroundArtTextures
    if textures then
        for _, texture in ipairs(textures) do Suppress(state, texture) end
    end
    for _, key in ipairs(DIVIDER_POOLS) do
        local pool = state.bar[key]
        if pool and pool.EnumerateActive then
            for divider in pool:EnumerateActive() do Suppress(state, divider) end
        end
    end
end
