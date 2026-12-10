local _, AL = ...
local tracked = setmetatable({}, { __mode = "k" })
local modifiers = {
    ["Hold Shift"] = IsShiftKeyDown, ["Hold Alt"] = IsAltKeyDown, ["Hold Ctrl"] = IsControlKeyDown,
}

function AL.ShowItemCounts()
    local settings = AL.db.settings
    if not settings.itemTooltips then return false end
    if settings.modifier == "Always" then return true end
    local isDown = modifiers[settings.modifier]
    return isDown and not not isDown() or false
end

local function addLedgerLines(tip, itemID, showCounts)
    local settings = AL.db.settings
    local total, rows = 0, {}
    if showCounts then total, rows = AL.ItemRows(itemID, settings.includeBank) end
    local missing = settings.recipeTooltips and AL.MissingRecipe(itemID)
    if total <= 0 and not (missing and #missing > 0) then return end
    tip:AddLine(" ")
    tip:AddLine(total > 0 and ("Alt Registry  ·  Total " .. total) or "Alt Registry", .98, .76, .38)
    for _, row in ipairs(rows) do
        local name = AL.DisplayName(row.char)
        local quantity = row.inventory .. " bags"
        if settings.includeBank then quantity = quantity .. "  ·  " .. row.bank .. " bank" end
        local color = AL.UI.ClassColor(row.char)
        tip:AddLine(name .. "  ·  " .. quantity, color[1], color[2], color[3], true)
    end
    if missing and #missing > 0 then
        tip:AddLine("Recipe not learned by", .98, .76, .38)
        for _, char in ipairs(missing) do
            local color = AL.UI.ClassColor(char)
            tip:AddLine(AL.DisplayName(char), color[1], color[2], color[3], true)
        end
    end
end

function AL.SetupTooltips()
    if not TooltipDataProcessor or not Enum.TooltipDataType then return end
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
        if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
        if tip:IsForbidden() then return end
        local info = tip.GetProcessingTooltipInfo and tip:GetProcessingTooltipInfo()
        if info and info.append then return end
        local _, link = AL.Call(tip.GetItem, tip)
        local id = (data and AL.Public(data.id)) or AL.ItemID(link)
        if type(id) ~= "number" or id <= 0 then return end
        local showCounts = AL.ShowItemCounts()
        tracked[tip] = showCounts
        local owner = tip:GetOwner()
        local item = owner and owner.altRegistryItem
        if item and item.durability and item.maxDurability then
            tip:AddLine(("Saved durability  %d / %d"):format(item.durability, item.maxDurability), .87, .75, .54)
        end
        addLedgerLines(tip, id, showCounts)
    end)
    local function clear(tip) tracked[tip] = nil end
    GameTooltip:HookScript("OnTooltipCleared", clear)
    GameTooltip:HookScript("OnHide", clear)
    if ItemRefTooltip then
        ItemRefTooltip:HookScript("OnTooltipCleared", clear)
        ItemRefTooltip:HookScript("OnHide", clear)
    end
end

function AL.RefreshTooltips(force)
    local show = AL.ShowItemCounts()
    for tip, previous in pairs(tracked) do
        if tip:IsShown() and not tip:IsForbidden() and (force or show ~= previous) and tip.RebuildFromTooltipInfo then
            tip:RebuildFromTooltipInfo()
        end
    end
end
