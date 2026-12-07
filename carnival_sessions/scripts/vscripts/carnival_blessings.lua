local catalog = {
    budget = 80,
    tracks = require("carnival_blessing_data"),
    nodesById = {},
    modifierIdsByType = {},
}

local nodeCount = 0
for _, track in ipairs(catalog.tracks) do
    local prerequisite
    for _, node in ipairs(track.nodes) do
        node.prerequisite = prerequisite
        catalog.nodesById[node.id] = node
        catalog.modifierIdsByType[node.blessingType] = node.modifierId
        prerequisite = node.id
        nodeCount = nodeCount + 1
    end
end

local function integer(value)
    if type(value) == "string" and value:match("^%d+$") then
        value = tonumber(value)
    end
    if type(value) == "number" and value % 1 == 0 then
        return value
    end
end

function catalog.validateSelection(selection)
    if type(selection) ~= "table" then
        return nil, "invalid_selection"
    end

    local indexUsed = {}
    local selected = {}
    local nodeIds = {}
    local firstIndex = 1
    local lastIndex = 0
    local cost = 0

    -- Panorama can serialize list indices as strings. Accept either dense list base.
    for key, value in pairs(selection) do
        local index = integer(key)
        if not index or index < 0 or index > nodeCount or indexUsed[index] then
            return nil, "invalid_selection"
        end
        indexUsed[index] = true
        firstIndex = math.min(firstIndex, index)
        lastIndex = math.max(lastIndex, index)

        local id = integer(value)
        local node = id and catalog.nodesById[id]
        if not node then
            return nil, "unknown_node"
        end
        if selected[id] then
            return nil, "duplicate_node"
        end
        selected[id] = true
        nodeIds[#nodeIds + 1] = id
        cost = cost + node.cost
    end

    if lastIndex - firstIndex + 1 ~= #nodeIds then
        return nil, "invalid_selection"
    end
    if cost > catalog.budget then
        return nil, "over_budget"
    end

    table.sort(nodeIds)
    local totals = {}
    for _, id in ipairs(nodeIds) do
        local node = catalog.nodesById[id]
        if node.prerequisite and not selected[node.prerequisite] then
            return nil, "missing_prerequisite"
        end
        totals[node.modifierId] = (totals[node.modifierId] or 0) + node.value
    end

    return { nodeIds = nodeIds, cost = cost, totals = totals }
end

return catalog
