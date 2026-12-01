-- Mailbox item list (Retail and Forever): while the mailbox is open, a Luna
-- window beside it lists every item attached to your inbox mail, added up by
-- item. Clicking an item takes every attachment of that item from all mail,
-- one at a time (the server handles one request at a time): each take waits
-- until that item's total in the inbox drops, or a short timeout, before the
-- next. The inbox is read again before each take, because mail emptied by a
-- take disappears and moves the others. The window sits beside the open
-- letter while one is shown, else beside the mailbox. Cash-on-delivery mail is left alone (taking it pays).
-- Only Luna's own window; Blizzard's mail frames are only anchored to.
-- Setting: qualityOfLife.mailItems.
local _, addon = ...
local QoL = addon.QualityOfLife
local Mail = {}
QoL.MailItems = Mail
QoL.AddModule(Mail)

local ATTACH_MAX = ATTACHMENTS_MAX_RECEIVE or 16
local STEP = 0.3     -- seconds between checks while taking
local TIMEOUT = 4    -- retry a take the inbox never answered

local isOpen = false
local taking         -- { itemID, name, start, taken, at, before, ticker }
local list -- the SideList window, created below
local status = ""

local function Say(text) print("|cff59e6c2Luna|r: " .. text) end

-- Every item on non-COD inbox mail: list of { itemID, name, icon, quality,
-- count, mails, link } sorted by name, plus how many COD mails were skipped
-- and how many mails are on the server but not loaded into the inbox yet.
function Mail.Scan()
    local list, byID, cod = {}, {}, 0
    local shown, total = GetInboxNumItems()
    shown = shown or 0
    for i = 1, shown do
        local _, _, _, _, _, codAmount, _, itemCount = GetInboxHeaderInfo(i)
        if itemCount and itemCount > 0 then
            if codAmount and codAmount > 0 then
                cod = cod + 1
            else
                for a = 1, ATTACH_MAX do
                    local name, itemID, icon, count, quality = GetInboxItem(i, a)
                    if name and itemID then
                        local entry = byID[itemID]
                        if not entry then
                            entry = { itemID = itemID, name = name, icon = icon, quality = quality, count = 0, mails = 0,
                                link = GetInboxItemLink and GetInboxItemLink(i, a), seen = {} }
                            byID[itemID] = entry
                            list[#list + 1] = entry
                        end
                        entry.count = entry.count + (count or 1)
                        if not entry.seen[i] then entry.seen[i], entry.mails = true, entry.mails + 1 end
                    end
                end
            end
        end
    end
    for _, entry in ipairs(list) do entry.seen = nil end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list, cod, math.max(0, (total or shown) - shown)
end

-- First attachment of itemID on non-COD mail (mail index, attachment index)
-- and the item's total on non-COD mail.
local function FindAttachment(itemID)
    local shown = GetInboxNumItems() or 0
    local firstMail, firstSlot, total = nil, nil, 0
    for i = 1, shown do
        local _, _, _, _, _, codAmount, _, itemCount = GetInboxHeaderInfo(i)
        if itemCount and itemCount > 0 and not (codAmount and codAmount > 0) then
            for a = 1, ATTACH_MAX do
                local name, id, _, count = GetInboxItem(i, a)
                if name and id == itemID then
                    if not firstMail then firstMail, firstSlot = i, a end
                    total = total + (count or 1)
                end
            end
        end
    end
    return firstMail, firstSlot, total
end

local Refresh, OnClosed

local function Stop(message)
    if not taking then return end
    if taking.ticker then taking.ticker:Cancel() end
    if message then
        status = message
        Say(message)
    end
    taking = nil
    if Refresh then Refresh() end
end
Mail.Stop = Stop

local function Pending()
    return C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending()
end

-- One step of taking: waits until the last take has arrived (the item's total
-- dropped) or timed out, then takes the next attachment, or finishes when
-- there are none left. Taken = the drop in the item's total since the start.
local function Step()
    if not taking then return end
    if not isOpen then return Stop() end
    if Pending() then return end
    local i, a, left = FindAttachment(taking.itemID)
    taking.start = taking.start or left
    taking.taken = math.max(0, taking.start - left)
    if taking.at and left >= taking.before and GetTime() - taking.at < TIMEOUT then return end
    if not i then
        local done = taking.taken > 0 and string.format("Took %d x %s from your mail.", taking.taken, taking.name)
            or ("No " .. taking.name .. " left in your mail.")
        return Stop(done)
    end
    taking.at, taking.before = GetTime(), left
    status = string.format("Taking %s... %d", taking.name, taking.taken)
    TakeInboxItem(i, a)
    if Refresh then Refresh() end
end
Mail.Step = Step

-- Takes every attachment of the item; clicking the item being taken stops.
function Mail.TakeAll(itemID, name)
    if not isOpen then return end
    if taking and taking.itemID == itemID then return Stop("Stopped taking " .. taking.name .. ".") end
    Stop()
    taking = { itemID = itemID, name = name or ("item " .. itemID), taken = 0 }
    taking.ticker = C_Timer.NewTicker(STEP, Step)
    Step()
end
function Mail.Taking() return taking and taking.itemID end

-- Window -----------------------------------------------------------------
-- Beside the open letter while one is shown (it sits right of the mailbox).
local function Anchor()
    return OpenMailFrame and OpenMailFrame:IsShown() and OpenMailFrame or MailFrame
end

Refresh = function()
    if not list or not list:IsShown() then return end
    local items, cod, unloaded = Mail.Scan()
    list:SetItems(items)
    local notes = {}
    if status ~= "" then notes[#notes + 1] = status end
    if cod > 0 then notes[#notes + 1] = string.format("|cff999999%d cash-on-delivery mail skipped.|r", cod) end
    if unloaded > 0 then notes[#notes + 1] = string.format("|cff999999%d more mail on the server: reopen the mailbox later.|r", unloaded) end
    if #notes == 0 then notes[1] = "|cff999999Click an item to take it from all your mail.|r" end
    list.status:SetText(table.concat(notes, "\n"))
end
Mail.Refresh = Refresh

local function ShowWindow()
    status = ""
    list:Open()
    Refresh()
end

local function OnShow()
    isOpen = true
    if QoL.Enabled("mailItems") then ShowWindow() end
end
OnClosed = function()
    isOpen = false
    Stop()
    list:Hide()
end
local function OnInboxUpdate() Refresh() end
local ERRORS = { ERR_INV_FULL, ERR_ITEM_MAX_COUNT, ERR_MAIL_DATABASE_ERROR }
local function OnError(_, _, message)
    if not taking or not QoL.Public(message) then return end
    for _, err in ipairs(ERRORS) do
        if err and message == err then
            local _, _, left = FindAttachment(taking.itemID)
            taking.taken = math.max(0, (taking.start or left) - left)
            return Stop("Stopped taking " .. taking.name .. ": " .. message)
        end
    end
end
Mail.OnShow, Mail.OnClosed, Mail.OnInboxUpdate, Mail.OnError = OnShow, OnClosed, OnInboxUpdate, OnError

-- Walking away from the mailbox ends the interaction without MAIL_CLOSED;
-- SideList closes on both, and when MailFrame hides.
list = addon.SideList.Create{
    name = "LunaMailItems", title = "Mail Items", empty = "No items in your mail.",
    width = 250, rows = 16, footer = 52, search = true,
    anchor = Anchor, watch = function() return MailFrame end,
    interaction = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo or 17,
    closeEvents = { "MAIL_CLOSED" },
    onClose = function() OnClosed() end,
    onHide = function() Stop() end,
    fill = function(row, entry)
        local color = entry.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[entry.quality]
        row.icon:SetTexture(entry.icon or 134400)
        row.name:SetText(color and color.hex and (color.hex .. entry.name .. "|r") or entry.name)
        row.right:SetText((taking and taking.itemID == entry.itemID and "|cff59e6c2>|r " or "") .. "x" .. entry.count)
    end,
    click = function(entry) Mail.TakeAll(entry.itemID, entry.name) end,
    tooltip = function(entry)
        if entry.link then GameTooltip:SetHyperlink(entry.link) else GameTooltip:SetText(entry.name) end
        GameTooltip:AddLine(string.format("%d in %d mail%s", entry.count, entry.mails, entry.mails == 1 and "" or "s"), 1, 1, 1)
        GameTooltip:AddLine(Mail.Taking() == entry.itemID and "Click to stop" or "Click to take all of it", .35, .9, .76)
    end,
}

local EVENTS = { MAIL_SHOW = OnShow, MAIL_INBOX_UPDATE = OnInboxUpdate, UI_ERROR_MESSAGE = OnError }
function Mail.UpdateSettings()
    local bus = addon.EventBus
    -- MAIL_SHOW stays registered so turning it on at the mailbox works.
    for event, fn in pairs(EVENTS) do bus.Register(event, fn, "MailItems") end
    if not QoL.Enabled("mailItems") then
        Stop()
        list:Hide()
    elseif isOpen and not list:IsShown() then
        ShowWindow()
    end
end
