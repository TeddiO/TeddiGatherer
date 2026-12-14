local addonName, addon = ...
local readable, number = addon.readable, addon.number
local frame = CreateFrame("Frame")
local debugEnabled = false

local function debugLog(format, ...)
    if debugEnabled then
        print("TeddiGatherer debug " .. string.format(format, ...))
    end
end

local spells = {
    [2575] = "MINING", [2576] = "MINING", [3564] = "MINING", [10248] = "MINING",
    [471013] = "MINING",
    [2366] = "HERBALISM", [2368] = "HERBALISM", [3570] = "HERBALISM", [11993] = "HERBALISM",
    [471022] = "HERBALISM",
}

local resources = {
    MINING = {
        [2770] = true, [2771] = true, [2772] = true, [2775] = true, [2776] = true,
        [3340] = true, [3858] = true, [4278] = true, [5833] = true, [7911] = true,
        [10620] = true, [11370] = true, [248815] = true,
    },
    HERBALISM = {
        [765] = true, [785] = true, [2447] = true, [2449] = true, [2450] = true,
        [2453] = true, [3355] = true, [3356] = true, [3357] = true,
        [3358] = true, [3369] = true, [3818] = true, [3819] = true, [3820] = true,
        [3821] = true, [4625] = true, [8831] = true, [8836] = true,
        [8838] = true, [8839] = true, [8845] = true, [8846] = true, [13463] = true,
        [13464] = true, [13465] = true, [13466] = true, [13467] = true, [13468] = true,
    },
}

local anchors = { 2575, 471013, 2366, 471022 }

local function profession(spellID)
    if not number(spellID) then
        return
    end

    if spells[spellID] ~= nil then
        return spells[spellID]
    end

    local name = C_Spell.GetSpellName(spellID)

    if not readable(name) or not name then
        return
    end

    local haveMining, haveHerbalism

    for _, anchor in ipairs(anchors) do
        local anchorName = C_Spell.GetSpellName(anchor)

        if readable(anchorName) and anchorName then
            if name == anchorName then
                spells[spellID] = spells[anchor]
                return spells[anchor]
            end

            if spells[anchor] == "MINING" then
                haveMining = true
            else
                haveHerbalism = true
            end
        end
    end

    if haveMining and haveHerbalism then
        spells[spellID] = false
    end
end

local pending, completed, lastSource, lastMap, lastNode
local enteredWorld

local function inBattleground()
    return select(2, IsInInstance()) == "pvp"
end

local function start(guid, spellID, target)
    if inBattleground() then
        return
    end

    local kind = profession(spellID)

    if not kind then
        return
    end

    local mapID = C_Map.GetBestMapForUnit("player")

    if not number(mapID) or mapID <= 0 then
        return
    end

    local x, y = addon.playerPosition(mapID)

    if x then
        local name = readable(target) and type(target) == "string" and target ~= "" and target or nil
        debugLog("Tracking %s cast (spell %d, map %d).", kind, spellID, mapID)

        return { guid = guid, mapID = mapID, x = x, y = y, at = GetTime(), kind = kind, name = name }
    end
end

local function locateSource(source, mapID, name, playerX, playerY)
    local vignettes = C_VignetteInfo and (source or name) and C_VignetteInfo.GetVignettes()

    if not readable(vignettes) or not vignettes then
        return
    end

    local width, height

    if not source then
        width, height = addon.mapSize(mapID)
        if not width then
            return
        end
    end

    local found, foundGUID

    for _, guid in ipairs(vignettes) do
        local info = readable(guid) and C_VignetteInfo.GetVignetteInfo(guid)

        if readable(info) and info then
            local vignetteName = readable(info.name) and info.name or nil
            local objectGUID = readable(info.objectGUID) and info.objectGUID or nil
            local matches = (source and objectGUID == source) or (width and vignetteName == name)
            local pos = matches and C_VignetteInfo.GetVignettePosition(guid, mapID)

            if readable(pos) and pos and addon.validPosition(pos.x, pos.y) then
                if source then
                    return pos.x, pos.y, vignetteName
                end

                -- A name alone identifies the node only if there's one nearby match.
                local east, south = (pos.x - playerX) * width, (pos.y - playerY) * height

                if east * east + south * south <= 11 * 11 then
                    if found then
                        return
                    end

                    found, foundGUID = pos, objectGUID
                end
            end
        end
    end

    if found then
        return found.x, found.y, name, foundGUID
    end
end

local function gameObjectID(guid)
    if readable(guid) and type(guid) == "string" then
        return tonumber(guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
    end
end

local skillSpells = {
    [2575] = "MINING", [471013] = "MINING",
    [2366] = "HERBALISM", [471022] = "HERBALISM", [170691] = "HERBALISM",
}

local function recordBlockedGather(errorID, message)
    if not addon.active or not number(errorID) or not readable(message) or type(message) ~= "string"
        or not GetGameMessageInfo or not C_TooltipInfo or not C_TooltipInfo.GetWorldCursor or inBattleground() then
        return
    end

    local errorName = GetGameMessageInfo(errorID)

    if not readable(errorName)
        or (errorName ~= "ERR_USE_LOCKED_WITH_SPELL_KNOWN_SI" and errorName ~= "ERR_USE_LOCKED_WITH_SPELL_S") then
        return
    end

    local kind

    for spellID, gatheringKind in pairs(skillSpells) do
        local skill = C_Spell.GetSpellName(spellID)

        if readable(skill) and skill and skill ~= "" and message:find(skill, 1, true) then
            kind = gatheringKind
            break
        end
    end

    if not kind then
        return
    end

    local data = C_TooltipInfo.GetWorldCursor()

    if not readable(data) or not data or not readable(data.type) or data.type ~= Enum.TooltipDataType.Object
        or not readable(data.lines) or not data.lines then
        return
    end

    local title = data.lines[1]
    local name = readable(title) and title and title.leftText

    if not readable(name) or type(name) ~= "string" or name == "" then
        return
    end

    local mapID = C_Map.GetBestMapForUnit("player")

    if not number(mapID) or mapID <= 0 then
        return
    end

    local x, y = addon.playerPosition(mapID)

    if x then
        local objectID = gameObjectID(data.guid)
        local nodeX, nodeY, _, source = locateSource(objectID and data.guid, mapID, name, x, y)

        addon.record(mapID, nodeX or x, nodeY or y, kind, objectID or gameObjectID(source), nodeX ~= nil, name)
        debugLog("Recorded blocked %s attempt at %s on map %d.", kind, name, mapID)
        addon.refreshMaps()
    end
end

local function readSources(source, ...)
    for i = 1, select("#", ...), 2 do
        local guid = select(i, ...)

        if readable(guid) and type(guid) == "string" then
            if not guid:match("^GameObject%-") or (source and source ~= guid) then
                return false
            end

            source = guid
        end
    end

    return source
end

local function commit()
    local cast = pending

    if not cast or not cast.succeeded or not cast.loot then
        return
    end

    pending, completed = nil, cast.guid
    if inBattleground() or GetTime() - cast.at > 7 then
        return
    end

    local mapID = C_Map.GetBestMapForUnit("player")

    if not number(mapID) or mapID ~= cast.mapID then
        return
    end

    local x, y = addon.playerPosition(mapID)

    if not x then
        return
    end

    local width, height = addon.mapSize(mapID)

    if width then
        local east, south = (x - cast.x) * width, (y - cast.y) * height

        if east * east + south * south > 25 * 25 then
            return
        end
    end

    local loot = cast.loot
    local source = loot.source
    local priorNode = source and source == lastSource and mapID == lastMap and lastNode or nil

    lastNode = addon.record(mapID, loot.x or cast.x, loot.y or cast.y, cast.kind,
        gameObjectID(source), loot.x ~= nil, loot.name or cast.name, loot, priorNode)
    lastSource, lastMap = source, mapID

    debugLog("Recorded %s gather on map %d.", cast.kind, mapID)

    addon.refreshMaps()
end

local function loot()
    local cast = pending

    if not cast or GetTime() - cast.at > 7 then
        return
    end

    local count = GetNumLootItems()

    if not number(count) then
        return
    end

    local itemID, source
    local bonusDrops = {}
    local observedPrimary = {}
    local primaryItems = resources[cast.kind]

    for slot = 1, count do
        local slotType = GetLootSlotType(slot)

        if not number(slotType) then
            bonusDrops = nil
        elseif slotType == Enum.LootSlotType.Item then
            source = readSources(source, GetLootSourceInfo(slot))

            if source == false then
                pending = nil

                return
            end

            local link = GetLootSlotLink(slot)
            local id = readable(link) and type(link) == "string" and tonumber(link:match("item:(%d+)"))

            if not id then
                bonusDrops = nil
            elseif primaryItems[id] then
                itemID = id
                observedPrimary[id] = true
            elseif bonusDrops then
                bonusDrops[id] = true
            end
        end
    end

    if not source and not itemID then
        return
    end

    local x, y, name = locateSource(source, cast.mapID)

    cast.loot = {
        source = source,
        itemID = itemID,
        x = x,
        y = y,
        name = name,
        bonusDrops = bonusDrops,
        observedPrimary = observedPrimary,
    }

    commit()
end

local displayToggles = {
    minimap = true,
    world = true,
    continent = true,
    zone = true,
    clusters = true,
    trail = true,
}

local mapFilters = {
    auto = "AUTO",
    all = "ALL",
    mining = "MINING",
    herbalism = "HERBALISM",
}

local zoneStatToggles = {
    stats = { "zoneStats", "zone primary stats" },
    bonus = { "zoneBonusStats", "zone bonus stats" },
}

local function setDisplay(key, label)
    addon.settings[key] = addon.settings[key] == false

    print("TeddiGatherer " .. (label or key) .. (addon.settings[key] and " on" or " off"))
end

local commandHelp = {
    { "/tg all", "Show all gathering pins" },
    { "/tg mining", "Show mining pins only" },
    { "/tg herbalism", "Show herb pins only" },
    { "/tg map auto", "Show learned professions on the world map (default)" },
    { "/tg map all", "Show all gathering pins on the world map" },
    { "/tg map mining", "Show only mining pins on the world map" },
    { "/tg map herbalism", "Show only herb pins on the world map" },
    { "/tg map bonus", "Toggle bonus-drop icons on the continent map" },
    { "/tg map alpha <0–100>", "Set unhighlighted continent icon opacity (default 25%)" },
    { "/tg minimap", "Toggle minimap pins" },
    { "/tg minimap auto", "Show learned professions on the minimap (default)" },
    { "/tg minimap all", "Show all gathering professions on the minimap" },
    { "/tg minimap mining", "Show mining pins on the minimap" },
    { "/tg minimap herbalism", "Show herb pins on the minimap" },
    { "/tg minimap chests", "Toggle chest pins independently of the minimap profession filter" },
    { "/tg world", "Toggle the entire world map overlay" },
    { "/tg continent", "Toggle continent resource icons" },
    { "/tg zone", "Toggle detailed zone gathering pins" },
    { "/tg zone stats", "Toggle primary resource stats on the zone map" },
    { "/tg zone bonus", "Toggle bonus-drop stats on the zone map" },
    { "/tg clusters", "Toggle world map clusters" },
    { "/tg trail", "Toggle breadcrumbs" },
    { "/tg trail <1–30>", "Set breadcrumb duration in minutes" },
    { "/tg opacity <10–100>", "Set pin opacity in percent" },
    { "/tg recent <0–60>", "Set gray pin duration in minutes (0 turns it off)" },
    { "/tg mined <0–60>", "Set amber checkmark duration in minutes (0 turns it off)" },
    { "/tg import", "Import locations from Gatherer" },
    { "/tg status", "Show saved location and visible pin counts" },
    { "/tg debug", "Toggle debug messages for this UI session" },
}

local function command(message)
    local verb, arg = message:lower():match("^%s*(%S*)%s*(.-)%s*$")

    if verb == "status" then
        addon.mapStatus()

        return

    elseif verb == "debug" then
        debugEnabled = not debugEnabled

        print("TeddiGatherer debug " .. (debugEnabled and "on for this UI session" or "off"))

        return

    elseif verb == "import" then
        local added = addon.import(GathererDB)

        print(
            added and ("TeddiGatherer imported " .. added .. " new Gatherer locations.")
                or "Enable Gatherer for this login to import its latest saved locations."
        )

    elseif verb == "trail" and arg ~= "" then
        local minutes = tonumber(arg)

        if not minutes or minutes < 1 or minutes > 30 then
            print("Use /tg trail 1–30 to set how many minutes of breadcrumbs to show.")

            return
        end

        addon.settings.trailMinutes, addon.settings.trail = minutes, true

        print("TeddiGatherer shows the last " .. minutes .. " min of breadcrumbs.")

    elseif verb == "minimap" and arg ~= "" then
        local filter = mapFilters[arg]

        if filter then
            addon.settings.minimapFilter = filter

            print("TeddiGatherer minimap filter set to " .. arg .. ".")
        elseif arg == "chests" then
            addon.settings.minimapTreasure = addon.settings.minimapTreasure == false

            print("TeddiGatherer minimap chests " .. (addon.settings.minimapTreasure and "on" or "off"))
        else
            print("Use /tg minimap with auto, all, mining, herbalism, or chests.")

            return
        end

    elseif verb == "zone" and arg ~= "" then
        local toggle = zoneStatToggles[arg]

        if not toggle then
            print("Use /tg zone for pins, /tg zone stats, or /tg zone bonus.")

            return
        end

        setDisplay(toggle[1], toggle[2])

    elseif displayToggles[verb] then
        setDisplay(verb)

    elseif verb == "map" and arg == "bonus" then
        setDisplay("bonus")

    elseif verb == "map" and (arg == "alpha" or arg:match("^alpha%s")) then
        local percent = tonumber(arg:match("^alpha%s+(.+)$"))

        if not number(percent) or percent < 0 or percent > 100 then
            print("Use /tg map alpha 0–100 to set the opacity of unhighlighted continent icons.")

            return
        end

        addon.settings.continentIdleAlpha = percent / 100

        print(string.format("TeddiGatherer unhighlighted continent icons set to %g%% opacity.", percent))

    elseif verb == "map" then
        local filter = mapFilters[arg]

        if not filter then
            print("Use /tg map with auto, all, mining, herbalism, bonus, or alpha.")

            return
        end

        addon.settings.mapFilter = filter

        print("TeddiGatherer world map filter set to " .. arg .. ".")

    elseif mapFilters[verb] and verb ~= "auto" then
        addon.settings.mapFilter = mapFilters[verb]
        addon.settings.filter = verb ~= "all" and mapFilters[verb] or nil
        addon.settings.minimapFilter = mapFilters[verb]

        print("TeddiGatherer showing " .. verb .. " locations.")

    elseif verb == "opacity"
        and tonumber(arg)
        and tonumber(arg) >= 10
        and tonumber(arg) <= 100
    then
        addon.settings.opacity = tonumber(arg) / 100

        print("TeddiGatherer opacity " .. arg .. "%")

    elseif verb == "recent"
        and tonumber(arg)
        and tonumber(arg) >= 0
        and tonumber(arg) <= 60
    then
        addon.settings.recentMinutes = tonumber(arg)

        print("TeddiGatherer recent passes " .. (tonumber(arg) == 0 and "off" or ("fade for " .. arg .. " min")))

    elseif verb == "mined" then
        local minutes = tonumber(arg)

        if not number(minutes) or minutes < 0 or minutes > 60 then
            print("Use /tg mined 0–60 to set the amber tick duration in minutes. Use 0 to hide it.")

            return
        end

        addon.settings.minedMinutes = minutes

        print("TeddiGatherer mined ticks " .. (minutes == 0 and "off" or ("last " .. minutes .. " min")))

    else
        print("|cffffd080TeddiGatherer commands|r")

        for _, entry in ipairs(commandHelp) do
            print(string.format("|cffffd080%s|r — %s", entry[1], entry[2]))
        end

        return
    end

    addon.revision = addon.revision + 1
    addon.refreshMaps()
end

local function restoreSparkleSettings()
    addon.settings.sparkles = nil
    local previous = addon.settings.sparkleCVars

    if type(previous) ~= "table" then
        addon.settings.sparkleCVars = nil
        return
    end

    if InCombatLockdown() then
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end

    for _, name in ipairs({ "SoftTargetNameplateInteract", "SoftTargetIconGameObject" }) do
        if previous[name] == "0" then
            local current = C_CVar.GetCVar(name)

            if readable(current) and current == "1" then
                pcall(C_CVar.SetCVar, name, "0")
                current = C_CVar.GetCVar(name)
            end

            if readable(current) and current ~= nil and current ~= "1" then
                previous[name] = nil
            end
        end
    end

    addon.settings.sparkleCVars = next(previous) and previous or nil
end

frame:SetScript("OnEvent", function(_, event, unit, a, b, c)
    if event == "ADDON_LOADED" then
        if unit == addonName then
            addon.initialize()
            SLASH_TEDDIGATHERER1 = "/tg"
            SLASH_TEDDIGATHERER2 = "/teddigatherer"
            SlashCmdList.TEDDIGATHERER = command
        elseif unit == "Gatherer" and addon.db then
            addon.import(GathererDB)
            if addon.active then
                addon.refreshMaps()
            end

        elseif unit == "Blizzard_WorldMap" and addon.active then
            addon.attachWorldMap()
        end

    elseif event == "PLAYER_LOGIN" then
        restoreSparkleSettings()
        addon.import(GathererDB)
        addon.active = true
        addon.initializeMaps()

        local version = C_AddOns.GetAddOnMetadata(addonName, "Version")

        print(addonName .. (version and " " .. version or "") .. " loaded.")

    elseif event == "PLAYER_REGEN_ENABLED" then
        frame:UnregisterEvent(event)
        restoreSparkleSettings()

    elseif event == "PLAYER_ENTERING_WORLD" then
        if addon.active then
            enteredWorld = true
            if inBattleground() then
                pending, lastSource, lastMap, lastNode = nil, nil, nil, nil
            end
            addon.refreshRouteTracking(true)
        end

    elseif event == "SHARD_TRANSFER" then
        if enteredWorld and not inBattleground() then
            pending, lastSource, lastMap, lastNode = nil, nil, nil, nil
            addon.refreshLayer()
        end

    elseif event == "MINIMAP_UPDATE_TRACKING" or event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        if addon.active then
            addon.refreshRouteTracking()
        end

    elseif event == "SKILL_LINES_CHANGED" then
        if addon.active then
            local settings = addon.settings
            local mapFilter = settings.mapFilter
            local minimapFilter = settings.minimapFilter or settings.filter
            local autoMap = not mapFilter or mapFilter == "AUTO"
            local autoMinimap = not minimapFilter or minimapFilter == "AUTO"

            if autoMap or autoMinimap then
                addon.refreshMaps()
            end
        end

    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA"
        or (event == "CVAR_UPDATE" and unit == "rotateMinimap") then
        if addon.active then
            addon.refreshMinimap()
        end

    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        if pending then
            debugLog("%s during %s capture.", event, pending.kind)
        end

        loot()

    elseif event == "UI_ERROR_MESSAGE" then
        recordBlockedGather(unit, a)

    elseif readable(unit) and unit == "player" then
        if event == "UNIT_SPELLCAST_SENT" then
            pending = readable(b) and type(b) == "string" and start(b, c, a) or nil
        elseif readable(a) and type(a) == "string" then
            if event == "UNIT_SPELLCAST_SUCCEEDED" and a ~= completed then
                if not pending or pending.guid ~= a then
                    pending = start(a, b)
                end

                if pending then
                    pending.succeeded = true
                    pending.at = GetTime()
                    commit()
                end

            elseif event ~= "UNIT_SPELLCAST_SUCCEEDED" and pending and pending.guid == a then
                pending = nil
            end
        end
    end
end)

for _, event in ipairs({
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS",
    "ZONE_CHANGED_NEW_AREA",
    "CVAR_UPDATE",
    "LOOT_READY",
    "LOOT_OPENED",
    "UI_ERROR_MESSAGE",
    "UNIT_SPELLCAST_SENT",
    "MINIMAP_UPDATE_TRACKING",
    "SKILL_LINES_CHANGED",
    "PLAYER_DEAD",
    "PLAYER_ALIVE",
    "PLAYER_UNGHOST",
    "SHARD_TRANSFER",
}) do
    frame:RegisterEvent(event)
end

for _, event in ipairs({
    "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_INTERRUPTED"
}) do
    frame:RegisterUnitEvent(event, "player")
end
