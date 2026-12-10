local _, AL = ...
local historyLimit = 50

local function alerts(char)
    local result, store = {}, char.auctions
    if not store then return result end
    for _, entries in ipairs({ store.entries, store.notifications }) do
        for _, entry in pairs(entries) do
            if entry.state == "sold" and (entry.signal or entries == store.notifications) then
                result[#result + 1] = entry
            end
        end
    end
    table.sort(result, function(a, b) return a.at > b.at end)
    return result
end

function AL.NoteAuctionSale(name, id)
    name, id = AL.Public(name), AL.Public(id)
    if not AL.me or type(name) ~= "string" or name == "" then return end
    name = name:match("|H.-|h%[(.-)%]|h") or name
    AL.me.auctions = AL.me.auctions or { entries = {}, notifications = {} }
    local store = AL.me.auctions
    local entry = { state = "sold", at = AL.Now(), name = name, signal = true }
    if type(id) == "number" and id > 0 then
        local prior = store.entries[id]
        if prior and prior.state == "sold" and prior.signal then return end
        store.entries[id] = entry
    else
        store.notifications[#store.notifications + 1] = entry
    end
    local recent = alerts(AL.me)
    if #recent > historyLimit then
        local oldest = recent[#recent]
        for key, value in pairs(store.entries) do
            if value == oldest then store.entries[key] = nil end
        end
        for i, value in ipairs(store.notifications) do
            if value == oldest then table.remove(store.notifications, i); break end
        end
    end
    return true
end

function AL.LinkAuctionSaleMail(char, message)
    if message.auction ~= "sale" or not message.auctionItem then return end
    local recent = AL.AuctionSaleAlerts(char, AL.Now())
    for i = #recent, 1, -1 do
        local entry = recent[i]
        if not entry.mailSeen and entry.name == message.auctionItem then
            entry.mailSeen = true
            return
        end
    end
end

function AL.AuctionSaleAlerts(char, now)
    local awaiting = {}
    for _, entry in ipairs(alerts(char)) do
        if not entry.mailSeen and now - entry.at < AL.mailTransitWindow then
            awaiting[#awaiting + 1] = entry
        end
    end
    return awaiting
end
