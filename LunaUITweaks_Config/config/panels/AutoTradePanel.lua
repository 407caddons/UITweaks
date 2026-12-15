local addon = _G.LunaUITweaks
addon.ConfigSetup = addon.ConfigSetup or {}
function addon.ConfigSetup.AutoTrade(panel)
    local function DB() return UIThingsDB.autoTrade end
    local title = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Auto Trade (Forever)")
    local desc = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    desc:SetPoint("TOPLEFT", 16, -44)
    desc:SetWidth(560)
    desc:SetJustifyH("LEFT")
    desc:SetText("When a party or raid member who uses mana opens a trade with you, one stack of your water goes into the trade window. You click Accept yourself (addons are not allowed to). The glow is not shown if they have put an item or money in.")
    local checks = {}
    local function Check(key, text, y)
        local c = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
        c:SetPoint("TOPLEFT", 20, y)
        c.Text:SetText(text)
        c:SetScript("OnClick", function(self) DB()[key] = not not self:GetChecked() end)
        checks[key] = c
    end
    Check("enabled", "Enable Auto Trade", -100)
    Check("highlight", "Make the Trade button glow when the water is in (you click it)", -130)
    Check("fullPartyOnly", "Only when my group has 5 or more players", -156)
    local label = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    label:SetPoint("TOPLEFT", 24, -190)
    label:SetText("Item name (every word must be in the item's name):")
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetPoint("TOPLEFT", 28, -212)
    box:SetSize(240, 24)
    box:SetAutoFocus(false)
    box:SetScript("OnEnterPressed", function(self)
        local text = strtrim(self:GetText())
        if text ~= "" then DB().itemName = text end
        self:SetText(DB().itemName)
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self) self:SetText(DB().itemName) self:ClearFocus() end)
    local sliders = {}
    local function StackSlider(key, name, text, y)
        local slider = CreateFrame("Slider", name, panel, "OptionsSliderTemplate")
        slider:SetPoint("TOPLEFT", 28, y)
        slider:SetWidth(240)
        slider:SetMinMaxValues(1, 6)
        slider:SetValueStep(1)
        slider:SetObeyStepOnDrag(true)
        _G[name .. "Low"]:SetText("1")
        _G[name .. "High"]:SetText("6")
        local refreshing = false
        slider:SetScript("OnValueChanged", function(_, value)
            _G[name .. "Text"]:SetText(text .. ": " .. value)
            if not refreshing then DB()[key] = value end
        end)
        sliders[#sliders + 1] = function()
            refreshing = true
            slider:SetValue(DB()[key] or 1)
            refreshing = false
        end
    end
    StackSlider("otherStacks", "LunaAutoTradeOtherStacks", "Stacks for everyone else", -262)
    StackSlider("healerStacks", "LunaAutoTradeHealerStacks", "Stacks for healers", -312)
    local hint = panel:CreateFontString(nil, "OVERLAY", "LunaFontDisableSmall")
    hint:SetPoint("TOPLEFT", 28, -340)
    hint:SetWidth(540)
    hint:SetJustifyH("LEFT")
    hint:SetText("Each person gets this many stacks, one per trade slot. Anyone with the healer role gets the healer number. Needs that many stacks in your bags.")
    panel:HookScript("OnShow", function()
        for _, refresh in ipairs(sliders) do refresh() end
        for key, c in pairs(checks) do c:SetChecked(DB()[key]) end
        box:SetText(DB().itemName or "")
    end)
end
