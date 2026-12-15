local addonName, addonTable = "LunaUITweaks", _G["LunaUITweaks"]

-- Create setup table if it doesn't exist
addonTable.ConfigSetup = addonTable.ConfigSetup or {}

-- Get helpers
local Helpers = addonTable.ConfigHelpers

-- Define the setup function for Vendor panel
function addonTable.ConfigSetup.Vendor(panel, tab, configWindow)
    Helpers.CreateResetButton(panel, "vendor")
    local fonts = Helpers.fonts

    -- Panel Title
    local vendorTitle = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalHuge")
    vendorTitle:SetPoint("TOPLEFT", 16, -16)
    vendorTitle:SetText("Vendor Automation")

    -- Enable Vendor Checkbox
    local enableVendorBtn = CreateFrame("CheckButton", "UIThingsVendorEnableCheck", panel,
        "ChatConfigCheckButtonTemplate")
    enableVendorBtn:SetPoint("TOPLEFT", 20, -50)
    _G[enableVendorBtn:GetName() .. "Text"]:SetText("Enable Vendor Automation")
    enableVendorBtn:SetChecked(UIThingsDB.vendor.enabled)
    enableVendorBtn:SetScript("OnClick", function(self)
        local enabled = not not self:GetChecked()
        UIThingsDB.vendor.enabled = enabled
        Helpers.UpdateModuleVisuals(panel, tab, enabled)
    end)
    Helpers.UpdateModuleVisuals(panel, tab, UIThingsDB.vendor.enabled)

    -- Auto Repair
    local repairBtn = CreateFrame("CheckButton", "UIThingsAutoRepairCheck", panel,
        "ChatConfigCheckButtonTemplate")
    repairBtn:SetPoint("TOPLEFT", 20, -70)
    _G[repairBtn:GetName() .. "Text"]:SetText("Auto Repair")
    repairBtn:SetChecked(UIThingsDB.vendor.autoRepair)
    repairBtn:SetScript("OnClick", function(self)
        local val = not not self:GetChecked()
        UIThingsDB.vendor.autoRepair = val
    end)

    -- Guild Repair
    local guildBtn = CreateFrame("CheckButton", "UIThingsGuildRepairCheck", panel,
        "ChatConfigCheckButtonTemplate")
    guildBtn:SetPoint("TOPLEFT", 40, -100) -- Indented
    _G[guildBtn:GetName() .. "Text"]:SetText("Use Guild Funds")
    guildBtn:SetChecked(UIThingsDB.vendor.useGuildRepair)
    guildBtn:SetScript("OnClick", function(self)
        local val = not not self:GetChecked()
        UIThingsDB.vendor.useGuildRepair = val
    end)

    -- Sell Greys
    local sellBtn = CreateFrame("CheckButton", "UIThingsSellGreysCheck", panel, "ChatConfigCheckButtonTemplate")
    sellBtn:SetPoint("TOPLEFT", 20, -130)
    _G[sellBtn:GetName() .. "Text"]:SetText("Auto Sell Greys")
    sellBtn:SetChecked(UIThingsDB.vendor.sellGreys)
    sellBtn:SetScript("OnClick", function(self)
        local val = not not self:GetChecked()
        UIThingsDB.vendor.sellGreys = val
    end)

    -- Only Check OOC
    local oocBtn = CreateFrame("CheckButton", "UIThingsVendorOOCCheck", panel, "ChatConfigCheckButtonTemplate")
    oocBtn:SetPoint("TOPLEFT", 20, -160)
    _G[oocBtn:GetName() .. "Text"]:SetText("Only Check Durability Out of Combat")
    oocBtn.tooltip = "If enabled, durability checks will not run during combat."
    oocBtn:SetChecked(UIThingsDB.vendor.onlyCheckDurabilityOOC)
    oocBtn:SetScript("OnClick", function(self)
        local val = not not self:GetChecked()
        UIThingsDB.vendor.onlyCheckDurabilityOOC = val
    end)

    -- Durability Threshold Slider
    local thresholdSlider = CreateFrame("Slider", "UIThingsThresholdSlider", panel, "OptionsSliderTemplate")
    thresholdSlider:SetPoint("TOPLEFT", 20, -200)
    thresholdSlider:SetMinMaxValues(0, 100)
    thresholdSlider:SetValueStep(1)
    thresholdSlider:SetObeyStepOnDrag(true)
    thresholdSlider:SetWidth(200)
    _G[thresholdSlider:GetName() .. 'Text']:SetText(string.format("Repair Reminder: %d%%",
        UIThingsDB.vendor.repairThreshold or 20))
    _G[thresholdSlider:GetName() .. 'Low']:SetText("0%")
    _G[thresholdSlider:GetName() .. 'High']:SetText("100%")
    thresholdSlider:SetValue(UIThingsDB.vendor.repairThreshold or 20)
    thresholdSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value)
        UIThingsDB.vendor.repairThreshold = value
        _G[self:GetName() .. 'Text']:SetText(string.format("Repair Reminder: %d%%", value))
        if addonTable.Vendor.UpdateSettings then addonTable.Vendor.UpdateSettings() end
    end)

    Helpers.CreateLayoutModeHint(panel, 20, -245)

    -- Vendor Font Selector
    Helpers.CreateGlobalFontNote(panel, 20, -280)

    -- Vendor Font Size Slider
    local vendorFontSizeSlider = CreateFrame("Slider", "UIThingsVendorFontSizeSlider", panel,
        "OptionsSliderTemplate")
    vendorFontSizeSlider:SetPoint("TOPLEFT", 20, -350)
    vendorFontSizeSlider:SetMinMaxValues(10, 64)
    vendorFontSizeSlider:SetValueStep(1)
    vendorFontSizeSlider:SetObeyStepOnDrag(true)
    vendorFontSizeSlider:SetWidth(200)
    _G[vendorFontSizeSlider:GetName() .. 'Text']:SetText(string.format("Alert Size: %d", UIThingsDB.vendor.fontSize))
    _G[vendorFontSizeSlider:GetName() .. 'Low']:SetText("10")
    _G[vendorFontSizeSlider:GetName() .. 'High']:SetText("64")
    vendorFontSizeSlider:SetValue(UIThingsDB.vendor.fontSize)
    vendorFontSizeSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value)
        UIThingsDB.vendor.fontSize = value
        _G[self:GetName() .. 'Text']:SetText(string.format("Alert Size: %d", value))
        if addonTable.Vendor.UpdateSettings then addonTable.Vendor.UpdateSettings() end
    end)

    -- Separator for Bag Warnings Section
    local bagSeparator = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
    bagSeparator:SetPoint("TOPLEFT", 16, -400)
    bagSeparator:SetText("Bag Space Warnings")

    -- Enable Bag Warning Checkbox
    local enableBagWarningBtn = CreateFrame("CheckButton", "UIThingsBagWarningEnableCheck", panel,
        "ChatConfigCheckButtonTemplate")
    enableBagWarningBtn:SetPoint("TOPLEFT", 20, -430)
    _G[enableBagWarningBtn:GetName() .. "Text"]:SetText("Enable Bag Space Warnings")
    enableBagWarningBtn:SetChecked(UIThingsDB.vendor.bagWarningEnabled)
    enableBagWarningBtn:SetScript("OnClick", function(self)
        local enabled = not not self:GetChecked()
        UIThingsDB.vendor.bagWarningEnabled = enabled
        if addonTable.Vendor.UpdateSettings then addonTable.Vendor.UpdateSettings() end
    end)

    -- Bag Warning Threshold Slider
    local bagThresholdSlider = CreateFrame("Slider", "UIThingsBagThresholdSlider", panel, "OptionsSliderTemplate")
    bagThresholdSlider:SetPoint("TOPLEFT", 20, -470)
    bagThresholdSlider:SetMinMaxValues(0, 40)
    bagThresholdSlider:SetValueStep(1)
    bagThresholdSlider:SetObeyStepOnDrag(true)
    bagThresholdSlider:SetWidth(200)
    _G[bagThresholdSlider:GetName() .. 'Text']:SetText(string.format("Warning Threshold: %d slots",
        UIThingsDB.vendor.bagWarningThreshold or 5))
    _G[bagThresholdSlider:GetName() .. 'Low']:SetText("0")
    _G[bagThresholdSlider:GetName() .. 'High']:SetText("40")
    bagThresholdSlider:SetValue(UIThingsDB.vendor.bagWarningThreshold or 5)
    bagThresholdSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value)
        UIThingsDB.vendor.bagWarningThreshold = value
        _G[self:GetName() .. 'Text']:SetText(string.format("Warning Threshold: %d slots", value))
        if addonTable.Vendor.UpdateSettings then addonTable.Vendor.UpdateSettings() end
    end)

    -- Help text for bag warnings
    local bagHelpText = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    bagHelpText:SetPoint("TOPLEFT", 40, -520)
    bagHelpText:SetWidth(500)
    bagHelpText:SetJustifyH("LEFT")
    bagHelpText:SetText(
        "Displays a warning when you have this many or fewer free bag slots remaining.\nShares font settings with durability warning. Use Layout Mode to position each warning.")
    bagHelpText:SetTextColor(0.7, 0.7, 0.7)

    -- Bulk Buy Section
    local bulkSeparator = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
    bulkSeparator:SetPoint("TOPLEFT", 16, -555)
    bulkSeparator:SetText("Buy Multiple")

    local bulkBtn = CreateFrame("CheckButton", "UIThingsVendorBulkBuyCheck", panel, "ChatConfigCheckButtonTemplate")
    bulkBtn:SetPoint("TOPLEFT", 20, -583)
    _G[bulkBtn:GetName() .. "Text"]:SetText("Ask how many to buy on Shift-click (items that cannot stack) or Alt-click (any item)")
    bulkBtn:SetChecked(UIThingsDB.vendor.bulkBuy ~= false)
    bulkBtn:SetScript("OnClick", function(self)
        UIThingsDB.vendor.bulkBuy = not not self:GetChecked()
    end)

    local bulkHelpText = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    bulkHelpText:SetPoint("TOPLEFT", 40, -608)
    bulkHelpText:SetWidth(500)
    bulkHelpText:SetJustifyH("LEFT")
    bulkHelpText:SetText("Shows the total cost and the most you can afford, then buys one at a time. Stops on any error or if the vendor closes.")
    bulkHelpText:SetTextColor(0.7, 0.7, 0.7)

    local listBtn = CreateFrame("CheckButton", "UIThingsVendorItemListCheck", panel, "ChatConfigCheckButtonTemplate")
    listBtn:SetPoint("TOPLEFT", 20, -632)
    _G[listBtn:GetName() .. "Text"]:SetText("Item list beside the vendor (click to buy)")
    listBtn:SetChecked(UIThingsDB.vendor.itemList ~= false)
    listBtn:SetScript("OnClick", function(self)
        UIThingsDB.vendor.itemList = not not self:GetChecked()
        if addonTable.VendorList then addonTable.VendorList.UpdateSettings() end
    end)

    -- Clicking an item dearer than this asks first.
    local confirmLabel = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    confirmLabel:SetPoint("TOPLEFT", 380, -638)
    confirmLabel:SetText("Ask before buying above:")
    confirmLabel:SetTextColor(0.7, 0.7, 0.7)
    local confirmBox = CreateFrame("EditBox", "UIThingsVendorItemListConfirm", panel, "InputBoxTemplate")
    confirmBox:SetSize(50, 20)
    confirmBox:SetPoint("LEFT", confirmLabel, "RIGHT", 8, 0)
    confirmBox:SetAutoFocus(false)
    confirmBox:SetNumeric(true)
    confirmBox:SetMaxLetters(6)
    local function Shown() return tostring(UIThingsDB.vendor.itemListConfirm or 1) end
    confirmBox:SetText(Shown())
    confirmBox:SetScript("OnEnterPressed", function(self)
        UIThingsDB.vendor.itemListConfirm = math.max(0, tonumber(self:GetText()) or 1)
        self:SetText(Shown())
        self:ClearFocus()
    end)
    confirmBox:SetScript("OnEscapePressed", function(self)
        self:SetText(Shown())
        self:ClearFocus()
    end)
    local confirmSuffix = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    confirmSuffix:SetPoint("LEFT", confirmBox, "RIGHT", 4, 0)
    confirmSuffix:SetText("gold")
    confirmSuffix:SetTextColor(0.7, 0.7, 0.7)
end
