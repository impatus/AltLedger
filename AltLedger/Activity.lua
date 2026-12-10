local _, AL = ...
local call = AL.Call

-- Recipe IDs with cooldowns in Forever's profession data. Live APIs supply every timer.
local cooldownRecipes = {
    [11479] = true, [11480] = true, [17187] = true, [17559] = true, [17560] = true,
    [17561] = true, [17562] = true, [17563] = true, [17564] = true, [17565] = true,
    [17566] = true, [18560] = true, [22430] = true, [25146] = true, [1317279] = true,
}
local craftProfessions = {
    [129] = true, [164] = true, [165] = true, [171] = true, [185] = true,
    [186] = true, [197] = true, [202] = true, [333] = true,
}

function AL.CaptureLockouts()
    if not AL.me then return end
    local count = call(GetNumSavedInstances)
    if type(count) ~= "number" or count < 0 then return end
    local now, entries = AL.Now(), {}
    for i = 1, count do
        local name, _, reset, _, locked, extended, _, isRaid, _, difficulty = call(GetSavedInstanceInfo, i)
        if not name or type(reset) ~= "number" or type(locked) ~= "boolean" then return end
        if reset > 0 and (locked or extended) then
            entries[#entries + 1] = { name = name, resetAt = now + math.ceil(reset), raid = isRaid, difficulty = difficulty }
        end
    end
    table.sort(entries, function(a, b)
        if a.resetAt == b.resetAt then return a.name < b.name end
        return a.resetAt < b.resetAt
    end)
    AL.me.lockouts = { at = now, entries = entries }
    return true
end

function AL.ActiveLockouts(char, now)
    local active = {}
    for _, entry in ipairs(char.lockouts and char.lockouts.entries or {}) do
        if entry.resetAt > now then active[#active + 1] = entry end
    end
    return active
end

local function spellTimer(id, known)
    local info = call(C_Spell and C_Spell.GetSpellCooldown, id)
    local duration = info and AL.Public(info.duration)
    local start = info and AL.Public(info.startTime)
    if type(duration) ~= "number" or type(start) ~= "number" or AL.Public(info.isEnabled) == false then return end
    -- Spell cooldowns can also report the global cooldown.
    if duration > 5 and start > 0 then return math.max(0, start + duration - GetTime()), true end
    if known and duration == 0 then return 0, true end
    return nil, true
end

local function recipeTimer(id, known)
    local fn = C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown
    if fn then
        local ok, seconds, isDaily, charges, maxCharges = pcall(fn, id)
        local secret = issecretvalue and (issecretvalue(seconds) or issecretvalue(isDaily)
            or issecretvalue(charges) or issecretvalue(maxCharges))
        if ok and not secret then
            if type(maxCharges) == "number" and maxCharges > 0 and type(charges) == "number" and charges > 0 then
                return 0, true
            end
            if type(seconds) == "number" and seconds > 0 then return seconds, true end
            if known and seconds == 0 then return 0, true end
            local spellSeconds, verified = spellTimer(id, known)
            if spellSeconds ~= nil then return spellSeconds, true, seconds == nil and spellSeconds == 0 end
            if type(maxCharges) == "number" and maxCharges > 0 and charges == 0 then return nil, true end
            -- A successful nil recipe cooldown can mean no running timer. Retain an
            -- earlier active expiry until the API confirms Ready or the expiry passes.
            if seconds == nil then return known and 0 or nil, true, true end
            return nil, verified or type(seconds) == "number"
        end
        return
    end
    return spellTimer(id, known)
end

function AL.CaptureCraftCooldowns(line, profession, entries)
    local char = AL.me
    if not char or not AL.tradeOpen or (InCombatLockdown and InCombatLockdown()) then return end
    local api = C_TradeSkillUI
    if not api or (not api.GetRecipeCooldown and not (C_Spell and C_Spell.GetSpellCooldown)) then return end

    local now = AL.Now()
    local prior = char.craftCooldowns and char.craftCooldowns[line]
    local byRecipe, attempted, checked = {}, 0, 0
    for id, recipe in pairs(entries) do
        if recipe.learned then
            attempted = attempted + 1
            local previous = prior and prior.entries[id]
            local seconds, readable, tentative = recipeTimer(id, cooldownRecipes[id] or previous ~= nil)
            if readable then checked = checked + 1 end
            if previous and (seconds == nil or (tentative and previous.readyAt > now)) then
                byRecipe[id] = previous
            elseif seconds ~= nil then
                byRecipe[id] = { name = recipe.name, icon = recipe.icon, readyAt = now + math.ceil(seconds), at = now }
            end
        end
    end
    if attempted > 0 and checked == 0 then return end
    char.craftCooldowns = char.craftCooldowns or {}
    char.craftCooldowns[line] = { at = now, name = profession, entries = byRecipe, partial = checked < attempted }
    return true
end

function AL.CraftingActivity(char, now)
    local result = { ready = 0, rows = {}, unchecked = {}, checked = {} }
    local scans = char.craftCooldowns or {}
    for _, profession in ipairs(char.professions or {}) do
        local scan = scans[profession.id]
        if scan then
            result.at = math.max(result.at or 0, scan.at)
            result.checked[#result.checked + 1] = scan
            for id, entry in pairs(scan.entries) do
                local ready = entry.readyAt <= now
                if ready then result.ready = result.ready + 1 end
                result.rows[#result.rows + 1] = { id = id, entry = entry, ready = ready, profession = scan.name }
            end
        elseif craftProfessions[profession.id] then
            result.unchecked[#result.unchecked + 1] = profession.name
        end
    end
    table.sort(result.rows, function(a, b)
        if a.ready ~= b.ready then return a.ready end
        if not a.ready and a.entry.readyAt ~= b.entry.readyAt then return a.entry.readyAt < b.entry.readyAt end
        if a.entry.name ~= b.entry.name then return a.entry.name < b.entry.name end
        return a.id < b.id
    end)
    return result
end
