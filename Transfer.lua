local addonName, addon = ...
local number = addon.number
local version = C_AddOns.GetAddOnMetadata(addonName, "Version") or ""
local formatMajor, formatMinor = version:match("^(%d+)%.(%d+)%.%d+$")
local prefix = "TG" .. version .. ":"
local maxText = 8 * 1024 * 1024
local maxData = 32 * 1024 * 1024
local maxNodes = 100000
local maxInteger = 2147483647

local function integer(value, minimum, maximum)
    return number(value) and value >= minimum and value <= maximum and value == math.floor(value)
end

local function safeString(value)
    return type(value) == "string" and #value > 0 and #value <= 256 and not value:find("[%c|]")
end

local function copyCounts(source)
    if source == nil then
        return
    end

    if type(source) ~= "table" then
        return false
    end

    local counts, entries = {}, 0

    for id, count in pairs(source) do
        entries = entries + 1
        if entries > 256 or not integer(id, 1, maxInteger) or not integer(count, 0, maxInteger) then
            return false
        end

        counts[id] = count
    end

    return next(counts) and counts or nil
end

local function copyStatistics(source, node)
    for _, field in ipairs({ "gathered", "lootSamples", "lastGather" }) do
        local value = source[field]

        if value ~= nil then
            if not integer(value, 0, field == "lastGather" and 4102444800 or maxInteger) then
                return false
            end

            if value > 0 then
                node[field] = value
            end
        end
    end

    node.bonusDrops = copyCounts(source.bonusDrops)
    if node.bonusDrops == false then
        return false
    end

    if source.lootByPrimary ~= nil then
        if type(source.lootByPrimary) ~= "table" then
            return false
        end

        local byPrimary, entries = {}, 0

        for id, sample in pairs(source.lootByPrimary) do
            entries = entries + 1
            if entries > 256 or not integer(id, 1, maxInteger) or type(sample) ~= "table"
                or not integer(sample.lootSamples, 0, maxInteger) then
                return false
            end

            local drops = copyCounts(sample.bonusDrops)
            if drops == false then
                return false
            end

            byPrimary[id] = { lootSamples = sample.lootSamples, bonusDrops = drops }
        end

        node.lootByPrimary = next(byPrimary) and byPrimary or nil
    end

    return true
end

local function copyLocation(source, statistics)
    if type(source) ~= "table" or type(source.kind) ~= "string" or not addon.styles[source.kind]
        or not addon.validPosition(source.x, source.y) then
        return
    end

    local node = { x = source.x, y = source.y, kind = source.kind }

    for _, field in ipairs({ "objectID", "itemID" }) do
        if source[field] ~= nil then
            if not integer(source[field], 1, maxInteger) then
                return
            end

            node[field] = source[field]
        end
    end

    for _, field in ipairs({ "name", "material" }) do
        if source[field] ~= nil then
            if not safeString(source[field]) then
                return
            end

            node[field] = source[field]
        end
    end

    if source.exact ~= nil and type(source.exact) ~= "boolean" then
        return
    end

    node.exact = source.exact or nil

    if not statistics or copyStatistics(source, node) then
        return node
    end
end

function addon.exportLocations(selected, statistics)
    if not formatMajor then
        return nil, "Invalid TeddiGatherer addon version."
    end

    local payload = { nodes = {}, statistics = statistics == true }
    local count = 0

    for mapID, nodes in pairs(addon.db.nodes) do
        if not selected or selected[mapID] then
            local locations = {}

            for _, source in ipairs(nodes) do
                local node = copyLocation(source, payload.statistics)
                if not node or not integer(mapID, 1, maxInteger) then
                    return nil, "Invalid saved location on map " .. tostring(mapID) .. "."
                end

                count = count + 1
                if count > maxNodes then
                    return nil, "Too many locations. Select fewer regions."
                end

                locations[#locations + 1] = node
            end

            if #locations > 0 then
                payload.nodes[mapID] = locations
            end
        end
    end

    if count == 0 then
        return nil, "No locations selected."
    end

    local ok, encoded = pcall(function()
        local data = C_EncodingUtil.SerializeCBOR(payload)
        if #data > maxData then
            return
        end

        return prefix .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(data, Enum.CompressionMethod.Zlib))
    end)

    if not ok then
        return nil, "Could not encode the export."
    elseif not encoded or #encoded > maxText then
        return nil, "Export is too large. Select fewer regions."
    end

    return encoded, count
end

function addon.decodeLocations(text)
    if type(text) ~= "string" or #text > maxText then
        return nil, "Import is too large."
    end

    text = text:gsub("%s", "")
    local major, minor, patch, dataStart = text:match("^TG(%d+)%.(%d+)%.(%d+):()")
    if not major or major ~= formatMajor or tonumber(minor) > tonumber(formatMinor)
        or minor:match("^0%d") or patch:match("^0%d") then
        return nil, "Invalid or unsupported TeddiGatherer export version."
    end

    local ok, payload = pcall(function()
        local compressed = C_EncodingUtil.DecodeBase64(text:sub(dataStart))
        local data = C_EncodingUtil.DecompressString(compressed, Enum.CompressionMethod.Zlib)
        if #data > maxData then
            return
        end

        return C_EncodingUtil.DeserializeCBOR(data)
    end)

    if not ok or type(payload) ~= "table" or type(payload.nodes) ~= "table" or type(payload.statistics) ~= "boolean" then
        return nil, "Invalid or damaged export data."
    end

    local maps, count, mapCount = {}, 0, 0

    for mapID, nodes in pairs(payload.nodes) do
        mapCount = mapCount + 1
        if mapCount > maxNodes or not integer(mapID, 1, maxInteger) or type(nodes) ~= "table" then
            return nil, "Invalid map in export."
        end

        local locations, entries = {}, 0

        for index, source in pairs(nodes) do
            if not integer(index, 1, #nodes) then
                return nil, "Invalid location list in export."
            end

            count, entries = count + 1, entries + 1
            if count > maxNodes then
                return nil, "Too many locations in export."
            end

            local node = copyLocation(source, payload.statistics)
            if not node then
                return nil, "Invalid location on map " .. mapID .. "."
            end

            locations[index] = node
        end

        if entries ~= #nodes or entries == 0 then
            return nil, "Invalid or empty location list in export."
        end

        maps[mapID] = locations
    end

    if count == 0 then
        return nil, "No locations in export."
    end

    return { nodes = maps, statistics = payload.statistics }
end

local function regions()
    local groups, byContinent = {}, {}

    for mapID, nodes in pairs(addon.db.nodes) do
        if #nodes > 0 then
            local info = C_Map.GetMapInfo(mapID)
            local name = info and info.name or "Map " .. mapID
            local continent, seen = info, {}

            while continent and continent.mapType ~= Enum.UIMapType.Continent do
                local parent = continent.parentMapID
                if not parent or parent == 0 or seen[parent] then
                    continent = nil
                else
                    seen[parent] = true
                    continent = C_Map.GetMapInfo(parent)
                end
            end

            local id = continent and continent.mapID or 0
            local group = byContinent[id]

            if not group then
                group = { name = continent and continent.name or "Other regions", zones = {} }
                groups[#groups + 1], byContinent[id] = group, group
            end

            group.zones[#group.zones + 1] = { id = mapID, name = name, count = #nodes }
        end
    end

    table.sort(groups, function(a, b) return a.name < b.name end)
    for _, group in ipairs(groups) do
        table.sort(group.zones, function(a, b)
            return a.name == b.name and a.id < b.id or a.name < b.name
        end)
    end

    return groups
end

local window, groups, selected
local scopeRows = {}

local function makeButton(parent, label, width)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetText(label)
    return button
end

local function makeCheckbox(parent)
    local button = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    button:SetSize(24, 24)
    button.text = button:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    button.text:SetPoint("LEFT", button, "RIGHT", 2, 0)
    return button
end

local function updateScope()
    local count, total = 0, 0

    for _, group in ipairs(groups) do
        local checked = 0

        for _, zone in ipairs(group.zones) do
            local enabled = selected[zone.id] == true

            zone.row:SetChecked(enabled)
            if enabled then
                count, checked = count + zone.count, checked + 1
            end

            total = total + zone.count
        end

        group.row:SetChecked(checked == #group.zones)
        group.row.text:SetText(string.format("%s (%d/%d zones)", group.name, checked, #group.zones))
    end

    window.status:SetText(string.format("%d of %d locations selected.", count, total))
    window.action:SetEnabled(count > 0)
end

local function selectAll(enabled)
    for _, group in ipairs(groups) do
        for _, zone in ipairs(group.zones) do
            selected[zone.id] = enabled
        end
    end

    updateScope()
end

local function buildScope()
    groups, selected = regions(), {}
    local index = 0

    local function row(indent, label, onClick)
        index = index + 1
        local check = scopeRows[index]

        if not check then
            check = makeCheckbox(window.scopeContent)
            scopeRows[index] = check
        end

        check:ClearAllPoints()
        check:SetPoint("TOPLEFT", window.scopeContent, "TOPLEFT", indent, -(index - 1) * 25)
        check:SetHitRectInsets(0, -(448 - indent), 0, 0)
        check.text:SetText(label)
        check:SetScript("OnClick", onClick)
        check:Show()
        return check
    end

    for _, group in ipairs(groups) do
        group.row = row(0, group.name, function(button)
            for _, zone in ipairs(group.zones) do
                selected[zone.id] = button:GetChecked() == true
            end

            updateScope()
        end)

        for _, zone in ipairs(group.zones) do
            zone.row = row(24, string.format("%s (%d)", zone.name, zone.count), function(button)
                selected[zone.id] = button:GetChecked() == true
                updateScope()
            end)
        end
    end

    for i = index + 1, #scopeRows do
        scopeRows[i]:Hide()
    end

    window.scopeContent:SetHeight(math.max(1, index * 25))
    window.scope:SetVerticalScroll(0)
    selectAll(true)
end

local function setMode(mode)
    window.mode, window.plan = mode, nil
    local scope = mode == "scope"
    local importing = mode == "import"

    window.title:SetText(importing and "TeddiGatherer - Import" or "TeddiGatherer - Export")
    window.scope:SetShown(scope)
    window.all:SetShown(scope)
    window.none:SetShown(scope)
    window.textScroll:SetShown(not scope)
    window.statistics:SetShown(scope or importing)
    window.edit:ClearFocus()
    window.action:SetEnabled(true)
    window.action:SetText(scope and "Export" or importing and "Preview" or "Close")
    window.back:SetText(mode == "output" and "Back" or "Cancel")
    window.instructions:SetText(scope and "Select the regions to export." or importing
        and "Paste a TeddiGatherer export string to preview changes." or "Copy the export string with Ctrl+C.")
    window.status:SetText("")
end

local function resetPreview()
    if window.mode == "import" then
        window.plan = nil
        window.action:SetText("Preview")
        window.status:SetText("")
    end
end

local function previewImport()
    local payload, err = addon.decodeLocations(window.edit:GetText())
    if not payload then
        window.status:SetText(err)
        return
    end

    local statistics = payload.statistics and window.statistics:GetChecked() == true
    local plan = addon.planImport(payload.nodes, statistics)

    window.plan = plan
    window.edit:ClearFocus()
    window.action:SetText("Import")
    local message = string.format("%d new, %d to update, %d duplicate entries.", plan.added, plan.updated, plan.duplicates)

    if statistics then
        message = message .. " Existing gathering counts will be retained."
    elseif payload.statistics then
        message = message .. " Statistics excluded."
    end

    window.status:SetText(message)
end

local function createWindow()
    window = CreateFrame("Frame", "TeddiGathererTransferFrame", UIParent, "BasicFrameTemplateWithInset")
    window:SetSize(560, 500)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetScript("OnHide", function()
        window.plan = nil
        window.edit:ClearFocus()
        window.edit:SetText("")
    end)
    UISpecialFrames[#UISpecialFrames + 1] = window:GetName()

    window.title = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    window.title:SetPoint("TOP", 0, -6)
    window.instructions = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    window.instructions:SetPoint("TOPLEFT", 18, -34)
    window.instructions:SetWidth(520)
    window.instructions:SetJustifyH("LEFT")

    window.all = makeButton(window, "Select all", 100)
    window.all:SetPoint("TOPLEFT", 18, -55)
    window.all:SetScript("OnClick", function() selectAll(true) end)
    window.none = makeButton(window, "Select none", 100)
    window.none:SetPoint("LEFT", window.all, "RIGHT", 8, 0)
    window.none:SetScript("OnClick", function() selectAll(false) end)

    window.scope = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
    window.scope:SetPoint("TOPLEFT", 18, -87)
    window.scope:SetPoint("BOTTOMRIGHT", -36, 110)
    window.scopeContent = CreateFrame("Frame", nil, window.scope)
    window.scopeContent:SetSize(500, 1)
    window.scope:SetScrollChild(window.scopeContent)

    window.textScroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
    window.textScroll:SetPoint("TOPLEFT", 18, -62)
    window.textScroll:SetPoint("BOTTOMRIGHT", -36, 110)
    window.edit = CreateFrame("EditBox", nil, window.textScroll)
    window.edit:SetSize(506, 328)
    window.edit:SetFontObject(ChatFontNormal)
    window.edit:SetMultiLine(true)
    window.edit:SetAutoFocus(false)
    window.edit:SetMaxLetters(maxText)
    window.edit:SetCountInvisibleLetters(false)
    window.edit:EnableMouse(true)
    window.edit:SetScript("OnEscapePressed", window.edit.ClearFocus)
    window.edit:SetScript("OnTextChanged", function(_, userInput)
        if userInput then
            resetPreview()
        end
    end)
    window.edit:SetScript("OnCursorChanged", function(_, _, y, _, height)
        local scroll = window.textScroll
        local offset = scroll:GetVerticalScroll()

        if -y < offset then
            scroll:SetVerticalScroll(-y)
        elseif -y + height > offset + scroll:GetHeight() then
            scroll:SetVerticalScroll(-y + height - scroll:GetHeight())
        end
    end)
    window.textScroll:SetScrollChild(window.edit)

    window.statistics = makeCheckbox(window)
    window.statistics:SetPoint("BOTTOMLEFT", 18, 80)
    window.statistics.text:SetText("Include gathering statistics (counts, timestamps and loot samples)")
    window.statistics:SetHitRectInsets(0, -430, 0, 0)
    window.statistics:SetScript("OnClick", resetPreview)

    window.status = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    window.status:SetPoint("BOTTOMLEFT", 18, 46)
    window.status:SetSize(522, 30)
    window.status:SetJustifyH("LEFT")
    window.status:SetJustifyV("MIDDLE")

    window.back = makeButton(window, "Cancel", 96)
    window.back:SetPoint("BOTTOMLEFT", 18, 15)
    window.back:SetScript("OnClick", function()
        if window.mode == "output" then
            setMode("scope")
            window.edit:SetText("")
            updateScope()
        else
            window:Hide()
        end
    end)

    window.action = makeButton(window, "Export", 110)
    window.action:SetPoint("BOTTOMRIGHT", -18, 15)
    window.action:SetScript("OnClick", function()
        if window.mode == "scope" then
            local encoded, result = addon.exportLocations(selected, window.statistics:GetChecked() == true)
            if not encoded then
                window.status:SetText(result)
                return
            end

            setMode("output")
            window.edit:SetText(encoded)
            window.edit:SetFocus()
            window.edit:HighlightText()
            window.status:SetText(string.format("Exported %d locations%s.", result,
                window.statistics:GetChecked() and " with statistics" or ""))
        elseif window.mode == "output" then
            window:Hide()
        elseif not window.plan then
            previewImport()
        else
            local plan = window.plan
            if not addon.applyImport(plan) then
                resetPreview()
                previewImport()
                return
            end

            local message = string.format("Imported %d new locations, updated %d, skipped %d duplicates.",
                plan.added, plan.updated, plan.duplicates)

            resetPreview()
            window.edit:SetText("")
            window.status:SetText(message)
            print("TeddiGatherer: " .. message)
            addon.refreshMaps()
        end
    end)
end

function addon.showTransfer(mode)
    if not window then
        createWindow()
    end

    setMode(mode == "export" and "scope" or "import")
    window.statistics:SetChecked(false)
    window.edit:SetText("")
    window:Show()

    if mode == "export" then
        buildScope()
    else
        window.edit:SetFocus()
    end
end
