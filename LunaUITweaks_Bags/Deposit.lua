local _, Bags = ...
local active
local ACCOUNT = Enum.BankType.Account
local function Ready()
    return not InCombatLockdown() and Bags.bank and Bags.bank:IsShown() and Bags.bank.bankTab == ACCOUNT
        and LunaUITweaksBagsDB.enabled ~= false and C_Bank and C_Bank.CanUseBank and C_Bank.CanUseBank(ACCOUNT)
        and type(C_Bank.AutoDepositItemsIntoBank) == "function"
end
local MatsReady
function Bags.UpdateDepositButton()
    local view = Bags.bank
    if view and view.depositMats then
        view.depositMats:SetShown(Bags.isForever)
        view.depositMats:SetEnabled(not active and not GetCursorInfo() and not not MatsReady())
    end
    if not view or not view.deposit then return end
    view.deposit:SetShown(not Bags.isForever and view.bankTab == ACCOUNT)
    view.deposit:SetEnabled(not active and not GetCursorInfo() and not not Ready())
end
local function Finish(message)
    active = nil
    if Bags.bank then Bags.bank.depositMessage = message end
    Bags.UpdateDepositButton()
    Bags.QueueRefresh()
end
function Bags.CancelDeposit()
    LunaUITweaksAPI.Style.HideConfirm("LunaBagsDepositRefund")
    if active then Finish(nil) end
end
local function BulkDeposit()
    if active or not Ready() or GetCursorInfo() then return end
    local getCVar = C_CVar and C_CVar.GetCVar or GetCVar
    local setCVar = C_CVar and C_CVar.SetCVar or SetCVar
    if not getCVar or not setCVar then
        Finish("Bulk deposit settings unavailable.")
        return
    end
    local previous = getCVar("bankAutoDepositReagents")
    if previous == nil then
        Finish("Bulk reagent deposit unavailable on this client.")
        return
    end
    -- Use the native Warbound deposit with its Include Reagents option, restoring the user's preference.
    local changed = previous ~= "1"
    if changed then setCVar("bankAutoDepositReagents", "1") end
    local operation = {}
    active = operation
    Bags.UpdateDepositButton()
    local ok = pcall(C_Bank.AutoDepositItemsIntoBank, ACCOUNT)
    if changed then setCVar("bankAutoDepositReagents", previous) end
    if not ok then
        Finish("Bulk deposit failed.")
        return
    end
    Bags.bank.depositMessage = "Deposit requested."
    Bags.QueueRefresh()
    C_Timer.After(.3, function()
        if active == operation then Finish("Deposit requested.") end
    end)
end
local function HasRefundableItems()
    if not ItemLocation or not C_Item.CanBeRefunded or not C_Bank.IsItemAllowedInBankType then return false end
    for _, bag in ipairs(Bags.InventoryIDs()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            if C_Container.GetContainerItemInfo(bag, slot) then
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                if C_Bank.IsItemAllowedInBankType(ACCOUNT, loc) and C_Item.CanBeRefunded(loc) then return true end
            end
        end
    end
    return false
end
function Bags.DepositWarbound()
    if active or not Ready() or GetCursorInfo() then return end
    if HasRefundableItems() then
        LunaUITweaksAPI.Style.Confirm{ key = "LunaBagsDepositRefund", title = "Deposit Warbound",
            text = ACCOUNT_BANK_DEPOSIT_ALL_NO_REFUND_CONFIRM or "Depositing refundable items ends their refund period. Continue?",
            accept = ACCEPT or "Accept", cancel = CANCEL or "Cancel", onAccept = BulkDeposit }
    else BulkDeposit() end
end

-- Forever: deposit crafting materials -------------------------------------
-- Forever has no Warband bank, so this is the counterpart of "Deposit Warbound":
-- every crafting material in your bags (not favorites or vendor marks, never
-- item class 5 spell components) goes into the bank, one item per 0.2 s through
-- the same right-click deposit Blizzard uses. Stops when the bank stops taking items.
MatsReady = function()
    return Bags.isForever and not InCombatLockdown() and Bags.bank and Bags.bank:IsShown()
        and LunaUITweaksBagsDB.enabled ~= false
end
local STEP, MAX_FAILS, MAX_WAITS = 0.2, 3, 10
function Bags.DepositMaterials()
    if active or not MatsReady() or GetCursorInfo() then return end
    local queue = {}
    for _, bag in ipairs(Bags.InventoryIDs()) do
        if bag ~= Bags.keyringID then
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID and not info.isLocked and Bags.IsCraftingMaterial(info) and not Bags.MarkOf(bag, slot) then
                    queue[#queue + 1] = { bag = bag, slot = slot, id = info.itemID, count = info.stackCount, key = Bags.ItemKey(bag, slot) }
                end
            end
        end
    end
    if #queue == 0 then
        Bags.bank.depositMessage = "No crafting materials to deposit."
        Bags.QueueRefresh()
        return
    end
    local operation = {}
    active = operation
    Bags.UpdateDepositButton()
    local index, moved, fails, waits, last = 0, 0, 0, 0
    local function Next()
        if active ~= operation then return end
        if not MatsReady() then
            return Finish("Stopped: bank closed or combat started.")
        end
        if last then
            local info = C_Container.GetContainerItemInfo(last.bag, last.slot)
            if info and info.isLocked and waits < MAX_WAITS then
                waits = waits + 1
                return C_Timer.After(STEP, Next)
            end
            waits = 0
            local same = info and info.itemID == last.id and info.stackCount == last.count and Bags.ItemKey(last.bag, last.slot) == last.key
            if same then
                fails = fails + 1
                if fails >= MAX_FAILS then
                    return Finish(string.format("Bank is full: %d stack%s deposited.", moved, moved == 1 and "" or "s"))
                end
            else
                moved, fails = moved + 1, 0
            end
            last = nil
        end
        index = index + 1
        local item = queue[index]
        if not item then
            return Finish(string.format("%d stack%s of crafting materials deposited.", moved, moved == 1 and "" or "s"))
        end
        local info = C_Container.GetContainerItemInfo(item.bag, item.slot)
        if info and info.itemID == item.id and not info.isLocked and Bags.ItemKey(item.bag, item.slot) == item.key then
            C_Container.UseContainerItem(item.bag, item.slot)
            last = item
        end
        C_Timer.After(STEP, Next)
    end
    Next()
end
