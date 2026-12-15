-- Forever, mages only: when a party/raid member who uses mana opens a trade, put one stack of your
-- conjured water into the trade window and (optionally) make the Trade button glow. Accepting is
-- protected (an addon cannot call AcceptTrade), so you click it yourself. The glow is not shown
-- once the other player has put an item or money in; one stack per trade.
local _, addon = ...
if not (addon.Client and addon.Client.isForever) then return end
-- Mages only (they conjure the water); other classes get no module and no config page.
if select(2, UnitClass("player")) ~= "MAGE" then return end
local AutoTrade = {}
addon.AutoTrade = AutoTrade
local bus = addon.EventBus

local active -- { name, placed, blocked } for the trade now open

local function DB() return UIThingsDB and UIThingsDB.autoTrade end
local function Say(msg) print("|cff00ccffLuna Auto Trade:|r " .. msg) end

-- The group unit with this name (the trade partner), or nil.
local function GroupUnit(name)
    if not name then return nil end
    local function Check(unit)
        if UnitExists(unit) and UnitName(unit) == name then return unit end
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local u = Check("raid" .. i)
            if u then return u end
        end
    else
        for i = 1, 4 do
            local u = Check("party" .. i)
            if u then return u end
        end
    end
end

-- Mana users only (not warriors, rogues, druids in bear/cat form...).
function AutoTrade.UsesMana(unit)
    local ok, powerType = pcall(UnitPowerType, unit)
    return ok and powerType == 0
end

-- True when the item name contains every word of the setting (case-insensitive).
function AutoTrade.Matches(itemName, wanted)
    if type(itemName) ~= "string" or type(wanted) ~= "string" then return false end
    local lower, any = itemName:lower(), false
    for word in wanted:lower():gmatch("%S+") do
        any = true
        if not lower:find(word, 1, true) then return false end
    end
    return any
end

-- Up to "count" matching stacks as {bag, slot, itemID, count}, largest first; a stack still locked
-- (just moved, the server has not confirmed) is not offered but counted in the second result.
function AutoTrade.FindStacks(wanted, count, maxCount)
    local found, locked = {}, 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local name = info.itemName or C_Item.GetItemNameByID(info.itemID)
                if AutoTrade.Matches(name, wanted) then
                    if info.isLocked then
                        locked = locked + 1
                    elseif not maxCount or (info.stackCount or 1) <= maxCount then
                        found[#found + 1] = {bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount or 1}
                    end
                end
            end
        end
    end
    table.sort(found, function(x, y)
        if x.count ~= y.count then return x.count > y.count end
        if x.bag ~= y.bag then return x.bag < y.bag end
        return x.slot < y.slot
    end)
    for i = #found, (count or 1) + 1, -1 do found[i] = nil end
    return found, locked
end

-- Total count of matching items in your bags (locked stacks included).
function AutoTrade.TotalCount(wanted)
    local total = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local name = info.itemName or C_Item.GetItemNameByID(info.itemID)
                if AutoTrade.Matches(name, wanted) then total = total + (info.stackCount or 1) end
            end
        end
    end
    return total
end

AutoTrade.keepForSelf = 20 -- you always keep this many; only whole stacks of the surplus are offered

-- Stacks this partner gets (1 to 6, one per trade slot): the healer setting for anyone with the
-- healer role, the other setting for everyone else.
function AutoTrade.StacksFor(unit)
    local db = DB() or {}
    local isHealer = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit) == "HEALER"
    local count = tonumber(isHealer and db.healerStacks or db.otherStacks) or 1
    return math.max(1, math.min(6, math.floor(count)))
end

-- True when the other player has put anything in the trade.
function AutoTrade.TheirOfferIsEmpty()
    if (GetTargetTradeMoney and GetTargetTradeMoney() or 0) > 0 then return false end
    for i = 1, 6 do
        if GetTradeTargetItemInfo(i) then return false end
    end
    return true
end

-- Pulsing glow on the Trade button: the reminder to click it. Accepting is protected.
local glow
local function Glow(show)
    local button = _G.TradeFrameTradeButton
    if not button then return end
    if not glow then
        glow = button:CreateTexture(nil, "OVERLAY")
        glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        glow:SetBlendMode("ADD")
        glow:SetPoint("CENTER")
        glow:SetSize(button:GetWidth() * 1.8, button:GetHeight() * 2.4)
        local pulse = glow:CreateAnimationGroup()
        pulse:SetLooping("BOUNCE")
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.25)
        fade:SetDuration(0.5)
        glow.pulse = pulse
    end
    if show then glow:Show() glow.pulse:Play() else glow.pulse:Stop() glow:Hide() end
end
AutoTrade.Glow = Glow

local function Ready()
    local db = DB()
    if not active or active.blocked or not active.finished or not (db and db.highlight) then return end
    if not AutoTrade.TheirOfferIsEmpty() then
        active.blocked = true
        Say("they added something to the trade, so check it before you accept.")
        return
    end
    Glow(true)
end

-- The client may only allow moving items during a key press or click. A refused move is put
-- back and tried again at your next key press or mouse click (as Mage Tools Forever does).
local nextInput, hooked = {}, false
local function OnInput()
    if #nextInput == 0 then return end
    local actions = nextInput
    nextInput = {}
    for _, action in ipairs(actions) do action() end
end
AutoTrade.OnInput = OnInput
local function AfterNextInput(action)
    nextInput[#nextInput + 1] = action
    if hooked then return end
    hooked = true
    if _G.WorldFrame and _G.WorldFrame.HookScript then _G.WorldFrame:HookScript("OnMouseDown", OnInput) end
    local keys = CreateFrame("Frame", nil, UIParent)
    if keys.SetPropagateKeyboardInput and keys.GetPropagateKeyboardInput then
        keys:SetPropagateKeyboardInput(true)
        if keys:GetPropagateKeyboardInput() then
            keys:SetScript("OnKeyDown", OnInput)
            keys:EnableKeyboard(true)
        end
    end
end

-- First trade slot of yours with nothing in it (never overwrites what you put in).
function AutoTrade.FreeTradeSlot()
    for slot = 1, 6 do
        if not GetTradePlayerItemLink(slot) then return slot end
    end
end

local SETTLE_WAIT = 5 -- seconds a just-moved (locked) stack is waited for

local Step
local function Finish()
    if not active then return end
    active.finished = true
    C_Timer.After(0.2, Ready)
end

-- Retry once at the next key press or click; a second refusal ends it.
local function Refused(why)
    ClearCursor()
    if active.retried then
        active.blocked = true
        Say(why .. "; drag the water in yourself.")
        return
    end
    active.retried = true
    Say(why .. "; press a key or click to try again.")
    AfterNextInput(function() if active then active.retried = true Step() end end)
end

-- Places one stack (largest unlocked first), then goes on to the next after a short pause.
function Step()
    local db = DB()
    if not (active and db and db.enabled) or active.blocked or active.finished then return end
    if InCombatLockdown() or CursorHasItem() then return end
    if not AutoTrade.TheirOfferIsEmpty() and active.placedCount == 0 then active.blocked = true return end
    if active.placedCount >= active.stacks then Finish() return end
    local slot = AutoTrade.FreeTradeSlot()
    if not slot then Finish() return end
    local stacks, locked = AutoTrade.FindStacks(db.itemName, 1, active.surplus)
    local stack = stacks[1]
    if not stack then
        if locked > 0 and GetTime() - active.startedAt < SETTLE_WAIT then
            C_Timer.After(0.2, Step) -- a stack just moved is still locked: wait for the server
            return
        end
        if active.placedCount == 0 then
            Say("no \"" .. tostring(db.itemName) .. "\" in your bags.")
            active.blocked = true
        else
            Finish()
        end
        return
    end
    C_Container.PickupContainerItem(stack.bag, stack.slot)
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" or itemID ~= stack.itemID then
        Refused("the game would not pick up the stack")
        return
    end
    active.placing, active.refused = true, false
    ClickTradeButton(slot)
    active.placing = false
    if active.refused or CursorHasItem() then
        Refused("the trade window would not take the stack")
        return
    end
    active.placedCount = active.placedCount + 1
    active.surplus = active.surplus - stack.count
    C_Timer.After(0.15, Step)
end

local function OnShow()
    active = nil
    local db = DB()
    if not (db and db.enabled) then return end
    if db.fullPartyOnly and (GetNumGroupMembers() or 0) < 5 then return end
    local name = UnitName("NPC") or UnitName("npc")
    local unit = GroupUnit(name)
    if not (unit and AutoTrade.UsesMana(unit)) then return end
    local surplus = AutoTrade.TotalCount(db.itemName) - AutoTrade.keepForSelf
    if surplus <= 0 then return end
    active = { surplus = surplus, name = name, stacks = AutoTrade.StacksFor(unit), placedCount = 0, startedAt = GetTime() }
    C_Timer.After(0.3, Step)
end

bus.Register("TRADE_SHOW", OnShow, "AutoTrade")
-- A refused ClickTradeButton shows up as a blocked action: note it, then retry at your next input.
bus.Register("ADDON_ACTION_BLOCKED", function(_, addonName)
    if active and active.placing and addonName == "LunaUITweaks" then active.refused = true end
end, "AutoTrade")
bus.Register("TRADE_CLOSED", function() active = nil Glow(false) end, "AutoTrade")
-- Anything they add after that cancels our acceptance.
bus.Register("TRADE_TARGET_ITEM_CHANGED", function()
    if active and not AutoTrade.TheirOfferIsEmpty() then active.blocked = true Glow(false) end
end, "AutoTrade")
bus.Register("TRADE_MONEY_CHANGED", function()
    if active and not AutoTrade.TheirOfferIsEmpty() then active.blocked = true Glow(false) end
end, "AutoTrade")

LunaUITweaksAPI.RegisterConfigPanel("autoTrade", "Auto Trade", "Interface\\Icons\\INV_Drink_18", function(...)
    addon.ConfigSetup.AutoTrade(...)
end)
