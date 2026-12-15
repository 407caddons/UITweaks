-- Vendor item list: while a merchant window is open, a Luna window beside it
-- lists everything the vendor sells, sorted by name, without the recipes you
-- already know. Clicking a row buys one (a bundle for items sold in stacks)
-- straight through BuyMerchantItem, so Blizzard's own purchase confirmations
-- (which belong to its merchant buttons) never appear. Blizzard's merchant
-- frame is not touched: buying there behaves as usual.
-- Known recipes are found from the item tooltip's "Already known" line.
-- Setting: vendor.itemList (needs vendor.enabled).
local _, addon = ...
local List = {}
addon.VendorList = List

local Public = addon.Secret.IsPublic
local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9

local list -- the SideList window, created below
local isOpen = false
local dirty = false

local function Enabled()
    local db = UIThingsDB and UIThingsDB.vendor
    return db and db.enabled and db.itemList ~= false
end

local function Info(index)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then return C_MerchantFrame.GetItemInfo(index) end
    local name, texture, price, quantity, numAvailable, isUsable, extendedCost = GetMerchantItemInfo(index)
    if not name then return nil end
    return { name = name, texture = texture, price = price, stackCount = quantity, numAvailable = numAvailable,
        isUsable = isUsable, hasExtendedCost = extendedCost, isPurchasable = true }
end

-- Tooltip lines of a merchant item, as plain strings (nil when unavailable).
local scanTip
local function TooltipLines(index)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetMerchantItem then
        local data = C_TooltipInfo.GetMerchantItem(index)
        if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
        for _, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if text and Public(text) then lines[#lines + 1] = text end
        end
        return lines
    end
    scanTip = scanTip or CreateFrame("GameTooltip", "LunaVendorListScan", nil, "GameTooltipTemplate")
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:SetMerchantItem(index)
    for i = 1, scanTip:NumLines() do
        local region = _G["LunaVendorListScanTextLeft" .. i]
        local text = region and region:GetText()
        if text and Public(text) then lines[#lines + 1] = text end
    end
    return lines
end

-- True for a recipe/pattern you already know.
function List.IsKnownRecipe(index, link)
    local classID = link and select(6, C_Item.GetItemInfoInstant(link))
    if classID ~= RECIPE_CLASS then return false end
    local known = ITEM_SPELL_KNOWN or "Already known"
    for _, text in ipairs(TooltipLines(index) or {}) do
        if text == known then return true end
    end
    return false
end

local function CostParts(index, info)
    local parts = {}
    if info.price and info.price > 0 then parts[#parts + 1] = GetMoneyString(info.price, true) end
    if info.hasExtendedCost and GetMerchantItemCostInfo then
        for i = 1, GetMerchantItemCostInfo(index) do
            local icon, amount = GetMerchantItemCostItem(index, i)
            if amount and amount > 0 then parts[#parts + 1] = amount .. (icon and ("|T" .. icon .. ":12|t") or "") end
        end
    end
    return #parts > 0 and table.concat(parts, " ") or "Free"
end

-- The vendor's items, sorted by name: { index, link, name, info, price text }.
-- hiddenKnown counts the known recipes left out.
function List.Scan()
    local list, hidden = {}, 0
    for index = 1, GetMerchantNumItems() or 0 do
        local info = Info(index)
        local link = GetMerchantItemLink(index)
        if info and link then
            if List.IsKnownRecipe(index, link) then
                hidden = hidden + 1
            else
                list[#list + 1] = { index = index, link = link, name = info.name or "?", info = info,
                    priceText = CostParts(index, info) }
            end
        end
    end
    table.sort(list, function(a, b)
        local x, y = a.name:lower(), b.name:lower()
        if x ~= y then return x < y end
        return a.index < b.index
    end)
    return list, hidden
end

-- Buys one (or one bundle) of the item at a vendor slot. The slot must still
-- hold the item that was listed: the vendor's list can change under us.
local function Purchase(index, link)
    if not isOpen or not MerchantFrame or not MerchantFrame:IsShown() then return false end
    if GetMerchantItemLink(index) ~= link then
        List.Refresh()
        return false
    end
    local info = Info(index)
    if not info or info.isPurchasable == false or info.numAvailable == 0 then return false end
    BuyMerchantItem(index, math.max(1, info.stackCount or 1))
    return true
end

-- Gold price above which a click asks first (vendor.itemListConfirm, default 1 g).
function List.ConfirmLimit()
    local gold = UIThingsDB and UIThingsDB.vendor and UIThingsDB.vendor.itemListConfirm
    return (type(gold) == "number" and gold >= 0 and gold or 1) * 10000
end

-- Buys right away when the price is at or under the limit; otherwise asks first
-- and returns false (the purchase happens when the question is accepted).
function List.Buy(index, link)
    if not isOpen or not MerchantFrame or not MerchantFrame:IsShown() then return false end
    local info = Info(index)
    if info and info.price and info.price > List.ConfirmLimit() and GetMerchantItemLink(index) == link then
        LunaUITweaksAPI.Style.Confirm{ key = "LunaVendorListConfirm", title = "Buy Item", accept = "Buy",
            text = "Buy " .. link .. " for " .. GetMoneyString(info.price, true) .. "?",
            data = { index = index, link = link },
            onAccept = function(d) if Purchase(d.index, d.link) then dirty = true end end }
        return false
    end
    return Purchase(index, link)
end

function List.Refresh()
    if not list or not list:IsShown() then return end
    local items, hiddenKnown = List.Scan()
    list:SetItems(items)
    list.status:SetText(hiddenKnown > 0
        and string.format("|cff999999%d known recipe%s hidden.|r", hiddenKnown, hiddenKnown == 1 and "" or "s")
        or "|cff999999Click an item to buy it.|r")
end

local function Close()
    isOpen = false
    LunaUITweaksAPI.Style.HideConfirm("LunaVendorListConfirm")
    list:Hide()
end

-- Closes on MERCHANT_CLOSED, walking away, or MerchantFrame hiding (SideList);
-- the purchase's result arrives as MERCHANT_UPDATE, which marks the list dirty.
list = addon.SideList.Create{
    name = "LunaVendorList", title = "Vendor Items", empty = "Nothing to buy here.",
    width = 300, rows = 18, footer = 34, search = true,
    anchor = function() return MerchantFrame end, watch = function() return MerchantFrame end,
    interaction = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Merchant or 5,
    closeEvents = { "MERCHANT_CLOSED" },
    onClose = Close,
    onTick = function() if dirty then dirty = false; List.Refresh() end end,
    fill = function(row, entry)
        local info = entry.info
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[select(3, C_Item.GetItemInfo(entry.link)) or 1]
        local name = entry.name .. ((info.stackCount or 1) > 1 and (" x" .. info.stackCount) or "")
        if info.numAvailable and info.numAvailable > 0 then name = name .. " (" .. info.numAvailable .. ")" end
        row.icon:SetTexture(info.texture or 134400)
        row.name:SetText(color and color.hex and (color.hex .. name .. "|r") or name)
        local cannotBuy = info.isPurchasable == false or info.numAvailable == 0
        local afford = not (info.price and info.price > GetMoney() and not info.hasExtendedCost)
        row.right:SetText((cannotBuy or not afford) and ("|cffff5555" .. entry.priceText .. "|r") or entry.priceText)
        row.icon:SetDesaturated(cannotBuy)
    end,
    click = function(entry)
        if List.Buy(entry.index, entry.link) then dirty = true end
    end,
    tooltip = function(entry)
        GameTooltip:SetMerchantItem(entry.index)
        GameTooltip:AddLine("Click to buy", .35, .9, .76)
    end,
}

local function Show()
    isOpen = true
    if not Enabled() then return end
    list:Open()
    List.Refresh()
end

-- The vendor list or your money changed: rescan shortly.
local function OnUpdate() if list:IsShown() then dirty = true end end

List.Show, List.Close = Show, Close
function List.UpdateSettings()
    if not Enabled() then
        list:Hide()
    elseif isOpen and MerchantFrame and MerchantFrame:IsShown() then
        Show()
    end
end

addon.EventBus.Register("MERCHANT_SHOW", Show, "VendorList")
addon.EventBus.Register("MERCHANT_UPDATE", OnUpdate, "VendorList")
addon.EventBus.Register("PLAYER_MONEY", OnUpdate, "VendorList")
