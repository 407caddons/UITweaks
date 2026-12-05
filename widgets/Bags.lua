local addonName, addonTable = ...
local Widgets = addonTable.Widgets
local EventBus = addonTable.EventBus

local GetCharacterKey = function() return addonTable.Core.GetCharacterKey() end

local function SaveCurrentGold()
    local key = GetCharacterKey()
    local gold = GetMoney()
    if not UIThingsDB.widgets.bags.goldData then
        UIThingsDB.widgets.bags.goldData = {}
    end
    UIThingsDB.widgets.bags.goldData[key] = gold
end

-- Slots in the character bank's general bags (reagent and other special bags left out). Counted
-- while the bank is available and remembered per character, since the bank can't be read away
-- from it. Returns nil until it has been seen once.
local function GeneralBankSlots()
    local ids = {}
    if C_Bank and C_Bank.FetchPurchasedBankTabData and Enum.BankType and Enum.BankType.Character
        and C_Bank.CanViewBank and C_Bank.CanViewBank(Enum.BankType.Character) then
        for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(Enum.BankType.Character) or {}) do ids[#ids + 1] = tab.ID end
    elseif not (C_Bank and C_Bank.FetchPurchasedBankTabData) and BankFrame and BankFrame:IsShown() then
        ids[1] = BANK_CONTAINER or -1
        local first = (NUM_BAG_SLOTS or 4) + 1
        for bag = first, first + (GetNumBankSlots and select(1, GetNumBankSlots()) or 0) - 1 do ids[#ids + 1] = bag end
    end
    local db = UIThingsDB.widgets.bags
    db.bankSlots = type(db.bankSlots) == "table" and db.bankSlots or {}
    local key = GetCharacterKey()
    if #ids > 0 then
        local total = 0
        for _, bag in ipairs(ids) do
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            if not (family and family ~= 0) and not (Enum.BagIndex and bag == Enum.BagIndex.ReagentBag) then
                total = total + (C_Container.GetContainerNumSlots(bag) or 0)
            end
        end
        db.bankSlots[key] = total
    end
    return db.bankSlots[key]
end

table.insert(Widgets.moduleInits, function()
    local bagFrame = Widgets.CreateWidgetFrame("Bags", "bags")
    bagFrame:RegisterForClicks("AnyUp")

    -- Save gold on load and when it changes
    local function OnGoldUpdate()
        if UIThingsDB.widgets.bags.enabled then
            SaveCurrentGold()
            bagFrame:UpdateContent()
        end
    end

    local function OnBankChange()
        if UIThingsDB.widgets.bags.enabled then bagFrame:UpdateContent() end
    end

    bagFrame.ApplyEvents = function(enabled)
        if enabled then
            EventBus.Register("PLAYER_MONEY", OnGoldUpdate, "W:Bags")
            EventBus.Register("PLAYER_ENTERING_WORLD", OnGoldUpdate, "W:Bags")
            for _, event in ipairs({ "BANKFRAME_OPENED", "BANK_TABS_CHANGED", "PLAYERBANKSLOTS_CHANGED" }) do
                pcall(EventBus.Register, event, OnBankChange, "W:Bags")
            end
        else
            EventBus.Unregister("PLAYER_MONEY", OnGoldUpdate)
            EventBus.Unregister("PLAYER_ENTERING_WORLD", OnGoldUpdate)
            for _, event in ipairs({ "BANKFRAME_OPENED", "BANK_TABS_CHANGED", "PLAYERBANKSLOTS_CHANGED" }) do
                EventBus.Unregister(event, OnBankChange)
            end
        end
    end

    bagFrame:SetScript("OnClick", function(self, button)
        if button == "RightButton" and IsShiftKeyDown() then
            UIThingsDB.widgets.bags.goldData = {}
            SaveCurrentGold()
            addonTable.Core.Log("Bags", "All character gold data cleared", addonTable.Core.LogLevel.INFO)
            GameTooltip:Hide()
            return
        end
        -- Luna Bags: toggle its window without calling Blizzard's bag functions
        -- from addon code (that taints the bank and blocks item use).
        local lunaBags = _G.LunaUITweaksBags
        if lunaBags and lunaBags.ToggleInventory and lunaBags.ToggleInventory() then return end
        ToggleAllBags()
    end)

    bagFrame:SetScript("OnEnter", function(self)
        if not UIThingsDB.widgets.bags.enabled then return end

        if not Widgets.SmartAnchorTooltip(self) then return end
        GameTooltip:SetText("Bags & Currency", 1, 1, 1)

        -- Show current toon gold
        local currentGold = GetMoney()
        local goldText = addonTable.Core.FormatMoney(currentGold)
        local currentKey = GetCharacterKey()
        GameTooltip:AddLine("Gold: " .. goldText, 1, 1, 1)

        -- Show other toons' gold (sorted descending)
        local goldData = UIThingsDB.widgets.bags.goldData or {}
        local otherToons = {}
        for name, gold in pairs(goldData) do
            if name ~= currentKey then
                table.insert(otherToons, { name = name, gold = gold })
            end
        end
        table.sort(otherToons, function(a, b) return a.gold > b.gold end)

        if #otherToons > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Other Characters:", 1, 0.82, 0)
            for _, toon in ipairs(otherToons) do
                GameTooltip:AddDoubleLine(toon.name, addonTable.Core.FormatMoney(toon.gold), 1, 1, 1, 1, 1, 1)
            end
        end

        -- Warband bank
        local warbandGold = 0
        if C_Bank and C_Bank.FetchDepositedMoney then
            warbandGold = C_Bank.FetchDepositedMoney(Enum.BankType.Account) or 0
        end

        -- Total
        local total = currentGold + warbandGold
        for _, toon in ipairs(otherToons) do
            total = total + toon.gold
        end

        GameTooltip:AddLine(" ")
        if warbandGold > 0 then
            GameTooltip:AddDoubleLine("Warband Bank:", addonTable.Core.FormatMoney(warbandGold), 0.4, 0.78, 1, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine("Total:", addonTable.Core.FormatMoney(total), 0, 1, 0, 1, 1, 1)

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Currencies:", 1, 0.82, 0)

        -- Show currencies that are set to "show on backpack"
        local currencyCount = 0
        local currencyList = C_CurrencyInfo.GetCurrencyListSize()

        for i = 1, currencyList do
            local info = C_CurrencyInfo.GetCurrencyListInfo(i)
            if info and info.isShowInBackpack then
                local iconText = CreateTextureMarkup(info.iconFileID, 64, 64, 16, 16, 0, 1, 0, 1)
                local color = info.quantity > 0 and "" or "|cff888888"
                GameTooltip:AddLine(
                    string.format("%s %s%s: %s", iconText, color, info.name, BreakUpLargeNumbers(info.quantity)), 1, 1, 1)
                currencyCount = currencyCount + 1
            end
        end

        if currencyCount == 0 then
            GameTooltip:AddLine("No currencies set to show in backpack", 0.7, 0.7, 0.7)
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to open bags", 0.5, 0.5, 1)
        GameTooltip:AddLine("Shift-Right-Click to clear data", 0.5, 0.5, 0.5)
        GameTooltip:Show()
    end)

    bagFrame:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
    end)

    bagFrame.UpdateContent = function(self)
        local copper = GetMoney()
        local gold = math.floor(copper / 10000)
        local silver = math.floor((copper % 10000) / 100)
        local slots = GeneralBankSlots()
        local suffix = slots and (" (" .. slots .. ")") or ""
        if gold >= 10000 then
            self.text:SetFormattedText("%sg%s", addonTable.Core.AbbreviateNumber(gold), suffix)
        elseif gold >= 1 then
            self.text:SetFormattedText("%d|cFFFFD700g|r %d|cFFC0C0C0s|r%s", gold, silver, suffix)
        else
            self.text:SetFormattedText("%d|cFFC0C0C0s|r %d|cFFB87333c|r%s", silver, copper % 100, suffix)
        end
    end
end)
