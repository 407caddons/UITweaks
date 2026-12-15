local addonName, addonTable = ...
local Widgets = addonTable.Widgets

table.insert(Widgets.moduleInits, function()
    local speedFrame = Widgets.CreateWidgetFrame("Speed", "speed")
    local BASE_SPEED = 7 -- base run speed in yards/sec

    local function GetCurrentSpeed()
        local isGliding, _, forwardSpeed = C_PlayerInfo.GetGlidingInfo()
        if isGliding and forwardSpeed and forwardSpeed > 0 then
            return forwardSpeed
        end
        local currentSpeed = GetUnitSpeed("player")
        return currentSpeed
    end

    speedFrame:SetScript("OnEnter", function(self)
        if not UIThingsDB.widgets.locked then return end
        if not Widgets.SmartAnchorTooltip(self) then return end
        GameTooltip:SetText("Movement Speed")

        local isGliding, _, forwardSpeed = C_PlayerInfo.GetGlidingInfo()
        local currentSpeed, runSpeed, flightSpeed, swimSpeed = GetUnitSpeed("player")

        if isGliding and forwardSpeed and forwardSpeed > 0 then
            GameTooltip:AddDoubleLine("Skyriding:", string.format("%.0f%%", (forwardSpeed / BASE_SPEED) * 100), 1, 1, 1,
                0, 0.8, 1)
        else
            GameTooltip:AddDoubleLine("Current:", string.format("%.0f%%", (currentSpeed / BASE_SPEED) * 100), 1, 1, 1, 1,
                1, 1)
        end

        GameTooltip:AddDoubleLine("Run:", string.format("%.0f%%", (runSpeed / BASE_SPEED) * 100), 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:AddDoubleLine("Flight:", string.format("%.0f%%", (flightSpeed / BASE_SPEED) * 100), 1, 1, 1, 0.8, 0.8,
            0.8)
        GameTooltip:AddDoubleLine("Swim:", string.format("%.0f%%", (swimSpeed / BASE_SPEED) * 100), 1, 1, 1, 0.8, 0.8,
            0.8)

        GameTooltip:Show()
    end)
    speedFrame:SetScript("OnLeave", GameTooltip_Hide)

    local function RefreshSpeed(self)
        local speed = GetCurrentSpeed()
        local percent = (speed / BASE_SPEED) * 100
        self.text:SetFormattedText("Speed: %.0f%%", percent)
    end

    -- Refresh at 0.5s while shown; the shared widget ticker only handles its layout.
    -- An animation ticker, so no Lua runs every frame between refreshes.
    speedFrame.usesOwnTicker = true
    local speedTicker
    local function OnSpeedTick()
        if UIThingsDB.widgets.speed.enabled and speedFrame:IsShown() then
            RefreshSpeed(speedFrame)
        end
    end
    local function StartSpeedTicker()
        if not speedTicker then speedTicker = addonTable.Core.NewTicker(0.5, OnSpeedTick) end
    end
    speedFrame:HookScript("OnShow", StartSpeedTicker)
    speedFrame:HookScript("OnHide", function()
        if speedTicker then speedTicker:Cancel(); speedTicker = nil end
    end)
    if speedFrame:IsShown() then StartSpeedTicker() end

    speedFrame.UpdateContent = function(self)
        RefreshSpeed(self)
    end
end)
