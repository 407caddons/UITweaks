-- A scrollable list window that sits beside a Blizzard frame (mailbox, vendor)
-- while that frame is open, for features that list what the frame holds.
-- Luna's own frame: Blizzard's is only anchored to and watched, never changed.
-- Closing is handled here for every way the frame can go away: its close
-- event, walking away (the interaction ends without the close event for some
-- frames, e.g. the mailbox) and the watched frame hiding. Each calls cfg.onClose.
--
--   local list = addon.SideList.Create{
--       name = "LunaMailItems", title = "Mail Items", empty = "No items.",
--       anchor = function() return MailFrame end,     -- frame to sit beside (may change while open)
--       watch = function() return MailFrame end,      -- closes once this has been shown and hides
--       interaction = 17, closeEvents = {"MAIL_CLOSED"},
--       footer = 52, rows = 16, width = 250,           -- optional
--       search = true,                                 -- optional search box, filters on entry.name
--       fill = function(row, entry) end,               -- set row.icon / row.name / row.right
--       click = function(entry) end, tooltip = function(entry) end,
--       onClose = function() end,                      -- must call list:Hide()
--       onTick = function() end,                       -- optional, ~5 times a second while shown
--   }
--   list:Open()  list:Hide()  list:SetItems(items)  list.status:SetText(...)
local _, addon = ...
local SideList = {}
addon.SideList = SideList

function SideList.Create(cfg)
    local ROWS, ROW_H, WIDTH = cfg.rows or 18, cfg.rowHeight or 22, cfg.width or 300
    local footer = cfg.footer or 34
    local TOP = cfg.search and 54 or 28 -- space above the first row
    local query = ""
    local list = { items = {}, offset = 0, rows = {} }
    local window, anchored, sawParent

    local function Row(i)
        if list.rows[i] then return list.rows[i] end
        local row = CreateFrame("Button", nil, window)
        row:SetSize(WIDTH - 24, ROW_H)
        row:SetPoint("TOPLEFT", 12, -TOP - (i - 1) * ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:RegisterForClicks("LeftButtonUp")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ROW_H - 4, ROW_H - 4)
        row.icon:SetPoint("LEFT", 2, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.right = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
        row.right:SetPoint("RIGHT", -4, 0)
        row.right:SetJustifyH("RIGHT")
        row.name = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row:SetScript("OnClick", function(self)
            if self.entry and cfg.click then cfg.click(self.entry) end
        end)
        row:SetScript("OnEnter", function(self)
            if not self.entry or not cfg.tooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            cfg.tooltip(self.entry)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        list.rows[i] = row
        return row
    end

    local function Anchor(frame)
        anchored = frame
        window:ClearAllPoints()
        if frame then
            window:SetPoint("TOPLEFT", frame, "TOPRIGHT", 4, 0)
            window:SetFrameStrata(frame:GetFrameStrata())
        else
            window:SetPoint("LEFT", UIParent, "CENTER", 200, 0)
        end
    end

    local function Window()
        if window then return window end
        window = CreateFrame("Frame", cfg.name, UIParent, "BasicFrameTemplateWithInset")
        list.window = window
        window:SetSize(WIDTH, TOP + ROWS * ROW_H + footer)
        window:SetClampedToScreen(true)
        window:EnableMouse(true)
        window:Hide()
        window.title = window:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
        window.title:SetPoint("TOP", 0, -5)
        window.title:SetText(cfg.title)
        list.empty = window:CreateFontString(nil, "OVERLAY", "LunaFontDisableSmall")
        list.empty:SetPoint("TOP", 0, -TOP - 12)
        list.empty:SetText(cfg.empty or "Nothing here.")
        list.status = window:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
        list.status:SetPoint("BOTTOMLEFT", 12, 10)
        list.status:SetPoint("BOTTOMRIGHT", -12, 10)
        list.status:SetJustifyH("LEFT")
        list.status:SetJustifyV("BOTTOM")
        list.status:SetHeight(footer - 16)
        if cfg.search then
            local box = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
            box:SetPoint("TOPLEFT", 20, -28)
            box:SetPoint("TOPRIGHT", -14, -28)
            box:SetHeight(20)
            box:SetAutoFocus(false)
            box:SetMaxLetters(40)
            box.hint = box:CreateFontString(nil, "OVERLAY", "LunaFontDisableSmall")
            box.hint:SetPoint("LEFT", 2, 0)
            box.hint:SetText("Search")
            box:SetScript("OnTextChanged", function(self)
                query = self:GetText():lower()
                self.hint:SetShown(query == "")
                list.offset = 0
                list:Filter()
            end)
            box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
            box:SetScript("OnEscapePressed", function(self)
                if self:GetText() ~= "" then self:SetText("") end
                self:ClearFocus()
            end)
            list.search = box
        end
        window:EnableMouseWheel(true)
        window:SetScript("OnMouseWheel", function(_, delta)
            list.offset = list.offset - delta * 3
            list:Render()
        end)
        if cfg.onHide then window:SetScript("OnHide", cfg.onHide) end
        local elapsed = 0
        window:SetScript("OnUpdate", function(_, dt)
            elapsed = elapsed + dt
            if elapsed < .2 then return end
            elapsed = 0
            local watched = cfg.watch and cfg.watch()
            if watched then
                if watched:IsShown() then sawParent = true
                elseif sawParent then return cfg.onClose() end
            end
            local frame = cfg.anchor()
            if frame and frame ~= anchored then Anchor(frame) end
            if cfg.onTick then cfg.onTick() end
        end)
        return window
    end

    function list:Window() return Window() end
    function list:IsShown() return window and window:IsShown() or false end

    function list:Open()
        Window()
        Anchor(cfg.anchor())
        sawParent, list.offset = false, 0
        if list.search then list.search:SetText(""); list.search:ClearFocus() end
        window:Show()
    end
    function list:Hide() if window then window:Hide() end end

    -- Shows items[offset+1 ..] in the rows, filling each through cfg.fill.
    function list:Render()
        if not window or not window:IsShown() then return end
        local items = list.items
        list.offset = math.max(0, math.min(list.offset, #items - ROWS))
        for i = 1, ROWS do
            local entry = items[i + list.offset]
            local row = entry and Row(i) or list.rows[i]
            if row then
                row.entry = entry
                if entry then
                    cfg.fill(row, entry)
                    row:Show()
                else
                    row:Hide()
                end
            end
        end
        list.empty:SetText(query ~= "" and #(list.all or {}) > 0 and "No matches." or (cfg.empty or "Nothing here."))
        list.empty:SetShown(#items == 0)
    end
    -- Applies the search text to everything SetItems was given.
    function list:Filter()
        local all = list.all or {}
        if query == "" then
            list.items = all
        else
            local shown = {}
            for _, entry in ipairs(all) do
                if (entry.name or ""):lower():find(query, 1, true) then shown[#shown + 1] = entry end
            end
            list.items = shown
        end
        list:Render()
    end
    function list:SetItems(items)
        list.all = items
        list:Filter()
    end

    -- Every way the watched frame can go away.
    local bus = addon.EventBus
    for _, event in ipairs(cfg.closeEvents or {}) do bus.Register(event, cfg.onClose, cfg.name) end
    if cfg.interaction then
        bus.Register("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(_, interactionType)
            if interactionType == cfg.interaction then cfg.onClose() end
        end, cfg.name)
    end
    return list
end
