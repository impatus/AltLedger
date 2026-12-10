local _, AL = ...
local call = AL.Call

local function nearestTalentRow(node, nodes)
    local distance = math.huge
    for _, other in ipairs(nodes) do
        if other ~= node then distance = math.min(distance, math.abs(other.y - node.y)) end
    end
    return distance
end

function AL.TalentDisplayNodes(nodes, requirements)
    local rows, seen = {}, {}
    for _, node in ipairs(nodes) do
        if not seen[node.y] then
            rows[#rows + 1] = node.y
            seen[node.y] = true
        end
    end
    if #rows < 4 then return nodes end
    table.sort(rows)
    local gaps = {}
    for i = 2, #rows do gaps[#gaps + 1] = rows[i] - rows[i - 1] end
    table.sort(gaps)
    local rowStep = gaps[math.ceil(#gaps / 2)]
    local display = {}
    for _, node in ipairs(nodes) do
        local duplicate = false
        -- The client can expose an extra copy far outside the visible grid.
        -- Keep distinct talents and nodes that contribute a prerequisite.
        if node.spell and not requirements[node.id] and not next(node.edges) and
            not next(node.conditions or {}) and nearestTalentRow(node, nodes) > rowStep * 4 then
            for _, other in ipairs(nodes) do
                if other.spell == node.spell and other.name == node.name and other.max == node.max and
                    other.rank == node.rank and (other.spent or other.rank) == (node.spent or node.rank) and
                    nearestTalentRow(other, nodes) <= rowStep then
                    duplicate = true
                    break
                end
            end
        end
        if not duplicate then display[#display + 1] = node end
    end
    return display
end

local function requirements(api, configID, ids)
    local result, used = {}, {}
    for _, id in ipairs(ids or {}) do
        local info = call(api.GetConditionInfo, configID, id)
        local level = info and AL.Public(info.playerLevel)
        local spent = info and AL.Public(info.spentAmountRequired)
        local message
        if spent and spent > 0 then message = ("Requires %d points spent"):format(spent) end
        if level and level > 0 then
            local levelMessage = ("Requires level %d"):format(level)
            message = message and (message .. " · " .. levelMessage) or levelMessage
        end
        if message and not used[message] then
            used[message] = true
            result[#result + 1] = message
        end
    end
    return result
end

local function readNode(api, configID, nodeID, info)
    local activeEntry = AL.Public(info.activeEntry)
    local options, chosen = {}, nil
    for _, entryID in ipairs(AL.Public(info.entryIDs) or {}) do
        local entry = call(api.GetEntryInfo, configID, entryID)
        local definitionID = entry and AL.Public(entry.definitionID)
        local def = definitionID and call(api.GetDefinitionInfo, definitionID) or {}
        local subTreeID = entry and AL.Public(entry.subTreeID)
        local subTree = subTreeID and call(api.GetSubTreeInfo, configID, subTreeID)
        local spell = AL.Public(def.spellID) or AL.Public(def.overriddenSpellID)
        local spellInfo = spell and call(C_Spell and C_Spell.GetSpellInfo, spell)
        local name = AL.Public(def.overrideName)
        if not name or name == "" then
            name = (spellInfo and AL.Public(spellInfo.name)) or (subTree and AL.Public(subTree.name))
        end
        local icon = AL.Public(def.overrideIcon)
        if not icon or icon == 0 then icon = spellInfo and AL.Public(spellInfo.iconID) end
        if name and name ~= "" then
            local option = { name = name, icon = icon, spell = spell, description = AL.Public(def.overrideDescription) }
            options[#options + 1] = option
            if activeEntry and AL.Public(activeEntry.entryID) == entryID then chosen = option end
        end
    end
    chosen = chosen or options[1]
    if not chosen then return end
    local edges = {}
    for _, edge in ipairs(AL.Public(info.visibleEdges) or {}) do
        local target = AL.Public(edge.targetNode)
        local kind = AL.Public(edge.type)
        local required = Enum and Enum.TraitEdgeType and Enum.TraitEdgeType.RequiredForAvailability
        local sufficient = Enum and Enum.TraitEdgeType and Enum.TraitEdgeType.SufficientForAvailability
        if target and (kind == nil or kind == required or kind == sufficient) then
            edges[#edges + 1] = { target = target, alternative = sufficient ~= nil and kind == sufficient }
        end
    end
    local rank = AL.Public(info.activeRank) or AL.Public(info.ranksPurchased)
    return { id = nodeID, x = AL.Public(info.posX), y = AL.Public(info.posY), edges = edges,
        rank = rank, max = AL.Public(info.maxRanks), name = chosen.name, spell = chosen.spell, icon = chosen.icon,
        spent = AL.Public(info.ranksPurchased) or rank,
        description = chosen.description, options = options, subTree = AL.Public(info.subTreeID),
        conditions = requirements(api, configID, AL.Public(info.conditionIDs)) }
end

local function branch(tree, api, configID, treeID, node, groupIDs, display)
    local id = node.subTree and node.subTree > 0 and node.subTree or treeID
    local metadata
    for _, groupID in ipairs(groupIDs or {}) do
        local choice = display[groupID]
        if choice and (not metadata or choice.order < metadata.order) then metadata = choice end
    end
    if metadata then id = metadata.id end
    local group = tree.groups[id]
    if not group then
        local data = not metadata and node.subTree and node.subTree > 0 and call(api.GetSubTreeInfo, configID, node.subTree)
        group = { id = id, title = (metadata and metadata.name) or (data and AL.Public(data.name)) or tree.title,
            icon = metadata and metadata.icon, atlas = data and AL.Public(data.iconElementID),
            order = metadata and metadata.order, nodes = {} }
        tree.groups[id] = group
    end
    group.nodes[#group.nodes + 1] = node
end

local function readConfig(configID)
    local api = C_Traits
    local config = call(api.GetConfigInfo, configID)
    local treeIDs = config and AL.Public(config.treeIDs)
    if not treeIDs or #treeIDs == 0 then return end
    local result = { trees = {}, available = nil, at = AL.Now() }
    local currencies = {}
    for _, treeID in ipairs(treeIDs) do
        local ids = call(api.GetTreeNodes, treeID)
        if not ids or #ids == 0 then return end
        local tree = { groups = {}, id = treeID }
        local treeInfo = call(api.GetTreeInfo, configID, treeID)
        tree.title = treeInfo and AL.Public(treeInfo.titleText)
        local display = {}
        for _, info in ipairs(call(api.GetGroupDisplayInfoByTreeID, treeID) or {}) do
            local id, name = AL.Public(info.groupID), AL.Public(info.displayName)
            if id and name and name ~= "" then
                display[id] = { id = id, name = name, order = AL.Public(info.orderIndex) or 0, icon = AL.Public(info.icon) }
            end
        end
        for _, id in ipairs(ids) do
            local info = call(api.GetNodeInfo, configID, id)
            if not info then return end
            local max = AL.Public(info.maxRanks)
            if AL.Public(info.ID) == id and AL.Public(info.isVisible) ~= false and max and max > 0 then
                local node = readNode(api, configID, id, info)
                if node and node.x and node.y and node.rank ~= nil then
                    branch(tree, api, configID, treeID, node, AL.Public(info.groupIDs), display)
                end
            end
        end
        if next(tree.groups) then
            result.trees[#result.trees + 1] = tree
        end
        for _, currency in ipairs(call(api.GetTreeCurrencyInfo, configID, treeID, true) or {}) do
            local id, value = AL.Public(currency.traitCurrencyID), AL.Public(currency.quantity)
            if id and value and not currencies[id] then
                currencies[id] = true
                result.available = (result.available or 0) + value
            end
        end
    end
    if #result.trees > 0 then return result end
end

function AL.CaptureTalents()
    if not AL.me or not C_Traits or (InCombatLockdown and InCombatLockdown()) then return end
    local spec = C_SpecializationInfo or {}
    local active = call(spec.GetActiveSpecGroup) or 1
    local count = math.max(active, call(spec.GetNumSpecGroups or GetNumSpecGroups) or 1)
    local record = AL.me.talents or { specs = {} }
    local read = false
    for index = 1, count do
        local id = call(spec.GetCombatConfigIDForSpecGroup, index)
        if (not id or id <= 0) and index == active then
            id = call(C_ClassTalents and C_ClassTalents.GetActiveConfigID)
        end
        if id and id > 0 then
            local data = readConfig(id)
            if data then
                record.specs[index] = data
                read = true
            end
        end
    end
    if read then
        for index in pairs(record.specs) do
            if index > count then record.specs[index] = nil end
        end
        record.active = active
        AL.me.talents = record
    end
    return read
end
