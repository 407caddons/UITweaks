-- NameplateQuestMarks.lua
-- A kill/loot icon and "3/8" progress beside nameplates of units that belong to
-- an unfinished objective of an active quest. Retail and Forever.
--
-- Taint safety:
--   * Blizzard nameplate frames are only read (to anchor), never modified. The
--     marker is an addon-owned, unprotected child frame of a non-forbidden plate.
--   * Tooltip quest lines are secret inside instances. Every value is checked
--     with Secret.IsPublic before it is compared or used, and the read is wrapped
--     in pcall as a backstop. When the lines cannot be read, the yes/no
--     C_QuestLog.UnitIsRelatedToActiveQuest result drives the marker through
--     SetAlphaFromBoolean, which accepts a secret boolean without branching on it.
local _, addon = ...
local Marks = {}
addon.NameplateQuestMarks = Marks
local Public = addon.Secret.IsPublic

local KILL_ATLAS, LOOT_ATLAS = "Crosshair_Attack_32", "Crosshair_pickup_32"
-- point on the marker, point on the bar, x direction, text side
local ANCHORS = {
    RIGHT = { "LEFT", "RIGHT", 1, "RIGHT" },
    LEFT  = { "RIGHT", "LEFT", -1, "LEFT" },
    TOP   = { "BOTTOM", "TOP", 0, "RIGHT" },
}
local markers = {} -- [plate] = marker frame (plates are pooled, never destroyed)

local function DB()
    local db = UIThingsDB and UIThingsDB.nameplateColors
    return db and db.questMarks
end

-- "3/8 Boar slain" (count first) or "Sanglier tués : 3/8" (count last).
local function CountOf(text)
    local have, need = text:match("^%s*(%d+)%s*/%s*(%d+)")
    if not have then have, need = text:match("(%d+)%s*/%s*(%d+)%s*$") end
    return tonumber(have), tonumber(need)
end
Marks.CountOf = CountOf

-- Returns unfinished, progress text. Counted objectives give "3/8"; progress-bar
-- objectives (world quests, bonus objectives: "Creatures slain (35%)") give "35%".
local function ProgressOf(text)
    local have, need = CountOf(text)
    if have and need then return have < need, have .. "/" .. need end
    local percent = tonumber(text:match("(%d+)%s*%%"))
    if percent then return percent < 100, percent .. "%" end
    return true, ""
end
Marks.ProgressOf = ProgressOf

-- Objective text without the count or percentage, spaces or punctuation, so the
-- tooltip line and the quest objective compare equal whatever their formatting.
local function Bare(text)
    return (text:gsub("%d+%s*/%s*%d+", ""):gsub("%d+%s*%%", ""):gsub("[%p%s]", ""):lower())
end

-- Unfinished objectives of the quest log, cached until the log changes:
-- bare text -> "monster" / "item" / ..., plus counts per kind on this map.
local objectives, kindCounts
local function AddObjectives(questID, onMap)
    for _, objective in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
        local text, kind = objective.text, objective.type
        if not objective.finished and Public(text) and Public(kind) and type(text) == "string" then
            objectives[Bare(text)] = kind
            if onMap and kindCounts[kind] then kindCounts[kind] = kindCounts[kind] + 1 end
        end
    end
end

local function BuildObjectives()
    objectives, kindCounts = {}, { monster = 0, item = 0 }
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetQuestObjectives) then return end
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID then
            AddObjectives(info.questID, info.isOnMap)
        end
    end
    -- Active world quests and bonus objectives are task quests, not quest log
    -- entries: add the ones on the current map so their kill/loot type is known.
    if C_TaskQuest and C_TaskQuest.GetQuestsOnMap and C_Map and C_Map.GetBestMapForUnit then
        local mapID = C_Map.GetBestMapForUnit("player")
        local ok, tasks = pcall(C_TaskQuest.GetQuestsOnMap, mapID)
        if mapID and ok and type(tasks) == "table" then
            for _, task in ipairs(tasks) do
                local questID = type(task) == "table" and (task.questID or task.questId)
                if Public(questID) and type(questID) == "number"
                    and (not C_TaskQuest.IsActive or C_TaskQuest.IsActive(questID)) then
                    AddObjectives(questID, true)
                end
            end
        end
    end
end

local function AtlasForKind(kind)
    return kind == "monster" and KILL_ATLAS or LOOT_ATLAS
end

-- When the objective cannot be read (instances): kill if every unfinished
-- objective on this map is a kill objective, else loot.
local function GuessAtlas()
    if not objectives then BuildObjectives() end
    if kindCounts.monster > 0 and kindCounts.item == 0 then return KILL_ATLAS end
    return LOOT_ATLAS
end

-- Returns readable, atlas, progress. readable=false when the tooltip lines are
-- secret or unavailable; atlas=nil when the unit has no unfinished objective.
local function ReadObjective(unit)
    if not (C_TooltipInfo and C_TooltipInfo.GetUnit) then return false end
    local objectiveType = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestObjective
    if not objectiveType then return false end
    local data = C_TooltipInfo.GetUnit(unit)
    if not Public(data) or type(data) ~= "table" then return false end
    local lines = data.lines
    if not Public(lines) or type(lines) ~= "table" then return false end
    if not objectives then BuildObjectives() end
    for _, line in ipairs(lines) do
        if not Public(line) or type(line) ~= "table" then return false end
        if TooltipUtil and TooltipUtil.SurfaceArgs then TooltipUtil.SurfaceArgs(line) end
        local lineType, text = line.type, line.leftText
        if not Public(lineType) or not Public(text) then return false end
        if lineType == objectiveType and type(text) == "string" then
            local unfinished, progress = ProgressOf(text)
            if unfinished then
                return true, AtlasForKind(objectives[Bare(text)]), progress
            end
        end
    end
    return true
end

-- The plate's health bar (falls back to the plate) and, on Forever, the level
-- badge Blizzard places right of the bar when it is shown.
local function AnchorsOf(plate)
    local frame = plate.UnitFrame
    if type(frame) ~= "table" or not frame.IsForbidden then return plate end
    local forbidden = frame:IsForbidden()
    if not Public(forbidden) or forbidden then return plate end
    local bar = frame.HealthBarsContainer or frame.healthBar
    if type(bar) ~= "table" or not bar.GetObjectType then bar = plate end
    local badge = frame.PlayerLevelDiffFrame
    if type(badge) == "table" and badge.IsShown then
        local ok, shown = pcall(badge.IsShown, badge)
        if not (ok and Public(shown) and shown == true) then badge = nil end
    else
        badge = nil
    end
    return bar, badge
end

-- Quest-mob outline: Luna's own textures drawn over the health bar's border.
-- Non-quest plates keep Blizzard's default and the bar fill keeps its threat
-- colour; only the target's selection border is tinted (see RenderGlow).
local BORDER_THICKNESS, BORDER_OUTSET = 2, 1
-- Blizzard's nameplate border (NamePlateFullBorderTemplate on Forever/classic
-- plates): a frame on the health bar with Top/Bottom/Left/Right edge textures,
-- which can sit a few pixels outside the bar. Returns them in our line order.
local function BlizzardBorderEdges(bar)
    local border = bar and bar.border
    if type(border) ~= "table" or (border.IsForbidden and border:IsForbidden()) then return end
    local edges = { border.Top, border.Bottom, border.Left, border.Right }
    for i = 1, 4 do
        if type(edges[i]) ~= "table" or not edges[i].GetObjectType then return end
    end
    return edges
end
-- Blizzard's selection border on modern plates (healthBar.selectedBorder, an
-- atlas drawn outside the bar's dark rim). Luna draws its own copy of that art,
-- tinted, so the quest outline sits where Blizzard's border does. Returns the
-- texture, its atlas and its size in the bar's scale, or nil when unreadable.
local function SelectionArt(bar)
    local healthBar = type(bar) == "table" and bar.healthBar or bar
    local sel = type(healthBar) == "table" and healthBar.selectedBorder
    if type(sel) ~= "table" or not sel.GetAtlas then return end
    local okA, atlas = pcall(sel.GetAtlas, sel)
    local okW, w = pcall(sel.GetWidth, sel)
    local okH, h = pcall(sel.GetHeight, sel)
    if not (okA and okW and okH) or not (Public(atlas) and Public(w) and Public(h)) then return end
    if type(atlas) ~= "string" or atlas == "" or type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return end
    return sel, healthBar, atlas, w, h
end
-- Default lines: a frame-relative outline. With Blizzard edges: each line
-- covers its matching edge exactly, so only one (quest-coloured) border shows.
local function LayoutLines(border, edges)
    local lines = border.lines
    local top, bottom, left, right = lines[1], lines[2], lines[3], lines[4]
    for i, line in ipairs(border.lines) do
        line:ClearAllPoints()
        if edges and pcall(line.SetAllPoints, line, edges[i]) then
            border.onBlizzardEdges = true
        else
            edges = nil
        end
    end
    if edges then return true end
    border.onBlizzardEdges = false
    for _, line in ipairs(border.lines) do line:ClearAllPoints() end
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(BORDER_THICKNESS)
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(BORDER_THICKNESS)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(BORDER_THICKNESS)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(BORDER_THICKNESS)
    return false
end
local function PlaceBorder(border, bar, plate, db)
    border:ClearAllPoints()
    -- With Blizzard's selection art the outline is the plate glow (RenderGlow);
    -- this frame then only holds the thin-line fallback, unused.
    border.usesArt = SelectionArt(bar) ~= nil
    for _, line in ipairs(border.lines) do line:SetShown(not border.usesArt) end
    if border.usesArt then return end
    LayoutLines(border, BlizzardBorderEdges(bar))
    local placed = pcall(border.SetPoint, border, "TOPLEFT", bar, "TOPLEFT", -BORDER_OUTSET, BORDER_OUTSET)
    placed = placed and pcall(border.SetPoint, border, "BOTTOMRIGHT", bar, "BOTTOMRIGHT", BORDER_OUTSET, -BORDER_OUTSET)
    if not placed then
        border:ClearAllPoints()
        border:SetAllPoints(plate)
    end
    -- Draw above the bar so the outline covers its edge.
    local ok, level = pcall(bar.GetFrameLevel, bar)
    if ok and Public(level) and type(level) == "number" then border:SetFrameLevel(level + 3) end
    local c = db.borderColor or {}
    for _, line in ipairs(border.lines) do
        line:SetColorTexture(c.r or 1, c.g or 0.82, c.b or 0, c.a or 1)
    end
end

local function IsTarget(unit)
    if not unit or not UnitIsUnit then return false end
    local ok, value = pcall(UnitIsUnit, unit, "target")
    return ok and Public(value) and value == true
end
local function ShowBorder(marker, db, unit)
    marker.border:SetShown(db.border ~= false and not marker.border.usesArt)
end

local function Place(marker, plate, db, unit)
    local spec = ANCHORS[db.anchor] or ANCHORS.RIGHT
    local bar, badge = AnchorsOf(plate)
    -- The marker frame is the shown/hidden quest state; icon and outline are optional parts.
    local showIcon = db.icon ~= false
    marker.tex:SetShown(showIcon)
    marker.text:SetShown(showIcon)
    if db.border ~= false then PlaceBorder(marker.border, bar, plate, db) end
    marker.unit = unit
    ShowBorder(marker, db, unit)
    local relative = (spec[1] == "LEFT" and badge) or bar
    local size = tonumber(db.size) or 20
    marker:SetSize(size, size)
    marker:ClearAllPoints()
    -- Anchoring to Blizzard's bar only reads it; fall back to the plate if refused.
    if not pcall(marker.SetPoint, marker, spec[1], relative, spec[2], spec[3] * 4, 0) then
        marker:ClearAllPoints()
        marker:SetPoint(spec[1], plate, spec[2], spec[3] * 4, 0)
    end
    marker.text:ClearAllPoints()
    if spec[4] == "LEFT" then
        marker.text:SetPoint("RIGHT", marker, "LEFT", -2, 0)
    else
        marker.text:SetPoint("LEFT", marker, "RIGHT", 2, 0)
    end
end

local function GetMarker(plate)
    local marker = markers[plate]
    if marker then return marker end
    marker = CreateFrame("Frame", nil, plate)
    marker.tex = marker:CreateTexture(nil, "OVERLAY")
    marker.tex:SetAllPoints()
    marker.text = marker:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    -- Outline: a child of the marker so it shares the marker's quest visibility.
    local border = CreateFrame("Frame", nil, marker)
    local top, bottom = border:CreateTexture(nil, "OVERLAY"), border:CreateTexture(nil, "OVERLAY")
    local left, right = border:CreateTexture(nil, "OVERLAY"), border:CreateTexture(nil, "OVERLAY")
    border.lines = { top, bottom, left, right }
    LayoutLines(border)
    marker.border = border
    marker.plate = plate
    marker:Hide()
    markers[plate] = marker
    return marker
end

local function Suppressed(db)
    if not db or not db.enabled then return true end
    if db.hideInInstances then
        local inInstance, instanceType = IsInInstance()
        if inInstance and instanceType ~= "none" then return true end
    end
    return false
end

local function PlateFor(unit)
    if not Public(unit) or type(unit) ~= "string" or not unit:match("^nameplate%d+$") then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate then return end
    local forbidden = plate:IsForbidden()
    if not Public(forbidden) or forbidden then return end
    return plate
end

-- ============================================================
-- Plate glow: one box per plate, shared by quest marks and NameplateCastTarget.
-- It uses Blizzard's selection-border art (healthBar.selectedBorder): red while
-- the unit's cast targets you, else the quest colour on quest mobs, else none.
-- * Not your target: Luna's own copy of that art, tinted.
-- * Your target: Blizzard shows its own selection border there, so Luna's copy
--   is hidden and Blizzard's texture is tinted instead (desaturate + vertex
--   colour only; restored to its plain yellow when the glow is off). One
--   border, drawn by Blizzard, so it cannot drift or flicker against ours.
-- The cast state may be a secret boolean in combat: it is never branched on,
-- only passed to Set*FromBoolean.
-- ============================================================
local glows = {} -- [plate] = glow frame (plates are pooled, never destroyed)
local function CastColor()
    local db = UIThingsDB and UIThingsDB.nameplateColors
    local c = db and db.castTarget and db.castTarget.color or {}
    return { c.r or 1, c.g or 0.15, c.b or 0.15 }
end
local function QuestColor()
    local c = (DB() or {}).borderColor or {}
    return { c.r or 1, c.g or 0.82, c.b or 0 }
end
local WHITE = { 1, 1, 1 }
-- Colours tex for the cast state: on (red) / off. hideWhenOff: Luna's own art
-- with nothing else to show is hidden while not cast at you (alpha only).
local function Paint(tex, cast, on, off, hideWhenOff)
    local useOn
    if cast ~= nil and not Public(cast) then
        if tex.SetVertexColorFromBoolean and CreateColor then
            tex:SetVertexColorFromBoolean(cast, CreateColor(on[1], on[2], on[3], 1), CreateColor(off[1], off[2], off[3], 1))
            if hideWhenOff ~= nil then
                if hideWhenOff then tex:SetAlphaFromBoolean(cast, 1, 0) else tex:SetAlpha(1) end
            end
            return
        end
        useOn = false -- cannot tell: treat as not cast at you
    else
        useOn = cast == true
    end
    local c = useOn and on or off
    tex:SetVertexColor(c[1], c[2], c[3], 1)
    if hideWhenOff ~= nil then tex:SetAlpha((useOn or not hideWhenOff) and 1 or 0) end
end
local function Untint(sel)
    pcall(sel.SetDesaturated, sel, false)
    pcall(sel.SetVertexColor, sel, 1, 1, 1, 1)
end

-- The level badge's own selection border (Forever/modern plates), tinted with
-- the bar's on your target so the whole selection reads in one colour.
local function BadgeSelection(plate)
    local frame = plate.UnitFrame
    local badge = type(frame) == "table" and frame.PlayerLevelDiffFrame
    if type(badge) ~= "table" or not badge.IsForbidden then return end
    local ok, forbidden = pcall(badge.IsForbidden, badge)
    if not ok or not Public(forbidden) or forbidden then return end
    local sel = badge.selectedBorder
    if type(sel) == "table" and sel.SetVertexColor then return sel end
end

local RenderGlow
-- Clears a cast that ended without a stop event (e.g. kicked).
local function WatchCast(self, elapsed)
    if self.cast == nil then return end
    self.elapsed = (self.elapsed or 0) + elapsed
    if self.elapsed < 0.2 then return end
    self.elapsed = 0
    local Cast = addon.NameplateCastTarget
    if not self.unit or not (Cast and Cast.IsCasting and Cast.IsCasting(self.unit)) then
        self.cast = nil
        RenderGlow(self.plate)
    end
end
local function GetGlow(plate)
    local g = glows[plate]
    if g then return g end
    g = CreateFrame("Frame", nil, plate)
    g:SetAllPoints(plate)
    g.plate = plate
    g.art = g:CreateTexture(nil, "OVERLAY")
    g.art:Hide()
    g:SetScript("OnUpdate", WatchCast)
    g:Hide()
    glows[plate] = g
    return g
end

-- Returns true when the plate has Blizzard's selection art (the glow is drawn).
RenderGlow = function(plate)
    local g = glows[plate]
    if not g then return false end
    local quest, cast = g.quest, g.cast
    local active = quest or cast ~= nil
    local bar = AnchorsOf(plate)
    local sel, healthBar, atlas, w, h = SelectionArt(bar)
    local target = active and sel ~= nil and IsTarget(g.unit)
    local badgeSel = target and BadgeSelection(plate) or nil
    if g.tinted and (g.tinted ~= sel or not target) then
        Untint(g.tinted)
        g.tinted = nil
    end
    if g.tintedBadge and g.tintedBadge ~= badgeSel then
        Untint(g.tintedBadge)
        g.tintedBadge = nil
    end
    if target then
        -- Quest: desaturated so the quest colour shows true. Cast only: Blizzard's
        -- yellow kept, and a red vertex colour over yellow art reads red.
        for _, tex in ipairs({ sel, badgeSel }) do
            pcall(tex.SetDesaturated, tex, quest and true or false)
            pcall(Paint, tex, cast, CastColor(), quest and QuestColor() or WHITE, nil)
        end
        g.tinted, g.tintedBadge = sel, badgeSel
    end
    local art = g.art
    if active and sel and not target then
        art:ClearAllPoints()
        local okS, from = pcall(healthBar.GetEffectiveScale, healthBar)
        local to = g:GetEffectiveScale()
        local k = (okS and Public(from) and type(from) == "number" and Public(to) and to > 0) and from / to or 1
        -- Anchored to the bar container (same centre as Blizzard's border): anchors
        -- to the inner health bar or its border left the art undrawn on Forever.
        if pcall(art.SetPoint, art, "CENTER", bar, "CENTER") and pcall(art.SetAtlas, art, atlas) then
            art:SetSize(w * k, h * k)
            art:SetDesaturated(true)
            Paint(art, cast, CastColor(), QuestColor(), not quest)
            art:Show()
        else
            art:Hide()
        end
        local ok, level = pcall(bar.GetFrameLevel, bar)
        if ok and Public(level) and type(level) == "number" then g:SetFrameLevel(level + 3) end
    else
        art:Hide()
    end
    g:SetShown(active and true or false)
    return sel ~= nil
end

local function SetQuestGlow(plate, unit, on)
    local g = glows[plate] or (on and plate and GetGlow(plate))
    if not g then return end
    if unit then g.unit = unit end
    g.quest = on and true or false
    RenderGlow(plate)
end

-- NameplateCastTarget: targeted = UnitIsSpellTarget(unit, "player") while the
-- unit casts (may be secret), or nil when it is not casting. Returns true when
-- the glow shows it (the caller then skips its own line outline).
function Marks.SetCastTarget(unit, targeted)
    local plate = PlateFor(unit)
    if not plate then return false end
    if Public(targeted) and targeted ~= true then targeted = nil end
    local g = glows[plate] or (targeted ~= nil and GetGlow(plate))
    if not g then return SelectionArt((AnchorsOf(plate))) ~= nil end
    g.unit, g.cast = unit, targeted
    return RenderGlow(plate)
end
function Marks.ClearCastTargets()
    for plate, g in pairs(glows) do
        if g.cast ~= nil then
            g.cast = nil
            RenderGlow(plate)
        end
    end
end

local function HideMarker(marker)
    marker:Hide()
    SetQuestGlow(marker.plate, nil, false)
end

local function Update(unit)
    local plate = PlateFor(unit)
    if not plate then return end
    local db = DB()
    if Suppressed(db) then
        if markers[plate] then HideMarker(markers[plate]) end
        return
    end
    local isPlayer = UnitIsPlayer(unit)
    if not Public(isPlayer) or isPlayer then
        if markers[plate] then HideMarker(markers[plate]) end
        return
    end

    local marker = GetMarker(plate)
    Place(marker, plate, db, unit)
    local ok, readable, atlas, progress = pcall(ReadObjective, unit)
    if ok and readable then
        marker:SetAlpha(1)
        if atlas then
            marker.tex:SetAtlas(atlas)
            marker.text:SetText(db.progress and progress or "")
            marker:Show()
            SetQuestGlow(plate, unit, db.border ~= false and marker.border.usesArt)
        else
            HideMarker(marker)
        end
        return
    end

    -- Tooltip lines unreadable (instances): yes/no from the quest log, no progress.
    local related
    if C_QuestLog.UnitIsRelatedToActiveQuest then
        local relatedOk, value = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
        if relatedOk then related = value end
    end
    marker.tex:SetAtlas(GuessAtlas())
    marker.text:SetText("")
    if Public(related) then
        marker:SetAlpha(1)
        marker:SetShown(related == true)
        SetQuestGlow(plate, unit, related == true and db.border ~= false and marker.border.usesArt)
    elseif marker.SetAlphaFromBoolean then
        -- Unknown (secret) quest state: Blizzard's selection border stays.
        marker:Show()
        marker:SetAlphaFromBoolean(related, 1, 0)
        SetQuestGlow(plate, unit, false)
    else
        HideMarker(marker)
    end
end

local function UpdateAll()
    if not C_NamePlate or not C_NamePlate.GetNamePlates then return end
    local done = {}
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = plate.namePlateUnitToken
        if Public(unit) and type(unit) == "string" then
            done[unit] = true
            Update(unit)
        end
    end
    -- Forever plates carry no namePlateUnitToken: reach them by unit token.
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if not done[unit] then Update(unit) end
    end
end

-- Quest log updates arrive in bursts; refresh all plates once per frame.
local refreshFrame = CreateFrame("Frame")
refreshFrame:Hide()
refreshFrame:SetScript("OnUpdate", function(self)
    self:Hide()
    UpdateAll()
end)
local function QueueRefresh() refreshFrame:Show() end

-- Target changes only swap which plate shows Luna's glow vs Blizzard's tinted
-- border (and re-tint, should Blizzard reset it): no tooltip rescan. Done a
-- frame later so it runs after Blizzard's own nameplate update.
local reapplyFrame = CreateFrame("Frame")
reapplyFrame:Hide()
reapplyFrame:SetScript("OnUpdate", function(self)
    self:Hide()
    for plate, g in pairs(glows) do
        if g.quest or g.cast ~= nil or g.tinted or g.tintedBadge then RenderGlow(plate) end
    end
end)
addon.EventBus.Register("PLAYER_TARGET_CHANGED", function() reapplyFrame:Show() end, "NameplateQuestMarks")

local function OnQuestLogChanged()
    objectives = nil
    QueueRefresh()
end

local function OnPlateAdded(_, unit) Update(unit) end

local function OnPlateRemoved(_, unit)
    if not Public(unit) or type(unit) ~= "string" then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if plate and markers[plate] then HideMarker(markers[plate]) end
end

local registered = false
local function SyncEvents()
    local want = DB() and DB().enabled and true or false
    if want == registered then return end
    registered = want
    local bus = addon.EventBus
    if want then
        bus.Register("NAME_PLATE_UNIT_ADDED", OnPlateAdded, "NameplateQuestMarks")
        bus.Register("NAME_PLATE_UNIT_REMOVED", OnPlateRemoved, "NameplateQuestMarks")
        bus.Register("QUEST_LOG_UPDATE", OnQuestLogChanged, "NameplateQuestMarks")
        bus.Register("PLAYER_ENTERING_WORLD", OnQuestLogChanged, "NameplateQuestMarks")
        -- World quests on the new map join the objective lookup
        bus.Register("ZONE_CHANGED_NEW_AREA", OnQuestLogChanged, "NameplateQuestMarks")
        bus.RegisterUnitEvent("UNIT_QUEST_LOG_CHANGED", "player", OnQuestLogChanged, "NameplateQuestMarks")
    else
        bus.Unregister("NAME_PLATE_UNIT_ADDED", OnPlateAdded)
        bus.Unregister("NAME_PLATE_UNIT_REMOVED", OnPlateRemoved)
        bus.Unregister("QUEST_LOG_UPDATE", OnQuestLogChanged)
        bus.Unregister("PLAYER_ENTERING_WORLD", OnQuestLogChanged)
        bus.Unregister("ZONE_CHANGED_NEW_AREA", OnQuestLogChanged)
        bus.UnregisterUnitEvent("UNIT_QUEST_LOG_CHANGED", "player", OnQuestLogChanged)
    end
end

function Marks.UpdateSettings()
    SyncEvents()
    objectives = nil
    if DB() and DB().enabled then
        UpdateAll()
    else
        for _, marker in pairs(markers) do HideMarker(marker) end
    end
end

addon.EventBus.Register("PLAYER_LOGIN", Marks.UpdateSettings, "NameplateQuestMarks")

-- ============================================================
-- Diagnostics (/luit npdebug): lists every texture around the target's health
-- bar so the quest outline can be matched to Blizzard's border. Read-only.
-- ============================================================
local function S(value)
    if not Public(value) then return "secret" end
    if type(value) == "number" then return ("%.2f"):format(value) end
    return tostring(value)
end
local function Call(object, method, ...)
    local fn = object and object[method]
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d = pcall(fn, object, ...)
    if ok then return a, b, c, d end
end
local function Rect(region, scale)
    local l, r, t, b = Call(region, "GetLeft"), Call(region, "GetRight"), Call(region, "GetTop"), Call(region, "GetBottom")
    if not (Public(l) and Public(r) and Public(t) and Public(b)) or type(l) ~= "number" or type(r) ~= "number" then return end
    local k = (Call(region, "GetEffectiveScale") or 1) / scale
    return l * k, r * k, t * k, b * k
end
local copyBox
local function ShowCopy(text)
    if not copyBox then
        local f = CreateFrame("Frame", "LunaNameplateDebug", UIParent, "BackdropTemplate")
        f:SetSize(640, 420)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        f:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
        f:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local title = f:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
        title:SetPoint("TOPLEFT", 10, -8)
        title:SetText("Nameplate debug: Ctrl+A, Ctrl+C to copy")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 10, -30)
        scroll:SetPoint("BOTTOMRIGHT", -30, 10)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject("ChatFontNormal")
        edit:SetWidth(590)
        edit:SetScript("OnEscapePressed", function() f:Hide() end)
        scroll:SetScrollChild(edit)
        f.edit = edit
        copyBox = f
    end
    copyBox.edit:SetText(text)
    copyBox:Show()
    copyBox.edit:SetFocus()
    copyBox.edit:HighlightText()
end

function Marks.DebugTarget()
    local out = {}
    local function Add(...) out[#out + 1] = table.concat({ ... }, " ") end
    -- Target, else the plate under the mouse (so untargeted plates can be checked).
    local plate
    for _, unit in ipairs({ "target", "mouseover" }) do
        plate = plate or (C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit))
    end
    if not plate then
        print("|cFF00FF96LunaUITweaks|r: target a mob, or hover its nameplate and use a keybound macro, first.")
        return
    end
    if not Public(plate:IsForbidden()) or plate:IsForbidden() then
        print("|cFF00FF96LunaUITweaks|r: this nameplate is protected by Blizzard and can't be inspected.")
        return
    end
    local bar = AnchorsOf(plate)
    local scale = Call(bar, "GetEffectiveScale") or 1
    if not Public(scale) or type(scale) ~= "number" then scale = 1 end
    -- Positions can be secret or unresolved; anchors and sizes are listed either way.
    local bl, br, bt, bb = Rect(bar, scale)
    local pw, ph = GetPhysicalScreenSize()
    Add("client", tostring(addon.Client and addon.Client.flavor), "build", S((select(4, GetBuildInfo()))))
    Add("screen", S(pw), "x", S(ph), "uiScale", S(UIParent:GetEffectiveScale()), "barScale", S(scale),
        "pixel", S(768 / ph / scale))
    Add("selectedScale", S(GetCVar and GetCVar("nameplateSelectedScale")), "globalScale", S(GetCVar and GetCVar("nameplateGlobalScale")))
    Add("bar", S(Call(bar, "GetDebugName")), "size", S(Call(bar, "GetWidth")), "x", S(Call(bar, "GetHeight")),
        "level", S(Call(bar, "GetFrameLevel")), "left", S(Call(bar, "GetLeft")), "top", S(Call(bar, "GetTop")))
    if bl then
        Add("dL dR dT dB = offsets from the bar edges (negative dL / positive dR = outside)")
    else
        Add("bar position unreadable: no dL/dR offsets, only sizes and anchors")
    end
    local function Anchors(region)
        local list = {}
        for n = 1, (Call(region, "GetNumPoints") or 0) do
            local point, rel, relPoint, x, y = Call(region, "GetPoint", n)
            local relName = rel and (rel == bar and "BAR" or S(Call(rel, "GetDebugName"))) or "parent"
            list[#list + 1] = S(point) .. ">" .. relName .. ":" .. S(relPoint) .. "(" .. S(x) .. "," .. S(y) .. ")"
        end
        return #list > 0 and table.concat(list, " ") or "none"
    end
    local seen = {}
    local function Region(region, depth)
        if seen[region] then return end
        seen[region] = true
        local l, r, t, b = Rect(region, scale)
        -- Only regions on or near the bar, when positions are readable.
        if l and bl and (r < bl - 12 or l > br + 12 or t < bb - 12 or b > bt + 12) then return end
        local kind = Call(region, "GetObjectType") or "?"
        local line = { ("  "):rep(depth) .. kind, S(Call(region, "GetDebugName")),
            "size", S(Call(region, "GetWidth")) .. "x" .. S(Call(region, "GetHeight")) }
        if l and bl then
            for _, v in ipairs({ "dL", S(l - bl), "dR", S(r - br), "dT", S(t - bt), "dB", S(b - bb) }) do line[#line + 1] = v end
        end
        for _, v in ipairs({ "shown", S(Call(region, "IsShown")), "visible", S(Call(region, "IsVisible")),
            "alpha", S(Call(region, "GetAlpha")) }) do line[#line + 1] = v end
        if kind == "Texture" then
            local layer, sub = Call(region, "GetDrawLayer")
            local cr, cg, cb, ca = Call(region, "GetVertexColor")
            local atlas = Call(region, "GetAtlas")
            line[#line + 1] = "layer " .. S(layer) .. "/" .. S(sub)
            line[#line + 1] = "rgba " .. S(cr) .. "," .. S(cg) .. "," .. S(cb) .. "," .. S(ca)
            line[#line + 1] = atlas and ("atlas " .. S(atlas)) or ("tex " .. S(Call(region, "GetTexture")))
        else
            line[#line + 1] = "level " .. S(Call(region, "GetFrameLevel"))
        end
        line[#line + 1] = "@ " .. Anchors(region)
        Add(table.concat(line, " "))
    end
    local function Walk(frame, depth)
        if depth > 5 or seen[frame] then return end
        local forbidden = Call(frame, "IsForbidden")
        if not Public(forbidden) or forbidden then return end
        Region(frame, depth)
        seen[frame] = true
        local ok, regions = pcall(function() return { frame:GetRegions() } end)
        for _, region in ipairs(ok and regions or {}) do Region(region, depth + 1) end
        local okc, children = pcall(function() return { frame:GetChildren() } end)
        for _, child in ipairs(okc and children or {}) do Walk(child, depth + 1) end
    end
    Walk(plate.UnitFrame or plate, 0)
    local marker = markers[plate]
    if marker and marker.border then
        Add("Luna outline: marker shown", S(marker:IsShown()), "onBlizzardEdges", S(marker.border.onBlizzardEdges), "usesArt", S(marker.border.usesArt),
            "level", S(marker.border:GetFrameLevel()))
        for _, line in ipairs(marker.border.lines) do Region(line, 1) end
        local g = glows[plate]
        if g then
            Region(g.art, 1)
            Add("  glow quest", S(g.quest), "cast", g.cast == nil and "none" or S(g.cast), "shown", S(g:IsShown()),
                "tintedBlizzard", S(g.tinted ~= nil), "scale", S(g:GetEffectiveScale()))
        else
            Add("  no glow on this plate")
        end
    else
        Add("Luna outline: none on this plate")
    end
    ShowCopy(table.concat(out, "\n"))
end
