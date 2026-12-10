local _, AL = ...
local UI = AL.UI
local text, panel, button = UI.Text, UI.Panel, UI.Button
local gold, muted = UI.gold, UI.muted
local green, amber = { .56, .88, .42 }, { 1, .67, .35 }
local notChecked = "Not checked yet"

local function checked(at)
    return at and ("Last checked " .. AL.Age(at)) or notChecked
end

local function quantity(amount, unit)
    return amount .. " " .. unit .. (amount == 1 and "" or "s")
end

local function safeText(value)
    return value and value:gsub("|", "||") or ""
end

local function entryTitle(message)
    if message.auctionItem then return safeText(message.auctionItem) end
    if message.subject ~= "" and message.subject ~= RETRIEVING_DATA then return safeText(message.subject) end
    return message.sender and safeText(message.sender) or "Untitled mail"
end

local function mailColumn(char, mail, saleAlerts, now)
    if #mail.soon > 0 then
        return quantity(#mail.soon, "expiring letter"), "Next in " .. AL.Duration(mail.soon[1].expiresAt - now), amber
    end
    if #saleAlerts > 0 then return "In transit", "Awaiting auction mail", gold end
    if #mail.pendingAuctions > 0 then
        local detail = mail.nextPayout and ("Expected in " .. AL.Duration(mail.nextPayout - now))
        return "In transit", detail or "Awaiting auction mail", gold
    end
    if #mail.transfers > 0 then return "In transit", quantity(#mail.transfers, "alt transfer"), gold end
    if mail.sales > 0 then return "Auction gold ready", AL.Money(mail.saleGold), green end
    local status, color
    if mail.new and mail.active == 0 then
        status, color = "New mail", green
    elseif not char.mail then
        status, color = notChecked, muted
    elseif char.mail.total == 0 then
        status, color = "Mailbox empty", muted
    elseif mail.active == 0 and mail.unseen == 0 then
        status, color = "Recorded mail expired", muted
    elseif mail.unseen > 0 then
        status = mail.active .. "+ letters"
    else
        status, color = quantity(mail.active, "letter"), mail.new and green or nil
    end
    local detail = {}
    if mail.attachments > 0 then detail[#detail + 1] = quantity(mail.attachments, "attachment") end
    if mail.gold > 0 then detail[#detail + 1] = AL.Money(mail.gold) end
    if #detail > 0 then return status, table.concat(detail, "  ·  "), color end
    if mail.new and mail.active == 0 then return status, "Check the mailbox", color end
    return status, (char.mail or mail.new) and checked(char.mail and char.mail.at) or nil, color
end

local function lockoutColumn(char, locks, now)
    if #locks > 0 then return quantity(#locks, "active lockout"), "Next " .. AL.Duration(locks[1].resetAt - now) end
    if char.lockouts then return "0 active lockouts", checked(char.lockouts.at), muted end
    return notChecked, nil, muted
end

local function cooldownColumn(crafts, now)
    if not crafts.at then return notChecked, nil, muted end
    if #crafts.rows == 0 then return "None recorded", checked(crafts.at), muted end
    local nextCraft = crafts.rows[crafts.ready + 1]
    local detail = nextCraft and ("Next " .. AL.Duration(nextCraft.entry.readyAt - now)) or "All tracked crafts ready"
    return crafts.ready .. " Ready  ·  " .. (#crafts.rows - crafts.ready) .. " cooling", detail, crafts.ready > 0 and green or gold
end

local function cell(parent, x, width, value, detail, color)
    text(parent, value, 13, x, detail and 4 or 0, width, detail and 20 or 44, color):SetWordWrap(false)
    if detail then text(parent, detail, 10, x, 24, width, 16, muted):SetWordWrap(false) end
end

local function renderDetails(right, char, mail, saleAlerts, locks, crafts, now)
    local height = right:GetHeight()
    UI.Portrait(right, char, 13, 12, 45)
    text(right, AL.DisplayName(char), 17, 67, 8, 229, 32, UI.ClassColor(char)):SetWordWrap(false)
    local status = char == AL.me and "Online" or ("Last seen " .. AL.Age(char.lastSeen))
    text(right, status, 11, 67, 37, 230, 20, char == AL.me and green or muted)
    UI.Line(right, 12, 65, 281)
    local area, done = UI.Scroll(right, 12, 72, 282, height - 83, "activityDetails")
    local y = 0
    local function section(title, detail)
        local strip = panel(area, 0, y, 265, 27, "selected")
        text(strip, title, 15, 7, 0, 251, 27, gold)
        y = y + 31
        if detail then
            text(area, detail, 11, 6, y, 252, 19, muted):SetWordWrap(false)
            y = y + 21
        end
    end
    local function line(value, color, wrapped)
        local h = wrapped and 31 or 19
        text(area, value, 12, 6, y, 253, h, color):SetWordWrap(wrapped == true)
        y = y + h + 2
    end
    local function pair(label, value, color)
        text(area, label, 12, 6, y, 154, 19):SetWordWrap(false)
        text(area, value, 12, 157, y, 102, 19, color or gold, "RIGHT"):SetWordWrap(false)
        y = y + 21
    end
    local inbox = char.mail
    section("Mail", checked(inbox and inbox.at))
    if #saleAlerts > 0 or #mail.pendingAuctions > 0 or #mail.transfers > 0 then
        line("In transit", gold)
        if #saleAlerts > 0 or #mail.pendingAuctions > 0 then
            line("Awaiting auction mail", amber)
            for _, sale in ipairs(saleAlerts) do
                pair(safeText(sale.name), AL.Age(sale.at), muted)
            end
            for _, sale in ipairs(mail.pendingAuctions) do
                local title = entryTitle(sale)
                if sale.saleCount then title = title .. " ×" .. sale.saleCount end
                local timing = "Time unknown"
                if sale.payoutAt then
                    timing = sale.payoutAt > now and (AL.Duration(sale.payoutAt - now) .. " left") or "Due · Check mail"
                elseif sale.payoutClock then
                    timing = sale.payoutClock .. " server"
                end
                pair(title, timing, amber)
                local amounts = {}
                if sale.salePrice then amounts[#amounts + 1] = "Sold " .. AL.Money(sale.salePrice) end
                if sale.payout then amounts[#amounts + 1] = "Payout " .. AL.Money(sale.payout) end
                if #amounts > 0 then line(table.concat(amounts, "  ·  "), muted) end
            end
        end
        for _, row in ipairs(mail.transfers) do
            local transfer = row.transfer
            local peer = row.sender and ("From " .. AL.DisplayName(row.sender)) or ("To " .. transfer.recipient)
            local detail = {}
            for _, item in ipairs(transfer.items) do
                local name = item.id and AL.ItemName(item) or item.name or "Attachment"
                detail[#detail + 1] = ("%s ×%d"):format(safeText(name), item.count)
            end
            if transfer.money > 0 then detail[#detail + 1] = AL.Money(transfer.money) end
            if transfer.cod > 0 then detail[#detail + 1] = AL.Money(transfer.cod) .. " C.O.D." end
            if #detail == 0 and transfer.subject ~= "" then detail[1] = safeText(transfer.subject) end
            pair(safeText(peer), transfer.checkedAt and "Unconfirmed" or AL.Age(transfer.at), muted)
            if #detail > 0 then line(table.concat(detail, "  ·  "), muted) end
        end
        y = y + 5
    end
    if #mail.soon > 0 then
        line("Expiring soon", amber)
        for _, message in ipairs(mail.soon) do
            pair(entryTitle(message), AL.Duration(message.expiresAt - now) .. " left", amber)
        end
        y = y + 5
    end
    if char.mailNotice and char.mailNotice.pending and (not inbox or char.mailNotice.at > inbox.at) then
        line("New mail reported. Check the mailbox.", green, true)
    elseif not inbox then
        line("Open this character's mailbox to check it.", muted, true)
    elseif mail.active > 0 or mail.unseen > 0 then
        local count = quantity(mail.active, "letter")
        if mail.unseen > 0 then count = count .. " loaded of " .. inbox.total end
        line(count .. "  ·  " .. quantity(mail.attachments, "attachment"), muted)
        if mail.saleGold > 0 then pair("Auction proceeds", AL.Money(mail.saleGold), green) end
        local otherGold = mail.gold - mail.saleGold
        if otherGold > 0 then pair("Gold to collect", AL.Money(otherGold), green) end
        if mail.returned > 0 then pair("Returned attachments", tostring(mail.returned)) end
        if mail.cod > 0 then pair("C.O.D. attachments", tostring(mail.cod), amber) end
    elseif inbox.total == 0 then
        line("Mailbox was empty when checked.", muted)
    elseif #mail.pendingAuctions == 0 then
        line("Recorded mail has expired.", muted)
    end
    y = y + 10


    section("Lockouts", checked(char.lockouts and char.lockouts.at))
    if #locks == 0 and char.lockouts then line("No active recorded lockouts.", muted) end
    if not char.lockouts then line("Waiting for this character's instance info.", muted, true) end
    for _, entry in ipairs(locks) do
        line(safeText(entry.name), UI.paper)
        local kind = entry.raid == true and "Raid" or entry.raid == false and "Dungeon" or "Instance"
        line(kind .. "  ·  Resets in " .. AL.Duration(entry.resetAt - now), gold)
        line(date("%Y-%m-%d  %H:%M", entry.resetAt), muted)
    end
    y = y + 12

    section("Crafting Cooldowns", checked(crafts.at))
    if #crafts.rows == 0 and crafts.at then line("No cooldowns found in checked professions.", muted, true) end
    if not crafts.at then line("Open a profession on this character to read its cooldowns.", muted, true) end
    for _, craft in ipairs(crafts.rows) do
        local entry = craft.entry
        line(safeText(entry.name), UI.paper)
        local state = craft.ready and "Ready" or (AL.Duration(entry.readyAt - now) .. " left")
        line(safeText(craft.profession) .. "  ·  " .. state, craft.ready and green or gold)
        y = y + 3
    end
    for _, scan in ipairs(crafts.checked) do
        local detail = safeText(scan.name) .. "  ·  " .. checked(scan.at)
        if scan.partial then detail = detail .. " (partial)" end
        line(detail, muted)
    end
    if #crafts.unchecked > 0 then
        line("Unchecked: " .. safeText(table.concat(crafts.unchecked, ", ")), muted, true)
    end
    done(y)
end

function UI.views.Activity(root, defaultChar)
    local now, chars = AL.Now(), AL.Characters()
    local selected = UI.activityChar or defaultChar or chars[1]
    local height = root:GetHeight()
    local left = panel(root, 0, 0, 656, height)
    local right = panel(root, 666, 0, 306, height)
    local columns = { { "Character", 12, 210 }, { "Mail", 226, 139 },
        { "Lockouts", 370, 123 }, { "Cooldowns", 498, 128 } }
    local header = panel(left, 7, 8, 641, 30, "button")
    for _, column in ipairs(columns) do text(header, column[1], 14, column[2], 0, column[3], 30, gold) end
    local area, done = UI.Scroll(left, 7, 45, 642, height - 84, "activityList")
    local rows = {}
    for i, char in ipairs(chars) do
        local locks = AL.ActiveLockouts(char, now)
        rows[i] = { char = char, locks = locks, nextReset = locks[1] and locks[1].resetAt or math.huge, order = i }
    end
    table.sort(rows, function(a, b)
        if a.nextReset == b.nextReset then return a.order < b.order end
        return a.nextReset < b.nextReset
    end)
    for i, row in ipairs(rows) do
        local char, locks = row.char, row.locks
        local mail = AL.ActivityMail(char, now)
        local saleAlerts = AL.AuctionSaleAlerts(char, now)
        local crafts = AL.CraftingActivity(char, now)
        local tile = button(area, "", 0, (i - 1) * 48, 628, 45, function()
            if UI.activityChar ~= char then
                UI.activityChar = char
                UI.scroll.activityDetails = 0
                UI.Refresh()
            end
        end, char == selected)
        local badge = UI.Icon(tile, 6, 5, 35)
        UI.ClassIcon(badge.icon, char)
        text(tile, AL.DisplayName(char), 14, 48, 4, 174, 20, UI.ClassColor(char)):SetWordWrap(false)
        text(tile, char == AL.me and "Online" or AL.Age(char.lastSeen), 11, 48, 24, 172, 16, char == AL.me and green or muted)
        cell(tile, 226, 139, mailColumn(char, mail, saleAlerts, now))
        cell(tile, 370, 123, lockoutColumn(char, locks, now))
        cell(tile, 498, 128, cooldownColumn(crafts, now))
        if char == selected then renderDetails(right, char, mail, saleAlerts, locks, crafts, now) end
    end
    if #chars == 0 then text(area, "No characters recorded yet.", 13, 12, 8, 560, 30, muted) end
    done(#chars * 48)
    UI.Line(left, 8, height - 36, 640)
    text(left, quantity(#chars, "character"), 13, 15, height - 33, 616, 26, muted)
end
