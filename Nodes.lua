local _, addon = ...

addon.styles = {
    MINING = { "Mining", "Diamond", 0.82, 0.20, 0.23 },
    HERBALISM = { "Herbalism", "Ring", 0.32, 0.93, 0.47 },
    TREASURE = { "Treasure", "Diamond", 1, 0.76, 0.30 },
}
addon.tracking = {}
addon.mined = {}

function addon.readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local readable = addon.readable

function addon.number(value)
    return readable(value) and type(value) == "number" and value > -math.huge and value < math.huge
end

local number = addon.number

function addon.readTracking()
    local mining, herbalism = false, false
    local dead = UnitIsDeadOrGhost("player")

    if readable(dead) and not dead then
        local count = C_Minimap.GetNumTrackingTypes()

        if number(count) then
            for index = 1, count do
                local info = C_Minimap.GetTrackingInfo(index)

                if readable(info) and info and readable(info.active) and info.active and number(info.spellID) then
                    if info.spellID == 2580 then
                        mining = true
                    end

                    if info.spellID == 2383 then
                        herbalism = true
                    end
                end
            end
        end
    end

    local tracking = addon.tracking

    local changed = tracking.MINING ~= mining or tracking.HERBALISM ~= herbalism

    tracking.MINING, tracking.HERBALISM = mining, herbalism
    return changed
end

local function validPosition(x, y)
    return number(x) and number(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1
end
addon.validPosition = validPosition

function addon.playerPosition(mapID)
    local position = C_Map.GetPlayerMapPosition(mapID, "player")

    if readable(position) and position and validPosition(position.x, position.y) then
        return position.x, position.y
    end
end

local dimensions = {}

function addon.mapSize(mapID)
    local size = dimensions[mapID]

    if not size then
        local width, height = C_Map.GetMapWorldSize(mapID)

        if not number(width) or not number(height) or width <= 0 or height <= 0 then
            return
        end

        size = { width, height }
        dimensions[mapID] = size
    end

    return size[1], size[2]
end

local legacyBonusItems = {
    [2452] = true, -- Swiftthistle
    [8153] = true, -- Wildvine
}

local legacyBonusMaterials = {
    SWIFTTHISTLE = 2452,
    WILDVINE = 8153,
}

local function normalizePrimaryItem(node)
    if node.kind ~= "HERBALISM" then
        return
    end

    local itemID = node.itemID or legacyBonusMaterials[node.material]

    if legacyBonusItems[itemID] then
        node.bonusDrops = node.bonusDrops or {}
        -- The old primary item shows a discovery, but its node count covers all gathers there.
        node.bonusDrops[itemID] = node.bonusDrops[itemID] or 0
        node.itemID, node.material = nil, nil
    end
end

local function includeLegacyLootByPrimary(node)
    if node.primaryLootMigrated or not node.itemID or not node.lootSamples then
        return
    end

    local byPrimary = node.lootByPrimary or {}
    local remainingSamples = node.lootSamples
    local alreadyAttributed = {}

    -- A sample could be present in several primary buckets. Subtract their sum to avoid counting it again.
    for _, totals in pairs(byPrimary) do
        remainingSamples = remainingSamples - totals.lootSamples

        for dropID, count in pairs(totals.bonusDrops or {}) do
            alreadyAttributed[dropID] = (alreadyAttributed[dropID] or 0) + count
        end
    end

    if remainingSamples > 0 then
        local totals = byPrimary[node.itemID] or { lootSamples = 0 }

        totals.lootSamples = totals.lootSamples + remainingSamples

        for dropID, count in pairs(node.bonusDrops or {}) do
            local remainingDrops = math.min(remainingSamples, count - (alreadyAttributed[dropID] or 0))

            if remainingDrops > 0 then
                totals.bonusDrops = totals.bonusDrops or {}
                totals.bonusDrops[dropID] = (totals.bonusDrops[dropID] or 0) + remainingDrops
            end
        end

        byPrimary[node.itemID] = totals
        node.lootByPrimary = byPrimary
    end

    node.primaryLootMigrated = true
end

function addon.initialize()
    TeddiGathererDB = TeddiGathererDB or {}
    local db = TeddiGathererDB

    db.nodes = db.nodes or {}
    db.settings = db.settings or {}
    db.nextID = db.nextID or 1
    TeddiGathererRouteDB = TeddiGathererRouteDB or {}

    for _, nodes in pairs(db.nodes) do
        for _, node in ipairs(nodes) do
            normalizePrimaryItem(node)
            includeLegacyLootByPrimary(node)
        end
    end

    local cutoff = GetServerTime() - 3600

    for id, at in pairs(TeddiGathererRouteDB) do
        if at <= cutoff then
            TeddiGathererRouteDB[id] = nil
        end
    end

    addon.db, addon.settings = db, db.settings
    addon.visits = TeddiGathererRouteDB
    addon.revision = 0
end

function addon.recent(node, now)
    if node.untapped or not addon.tracking[node.kind] then
        return false
    end

    local seconds = (addon.settings.recentMinutes or 5) * 60
    local visited = addon.visits[node.id]

    return seconds > 0 and visited ~= nil and now >= visited and now - visited < seconds
end

function addon.minedUntil(node)
    local minedAt = addon.mined[node.id]
    local minutes = addon.settings.minedMinutes or 5

    if minedAt and minutes > 0 then
        return minedAt + minutes * 60
    end
end

local grids = {}
local cellSize = 100
local floor = math.floor

local function indexNode(grid, node)
    local column = floor(node.x * grid.width / cellSize)
    local row = floor(node.y * grid.height / cellSize)

    grid[column] = grid[column] or {}
    local rows = grid[column]

    rows[row] = rows[row] or {}
    local bucket = rows[row]

    bucket[#bucket + 1] = node
end

local function getGrid(mapID, width, height)
    local grid = grids[mapID]

    if not grid then
        grid = { width = width, height = height }
        for _, node in ipairs(addon.db.nodes[mapID] or {}) do
            indexNode(grid, node)
        end

        grids[mapID] = grid
    end

    return grid
end

local function nearbyGrid(grid, x, y, radius, visit)
    local width, height = grid.width, grid.height
    local east, south = x * width, y * height
    local radiusSquared = radius * radius

    for column = floor((east - radius) / cellSize), floor((east + radius) / cellSize) do
        local rows = grid[column]

        if rows then
            for row = floor((south - radius) / cellSize), floor((south + radius) / cellSize) do
                local bucket = rows[row]

                if bucket then
                    for _, node in ipairs(bucket) do
                        local dx, dy = node.x * width - east, south - node.y * height
                        local distance = dx * dx + dy * dy

                        if distance <= radiusSquared then
                            visit(node, dx, dy, distance)
                        end
                    end
                end
            end
        end
    end
end

function addon.nearby(mapID, x, y, width, height, radius, visit)
    nearbyGrid(getGrid(mapID, width, height), x, y, radius, visit)
end

local function addNode(mapID, node)
    node.id = addon.db.nextID
    addon.db.nextID = node.id + 1
    local maps = addon.db.nodes

    maps[mapID] = maps[mapID] or {}
    local nodes = maps[mapID]

    nodes[#nodes + 1] = node
    if grids[mapID] then
        indexNode(grids[mapID], node)
    end
end

local function copyNode(node)
    local copy = {}

    for key, value in pairs(node) do
        copy[key] = value
    end

    return copy
end

local function removeIndexedNode(grid, node)
    local column = floor(node.x * grid.width / cellSize)
    local row = floor(node.y * grid.height / cellSize)
    local bucket = grid[column][row]

    for i, entry in ipairs(bucket) do
        if entry == node then
            bucket[i] = bucket[#bucket]
            bucket[#bucket] = nil
            return
        end
    end
end

local locationFields = { "objectID", "itemID", "material", "name" }
local statisticsFields = { "gathered", "lootSamples", "bonusDrops", "lootByPrimary" }

local function sameLocationType(node, incoming)
    if node.kind ~= incoming.kind then
        return false
    end

    if node.objectID and incoming.objectID then
        return node.objectID == incoming.objectID
    end

    if node.itemID and incoming.itemID then
        return node.itemID == incoming.itemID
    end

    if node.material and incoming.material then
        return node.material:lower() == incoming.material:lower()
    end

    return not node.name or not incoming.name or node.name:lower() == incoming.name:lower()
end

local function hasSamples(node)
    return (node.gathered or 0) > 0 or (node.lootSamples or 0) > 0
        or (node.bonusDrops and next(node.bonusDrops) ~= nil)
        or (node.lootByPrimary and next(node.lootByPrimary) ~= nil)
end

local function mergeImportedNode(grid, node, incoming, includeStatistics)
    local changed = false

    if incoming.exact and not node.exact then
        removeIndexedNode(grid, node)
        node.x, node.y, node.exact = incoming.x, incoming.y, true
        indexNode(grid, node)
        changed = true
    end

    for _, key in ipairs(locationFields) do
        if node[key] == nil and incoming[key] ~= nil then
            node[key] = incoming[key]
            changed = true
        end
    end

    if includeStatistics then
        -- Import a complete snapshot only if there are no local samples to preserve.
        if not hasSamples(node) and hasSamples(incoming) then
            for _, key in ipairs(statisticsFields) do
                node[key] = incoming[key]
            end

            node.primaryLootMigrated = true
            changed = true
        end

        if incoming.lastGather and incoming.lastGather > (node.lastGather or 0) then
            node.lastGather = incoming.lastGather
            changed = true
        end
    end

    return changed
end

function addon.planImport(maps, includeStatistics)
    local plan = { added = 0, updated = 0, duplicates = 0, changes = {}, revision = addon.revision }

    for mapID, incomingNodes in pairs(maps) do
        local ok, width, height = pcall(addon.mapSize, mapID)
        if not ok then
            width, height = nil, nil
        end
        local radius = width and 11 or 1
        local grid = { width = width or 1000000, height = height or 1000000 }
        local entries = {}

        -- Work on copies so that the preview cannot mutate the live database.
        for _, original in ipairs(addon.db.nodes[mapID] or {}) do
            local node = copyNode(original)

            entries[node] = { mapID = mapID, original = original, node = node }
            indexNode(grid, node)
        end

        for _, incoming in ipairs(incomingNodes) do
            local best, bestDistance = nil, math.huge

            nearbyGrid(grid, incoming.x, incoming.y, radius, function(node, _, _, distance)
                if sameLocationType(node, incoming) and distance < bestDistance
                    and (not width or not incoming.exact or not node.exact or distance <= 16) then
                    best, bestDistance = node, distance
                end
            end)

            if best then
                local entry = entries[best]

                if mergeImportedNode(grid, best, incoming, includeStatistics) and not entry.changed then
                    entry.changed = true
                    plan.changes[#plan.changes + 1] = entry
                    plan.updated = plan.updated + 1
                else
                    plan.duplicates = plan.duplicates + 1
                end
            else
                local node = { x = incoming.x, y = incoming.y, kind = incoming.kind, exact = incoming.exact }
                local entry = { mapID = mapID, node = node, changed = true }

                indexNode(grid, node)
                mergeImportedNode(grid, node, incoming, includeStatistics)
                entries[node] = entry
                plan.changes[#plan.changes + 1] = entry
                plan.added = plan.added + 1
            end
        end
    end

    return plan
end

function addon.applyImport(plan)
    if plan.revision ~= addon.revision then
        return false
    end

    for _, entry in ipairs(plan.changes) do
        if entry.original then
            for key, value in pairs(entry.node) do
                entry.original[key] = value
            end
        else
            addNode(entry.mapID, entry.node)
        end

        grids[entry.mapID] = nil
    end

    if #plan.changes > 0 then
        addon.revision = addon.revision + 1
    end

    return true
end

local function recordLootSample(totals, bonusDrops)
    totals.lootSamples = (totals.lootSamples or 0) + 1

    if next(bonusDrops) then
        totals.bonusDrops = totals.bonusDrops or {}

        for dropID in pairs(bonusDrops) do
            totals.bonusDrops[dropID] = (totals.bonusDrops[dropID] or 0) + 1
        end
    end
end

function addon.record(mapID, x, y, kind, objectID, exact, name, loot, priorNode)
    local itemID = loot and loot.itemID
    local width, height = addon.mapSize(mapID)
    local best, bestDistance = priorNode, math.huge

    if not best and width then
        addon.nearby(mapID, x, y, width, height, 11, function(node, _, _, distance)
            local sameObject = objectID and objectID == node.objectID
            local matches = node.kind == kind and (not objectID or not node.objectID or sameObject)
                and (not itemID or not node.itemID or node.itemID == itemID or sameObject)
                and (sameObject or (loot and not node.untapped) or not name or not node.name
                    or name:lower() == node.name:lower())

            if matches and distance < bestDistance and (not exact or not node.exact or distance <= 16) then
                best, bestDistance = node, distance
            end
        end)
    end

    if not best then
        best = { x = x, y = y, kind = kind }
        addNode(mapID, best)
    elseif exact and not best.exact then
        best.x, best.y = x, y
        grids[mapID] = nil
    end

    best.exact = best.exact or exact
    best.itemID = best.itemID or itemID
    best.objectID = best.objectID or objectID
    best.name = best.name or name
    addon.revision = addon.revision + 1
    if not loot then
        best.untapped = (best.gathered or 0) == 0 or nil
        return best
    end

    best.untapped = nil
    best.gathered = (best.gathered or 0) + 1
    best.lastGather = GetServerTime()

    if kind == "MINING" then
        addon.mined[best.id] = best.lastGather
    end

    local bonusDrops, observedPrimary = loot.bonusDrops, loot.observedPrimary

    if bonusDrops then
        includeLegacyLootByPrimary(best)
        best.primaryLootMigrated = true

        recordLootSample(best, bonusDrops)

        if observedPrimary and next(observedPrimary) then
            best.lootByPrimary = best.lootByPrimary or {}

            for primaryID in pairs(observedPrimary) do
                local totals = best.lootByPrimary[primaryID] or {}

                best.lootByPrimary[primaryID] = totals
                recordLootSample(totals, bonusDrops)
            end
        end
    end

    if addon.tracking[kind] and addon.settings.recentMinutes ~= 0 then
        addon.visits[best.id] = best.lastGather
    end

    return best
end
