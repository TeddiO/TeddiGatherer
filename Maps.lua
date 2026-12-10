local _, addon = ...
local number, readable = addon.number, addon.readable
local style = addon.styles
local tracking = addon.tracking
local texturePath = "Interface\\AddOns\\TeddiGatherer\\"
local miniSize = 14

local function visible(kind)
    return not addon.settings.filter or addon.settings.filter == kind
end

local function paint(texture, node, opacity, recent)
    local look = style[node.kind]

    texture:SetTexture(texturePath .. look[2])
    local strength = (node.gathered or 0) > 0 and 1 or 0.72
    local red, green, blue = look[3], look[4], look[5]

    if recent then
        local gray = 0.54

        red, green, blue = gray + red * 0.12, gray + green * 0.12, gray + blue * 0.12
        strength = strength * 0.8
    end

    texture:SetVertexColor(red, green, blue, opacity * strength)
end

local function showMinedMark(pin, parent, mined)
    local mark = pin.minedMark

    if not mark and mined then
        mark = CreateFrame("Frame", nil, parent)
        mark:SetSize(9, 9)
        mark:SetPoint("CENTER", pin, "RIGHT", -1, 0)

        local shortStroke = mark:CreateLine(nil, "OVERLAY")
        local longStroke = mark:CreateLine(nil, "OVERLAY")

        for _, stroke in ipairs({ shortStroke, longStroke }) do
            stroke:SetThickness(1.8)
            stroke:SetColorTexture(1, 0.76, 0.36, 0.92)
        end

        shortStroke:SetStartPoint("CENTER", mark, -3, 0)
        shortStroke:SetEndPoint("CENTER", mark, -1, -2)
        longStroke:SetStartPoint("CENTER", mark, -1, -2)
        longStroke:SetEndPoint("CENTER", mark, 3, 3)
        pin.minedMark = mark
    end

    if mark then
        mark:SetShown(mined)
    end
end

local mini, miniCount, shown = {}, 0, 0
local overlay, ticker, tickerInterval, currentMap, rotate, instance, battleground
local trailActive, cityMap
local lastX, lastY, lastFacing, lastRadius, lastWidth, lastHeight, lastRevision
local cos, sin, pxPerYardX, pxPerYardY
local routeX, routeY, routeSecond, now
local routeHoldMap, routeHoldX, routeHoldY
local passDX, passDY, passLengthSquared = 0, 0, 0
local passRadius = 125
local trail, trailHead, trailTail, trailVersion = {}, 1, 0, 0
local trailX, trailY, trailSecond

local function trailLifetime()
    return (addon.settings.trailMinutes or 7) * 60
end

local function refreshMiniMined(pin)
    local expires = addon.minedUntil(pin.node)
    local mined = expires ~= nil and now < expires

    if pin.minedOnLayer ~= mined then
        pin.minedOnLayer = mined
        showMinedMark(pin, overlay, mined)
    end
end

local function showMini(node, east, north)
    if not visible(node.kind) then
        return
    end

    shown = shown + 1
    local pin = mini[shown]

    if not pin then
        pin = overlay:CreateTexture(nil, "ARTWORK")
        pin:SetSize(miniSize, miniSize)
        mini[shown] = pin
    end

    local recent = addon.recent(node, now)

    if pin.node ~= node or pin.recent ~= recent or lastRevision ~= addon.revision then
        pin.node = node
        pin.recent = recent
        pin:SetDrawLayer("ARTWORK", node.kind == "MINING" and 2 or 1)
        paint(pin, node, addon.settings.opacity or 0.58, recent)
    end

    refreshMiniMined(pin)
    pin:SetPoint("CENTER", overlay, "CENTER", (east * cos - north * sin) * pxPerYardX,
        (east * sin + north * cos) * pxPerYardY)
    pin:Show()
end

local outdoorRadii = { [0] = 233.333, 200, 166.667, 133.333, 100, 66.667 }
local indoorRadii = { [0] = 150, 120, 90, 60, 40, 25 }

local function minimapRadius()
    local radius = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()

    if number(radius) and radius > 0 then
        return radius
    end

    local zoom = Minimap:GetZoom()

    if number(zoom) then
        return (IsIndoors() and indoorRadii or outdoorRadii)[zoom]
    end
end

local function hideMiniPin(pin)
    pin:Hide()
    if pin.minedOnLayer then
        pin.minedOnLayer = false
        pin.minedMark:Hide()
    end
end

local function clearMini()
    for i = 1, miniCount do
        hideMiniPin(mini[i])
    end

    miniCount, lastX = 0, nil
end

local function markPassed(node, east, north)
    if not tracking[node.kind] then
        return
    end

    if passLengthSquared > 0 then
        local along = (east * passDX + north * passDY) / passLengthSquared

        along = math.max(-0.5, math.min(0.5, along))
        east, north = east - along * passDX, north - along * passDY
    end

    if east * east + north * north <= passRadius * passRadius then
        addon.visits[node.id] = now
    end
end

local function routeReadyAfterSwap(x, y, mapWidth, mapHeight)
    if currentMap ~= routeHoldMap then
        return true
    end

    if not routeHoldX then
        routeHoldX, routeHoldY = x, y
    end

    local dx, dy = (x - routeHoldX) * mapWidth, (y - routeHoldY) * mapHeight

    if dx * dx + dy * dy < 8 * 8 then
        return false
    end

    routeHoldMap = nil
    return true
end

local function recordTrail(x, y, mapWidth, mapHeight)
    if not trailActive or (trailSecond and now - trailSecond < 2) or UnitOnTaxi("player") then
        return
    end

    local dx, dy = (x - (trailX or x)) * mapWidth, (y - (trailY or y)) * mapHeight

    if trailX and dx * dx + dy * dy < 22 * 22 then
        return
    end

    local keepFor = trailLifetime()

    while trailHead <= trailTail and now - trail[trailHead].at >= keepFor do
        trail[trailHead] = nil
        trailHead = trailHead + 1
    end

    if trailHead > trailTail then
        trailHead, trailTail = 1, 0
    end

    trailTail = trailTail + 1
    trail[trailTail] = { mapID = currentMap, x = x, y = y, at = now }
    trailX, trailY, trailSecond = x, y, now
    trailVersion = trailVersion + 1
end

local function refreshMiniColors()
    for i = 1, miniCount do
        local pin = mini[i]
        local recent = addon.recent(pin.node, now)

        if pin.recent ~= recent then
            pin.recent = recent
            paint(pin, pin.node, addon.settings.opacity or 0.58, recent)
        end

        refreshMiniMined(pin)
    end
end

local function drawMini()
    local x, y = addon.playerPosition(currentMap)

    if not x then
        routeX, trailX, routeHoldX = nil, nil, nil
        clearMini()
        return
    end

    local mapWidth, mapHeight = addon.mapSize(currentMap)

    if not mapWidth then
        clearMini()
        return
    end

    now = GetServerTime()
    local routeReady = routeReadyAfterSwap(x, y, mapWidth, mapHeight)

    if routeReady then
        recordTrail(x, y, mapWidth, mapHeight)
    end

    local routeChanged = false
    local dx = (x - (routeX or x)) * mapWidth
    local dy = ((routeY or y) - y) * mapHeight
    local stepSquared = dx * dx + dy * dy

    if not routeX or now ~= routeSecond or stepSquared >= 16 then
        if routeReady and (tracking.MINING or tracking.HERBALISM) and addon.settings.recentMinutes ~= 0
            and addon.db.nodes[currentMap] then
            if routeX and now - routeSecond <= 2 and stepSquared <= 100 * 100 then
                passDX, passDY, passLengthSquared = dx, dy, stepSquared
                addon.nearby(currentMap, (x + routeX) * 0.5, (y + routeY) * 0.5, mapWidth, mapHeight,
                    passRadius + math.sqrt(stepSquared) * 0.5, markPassed)
            else
                passLengthSquared = 0
                addon.nearby(currentMap, x, y, mapWidth, mapHeight, passRadius, markPassed)
            end
        end

        routeX, routeY, routeSecond = x, y, now
        routeChanged = true
    end

    if not addon.db.nodes[currentMap] or not overlay:IsVisible() or addon.settings.minimap == false then
        return
    end

    local facing = 0

    if rotate then
        facing = GetPlayerFacing()
    end

    local radius = minimapRadius()
    local width, height = overlay:GetWidth(), overlay:GetHeight()

    if not number(facing) or not radius or width <= 10 or height <= 10 then
        clearMini()
        return
    end

    if x == lastX and y == lastY and facing == lastFacing and radius == lastRadius
        and width == lastWidth and height == lastHeight and lastRevision == addon.revision then
        if routeChanged then
            refreshMiniColors()
        end

        return
    end

    cos, sin = math.cos(facing), math.sin(facing)
    pxPerYardX, pxPerYardY = width / (2 * radius), height / (2 * radius)
    shown = 0
    local inset = (miniSize / 2 + 1) / math.min(pxPerYardX, pxPerYardY)

    if radius > inset then
        addon.nearby(currentMap, x, y, mapWidth, mapHeight, radius - inset, showMini)
    end

    for i = shown + 1, miniCount do
        hideMiniPin(mini[i])
    end

    miniCount = shown
    lastX, lastY, lastFacing, lastRadius, lastWidth, lastHeight, lastRevision =
        x, y, facing, radius, width, height, addon.revision
end

local provider
local worldPins, activeWorld = {}, 0
local worldTicker, worldInterval, worldOverlay, zoomTimer, minedTimer
local worldEntries, worldRects, worldWidth, worldHeight, worldScale
local breadcrumbs, activeBreadcrumbs = {}, 0
local lastTrailVersion, lastTrailMinute, nextTrailExpiry

local function nodeName(node)
    local itemName = node.itemID and C_Item.GetItemNameByID(node.itemID)

    if not readable(itemName) then
        itemName = nil
    end

    return node.name or itemName or (node.material and node.material:gsub("_", " ")) or style[node.kind][1]
end

local function tooltip(pin)
    local node = pin.node
    local minedCount = pin.minedCount or 0

    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    local members = pin.group.members

    if #members > 1 then
        GameTooltip:SetText(string.format("%d %s locations", #members, style[node.kind][1]:lower()))
        for i = 1, math.min(#members, 5) do
            GameTooltip:AddLine(nodeName(members[i].node), 0.8, 0.8, 0.8)
        end

        if #members > 5 then
            GameTooltip:AddLine(string.format("+%d more", #members - 5), 0.7, 0.7, 0.7)
        end

        if minedCount > 0 then
            GameTooltip:AddLine(string.format("Recently mined on this layer: %d of %d", minedCount, #members), 0.95, 0.73, 0.38)
        end

        GameTooltip:AddLine("Zoom in to separate nearby pins.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
        return
    end

    GameTooltip:SetText(nodeName(node))
    local count = node.gathered or 0

    GameTooltip:AddLine(count > 0 and string.format("Recorded gathers: %d", count) or "Recorded sighting", 0.8, 0.8, 0.8)

    if minedCount > 0 then
        GameTooltip:AddLine("Recently mined on this layer", 0.95, 0.73, 0.38)
    elseif addon.recent(node, GetServerTime()) then
        GameTooltip:AddLine("Recently passed", 0.7, 0.7, 0.7)
    end

    GameTooltip:AddLine(string.format("%.1f, %.1f", node.x * 100, node.y * 100), 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function hideTooltip(pin)
    if GameTooltip:IsOwned(pin) then
        GameTooltip:Hide()
    end
end

local function resizeWorld(scale)
    for i = 1, activeWorld do
        local pin = worldPins[i]

        pin:SetSize(pin.size / scale, pin.size / scale)
        if pin.badge:IsShown() then
            pin.badge:SetScale(1 / scale)
        end

        if pin.minedMark and pin.minedMark:IsShown() then
            pin.minedMark:SetScale(1 / scale)
        end
    end

    for i = 1, activeBreadcrumbs do
        breadcrumbs[i]:SetSize(3.5 / scale, 3.5 / scale)
    end
end

local function groupRecent(group, timestamp)
    for _, entry in ipairs(group.members) do
        if not addon.recent(entry.node, timestamp) then
            return false
        end
    end

    return true
end

local function groupsAtScale(scale)
    local groups, cells = {}, {}
    local radius = 15
    local cellStride = math.ceil(worldWidth * scale / radius) + 3

    for _, entry in ipairs(worldEntries) do
        local sx, sy = entry.x * worldWidth * scale, entry.y * worldHeight * scale
        local col, row = math.floor(sx / radius), math.floor(sy / radius)
        local group, closest = nil, radius * radius

        if addon.settings.clusters ~= false then
            for dy = -1, 1 do
                for dx = -1, 1 do
                    local bucket = cells[(row + dy) * cellStride + col + dx]

                    if bucket then
                        for _, candidate in ipairs(bucket) do
                            if candidate.kind == entry.node.kind then
                                local east, south = sx - candidate.sx, sy - candidate.sy
                                local distance = east * east + south * south

                                if distance < closest then
                                    group, closest = candidate, distance
                                end
                            end
                        end
                    end
                end
            end
        end

        if group then
            group.members[#group.members + 1] = entry
            group.sumX, group.sumY = group.sumX + entry.x, group.sumY + entry.y
        else
            group = { kind = entry.node.kind, sx = sx, sy = sy, sumX = entry.x, sumY = entry.y, members = { entry } }
            groups[#groups + 1] = group
            local key = row * cellStride + col

            cells[key] = cells[key] or {}
            cells[key][#cells[key] + 1] = group
        end
    end

    return groups
end

local function paintWorld(pin, timestamp)
    pin.recent = groupRecent(pin.group, timestamp)
    paint(pin.texture, pin.node, math.min(1, (addon.settings.opacity or 0.58) + 0.14), pin.recent)
    pin.badge:SetAlpha(pin.recent and 0.6 or 0.9)
end

local function refreshWorldMined(timestamp)
    local nextExpiry

    for i = 1, activeWorld do
        local pin = worldPins[i]
        local members = pin.group.members
        local minedCount = 0

        for _, member in ipairs(members) do
            local expiry = addon.minedUntil(member.node)

            if expiry and timestamp < expiry then
                minedCount = minedCount + 1
                nextExpiry = math.min(nextExpiry or expiry, expiry)
            end
        end

        showMinedMark(pin, pin, minedCount == #members)
        if pin.minedCount ~= minedCount then
            pin.minedCount = minedCount
            if GameTooltip:IsOwned(pin) then
                tooltip(pin)
            end
        end
    end

    if minedTimer then
        minedTimer:Cancel()
        minedTimer = nil
    end

    if nextExpiry then
        minedTimer = C_Timer.NewTimer(math.ceil(nextExpiry - timestamp), function()
            minedTimer = nil
            refreshWorldMined(GetServerTime())
        end)
    end
end

local function layoutWorldPins(scale)
    local timestamp = GetServerTime()
    local groups = groupsAtScale(scale)

    for i, group in ipairs(groups) do
        local pin = worldPins[i]

        if not pin then
            pin = CreateFrame("Frame", nil, worldOverlay)
            pin:EnableMouseMotion(true)
            pin:SetScript("OnEnter", tooltip)
            pin:SetScript("OnLeave", hideTooltip)
            pin.texture = pin:CreateTexture(nil, "ARTWORK")
            pin.texture:SetAllPoints()
            pin.badge = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            pin.badge:SetPoint("BOTTOMLEFT", pin, "CENTER", 3, 1)
            pin.badge:SetTextColor(0.95, 0.95, 0.95)
            worldPins[i] = pin
        end

        hideTooltip(pin)
        local entry, count = group.members[1], #group.members

        pin.node, pin.group, pin.size = entry.node, group, count > 1 and 17 or entry.size
        pin:SetFrameLevel(worldOverlay:GetFrameLevel() + (pin.node.kind == "MINING" and 2 or 1))
        pin:SetPoint("CENTER", worldOverlay, "TOPLEFT", group.sumX * worldWidth / count, -group.sumY * worldHeight / count)
        if count > 1 then
            pin.badge:SetText(tostring(count))
        end

        pin.badge:SetShown(count > 1)
        paintWorld(pin, timestamp)
        pin:Show()
    end

    for i = #groups + 1, activeWorld do
        hideTooltip(worldPins[i])
        worldPins[i]:Hide()
    end

    activeWorld = #groups
    refreshWorldMined(timestamp)
    resizeWorld(scale)
end

local function refreshBreadcrumbs(timestamp, scale)
    local minute = math.floor(timestamp / 30)

    if lastTrailVersion == trailVersion and lastTrailMinute == minute
        and (not nextTrailExpiry or timestamp < nextTrailExpiry) then
        return
    end

    lastTrailVersion, lastTrailMinute = trailVersion, minute
    nextTrailExpiry = nil
    local used = 0
    local keepFor = trailLifetime()

    if addon.settings.trail ~= false and not instance then
        for i = trailHead, trailTail do
            local point = trail[i]
            local rect = worldRects[point.mapID]
            local age = timestamp - point.at

            if rect and age < keepFor then
                nextTrailExpiry = nextTrailExpiry or (point.at + keepFor)
                used = used + 1
                local dot = breadcrumbs[used]

                if not dot then
                    dot = worldOverlay:CreateTexture(nil, "OVERLAY")
                    breadcrumbs[used] = dot
                end

                dot:SetSize(3.5 / scale, 3.5 / scale)
                dot:SetPoint("CENTER", worldOverlay, "TOPLEFT",
                    (rect[1] + point.x * rect[3]) * worldWidth, -(rect[2] + point.y * rect[4]) * worldHeight)
                dot:SetColorTexture(0.46, 0.78, 0.92, 0.24 + 0.48 * (1 - age / keepFor))
                dot:Show()
            end
        end
    end

    for i = used + 1, activeBreadcrumbs do
        breadcrumbs[i]:Hide()
    end

    activeBreadcrumbs = used
end

local function refreshWorldColors(timestamp)
    for i = 1, activeWorld do
        local pin = worldPins[i]

        if pin.recent ~= groupRecent(pin.group, timestamp) then
            paintWorld(pin, timestamp)
        end
    end
end

local function updateWorld()
    local timestamp = GetServerTime()

    if (tracking.MINING or tracking.HERBALISM) and addon.settings.recentMinutes ~= 0 then
        refreshWorldColors(timestamp)
    end

    refreshBreadcrumbs(timestamp, worldScale)
    if worldInterval == 5 and activeBreadcrumbs == 0 then
        worldTicker:Cancel()
        worldTicker, worldInterval = nil, nil
    end
end

local function refreshWorldTicker()
    local interval
    local refreshPins = (tracking.MINING or tracking.HERBALISM) and activeWorld > 0 and addon.settings.recentMinutes ~= 0

    if trailActive or refreshPins then
        interval = instance and 3 or 1
    elseif activeBreadcrumbs > 0 then
        interval = 5
    end

    if worldTicker and interval ~= worldInterval then
        worldTicker:Cancel()
        worldTicker = nil
    end

    if interval and not worldTicker then
        worldTicker = C_Timer.NewTicker(interval, updateWorld)
    end

    worldInterval = interval
end

-- Forever's capital maps can lack the IsCityMap flag.
local capitalMaps = {
    [1453] = true, -- Stormwind City
    [1454] = true, -- Orgrimmar
    [1455] = true, -- Ironforge
    [1456] = true, -- Thunder Bluff
    [1457] = true, -- Darnassus
    [1458] = true, -- Undercity
}

local function isCityMap(mapID)
    while number(mapID) and mapID > 0 do
        if capitalMaps[mapID] or C_Map.IsCityMap(mapID) then
            return true
        end

        local info = C_Map.GetMapInfo(mapID)
        mapID = info and info.parentMapID
    end

    return false
end

function addon.refreshMinimap()
    local _, instanceType = IsInInstance()

    instance = instanceType == "party" or instanceType == "raid"
    battleground = instanceType == "pvp"
    local mapID = not battleground and C_Map.GetBestMapForUnit("player")

    if not number(mapID) or mapID <= 0 then
        mapID = nil
    end

    if mapID ~= currentMap then
        clearMini()
        cityMap = isCityMap(mapID)
        routeX, trailX, trailSecond = nil, nil, nil
        if mapID and routeHoldMap ~= mapID then
            routeHoldMap = nil
        end
    end

    currentMap = mapID
    local rotation = C_CVar.GetCVar("rotateMinimap")

    rotate = readable(rotation) and rotation == "1"
    local haveNodes = currentMap and addon.db.nodes[currentMap]
    local display = haveNodes and addon.settings.minimap ~= false and overlay:IsVisible()
    local trackingActive = tracking.MINING or tracking.HERBALISM
    local wasTrailActive = trailActive
    trailActive = currentMap ~= nil and trackingActive and not instance and not cityMap
        and addon.settings.trail ~= false
    local routeActive = trailActive or (trackingActive and haveNodes and addon.settings.recentMinutes ~= 0)
    local active = currentMap and (display or routeActive)
    local interval = active and (instance and 1 or (display and 0.05 or 0.2)) or nil

    if ticker and tickerInterval ~= interval then
        ticker:Cancel()
        ticker = nil
    end

    if not display or not active then
        clearMini()
    end

    if active then
        if not ticker then
            ticker = C_Timer.NewTicker(interval, drawMini)
            tickerInterval = interval
        end

        drawMini()
    end

    if wasTrailActive ~= trailActive and worldEntries then
        refreshWorldTicker()
    end
end

function addon.attachWorldMap()
    if provider or not WorldMapFrame or not MapCanvasDataProviderMixin then
        return
    end

    local canvas = WorldMapFrame.ScrollContainer.Child

    worldOverlay = CreateFrame("Frame", nil, canvas)
    worldOverlay:SetAllPoints(canvas)
    worldOverlay:SetFrameStrata("HIGH")
    worldOverlay:SetFrameLevel(canvas:GetFrameLevel() + 50)
    provider = CreateFromMixins(MapCanvasDataProviderMixin)

    function provider:RemoveAllData()
        if worldTicker then
            worldTicker:Cancel()
            worldTicker = nil
        end

        if zoomTimer then
            zoomTimer:Cancel()
            zoomTimer = nil
        end

        if minedTimer then
            minedTimer:Cancel()
            minedTimer = nil
        end

        for i = 1, activeWorld do
            local pin = worldPins[i]

            hideTooltip(pin)
            pin:Hide()
        end

        for i = 1, activeBreadcrumbs do
            breadcrumbs[i]:Hide()
        end

        activeWorld = 0
        activeBreadcrumbs = 0
        worldEntries = nil
        lastTrailVersion = nil
    end

    function provider:RefreshAllData()
        self:RemoveAllData()
        local map = self:GetMap()

        if battleground or not map:IsShown() or addon.settings.world == false then
            return
        end

        local mapID = map:GetMapID()

        if not number(mapID) then
            return
        end

        worldWidth, worldHeight = canvas:GetSize()
        if worldWidth <= 0 or worldHeight <= 0 then
            return
        end

        worldScale = map:GetCanvasScale()
        if not number(worldScale) or worldScale <= 0 then
            worldScale = 1
        end

        worldEntries, worldRects = {}, {}
        local function addPins(nodes, left, top, spanX, spanY, size)
            if not nodes then
                return
            end

            for _, node in ipairs(nodes) do
                if visible(node.kind) then
                    worldEntries[#worldEntries + 1] = {
                        node = node, x = left + node.x * spanX, y = top + node.y * spanY, size = size,
                    }
                end
            end
        end

        worldRects[mapID] = { 0, 0, 1, 1 }
        addPins(addon.db.nodes[mapID], 0, 0, 1, 1, 15)
        local info = C_Map.GetMapInfo(mapID)

        if info and info.mapType == Enum.UIMapType.Continent then
            for _, child in ipairs(C_Map.GetMapChildrenInfo(mapID, Enum.UIMapType.Zone, false) or {}) do
                local left, right, top, bottom = C_Map.GetMapRectOnMap(child.mapID, mapID)

                if number(left) and number(right) and number(top) and number(bottom) and right > left and bottom > top then
                    worldRects[child.mapID] = { left, top, right - left, bottom - top }
                    addPins(addon.db.nodes[child.mapID], left, top, right - left, bottom - top, 8)
                end
            end
        end

        layoutWorldPins(worldScale)
        refreshBreadcrumbs(GetServerTime(), worldScale)
        refreshWorldTicker()
    end

    function provider:OnCanvasScaleChanged()
        if not worldEntries then
            return
        end

        local scale = self:GetMap():GetCanvasScale()

        if not number(scale) or scale <= 0 or scale == worldScale then
            return
        end

        worldScale = scale
        resizeWorld(scale)
        if addon.settings.clusters ~= false and #worldEntries > 1 then
            if zoomTimer then
                zoomTimer:Cancel()
            end

            zoomTimer = C_Timer.NewTimer(0.15, function()
                zoomTimer = nil
                if worldEntries then
                    layoutWorldPins(worldScale)
                end
            end)
        end
    end

    provider.OnCanvasSizeChanged = provider.RefreshAllData
    provider.OnHide = provider.RemoveAllData
    WorldMapFrame:AddDataProvider(provider)
    WorldMapFrame:HookScript("OnShow", function() provider:RefreshAllData() end)
    if WorldMapFrame:IsShown() then
        provider:RefreshAllData()
    end
end

function addon.refreshMaps()
    addon.refreshMinimap()
    if provider and WorldMapFrame:IsShown() then
        provider:RefreshAllData()
    end
end

function addon.refreshLayer()
    local mapID = C_Map.GetBestMapForUnit("player")
    local mapReady = number(mapID) and mapID > 0

    if not mapReady then
        mapID = currentMap
    end

    if mapID then
        for _, node in ipairs(addon.db.nodes[mapID] or {}) do
            addon.visits[node.id] = nil
        end
    end

    -- Wait for movement before drawing the new layer's route.
    routeHoldMap, routeHoldX, routeHoldY = mapID, nil, nil
    addon.mined = {}
    trail, trailHead, trailTail = {}, 1, 0
    trailVersion = trailVersion + 1
    trailX, trailY, trailSecond = nil, nil, nil
    routeX, lastX = nil, nil
    addon.refreshMaps()
    if not mapReady then
        C_Timer.After(0, addon.refreshMaps)
    end
end

function addon.refreshRouteTracking(enteringWorld)
    local changed = addon.readTracking()

    if not changed and not enteringWorld then
        return
    end

    routeX, lastX = nil, nil
    if enteringWorld then
        addon.refreshMaps()
        return
    end

    addon.refreshMinimap()
    if worldEntries then
        refreshWorldColors(GetServerTime())
        refreshWorldTicker()
    end
end

function addon.mapStatus()
    local total, recent = 0, 0

    for _, nodes in pairs(addon.db.nodes) do
        total = total + #nodes
    end

    local nearbyMap = currentMap and addon.db.nodes[currentMap]

    if nearbyMap then
        local timestamp = GetServerTime()

        for _, node in ipairs(nearbyMap) do
            if addon.recent(node, timestamp) then
                recent = recent + 1
            end
        end
    end

    local worldMapID = WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame:GetMapID()

    print(string.format("TeddiGatherer has %d locations. Player map %s has %d, with %d recently passed. Minimap shows %d. World map %s shows %d pins and %d breadcrumbs.",
        total, tostring(currentMap or "unknown"), nearbyMap and #nearbyMap or 0, recent, miniCount,
        tostring(worldMapID or "closed"), activeWorld, activeBreadcrumbs))
end

function addon.initializeMaps()
    addon.readTracking()
    overlay = CreateFrame("Frame", nil, Minimap)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(Minimap:GetFrameLevel() + 10)
    overlay:SetScript("OnShow", addon.refreshMinimap)
    overlay:SetScript("OnHide", addon.refreshMinimap)
    addon.refreshMinimap()
    addon.attachWorldMap()
end
