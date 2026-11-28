local _, addon = ...
local Layout = { active = false }
addon.LayoutMode = Layout
local targets, handles, participants = {}, {}, {}
local function NotifyParticipant(callback)
    xpcall(callback, geterrorhandler(), Layout.active)
end
local function NotifyParticipants()
    for _, callback in pairs(participants) do NotifyParticipant(callback) end
end
-- Companions keep ownership of their frames, previews and saved variables.
function Layout.RegisterParticipant(key, callback)
    participants[key] = callback
    C_Timer.After(0, function()
        if participants[key] == callback and not InCombatLockdown() then NotifyParticipant(callback) end
    end)
end
local toolbar, ticker, pendingLock
local function Call(module, method, ...)
    local m = addon[module]
    if m and m[method] then m[method](...) end
end

-- Built-in modules own their Layout Mode integration and register it here
-- (companions use RegisterParticipant instead). Called in registration order,
-- which is TOC load order, so frames a module docks to are refreshed first.
--   setLocked(locked)  flip the module's saved lock flags only; runs in combat
--                      and at logout, so it must not touch frames
--   apply(locked)      refresh the module's frames; only runs out of combat
--   combatLocked()     optional; live update when combat forces a lock
local modules, moduleIndex = {}, {}
function Layout.RegisterModule(key, spec)
    local index = moduleIndex[key]
    if not index then
        index = #modules + 1
        moduleIndex[key] = index
    end
    modules[index] = spec
end
local function EachModule(method, ...)
    for _, spec in ipairs(modules) do
        local fn = spec[method]
        if fn then xpcall(fn, geterrorhandler(), ...) end
    end
end
function Layout.IsActive() return Layout.active end

-- Targets retain their own save logic; the common overlay only handles interaction.
function Layout.RegisterTarget(key, getFrame, enabled, save)
    targets[key] = {getFrame = getFrame, enabled = enabled, save = save}
end
-- Every target saves by reading its frame's current position, so drags and
-- nudges share one save path.
local function SaveTarget(handle)
    local target = handle.target
    if handle.spec.save then handle.spec.save(target)
    else
        local stop = target:GetScript("OnDragStop")
        if stop then stop(target) end
    end
end

-- Nudge controls: one shared L/R/U/D (+ H/V centre) bar shown beside the selected handle.
-- Any handle can be selected with its own nudge(dx, dy) function (screen
-- pixels), so companions with their own handles (action bars) share the bar.
local selected, selectedNudge, nudgeBar
local function PlaceNudgeBar()
    if not nudgeBar then return end
    local handle = selected
    local l, r, t, b
    if handle and handle:IsShown() and not handle.dragging then
        l, r, t, b = handle:GetLeft(), handle:GetRight(), handle:GetTop(), handle:GetBottom()
    end
    if not (l and r and t and b) then
        nudgeBar:Hide()
        return
    end
    -- Handles are UIParent children at scale 1, so they share its coordinates.
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local w, h, gap = nudgeBar:GetWidth(), nudgeBar:GetHeight(), 2
    local spots = {
        {r + gap, t - h},          -- outside, top-right
        {l - gap - w, t - h},      -- outside, top-left
        {r - w, t + gap},          -- above, right-aligned
        {r - w, b - gap - h},      -- below, right-aligned
        {l, t + gap},              -- above, left-aligned
        {l, b - gap - h},          -- below, left-aligned
    }
    local x, y
    for _, spot in ipairs(spots) do
        if spot[1] >= 0 and spot[1] + w <= sw and spot[2] >= 0 and spot[2] + h <= sh then
            x, y = spot[1], spot[2]
            break
        end
    end
    if not x then -- frame fills the screen: sit inside its top-left corner
        x = math.max(0, math.min(l + gap, sw - w))
        y = math.max(0, math.min(t - gap - h, sh - h))
    end
    nudgeBar:ClearAllPoints()
    nudgeBar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
    nudgeBar:Show()
end
-- Built-in targets: move the frame, then save it as a drag would.
local function NudgeTarget(handle, dx, dy)
    local target = handle.target
    -- One press moves one screen pixel, whatever the target's scale.
    local scale = target:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if not scale or scale <= 0 then scale = 1 end
    target:AdjustPointsOffset(dx / scale, dy / scale)
    SaveTarget(handle)
end
local function Nudge(dx, dy)
    if not Layout.active or InCombatLockdown() then return end
    local handle = selected
    if not handle or not handle:IsShown() or handle.dragging then return end
    if IsShiftKeyDown() then dx, dy = dx * 10, dy * 10 end
    xpcall(selectedNudge, geterrorhandler(), handle, dx, dy)
    PlaceNudgeBar()
end
-- H / V: centre the selected item on the screen by its own centre, through
-- the same nudge (and save) path as the arrows. Handles share UIParent's
-- coordinates.
local function Center(horizontal)
    if not Layout.active or InCombatLockdown() then return end
    local handle = selected
    if not handle or not handle:IsShown() or handle.dragging then return end
    local x, y = handle:GetCenter()
    if not (x and y) then return end
    local dx = horizontal and (UIParent:GetWidth() / 2 - x) or 0
    local dy = horizontal and 0 or (UIParent:GetHeight() / 2 - y)
    if math.abs(dx) < .01 and math.abs(dy) < .01 then return end
    xpcall(selectedNudge, geterrorhandler(), handle, dx, dy)
    PlaceNudgeBar()
end
local function CenterButton(label, horizontal)
    local button = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, nudgeBar, "UIPanelButtonTemplate"))
    button:SetSize(22, 20)
    button:SetText(label)
    button:SetScript("OnClick", function() Center(horizontal) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(horizontal and "Centre horizontally on screen" or "Centre vertically on screen")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end
local function NudgeButton(label, dx, dy)
    local button = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, nudgeBar, "UIPanelButtonTemplate"))
    button:SetSize(22, 20)
    button:SetText(label)
    -- Hold to repeat after a short delay.
    local function Repeat(self, elapsed)
        self.wait = self.wait - elapsed
        if self.wait <= 0 then
            self.wait = .05
            Nudge(dx, dy)
        end
    end
    button:SetScript("OnMouseDown", function(self, mouse)
        if mouse ~= "LeftButton" then return end
        Nudge(dx, dy)
        self.wait = .4
        self:SetScript("OnUpdate", Repeat)
    end)
    local function Stop(self) self:SetScript("OnUpdate", nil) end
    button:SetScript("OnMouseUp", Stop)
    button:SetScript("OnHide", Stop)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Nudge 1px (Shift: 10px)")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end
local function EnsureNudgeBar()
    if nudgeBar then return end
    nudgeBar = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    nudgeBar:SetSize(152, 24)
    nudgeBar:SetFrameStrata("TOOLTIP")
    nudgeBar:SetFrameLevel(150)
    nudgeBar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    nudgeBar:SetBackdropColor(.04, .08, .1, .97)
    nudgeBar:SetBackdropBorderColor(.19, .25, .29, 1)
    nudgeBar:EnableMouse(true)
    local previous
    for _, spec in ipairs({{"L", -1, 0}, {"R", 1, 0}, {"U", 0, 1}, {"D", 0, -1}}) do
        local button = NudgeButton(spec[1], spec[2], spec[3])
        if previous then button:SetPoint("LEFT", previous, "RIGHT", 2, 0)
        else button:SetPoint("LEFT", nudgeBar, "LEFT", 2, 0) end
        previous = button
    end
    for i, spec in ipairs({{"H", true}, {"V", false}}) do
        local button = CenterButton(spec[1], spec[2])
        button:SetPoint("LEFT", previous, "RIGHT", i == 1 and 6 or 2, 0)
        previous = button
    end
    nudgeBar:Hide()
end
-- Select(handle, nudge) highlights the handle and shows the bar beside it;
-- Select(nil) clears. The handle's own border colour returns on deselect.
local function Select(handle, nudge)
    if selected and selected ~= handle and selected.normalBorder then
        selected:SetBackdropBorderColor(unpack(selected.normalBorder))
        selected.normalBorder = false
    end
    selected, selectedNudge = handle, handle and nudge or nil
    if handle then
        if not handle.normalBorder then
            handle.normalBorder = {handle:GetBackdropBorderColor()}
            handle:SetBackdropBorderColor(1, 1, 1, 1)
        end
        EnsureNudgeBar()
    end
    PlaceNudgeBar()
end

local function StopDrag(handle)
    if not handle.dragging then return end
    handle.dragging = false
    handle.target:StopMovingOrSizing()
    SaveTarget(handle)
    if handle == selected then PlaceNudgeBar() end
end
local function RefreshHandles()
    if not Layout.active or InCombatLockdown() then return end
    for key, spec in pairs(targets) do
        local target = spec.getFrame()
        local handle = handles[key]
        if target and spec.enabled() and target:IsShown() then
            if not handle then
                handle = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
                handle:SetFrameStrata("TOOLTIP")
                handle:SetFrameLevel(100)
                handle:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
                handle:SetBackdropColor(.04, .12, .14, .8)
                handle:SetBackdropBorderColor(.3, .9, .75, 1)
                handle.text = handle:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
                handle.text:SetPoint("CENTER")
                handle.text:SetText(key)
                handle:EnableMouse(true)
                handle:RegisterForDrag("LeftButton")
                handle:SetScript("OnDragStart", function(self)
                    if not Layout.active or InCombatLockdown() then return end
                    self.dragging = true
                    Select(self, NudgeTarget)
                    self.target:SetMovable(true)
                    self.target:StartMoving()
                end)
                handle:SetScript("OnDragStop", StopDrag)
                -- Left-click selects for nudging; right-click deselects.
                handle:SetScript("OnMouseUp", function(self, mouse)
                    if not Layout.active or self.dragging then return end
                    if mouse == "RightButton" then
                        if selected == self then Select(nil) end
                    elseif mouse == "LeftButton" then
                        Select(self, NudgeTarget)
                    end
                end)
                handles[key] = handle
            end
            handle.target, handle.spec = target, spec
            -- The overlay is the only drag surface during Layout Mode. This also
            -- keeps deferred combat locking from leaving native drag scripts active.
            target:EnableMouse(false)
            if not handle.dragging then
                handle:ClearAllPoints()
                handle:SetAllPoints(target)
            end
            handle:Show()
        elseif handle then
            StopDrag(handle)
            handle:Hide()
            if handle == selected then Select(nil) end
        end
    end
    PlaceNudgeBar()
end
local function SetFlags(locked)
    EachModule("setLocked", locked)
end
local function Apply(locked)
    EachModule("apply", locked)
    NotifyParticipants()
    Call("Config", "RefreshFrameControls")
end
function Layout.LockAll()
    Layout.active = false
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
    if toolbar then toolbar:Hide() end
    Select(nil)
    -- Do not mutate protected frames in combat; saved lock flags are safe to set.
    for _, handle in pairs(handles) do
        if not InCombatLockdown() then StopDrag(handle) end
        handle:Hide()
    end
    if not UIThingsDB then return end
    SetFlags(true)
    UIThingsDB.layoutModeActive = nil
    if InCombatLockdown() then
        pendingLock = true
        EachModule("combatLocked")
        return
    end
    pendingLock = false
    Apply(true)
end
function Layout.Start()
    if Layout.active then return end
    if InCombatLockdown() or IsEncounterInProgress() then
        print("LunaUITweaks: Layout Mode is only available outside combat and encounters.")
        return
    end
    Layout.active = true
    UIThingsDB.layoutModeActive = true
    SetFlags(false)
    Apply(false)
    if not toolbar then
        toolbar = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        toolbar:SetSize(520, 64)
        toolbar:SetPoint("TOP", 0, -40)
        toolbar:SetFrameStrata("TOOLTIP")
        toolbar:SetFrameLevel(200)
        toolbar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
        toolbar:SetBackdropColor(.04, .08, .1, .97)
        local text = toolbar:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
        text:SetPoint("TOP", 0, -8)
        text:SetText("Layout Mode — drag a handle, or click it to nudge; docked items follow")
        local done = LunaUITweaksAPI.Style.Button(CreateFrame("Button", nil, toolbar, "UIPanelButtonTemplate"))
        done:SetSize(150, 26)
        done:SetPoint("BOTTOM", 0, 6)
        done:SetText("Done / Lock All")
        done:SetScript("OnClick", Layout.LockAll)
    end
    toolbar:Show()
    RefreshHandles()
    ticker = C_Timer.NewTicker(.25, RefreshHandles)
end
function Layout.Toggle() if Layout.active then Layout.LockAll() else Layout.Start() end end

-- Optional API: companions continue to work standalone when Luna is absent.
LunaUITweaksAPI.RegisterLayoutParticipant = Layout.RegisterParticipant
LunaUITweaksAPI.RegisterLayoutTarget = Layout.RegisterTarget
LunaUITweaksAPI.IsLayoutModeActive = Layout.IsActive
-- Companions with their own handles: SelectLayoutHandle(handle, nudge) on click,
-- where nudge(handle, dx, dy) moves and saves by dx/dy screen pixels;
-- SelectLayoutHandle(nil) deselects. The handle needs a backdrop border.
LunaUITweaksAPI.SelectLayoutHandle = function(handle, nudge)
    if handle and (not Layout.active or InCombatLockdown()) then return end
    if handle and not nudge then handle = nil end
    Select(handle, nudge)
end
LunaUITweaksAPI.GetSelectedLayoutHandle = function() return selected end
LunaUITweaksAPI.SetLayoutMode = function(active)
    if active then Layout.Start() else Layout.LockAll() end
end
addon.EventBus.Register("PLAYER_REGEN_DISABLED", function() if Layout.active then Layout.LockAll() end end, "LayoutMode")
addon.EventBus.Register("PLAYER_REGEN_ENABLED", function()
    if pendingLock then
        for _, handle in pairs(handles) do StopDrag(handle) end
        Layout.LockAll()
    else
        NotifyParticipants() -- includes companions loaded during combat
    end
end, "LayoutMode")
addon.EventBus.Register("PLAYER_LOGOUT", function()
    if UIThingsDB then
        SetFlags(true)
        UIThingsDB.layoutModeActive = nil
    end
end, "LayoutMode")
addon.EventBus.Register("PLAYER_LOGIN", function()
    if not UIThingsDB then return end
    if UIThingsDB.layoutModeActive then
        -- The last session ended with Layout Mode open (e.g. a crash): run a
        -- full lock once modules have initialised.
        C_Timer.After(2, function() if not Layout.active then Layout.LockAll() end end)
    else
        -- Normal login: saved flags only; modules initialise themselves locked.
        SetFlags(true)
    end
end, "LayoutMode")
SLASH_LUNALAYOUT1 = "/lunalayout"
SlashCmdList.LUNALAYOUT = Layout.Toggle
