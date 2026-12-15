-- Chat Dock (proof of concept, off by default): puts Blizzard's main chat window inside one of your
-- Frames-module rectangles (the same "dock to frame" as the damage meter) and strips its chrome so it
-- looks flat. Blizzard's chat does the real work (formatting, links, channels, secret messages), so
-- this only moves and restyles it. Never runs while Chattynator is loaded.
-- Layout inside the frame: tab strip on top, chat in the middle, edit box at the bottom.
-- /lunachatdock [on|off|probe]; "probe" lists what the chat frames are made of on this client.
local _, addon = ...
local ChatDock = {}
addon.ChatDock = ChatDock
local bus = addon.EventBus

local PAD = 4
local FLASH = { .95, .6, .15 } -- tab underline while a tab has unread chat
local applied, hooked, pending = false, false, false
local lines = {}    -- tab -> underline texture (kept here, not on Blizzard's frame)
local floors = {}   -- edit box -> flat background texture
local flashing = {} -- tab -> true while Blizzard flashes it for new messages
local saved = {}    -- frame -> where Blizzard had it (anchors, strata, level, size), put back on release
local borderTicker

local function DB() return UIThingsDB and UIThingsDB.chatDock end
local function Say(msg) print("|cff59e6c2Luna Chat Dock:|r " .. msg) end

function ChatDock.ChattynatorLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded("Chattynator") and true or false end
    return IsAddOnLoaded and IsAddOnLoaded("Chattynator") and true or false
end

-- The frame docked to, or nil.
local function Target()
    local db = DB()
    local index = db and tonumber(db.dockToFrame) or 0
    return index > 0 and _G["UIThingsCustomFrame" .. index] or nil
end

local TAB_PARTS = { "Left", "Middle", "Right", "SelectedLeft", "SelectedMiddle", "SelectedRight",
    "HighlightLeft", "HighlightMiddle", "HighlightRight", "ActiveLeft", "ActiveMiddle", "ActiveRight" }
local EDIT_PARTS = { "Left", "Mid", "Right", "FocusLeft", "FocusMid", "FocusRight" }

local function Hide(region) if region and region.SetAlpha then region:SetAlpha(0) end end
local function Show(region) if region and region.SetAlpha then region:SetAlpha(1) end end

-- Allocation-free walk over a frame's regions / children (the hooks below can fire often).
local function EachRegion(frame, fn)
    if not (frame and frame.GetRegions) then return end
    for i = 1, select("#", frame:GetRegions()) do fn((select(i, frame:GetRegions()))) end
end

-- The chat windows that are part of the dock: the main one and every window docked to it.
local function Windows()
    local list = {}
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local frame = _G["ChatFrame" .. i]
        if frame and (i == 1 or frame.isDocked) then list[#list + 1] = i end
    end
    return list
end

local function TabLine(tab)
    local line = lines[tab]
    if not line then
        line = tab:CreateTexture(nil, "OVERLAY")
        line:SetHeight(2)
        line:SetPoint("BOTTOMLEFT", 2, 0)
        line:SetPoint("BOTTOMRIGHT", -2, 0)
        lines[tab] = line
    end
    return line
end

-- Only the chat windows' own tabs (the hook is also called for tabs in Blizzard's chat settings window).
local function IsChatTab(tab)
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        if _G["ChatFrame" .. i .. "Tab"] == tab then return true end
    end
    return false
end

-- The tab's textures are fields (tab.Left, tab.ActiveMiddle...) and plain regions; all go, not our line.
local function FlattenTab(tab)
    for _, part in ipairs(TAB_PARTS) do Hide(tab[part]) end
    EachRegion(tab, function(region)
        if region ~= lines[tab] and region.IsObjectType and region:IsObjectType("Texture") then Hide(region) end
    end)
end

local function ColorTab(tab, selected)
    if not applied or not tab or not IsChatTab(tab) then return end
    FlattenTab(tab)
    local line = TabLine(tab)
    line:Show() -- Release hides it; turning the dock back on must bring it back
    local db = DB()
    if flashing[tab] and not (db and db.flashTabs == false) then line:SetColorTexture(FLASH[1], FLASH[2], FLASH[3], 1)
    elseif selected then line:SetColorTexture(.35, .9, .76, 1)
    else line:SetColorTexture(.19, .25, .29, 1) end
end

-- Blizzard flashes a tab when its window gets chat while another tab is showing; the underline does it here.
local function Flash(chatFrame, on)
    if not (applied and chatFrame and chatFrame.GetName) then return end
    local tab = _G[(chatFrame:GetName() or "") .. "Tab"]
    if not tab then return end
    flashing[tab] = on or nil
    ColorTab(tab, GeneralDockManager and GeneralDockManager.selected == chatFrame)
end

local function EditBoxOf(i) return _G["ChatFrame" .. i .. "EditBox"] end

-- The edit box brings its border back when it gains or loses focus. Newer clients no longer call the
-- ChatEdit_* functions hooked below, so while docked this also looks now and then. Alpha only.
local function HideEditBorders()
    if not applied then return end
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        for _, part in ipairs(EDIT_PARTS) do
            local region = _G["ChatFrame" .. i .. "EditBox" .. part]
            if region and region.GetAlpha and region:GetAlpha() > 0 then region:SetAlpha(0) end
        end
    end
end

-- Takes the chrome off the chat windows, tabs and edit boxes (alpha only: nothing Blizzard saves).
local function Flatten()
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local name = "ChatFrame" .. i
        for _, suffix in ipairs(CHAT_FRAME_TEXTURES or {}) do Hide(_G[name .. suffix]) end
        Hide(_G[name .. "ResizeButton"]) -- the dock decides the size, not a drag handle
        local tab = _G[name .. "Tab"]
        if tab then
            ColorTab(tab, GeneralDockManager and GeneralDockManager.selected == _G[name])
        end
        local edit = EditBoxOf(i)
        if edit then
            for _, part in ipairs(EDIT_PARTS) do Hide(_G[name .. "EditBox" .. part]) end
            if not floors[edit] then
                floors[edit] = edit:CreateTexture(nil, "BACKGROUND")
                floors[edit]:SetAllPoints()
                floors[edit]:SetColorTexture(.045, .065, .085, 1)
            end
            floors[edit]:Show()
        end
    end
end

-- Blizzard hangs widgets off the chat window: the side buttons (social, voice, menu), the scroll bar and
-- the scroll-to-bottom button. They are anchored to the chat window, so the frame is measured after
-- placing the chat and the chat is pulled in by however far they stick out (left, right, top).
local side = {}
local function SideWidgets()
    local n = 0
    local function Add(widget) if widget and widget.GetLeft then n = n + 1 side[n] = widget end end
    local bar = _G.ChatFrame1ButtonFrame
    Add(bar)
    if bar and bar.GetChildren then
        for i = 1, select("#", bar:GetChildren()) do Add((select(i, bar:GetChildren()))) end
    end
    if _G.ChatFrame1 then
        Add(ChatFrame1.ScrollBar)
        Add(ChatFrame1.ScrollToBottomButton)
    end
    Add(_G.ChatFrame1ScrollBar)
    for i = n + 1, #side do side[i] = nil end
    return side
end

local function Overshoot(target)
    local left, right, top = 0, 0, 0
    local tl, tr, tt = target:GetLeft(), target:GetRight(), target:GetTop()
    if not (tl and tr and tt) then return 0, 0, 0 end
    for _, widget in ipairs(SideWidgets()) do
        if widget:IsShown() then
            local wl, wr, wt = widget:GetLeft(), widget:GetRight(), widget:GetTop()
            if wl and (tl + PAD) - wl > left then left = (tl + PAD) - wl end
            if wr and wr - (tr - PAD) > right then right = wr - (tr - PAD) end
            if wt and wt - (tt - PAD) > top then top = wt - (tt - PAD) end
        end
    end
    return math.ceil(left), math.ceil(right), math.ceil(top)
end

-- Where Blizzard had a frame, taken the first time (and again after Blizzard moved it back), so
-- releasing needs no /reload. Plain reads and writes of anchors: no Blizzard function is called.
local function Snapshot(frame, target)
    if not (frame and frame.GetNumPoints) then return end
    local _, rel = frame:GetPoint(1)
    if rel == target then return end -- already ours
    -- Still on the previously chosen frame: that is our placing too, so keep the first snapshot.
    local name = rel and rel.GetName and rel:GetName()
    if saved[frame] and name and name:match("^UIThingsCustomFrame%d+$") then return end
    local s = { points = {}, strata = frame:GetFrameStrata(), level = frame:GetFrameLevel(), scale = frame.GetScale and frame:GetScale(), w = frame:GetWidth(), h = frame:GetHeight() }
    for i = 1, frame:GetNumPoints() do s.points[i] = { frame:GetPoint(i) } end
    saved[frame] = s
end

local function Restore(frame, s)
    if #s.points > 0 then
        frame:ClearAllPoints()
        for _, pt in ipairs(s.points) do frame:SetPoint(pt[1], pt[2], pt[3], pt[4], pt[5]) end
    end
    frame:SetFrameStrata(s.strata)
    frame:SetFrameLevel(s.level)
    if s.scale and frame.SetScale then frame:SetScale(s.scale) end
    if frame.SetSize and s.w and s.h then frame:SetSize(s.w, s.h) end
end

-- Sets anchors (five values per anchor: point, relativeTo, relativePoint, x, y) only when they differ:
-- re-setting identical anchors makes the chat window re-flow its text and lose its scroll position.
local function SetPoints(frame, ...)
    local n = select("#", ...) / 5
    local same = frame:GetNumPoints() == n
    if same then
        for i = 1, n do
            local p, rel, rp, x, y = select((i - 1) * 5 + 1, ...)
            local fp, frel, frp, fx, fy = frame:GetPoint(i)
            if fp ~= p or frel ~= rel or frp ~= rp or math.abs((fx or 0) - x) > .01 or math.abs((fy or 0) - y) > .01 then
                same = false
                break
            end
        end
    end
    if same then return end
    frame:ClearAllPoints()
    for i = 1, n do
        local p, rel, rp, x, y = select((i - 1) * 5 + 1, ...)
        frame:SetPoint(p, rel, rp, x, y)
    end
end

local function SetLayer(frame, strata, level)
    if frame:GetFrameStrata() ~= strata then frame:SetFrameStrata(strata) end
    if frame:GetFrameLevel() ~= level then frame:SetFrameLevel(level) end
end

local function SetHeightIf(frame, h)
    if math.abs((frame:GetHeight() or 0) - h) > .01 then frame:SetHeight(h) end
end

local function Place(target, db, left, right, top)
    local tab, edit = tonumber(db.tabHeight) or 22, tonumber(db.editHeight) or 24
    local strata, level = target:GetFrameStrata(), target:GetFrameLevel()
    Snapshot(ChatFrame1, target)
    SetLayer(ChatFrame1, strata, level + 2)
    SetPoints(ChatFrame1,
        "TOPLEFT", target, "TOPLEFT", PAD + left, -(tab + PAD + 2 + top),
        "BOTTOMRIGHT", target, "BOTTOMRIGHT", -(PAD + right), edit + PAD + 2)
    if GeneralDockManager then
        Snapshot(GeneralDockManager, target)
        SetLayer(GeneralDockManager, strata, level + 3)
        SetPoints(GeneralDockManager,
            "TOPLEFT", target, "TOPLEFT", PAD + left, -PAD,
            "TOPRIGHT", target, "TOPRIGHT", -(PAD + right), -PAD)
        SetHeightIf(GeneralDockManager, tab)
    end
    -- The Social button belongs in the tab row, beside the tabs, not above the frame.
    local social = _G.QuickJoinToastButton
    if social and social.ClearAllPoints and social:IsShown() then
        Snapshot(social, target)
        SetLayer(social, strata, level + 4)
        -- It is taller than the tab row and would sit on the first side button below it: shrink it to fit.
        local scale = math.min(1, tab / math.max(1, social:GetHeight()))
        if math.abs(social:GetScale() - scale) > .001 then social:SetScale(scale) end
        SetPoints(social, "TOPLEFT", target, "TOPLEFT", PAD / scale, -PAD / scale)
    end
    -- One edit box per docked window; only the active one shows, so all sit in the same place.
    local docked = {}
    for _, i in ipairs(Windows()) do
        local editBox = EditBoxOf(i)
        if editBox then
            docked[editBox] = true
            Snapshot(editBox, target)
            SetLayer(editBox, strata, level + 3)
            SetPoints(editBox,
                "BOTTOMLEFT", target, "BOTTOMLEFT", PAD + left, PAD,
                "BOTTOMRIGHT", target, "BOTTOMRIGHT", -(PAD + right), PAD)
            SetHeightIf(editBox, edit)
        end
    end
    -- A window dragged off the dock takes its edit box with it.
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local editBox = EditBoxOf(i)
        if editBox and saved[editBox] and not docked[editBox] then
            Restore(editBox, saved[editBox])
            saved[editBox] = nil
        end
    end
end

-- The insets found last time are the starting point, so a re-dock with nothing moved sets nothing
-- (starting from zero every time would move the chat window back and forth). `fresh` starts over.
local inset = { 0, 0, 0 }
local function Layout(fresh)
    local target, db = Target(), DB()
    if not (target and db and _G.ChatFrame1) then return false end
    if fresh then inset[1], inset[2], inset[3] = 0, 0, 0 end
    for _ = 1, 3 do -- place, measure what sticks out, place again
        Place(target, db, inset[1], inset[2], inset[3])
        local l, r, t = Overshoot(target)
        if l == 0 and r == 0 and t == 0 then return true end
        inset[1], inset[2], inset[3] = inset[1] + l, inset[2] + r, inset[3] + t
    end
    Place(target, db, inset[1], inset[2], inset[3])
    return true
end

-- Chat text size, for every docked window. Blizzard keeps the size in its own chat settings, so the sizes
-- from before are saved (chatDock.originalFonts[window]) and put back when released. 0 leaves Blizzard's.
local function SetFontSize(frame, size)
    if type(_G.FCF_SetChatWindowFontSize) == "function" then
        pcall(FCF_SetChatWindowFontSize, nil, frame, size)
    elseif frame.GetFont then
        local path, _, flags = frame:GetFont()
        pcall(frame.SetFont, frame, path, size, flags)
    end
end

local function RestoreFonts(db)
    if not db then return end
    if db.originalFont then -- older saved form: only the main window
        db.originalFonts = db.originalFonts or {}
        db.originalFonts[1] = db.originalFonts[1] or db.originalFont
        db.originalFont = nil
    end
    for i, size in pairs(db.originalFonts or {}) do
        if _G["ChatFrame" .. i] then SetFontSize(_G["ChatFrame" .. i], size) end
    end
    db.originalFonts = nil
end

local function ApplyFont()
    local db, size = DB(), tonumber(DB() and DB().fontSize)
    if not (db and _G.ChatFrame1) then return end
    if not size or size <= 0 then return RestoreFonts(db) end
    if db.originalFont then RestoreFonts(db) end -- migrate
    db.originalFonts = db.originalFonts or {}
    for _, i in ipairs(Windows()) do
        local frame = _G["ChatFrame" .. i]
        local _, current = frame:GetFont()
        if not db.originalFonts[i] and type(current) == "number" then db.originalFonts[i] = math.floor(current + .5) end
        -- The client reports 11 as 11.0000009: an exact compare would set it again every frame, for ever
        -- (setting it runs a hook that brings us back here).
        if type(current) ~= "number" or math.abs(current - size) > .5 then SetFontSize(frame, size) end
    end
end

-- Blizzard moves and fades the chat in many places; do it all again once, a frame after it did. Always
-- from a timer: the hooks below run inside Blizzard's own call, and this keeps our work out of it.
local function Reassert()
    if not applied or pending then return end
    pending = true
    C_Timer.After(0, function()
        pending = false
        if applied and Layout() then
            Flatten()
            ApplyFont()
        end
    end)
end

local HOOKS = { "FCF_FadeInChatFrame", "FCF_FadeOutChatFrame", "FCF_SetWindowAlpha", "FCF_RestorePositionAndDimensions",
    "FCF_DockUpdate", "FCF_SetTabPosition", "FCF_UpdateButtonSide", "FCF_UpdateDockPosition", "FCF_SetLocked",
    "FCF_SetChatWindowFontSize", "FCF_SelectDockFrame", "FCF_Tab_OnClick", "FCF_OpenTemporaryWindow",
    "FCF_Close", "FCF_ResetAllWindows",
    -- the edit box shows its border parts again when it gains or loses focus
    "ChatEdit_ActivateChat", "ChatEdit_DeactivateChat", "ChatEdit_OnEditFocusGained", "ChatEdit_OnEditFocusLost",
    "ChatEdit_UpdateHeader", "ChatEdit_SetLastActiveWindow", "ChatEdit_OnShow", "ChatEdit_OnHide" }
local function InstallHooks()
    if hooked then return end
    hooked = true
    for _, name in ipairs(HOOKS) do
        if type(_G[name]) == "function" then hooksecurefunc(name, Reassert) end -- global form: does not taint
    end
    if type(_G.FCFTab_UpdateColors) == "function" then
        hooksecurefunc("FCFTab_UpdateColors", function(tab, selected) ColorTab(tab, selected) end)
    end
    -- Only our own underline texture is touched here, so no timer is needed.
    if type(_G.FCF_StartAlertFlash) == "function" then hooksecurefunc("FCF_StartAlertFlash", function(frame) Flash(frame, true) end) end
    if type(_G.FCF_StopAlertFlash) == "function" then hooksecurefunc("FCF_StopAlertFlash", function(frame) Flash(frame, false) end) end
    bus.Register("UI_SCALE_CHANGED", Reassert, "ChatDock")
    bus.Register("DISPLAY_SIZE_CHANGED", Reassert, "ChatDock")
    -- Login, Edit Mode and group changes have Blizzard lay the chat out again, a little later: dock right
    -- away and several more times as the layout settles. Events come in bursts (a raid roster), so a burst
    -- gets one run of re-docks plus a single trailing one.
    local lastRun, trailing = -100, false
    local function Settle()
        Reassert()
        local now = GetTime()
        if now - lastRun < 5 then
            if not trailing then
                trailing = true
                C_Timer.After(1.5, function() trailing = false Reassert() end)
            end
            return
        end
        lastRun = now
        for _, t in ipairs({ 0.5, 1.5, 3, 5 }) do C_Timer.After(t, Reassert) end
    end
    bus.Register("PLAYER_ENTERING_WORLD", Settle, "ChatDock")
    for _, ev in ipairs({ "GROUP_JOINED", "GROUP_LEFT", "GROUP_ROSTER_UPDATE", "PARTY_CONVERTED_TO_RAID", "CHANNEL_UI_UPDATE",
        "EDIT_MODE_LAYOUTS_UPDATED" }) do
        if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(ev) then
            bus.Register(ev, Settle, "ChatDock")
        end
    end
    if _G.EventRegistry and EventRegistry.RegisterCallback then
        pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", Settle, ChatDock)
    end
    Settle() -- the first apply happens at login, while the layout is still settling
end

-- Docks and flattens. Returns false and a reason when it cannot.
function ChatDock.Apply()
    local db = DB()
    if not db or not db.enabled then return false, "off" end
    if ChatDock.ChattynatorLoaded() then
        return false, "Chattynator is loaded" -- the saved setting stays: addons are enabled per character
    end
    if not Target() then return false, "choose a frame to dock to (Frames module)" end
    applied = true
    InstallHooks()
    if not Layout(true) then applied = false return false, "the chosen frame is not available" end
    Flatten()
    ApplyFont()
    if not borderTicker and C_Timer.NewTicker then borderTicker = C_Timer.NewTicker(0.3, HideEditBorders) end
    return true
end

-- Puts everything back: the chrome at Blizzard's own alpha, the anchors where Blizzard had them, the text size.
function ChatDock.Release()
    if not applied then return end
    applied = false
    RestoreFonts(DB())
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local name = "ChatFrame" .. i
        local frame = _G[name]
        local alpha = frame and type(frame.oldAlpha) == "number" and frame.oldAlpha or _G.DEFAULT_CHATFRAME_ALPHA or 0.25
        for _, suffix in ipairs(CHAT_FRAME_TEXTURES or {}) do
            local region = _G[name .. suffix]
            if region and region.SetAlpha then region:SetAlpha(alpha) end
        end
        Show(_G[name .. "ResizeButton"])
        local tab = _G[name .. "Tab"]
        if tab then
            for _, part in ipairs(TAB_PARTS) do Show(tab[part]) end
            EachRegion(tab, function(region)
                if region ~= lines[tab] and region.IsObjectType and region:IsObjectType("Texture") then Show(region) end
            end)
            if lines[tab] then lines[tab]:Hide() end
        end
        for _, part in ipairs(EDIT_PARTS) do Show(_G[name .. "EditBox" .. part]) end
    end
    for _, floor in pairs(floors) do floor:Hide() end
    for tab in pairs(flashing) do flashing[tab] = nil end
    for frame, s in pairs(saved) do Restore(frame, s) end
    saved = {}
    if borderTicker then borderTicker:Cancel() borderTicker = nil end
    Say("released. If anything looks off, /reload puts the chat window back exactly as Blizzard keeps it.")
end

function ChatDock.UpdateSettings()
    local db = DB()
    if db and db.enabled then
        local ok, why = ChatDock.Apply()
        if not ok then Say("not applied: " .. tostring(why)) end
    else
        ChatDock.Release()
    end
end

---------------------------------------------------------------- probe
local function Describe(region)
    local kind = region.GetObjectType and region:GetObjectType() or "?"
    local name = region.GetName and region:GetName() or "(unnamed)"
    local layer = region.GetDrawLayer and region:GetDrawLayer() or "-"
    local alpha = region.GetAlpha and region:GetAlpha() or 0
    return string.format("%s %s layer=%s alpha=%.2f", kind, name, tostring(layer), alpha)
end

function ChatDock.Probe()
    local out = {}
    local function Add(text) out[#out + 1] = text end
    Add("Chattynator loaded: " .. tostring(ChatDock.ChattynatorLoaded()))
    Add("NUM_CHAT_WINDOWS=" .. tostring(NUM_CHAT_WINDOWS) .. " CHAT_FRAME_TEXTURES=" .. (CHAT_FRAME_TEXTURES and table.concat(CHAT_FRAME_TEXTURES, ",") or "nil"))
    for _, name in ipairs(HOOKS) do Add("  " .. name .. ": " .. type(_G[name])) end
    Add("  FCFTab_UpdateColors: " .. type(_G.FCFTab_UpdateColors))
    local f = _G.ChatFrame1
    if f then
        local p, rel, rp, x, y = f:GetPoint(1)
        Add(string.format("ChatFrame1 type=%s %.0fx%.0f strata=%s level=%d point1=%s %s %s %.0f %.0f",
            f:GetObjectType(), f:GetWidth(), f:GetHeight(), f:GetFrameStrata(), f:GetFrameLevel(),
            tostring(p), rel and rel.GetName and tostring(rel:GetName()) or "?", tostring(rp), x or 0, y or 0))
        for _, suffix in ipairs(CHAT_FRAME_TEXTURES or {}) do
            local t = _G["ChatFrame1" .. suffix]
            Add("  texture " .. suffix .. ": " .. (t and Describe(t) or "missing"))
        end
        local n = 0
        for _, region in ipairs({ f:GetRegions() }) do
            n = n + 1
            if n <= 12 then Add("  region: " .. Describe(region)) end
        end
        Add("  regions=" .. n .. " children=" .. select("#", f:GetChildren()))
    else
        Add("ChatFrame1: missing")
    end
    local tab = _G.ChatFrame1Tab
    Add("ChatFrame1Tab: " .. (tab and Describe(tab) or "missing"))
    if tab then
        local found = {}
        for _, part in ipairs(TAB_PARTS) do if tab[part] then found[#found + 1] = part end end
        Add("  tab parts present: " .. table.concat(found, ","))
    end
    local edit = _G.ChatFrame1EditBox
    Add("ChatFrame1EditBox: " .. (edit and Describe(edit) or "missing"))
    if edit then
        local found = {}
        for _, part in ipairs(EDIT_PARTS) do if _G["ChatFrame1EditBox" .. part] then found[#found + 1] = part end end
        Add("  edit parts present: " .. table.concat(found, ","))
    end
    Add("GeneralDockManager: " .. (_G.GeneralDockManager and Describe(GeneralDockManager) or "missing")
        .. ", selected=" .. tostring(GeneralDockManager and GeneralDockManager.selected and GeneralDockManager.selected:GetName()))
    Add("ChatFrame1ButtonFrame: " .. (_G.ChatFrame1ButtonFrame and Describe(ChatFrame1ButtonFrame) or "missing"))
    local widgets = SideWidgets()
    Add("Side widgets measured: " .. #widgets)
    for _, widget in ipairs(widgets) do
        Add(string.format("  %s shown=%s left=%s right=%s top=%s", tostring(widget.GetName and widget:GetName() or "(unnamed)"),
            tostring(widget:IsShown()), tostring(widget:GetLeft()), tostring(widget:GetRight()), tostring(widget:GetTop())))
    end
    local target = Target()
    Add("Dock target: " .. (target and (target:GetName() .. string.format(" %.0fx%.0f", target:GetWidth(), target:GetHeight())) or "none chosen")
        .. ", applied=" .. tostring(applied))
    for _, text in ipairs(out) do print("|cff59e6c2chatdock|r " .. text) end
end

SLASH_LUNACHATDOCK1 = "/lunachatdock"
SlashCmdList["LUNACHATDOCK"] = function(msg)
    msg = strtrim((msg or ""):lower())
    local db = DB()
    if not db then return end
    if msg == "probe" then return ChatDock.Probe() end
    if msg == "on" and ChatDock.ChattynatorLoaded() then return Say("not turned on: Chattynator is loaded.") end
    if msg == "on" then db.enabled = true elseif msg == "off" then db.enabled = false
    elseif msg ~= "" then return Say("/lunachatdock on | off | probe") end
    ChatDock.UpdateSettings()
    Say(db.enabled and "on" or "off")
end

bus.Register("PLAYER_LOGIN", function()
    local db = DB()
    if not db then return end
    if ChatDock.ChattynatorLoaded() and db.enabled then
        Say("not applied on this character because Chattynator is loaded.")
        return
    end
    if db.enabled then C_Timer.After(1.5, ChatDock.UpdateSettings) end
end, "ChatDock")

LunaUITweaksAPI.RegisterConfigPanel("chatDock", "Chat Dock (test)", "Interface\\Icons\\INV_Misc_Note_01", function(...)
    addon.ConfigSetup.ChatDock(...)
end)
