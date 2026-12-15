local addon = _G.LunaUITweaks
addon.ConfigSetup = addon.ConfigSetup or {}
function addon.ConfigSetup.ChatDock(panel)
    local function DB() return UIThingsDB.chatDock end
    local title = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Chat Dock (test)")
    local desc = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    desc:SetPoint("TOPLEFT", 16, -44)
    desc:SetWidth(560)
    desc:SetJustifyH("LEFT")
    desc:SetText("Puts Blizzard's chat (the main window and every tab docked to it) inside one of your Frames rectangles: tabs on top, edit box at the bottom, borders and background removed so it looks flat. Create and size the rectangle on the Frames page first. Turning it off puts the window back (use /reload if anything looks off). Nothing of Blizzard's is replaced, so chat links, channels and combat restrictions all keep working.")
    local note = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    note:SetPoint("TOPLEFT", 16, -110)
    note:SetWidth(560)
    note:SetJustifyH("LEFT")
    local enable = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
    enable:SetPoint("TOPLEFT", 20, -140)
    enable.Text:SetText("Dock and flatten the chat window")
    enable:SetScript("OnClick", function(self)
        DB().enabled = not not self:GetChecked()
        addon.ChatDock.UpdateSettings()
        self:SetChecked(DB().enabled)
    end)
    local label = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
    label:SetPoint("TOPLEFT", 24, -184)
    label:SetText("Dock to frame:")
    local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    button:SetSize(220, 22)
    button:SetPoint("LEFT", label, "RIGHT", 10, 0)
    LunaUITweaksAPI.Style.Button(button)
    local function Label()
        local index = DB().dockToFrame or 0
        local list = UIThingsDB.frames and UIThingsDB.frames.list or {}
        if index == 0 or not list[index] then return "None (click to choose)" end
        return (list[index].name or ("Frame " .. index)) .. " (#" .. index .. ")"
    end
    -- Same dropdown list as the Damage Meter's "dock to frame".
    local popup = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    popup:SetFrameStrata("TOOLTIP")
    popup:Hide()
    popup:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        tile = false, tileSize = 0, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
    popup:SetBackdropColor(0.1, 0.1, 0.1, 0.97)
    popup:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
    local rows = {}
    local function Choose(value)
        DB().dockToFrame = value
        button:SetText(Label())
        popup:Hide()
        if DB().enabled then addon.ChatDock.UpdateSettings() end
    end
    local function BuildPopup()
        local list = UIThingsDB.frames and UIThingsDB.frames.list or {}
        local items = { { label = "None (click to choose)", value = 0 } }
        for i, fd in ipairs(list) do items[#items + 1] = { label = (fd.name or ("Frame " .. i)) .. " (#" .. i .. ")", value = i } end
        while #rows < #items do
            local row = CreateFrame("Button", nil, popup)
            row:SetHeight(20)
            row.fs = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
            row.fs:SetPoint("LEFT", 6, 0)
            row:SetScript("OnEnter", function(self) self.fs:SetTextColor(1, 1, 0) end)
            row:SetScript("OnLeave", function(self) self.fs:SetTextColor(1, 1, 1) end)
            row:SetScript("OnClick", function(self) Choose(self.value) end)
            rows[#rows + 1] = row
        end
        for i, row in ipairs(rows) do
            local item = items[i]
            if item then
                row.value = item.value
                row.fs:SetText(item.label)
                row.fs:SetTextColor(1, 1, 1)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", popup, "TOPLEFT", 2, -(i - 1) * 20 - 2)
                row:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -2, -(i - 1) * 20 - 2)
                row:Show()
            else
                row:Hide()
            end
        end
        popup:SetSize(220, #items * 20 + 4)
    end
    button:SetScript("OnClick", function(self)
        if popup:IsShown() then popup:Hide() return end
        BuildPopup()
        popup:ClearAllPoints()
        popup:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
        popup:Show()
    end)
    local closer = CreateFrame("Frame", nil, UIParent) -- click anywhere else to close
    closer:SetAllPoints()
    closer:EnableMouse(true)
    closer:SetFrameStrata("FULLSCREEN_DIALOG")
    closer:Hide()
    closer:SetScript("OnMouseDown", function() popup:Hide() end)
    popup:SetScript("OnShow", function() closer:Show() end)
    popup:SetScript("OnHide", function() closer:Hide() end)
    panel:HookScript("OnHide", function() popup:Hide() end)
    local probe = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    probe:SetSize(220, 22)
    probe:SetPoint("TOPLEFT", 24, -222)
    probe:SetText("Print chat frame details")
    LunaUITweaksAPI.Style.Button(probe)
    probe:SetScript("OnClick", function() addon.ChatDock.Probe() end)
    local size = CreateFrame("Slider", "LunaChatDockFontSize", panel, "OptionsSliderTemplate")
    size:SetPoint("TOPLEFT", 28, -280)
    size:SetWidth(240)
    size:SetMinMaxValues(0, 18)
    size:SetValueStep(1)
    size:SetObeyStepOnDrag(true)
    _G["LunaChatDockFontSizeLow"]:SetText("Off")
    _G["LunaChatDockFontSizeHigh"]:SetText("18")
    local refreshing = false
    size:SetScript("OnValueChanged", function(_, value)
        _G["LunaChatDockFontSizeText"]:SetText(value > 0 and ("Chat text size: " .. value) or "Chat text size: Blizzard's")
        if refreshing then return end
        DB().fontSize = value
        if DB().enabled then addon.ChatDock.UpdateSettings() end
    end)
    local function Slider(name, y, low, high, key, text)
        local slider = CreateFrame("Slider", name, panel, "OptionsSliderTemplate")
        slider:SetPoint("TOPLEFT", 28, y)
        slider:SetWidth(240)
        slider:SetMinMaxValues(low, high)
        slider:SetValueStep(1)
        slider:SetObeyStepOnDrag(true)
        _G[name .. "Low"]:SetText(low)
        _G[name .. "High"]:SetText(high)
        slider:SetScript("OnValueChanged", function(_, value)
            _G[name .. "Text"]:SetText(text .. ": " .. value)
            if refreshing then return end
            DB()[key] = value
            if DB().enabled then addon.ChatDock.UpdateSettings() end
        end)
        return slider
    end
    local tabs = Slider("LunaChatDockTabHeight", -330, 14, 40, "tabHeight", "Tab row height")
    local edit = Slider("LunaChatDockEditHeight", -380, 16, 40, "editHeight", "Edit box height")
    local flash = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
    flash:SetPoint("TOPLEFT", 20, -420)
    flash.Text:SetText("Colour a tab's underline when it has new chat")
    flash:SetScript("OnClick", function(self)
        DB().flashTabs = not not self:GetChecked()
        if DB().enabled then addon.ChatDock.UpdateSettings() end
    end)
    panel:HookScript("OnShow", function()
        refreshing = true
        size:SetValue(DB().fontSize or 0)
        tabs:SetValue(DB().tabHeight or 22)
        edit:SetValue(DB().editHeight or 24)
        flash:SetChecked(DB().flashTabs ~= false)
        refreshing = false
        local blocked = addon.ChatDock.ChattynatorLoaded()
        note:SetText(blocked and "|cffff6666Chattynator is loaded, so this stays off.|r" or "")
        enable:SetChecked(DB().enabled and not blocked)
        enable:SetEnabled(not blocked)
        button:SetText(Label())
    end)
end
