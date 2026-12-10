local _, AL = ...
local call = AL.Call
local day = 86400
local historyLimit = 50
AL.mailTransitWindow = day

local function subjectPattern(template)
    if type(template) ~= "string" or template == "" then return end
    local pattern = template:gsub("%%%d+%$[sd]", "\001"):gsub("%%[sd]", "\001")
    pattern = pattern:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("\001", "(.+)")
    return "^" .. pattern .. "$"
end

local sold = subjectPattern(AUCTION_SOLD_MAIL_SUBJECT)
local pendingFunds = subjectPattern(AUCTION_INVOICE_MAIL_SUBJECT)
local expired = subjectPattern(AUCTION_EXPIRED_MAIL_SUBJECT)
local removed = subjectPattern(AUCTION_REMOVED_MAIL_SUBJECT)
local won = subjectPattern(AUCTION_WON_MAIL_SUBJECT)

local function payoutTime(now, hour, minute, expiresAt)
    if type(hour) == "number" and hour >= 0 and hour < 24 and type(minute) == "number"
        and minute >= 0 and minute < 60 then
        local currentHour, currentMinute = call(GetGameTime)
        if type(currentHour) == "number" and type(currentMinute) == "number" then
            local wait = (hour * 60 + minute - currentHour * 60 - currentMinute) % 1440
            if wait >= 1320 then wait = wait - 1440 end
            if wait <= 120 then return now - now % 60 + wait * 60, nil, true end
        else
            return nil, ("%02d:%02d"):format(hour, minute), true
        end
    end
    -- A short-lived pending invoice normally expires when its payout is sent.
    if expiresAt and expiresAt - now <= 7200 then return expiresAt end
end

local function readAuction(index, message, now)
    local invoice, item, _, bid, _, deposit, cut, delayed, hour, minute, count = call(GetInboxInvoiceInfo, index)
    local subject = message.subject
    local saleName = sold and subject:match(sold)
    local pendingName = pendingFunds and subject:match(pendingFunds)
    if invoice == "seller_temp_invoice" or invoice == "seller" or saleName or pendingName then
        message.auction, message.auctionItem = "sale", item or pendingName or saleName
        message.settling = invoice == "seller_temp_invoice" or (pendingName ~= nil and invoice ~= "seller")
        message.salePrice = type(bid) == "number" and bid > 0 and bid or nil
        message.saleCount = type(count) == "number" and count > 1 and count or nil
        if message.settling then
            message.payoutAt, message.payoutClock, message.invoiceETA = payoutTime(now, hour, minute, message.expiresAt)
            if message.salePrice and type(deposit) == "number" and type(cut) == "number" then
                message.payout = math.max(0, bid + deposit - cut)
            elseif type(delayed) == "number" and delayed > 0 then
                message.payout = delayed
            elseif message.money > 0 then
                message.payout = message.money
            end
        end
        return
    end
    local returnName = (expired and subject:match(expired)) or (removed and subject:match(removed))
    local purchase = won and subject:match(won)
    if returnName then
        message.auction, message.auctionItem = "return", returnName
    elseif invoice == "buyer" or purchase then
        message.auction, message.auctionItem = "purchase", item or purchase
    end
end

local function mailItem(getItem, getLink, ...)
    local name, id, _, count = call(getItem, ...)
    local link = call(getLink, ...)
    id = type(id) == "number" and id > 0 and id or AL.ItemID(link)
    if not name and not id then return end
    if name == "" or name == RETRIEVING_DATA then name = nil end
    return { name = name, id = id, count = type(count) == "number" and count or 1, link = link }
end

local function normalized(value)
    if type(value) == "string" then return (strlower or string.lower)(value):gsub("[%s%-]+", "") end
end

local function nameMatches(name, char, qualified)
    return name == normalized(char.name .. (qualified and char.realm or ""))
end

local function recipientFor(name)
    local sameRealm, otherRealm, ambiguous
    for _, char in ipairs(AL.Characters()) do
        if char.realm ~= "" and nameMatches(name, char, true) then return char end
        if nameMatches(name, char) then
            if char.realm == AL.me.realm and char.realm ~= "" then
                if sameRealm then return end
                sameRealm = char
            elseif otherRealm then
                ambiguous = true
            else
                otherRealm = char
            end
        end
    end
    return sameRealm or (not ambiguous and otherRealm or nil)
end

local function targets(transfer, char)
    if transfer.guid and char.guid then return transfer.guid == char.guid end
    return transfer.recipient == char.name and (transfer.realm == char.realm or transfer.realm == "" or char.realm == "")
end

local outgoing
function AL.SetupMailTracking()
    if type(SendMail) ~= "function" or type(hooksecurefunc) ~= "function" then return end
    hooksecurefunc("SendMail", function(recipient, subject)
        outgoing = nil
        recipient, subject = AL.Public(recipient), AL.Public(subject)
        if not AL.me or type(recipient) ~= "string" then return end
        local target = recipientFor(normalized(recipient))
        if not target or target == AL.me then return end
        local items = {}
        for slot = 1, ATTACHMENTS_MAX_SEND or 12 do
            local item = mailItem(GetSendMailItem, GetSendMailItemLink, slot)
            if item then items[#items + 1] = item end
        end
        outgoing = {
            sender = AL.me, target = target,
            transfer = {
                recipient = target.name, realm = target.realm, guid = target.guid, subject = subject or "",
                money = call(GetSendMailMoney) or 0, cod = call(GetSendMailCOD) or 0, items = items,
            },
        }
    end)
end

local function mailMatches(message, transfer, sender)
    local from = normalized(message.sender)
    return not message.auction and (nameMatches(from, sender) or nameMatches(from, sender, true))
        and (transfer.subject == "" or message.subject == transfer.subject)
end

local function sameDelivery(a, b)
    if a.expiresAt and b.expiresAt then return math.abs(a.expiresAt - b.expiresAt) <= 5 end
    return a.expiresAt == b.expiresAt
end

local function contentsMatch(message, transfer)
    if message.money ~= transfer.money or message.cod ~= transfer.cod or message.attachments ~= #transfer.items then
        return false
    end
    local used = {}
    for _, item in ipairs(message.items) do
        local found
        for i, sent in ipairs(transfer.items) do
            if not used[i] and item.count == sent.count
                and ((item.id and sent.id and item.id == sent.id) or (item.name and item.name == sent.name)) then
                found = i
                break
            end
        end
        if not found then return false end
        used[found] = true
    end
    return true
end

function AL.FinishMailSend(success)
    local send = outgoing
    outgoing = nil
    if not success or not send then return end
    local char, transfer, inbox = send.sender, send.transfer, send.target.mail
    transfer.at = AL.Now()
    if inbox then
        for _, message in ipairs(inbox.messages) do
            if mailMatches(message, transfer, char) and message.attachments == #transfer.items
                and message.money == transfer.money and message.cod == transfer.cod then
                transfer.earlier = transfer.earlier or {}
                transfer.earlier[#transfer.earlier + 1] = { subject = message.subject, expiresAt = message.expiresAt }
            end
        end
    end
    char.sentMail = char.sentMail or {}
    char.sentMail[#char.sentMail + 1] = transfer
    if #char.sentMail > historyLimit then table.remove(char.sentMail, 1) end
    return true
end

local function transfersFor(char)
    local incoming = {}
    for _, sender in ipairs(AL.Characters()) do
        for _, transfer in ipairs(sender.sentMail or {}) do
            if targets(transfer, char) then incoming[#incoming + 1] = { sender = sender, transfer = transfer } end
        end
    end
    return incoming
end

local function confirmTransfers(char, messages, now)
    local incoming, used = transfersFor(char), {}
    if #incoming == 0 then return end
    -- Reserve previously observed letters before looking for another identical delivery.
    for _, row in ipairs(incoming) do
        local transfer = row.transfer
        if transfer.seenAt then
            for i, message in ipairs(messages) do
                if not used[i] and mailMatches(message, transfer, row.sender) and sameDelivery(message, transfer)
                    and (message.money == 0 or message.money == transfer.money)
                    and message.attachments <= #transfer.items then
                    used[i] = true
                    break
                end
            end
        end
    end
    table.sort(incoming, function(a, b) return a.transfer.at < b.transfer.at end)
    for _, row in ipairs(incoming) do
        local transfer = row.transfer
        if not transfer.seenAt then
            transfer.checkedAt = now
            local earlier = {}
            for _, old in ipairs(transfer.earlier or {}) do
                for i, message in ipairs(messages) do
                    if not earlier[i] and old.subject == message.subject and mailMatches(message, transfer, row.sender)
                        and sameDelivery(old, message) then
                        earlier[i] = true
                        break
                    end
                end
            end
            for i, message in ipairs(messages) do
                if not used[i] and not earlier[i] and mailMatches(message, transfer, row.sender)
                    and contentsMatch(message, transfer) then
                    used[i] = true
                    transfer.seenAt, transfer.expiresAt = now, message.expiresAt
                    transfer.earlier = nil
                    break
                end
            end
        end
    end
end

local function matchSaleMail(char, messages)
    local previous = char.mail and char.mail.messages or {}
    local used = {}
    for _, message in ipairs(messages) do
        if message.auction == "sale" then
            local earlier
            for i, old in ipairs(previous) do
                if not used[i] and old.auction == "sale" and old.subject == message.subject
                    and (not old.settling) == (not message.settling) and sameDelivery(old, message) then
                    earlier, used[i] = old, true
                    break
                end
            end
            if earlier then
                message.auctionItem = message.auctionItem or earlier.auctionItem
                message.salePrice = message.salePrice or earlier.salePrice
                message.saleCount = message.saleCount or earlier.saleCount
                message.payout = message.payout or earlier.payout
                if not message.invoiceETA and earlier.invoiceETA then
                    message.payoutAt, message.payoutClock, message.invoiceETA = earlier.payoutAt, earlier.payoutClock, true
                end
            else
                AL.LinkAuctionSaleMail(char, message)
            end
        end
    end
end

function AL.CaptureMailNotice()
    if not AL.me then return end
    local flag = call(HasNewMail)
    if type(flag) ~= "boolean" and flag ~= 1 and flag ~= 0 then return end
    AL.me.mailNotice = { at = AL.Now(), pending = flag == true or flag == 1 }
    return true
end

function AL.CaptureMail()
    if not AL.me or not AL.mailOpen or not AL.mailReady then return end
    local visible, total = call(GetInboxNumItems)
    if type(visible) ~= "number" or visible < 0 then return end
    total = type(total) == "number" and math.max(visible, total) or visible
    if visible == 0 and total > 0 then return end

    local now, messages = AL.Now(), {}
    for index = 1, visible do
        local _, _, sender, subject, money, cod, daysLeft, attachments, wasRead, _, _, _, _, firstCount, firstLink =
            call(GetInboxHeaderInfo, index)
        if not sender and not subject then return end
        if money == nil and call(C_Mail and C_Mail.HasInboxMoney, index) == true then return end
        subject = subject or ""
        local items = {}
        attachments = attachments or 0
        if attachments > 0 then
            for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
                local item = mailItem(GetInboxItem, GetInboxItemLink, index, slot)
                if item then items[#items + 1] = item end
                if #items == attachments then break end
            end
            local firstID = AL.ItemID(firstLink)
            if #items == 0 and firstID then
                items[1] = { id = firstID, link = firstLink, count = firstCount or 1 }
            end
        end
        local message = {
            subject = subject, sender = sender, money = money or 0, cod = cod or 0, attachments = attachments,
            unread = not wasRead or wasRead == 0,
            expiresAt = type(daysLeft) == "number" and now + math.floor(daysLeft * day + .5) or nil,
            items = items,
        }
        readAuction(index, message, now)
        messages[#messages + 1] = message
    end
    confirmTransfers(AL.me, messages, now)
    matchSaleMail(AL.me, messages)
    AL.me.mail = { at = now, total = total, messages = messages }
    return true
end

local function firstExpiry(a, b)
    return (a.expiresAt or math.huge) < (b.expiresAt or math.huge)
end

function AL.ActivityMail(char, now)
    local inbox, notice = char.mail, char.mailNotice
    local summary = { new = notice and notice.pending and (not inbox or notice.at > inbox.at),
        active = 0, unread = 0, attachments = 0, cod = 0, gold = 0, unseen = 0,
        saleGold = 0, returned = 0, sales = 0, soon = {}, pendingAuctions = {}, transfers = {} }
    for _, row in ipairs(transfersFor(char)) do
        local transfer = row.transfer
        if not transfer.seenAt and now - transfer.at < AL.mailTransitWindow then
            summary.transfers[#summary.transfers + 1] = row
        end
    end
    for _, transfer in ipairs(char.sentMail or {}) do
        if not transfer.seenAt and now - transfer.at < AL.mailTransitWindow then
            summary.transfers[#summary.transfers + 1] = { transfer = transfer }
        end
    end
    table.sort(summary.transfers, function(a, b) return a.transfer.at > b.transfer.at end)

    if not inbox then return summary end
    summary.unseen = math.max(0, inbox.total - #inbox.messages)
    for _, message in ipairs(inbox.messages) do
        if not message.expiresAt or message.expiresAt > now then
            summary.active = summary.active + 1
            if message.unread then summary.unread = summary.unread + 1 end
            if message.cod > 0 then
                summary.cod = summary.cod + message.attachments
            else
                summary.attachments = summary.attachments + message.attachments
                if not message.settling then summary.gold = summary.gold + message.money end
            end
            if message.auction == "sale" and message.money > 0 and not message.settling then
                summary.saleGold = summary.saleGold + message.money
                summary.sales = summary.sales + 1
            elseif message.auction == "return" then
                summary.returned = summary.returned + message.attachments
            end
            if not message.settling and message.expiresAt and message.expiresAt <= now + 2 * day then
                summary.soon[#summary.soon + 1] = message
            end
        end
        if message.settling and now - (message.payoutAt or message.expiresAt or inbox.at) < AL.mailTransitWindow then
            summary.pendingAuctions[#summary.pendingAuctions + 1] = message
            if message.payoutAt and message.payoutAt > now
                and (not summary.nextPayout or message.payoutAt < summary.nextPayout) then
                summary.nextPayout = message.payoutAt
            end
        end
    end
    summary.new = summary.new or summary.unread > 0
    table.sort(summary.soon, firstExpiry)
    return summary
end
