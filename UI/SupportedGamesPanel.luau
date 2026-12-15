-- UI/SupportedGamesPanel: card catalog of the game packs present in Games/*.luau.
--
-- Layouts (persisted in settings.ui.supportedLayout): Grid (2 columns), Showcase (one large card, no scrolling) and List.
-- Pressing a card expands it into a full detail view: overview and every feature in the pack.
--
-- Artwork is rendered entirely from native Roblox UI primitives. No image URLs,
-- executor filesystem, custom-asset API, or external HTTP calls are required.
-- Status stays Testing until a pack has recorded runtime validation.
-- A status filter (All / Working / Testing / Upcoming / Patched / Outdated) narrows the catalog; Upcoming also lists the
-- planned catalog from UI/UpcomingGamesData.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Data = ctx.Require("UI/SupportedGamesData")
local UpcomingData = ctx.Require("UI/UpcomingGamesData")
local AssetResolver = ctx.Require("UI/AssetResolver")

local Panel = {}

local LAYOUTS = { "Grid", "Showcase", "List" }
local LAYOUT_KEY = "settings.ui.supportedLayout"
local FEATURE_PREVIEW = 6

-- Survives style switches and theme re-renders; the detail view is intentionally not remembered across page visits.
local session = { Layout = nil, Detail = nil, Index = 1, ShowAll = false, Filter = "All" }

local create = Components.New
local FONT = Components.Font

local function palette(theme)
    local T = theme or Components.Theme
    return {
        Text = T.Text or Color3.fromRGB(243, 245, 249),
        Muted = T.Muted or Color3.fromRGB(158, 165, 178),
        Faint = T.Faint or Color3.fromRGB(100, 108, 121),
        Accent = T.Accent or Color3.fromRGB(116, 159, 255),
        Wash = T.AccentWash or T.Surface3 or Color3.fromRGB(34, 45, 69),
        Surface = T.Surface or Color3.fromRGB(17, 19, 23),
        Surface2 = T.Surface2 or Color3.fromRGB(21, 24, 29),
        Surface3 = T.Surface3 or Color3.fromRGB(27, 31, 37),
        Surface4 = T.Surface4 or Color3.fromRGB(34, 39, 47),
        Border = T.Border or Color3.fromRGB(66, 72, 84),
        Success = T.Success or Color3.fromRGB(104, 216, 150),
        Warning = T.Warning or Color3.fromRGB(236, 191, 109),
        Danger = T.Danger or Color3.fromRGB(238, 113, 118),
    }
end

local function notify(jk, title, body, level, duration)
    if jk and jk.UI and jk.UI.Notify then
        pcall(jk.UI.Notify, jk.UI, title, body, level or "Info", duration or 4)
    end
end

local function logWarn(jk, message)
    if jk and jk.Log and jk.Log.Warn then pcall(jk.Log.Warn, jk.Log, "SupportedGames", "%s", message) end
end

local function text(parent, value, size, position, color, font, textSize, z)
    return Components.Label({
        Parent = parent, Text = tostring(value), Size = size, Position = position, TextColor3 = color, Font = font,
        TextSize = textSize, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = z,
    })
end

-- A label that grows with its wrapped text; the parent must provide a vertical layout.
local function block(parent, value, color, font, textSize, order, z)
    return Components.Label({
        Parent = parent, Text = tostring(value), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = color, Font = font, TextSize = textSize,
        LayoutOrder = order or 0, ZIndex = z,
    })
end

local FILTERS = { "All", "Working", "Testing", "Upcoming", "Patched", "Outdated" }
local STATUS_ALIASES = {
    Stable = "Working", Complete = "Working", Completed = "Working",
    Tested = "Testing", ["Under work"] = "Testing", Underwork = "Testing", ["Under Work"] = "Testing",
    Planned = "Upcoming", Unsupported = "Outdated",
}
local function normalizeStatus(status)
    if type(status) ~= "string" or status == "" then return "Testing" end
    return STATUS_ALIASES[status] or status
end
-- Chip / info text: the normalised status plus an optional StatusDetail such as "Complete".
local function statusLabel(def)
    local status = normalizeStatus(def.Status)
    if type(def.StatusDetail) == "string" and def.StatusDetail ~= "" and def.StatusDetail ~= status then
        return status .. " · " .. def.StatusDetail
    end
    return status
end

local function statusColor(P, status)
    local normalized = normalizeStatus(status)
    if normalized == "Working" then return P.Success end
    if normalized == "Patched" then return P.Danger end
    if normalized == "Upcoming" then return P.Accent end
    if normalized == "Outdated" then return P.Muted end
    return P.Warning
end

local function chip(parent, label, color, position, anchor, z)
    local width = math.clamp(#label * 6 + 16, 40, 150)
    local holder = create("Frame", {
        Name = "Chip", AnchorPoint = anchor, Position = position, Size = UDim2.fromOffset(width, 17),
        BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.38, BorderSizePixel = 0, ZIndex = z, Parent = parent,
    }, { Components.Corner(99), Components.Stroke(color, 0.55, 1) })
    Components.Label({
        Parent = holder, Text = label, Size = UDim2.fromScale(1, 1), TextColor3 = color, Font = FONT.Bold, TextSize = 8,
        TextXAlignment = Enum.TextXAlignment.Center, ZIndex = z + 1,
    })
    return holder
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Data

local function buildEntries(jk)
    local currentUniverse = tonumber(game.GameId) or 0
    local list = {}
    for index, def in ipairs(Data.Games) do
        local entry = { Def = def, Index = index, Status = normalizeStatus(def.Status), IsCurrent = currentUniverse == def.Id, Total = #def.Features, Availability = {} }
        if entry.IsCurrent then
            -- Only the current experience's pack is loaded, so only it has live availability.
            local ok, listed = pcall(function() return jk.Modules:List({ Type = "Feature", Category = def.Category, IncludeHidden = false }) end)
            if ok and type(listed) == "table" then
                local total, available = 0, 0
                for _, info in ipairs(listed) do
                    total += 1
                    entry.Availability[info.Name] = info.Availability
                    if info.Availability == "Available" then available += 1 end
                end
                entry.Total, entry.Available = total, available
            end
        end
        list[#list + 1] = entry
    end
    table.sort(list, function(a, b)
        if a.IsCurrent ~= b.IsCurrent then return a.IsCurrent end
        return a.Index < b.Index
    end)
    return list
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Artwork

-- Native artwork: deliberately independent from executor files, HTTP, Roblox thumbnails,
-- and custom-asset APIs. Every cover is drawn from Roblox UI primitives so it always renders.
local COVER_PALETTES = {
    ["mm2"] = { Color3.fromRGB(116, 48, 66), Color3.fromRGB(24, 28, 45), Color3.fromRGB(239, 190, 126) },
    ["the-intruder"] = { Color3.fromRGB(111, 35, 43), Color3.fromRGB(14, 18, 29), Color3.fromRGB(220, 91, 83) },
    ["break-in"] = { Color3.fromRGB(191, 112, 57), Color3.fromRGB(49, 35, 35), Color3.fromRGB(255, 213, 143) },
    ["break-in-2"] = { Color3.fromRGB(177, 87, 57), Color3.fromRGB(37, 31, 45), Color3.fromRGB(255, 183, 119) },
    ["brookhaven"] = { Color3.fromRGB(57, 117, 151), Color3.fromRGB(25, 43, 64), Color3.fromRGB(146, 220, 224) },
    ["blocks-n-props"] = { Color3.fromRGB(69, 133, 112), Color3.fromRGB(24, 48, 49), Color3.fromRGB(174, 226, 170) },
    ["build-a-boat"] = { Color3.fromRGB(47, 123, 171), Color3.fromRGB(21, 45, 76), Color3.fromRGB(143, 222, 236) },
    ["hide-and-seek-extreme"] = { Color3.fromRGB(67, 137, 102), Color3.fromRGB(26, 54, 58), Color3.fromRGB(190, 232, 154) },
    ["satkia"] = { Color3.fromRGB(132, 80, 151), Color3.fromRGB(37, 30, 67), Color3.fromRGB(229, 176, 238) },
}

local function artwork(parent, def, P, size, position, z, cornerRadius, jk)
    local colors = COVER_PALETTES[def.Slug] or { P.Accent, P.Surface, P.Text }
    local holder = create("Frame", {
        Name = "Media", BackgroundColor3 = colors[2], BorderSizePixel = 0, ClipsDescendants = true,
        Size = size, Position = position or UDim2.new(), ZIndex = z, Parent = parent,
    }, cornerRadius and { Components.Corner(cornerRadius) } or nil)

    -- Local packaged PNG through the executor custom-asset bridge. Native cover stays underneath as fallback.
    local cover = create("ImageLabel", {
        Name = "GameCover", BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0),
        ImageTransparency = 0, ScaleType = Enum.ScaleType.Crop,
        ZIndex = z + 5, Parent = holder,
    })
    local coverUri = AssetResolver.Resolve("Games/" .. tostring(def.Slug) .. ".png")
    if coverUri then cover.Image = coverUri else cover.Visible = false end

    create("UIGradient", {
        Rotation = 28,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, colors[1]),
            ColorSequenceKeypoint.new(1, colors[2]),
        }),
    }, nil).Parent = holder

    -- Layered geometric forms create depth without relying on external image loading.
    local function orb(name, diameter, x, y, transparency, color)
        local shape = create("Frame", {
            Name = name, Size = UDim2.fromScale(diameter, diameter),
            Position = UDim2.fromScale(x, y), BackgroundColor3 = color or colors[3],
            BackgroundTransparency = transparency, BorderSizePixel = 0, ZIndex = z + 1, Parent = holder,
        }, { Components.Corner(999) })
        return shape
    end
    orb("GlowLarge", 0.82, 0.58, -0.24, 0.88, colors[3])
    orb("GlowSmall", 0.42, -0.12, 0.54, 0.84, colors[1])
    orb("AccentOrb", 0.24, 0.76, 0.60, 0.70, colors[3])

    create("Frame", {
        Name = "DiagonalAccent", AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1.25, 0, 0, 2),
        Rotation = -18, BackgroundColor3 = colors[3], BackgroundTransparency = 0.58,
        BorderSizePixel = 0, ZIndex = z + 2, Parent = holder,
    })

    local mark = Components.Label({
        Parent = holder, Text = tostring(def.Short or "GAME"), Size = UDim2.new(0.72, 0, 0.56, 0),
        Position = UDim2.fromScale(0.08, 0.18), TextColor3 = Color3.new(1, 1, 1),
        TextTransparency = 0.04, Font = FONT.Bold, TextSize = 30,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = z + 3,
    })
    mark.TextScaled = true
    mark.TextWrapped = false

    Components.Label({
        Parent = holder, Text = string.upper(tostring(def.Title or "SUPPORTED GAME")),
        Size = UDim2.new(0.84, 0, 0, 12), Position = UDim2.new(0.09, 0, 0.76, 0),
        TextColor3 = colors[3], TextTransparency = 0.10, Font = FONT.Bold, TextSize = 8,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = z + 3,
    })
    return holder
end

-- ---------------------------------------------------------------------------------------------------------------------

-- Dark overlay used by Showcase/Grid cards and detail heroes.
-- Native Frame implementation keeps covers executor-independent.
local function shade(parent, transparency, z)
    return create("Frame", {
        Name = "ArtworkShade",
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = math.clamp(tonumber(transparency) or 0.7, 0, 1),
        BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
        Position = UDim2.fromScale(0, 0),
        ZIndex = z,
        Parent = parent,
    })
end

-- Cards

local function overviewLine(entry)
    local count = entry.Available and string.format("%d of %d features ready", entry.Available, entry.Total) or string.format("%d features", entry.Total)
    return string.format("%s  ·  v%s", count, entry.Def.Version)
end

-- One tappable card. Kind: "Card" (grid cell), "Hero" (showcase) or "Row" (list). options.OnOpen opens the detail view.
local function buildCard(parent, entry, P, jk, options)
    local def = entry.Def
    local z = options.ZIndex or 1
    local kind = options.Kind
    local height = options.Height
    local card = create("Frame", {
        Name = "SupportedGame_" .. tostring(def.Id), BackgroundColor3 = P.Surface2, BorderSizePixel = 0, ClipsDescendants = false,
        Size = options.Size, LayoutOrder = options.Order or 0, ZIndex = z, Parent = parent,
    })
    Components.Corner(kind == "Row" and 10 or 12).Parent = card
    local baseAlpha = entry.IsCurrent and 0.35 or 0.68
    local stroke = Components.Stroke(entry.IsCurrent and P.Accent or P.Border, baseAlpha, 1)
    stroke.Parent = card

    if kind == "Row" then
        artwork(card, def, P, UDim2.fromOffset(46, 46), UDim2.fromOffset(8, 6), z + 1, 8, jk)
        text(card, def.Title, UDim2.new(1, -150, 0, 18), UDim2.fromOffset(64, 8), P.Text, FONT.Bold, 11, z + 2)
        text(card, overviewLine(entry), UDim2.new(1, -150, 0, 14), UDim2.fromOffset(64, 28), P.Muted, FONT.Regular, 8, z + 2)
        local label = entry.IsCurrent and "CURRENT" or string.upper(statusLabel(def))
        local color = entry.IsCurrent and P.Accent or statusColor(P, def.Status)
        chip(card, label, color, UDim2.new(1, -10, 0, 8), Vector2.new(1, 0), z + 2)
    else
        artwork(card, def, P, UDim2.fromScale(1, 1), nil, z + 1, nil, jk)
        shade(card, kind == "Hero" and 0.72 or 0.66, z + 6)
        local titleSize = kind == "Hero" and 15 or 12
        local lowerY = height - (kind == "Hero" and 62 or 44)
        text(card, def.Title, UDim2.new(1, -52, 0, titleSize + 6), UDim2.fromOffset(12, lowerY), Color3.new(1, 1, 1), FONT.Bold, titleSize, z + 7)
        text(card, overviewLine(entry), UDim2.new(1, -52, 0, 14), UDim2.fromOffset(12, lowerY + titleSize + 7), Color3.fromRGB(205, 211, 222), FONT.Medium, 8, z + 7)
        if kind == "Hero" then
            text(card, def.Tagline, UDim2.new(1, -52, 0, 14), UDim2.fromOffset(12, lowerY + titleSize + 23), Color3.fromRGB(170, 177, 190), FONT.Regular, 8, z + 7)
        end
        chip(card, string.upper(statusLabel(def)), statusColor(P, def.Status), UDim2.new(1, -10, 0, 10), Vector2.new(1, 0), z + 8)
        if entry.IsCurrent then
            chip(card, "CURRENT", P.Accent, UDim2.fromOffset(10, 10), Vector2.new(0, 0), z + 8)
        end
    end

    local hit = create("TextButton", {
        Name = "Open", Text = "", BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Active = true,
        Size = UDim2.fromScale(1, 1), ZIndex = z + 9, Parent = card,
    })
    hit.MouseEnter:Connect(function() Components.Tween(stroke, 0.14, { Transparency = 0.15 }) end)
    hit.MouseLeave:Connect(function() Components.Tween(stroke, 0.18, { Transparency = baseAlpha }) end)
    hit.Activated:Connect(function() options.OnOpen(def.Id) end)

    return card
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Detail view

local function infoCell(parent, label, value, P, order, z)
    local cell = Components.Card(parent, { Name = "Info_" .. label, Size = UDim2.new(), BackgroundColor3 = P.Surface, StrokeTransparency = 0.8, Radius = 8 })
    cell.LayoutOrder = order
    cell.ZIndex = z
    text(cell, string.upper(label), UDim2.new(1, -16, 0, 12), UDim2.fromOffset(10, 6), P.Faint, FONT.Bold, 7, z + 1)
    text(cell, value, UDim2.new(1, -16, 0, 18), UDim2.fromOffset(10, 20), P.Text, FONT.Bold, 11, z + 1)
    return cell
end

local function sectionCard(parent, title, P, order, z)
    local card = Components.Card(parent, { Name = "Section_" .. title, Size = UDim2.new(1, 0, 0, 0), BackgroundColor3 = P.Surface2, StrokeTransparency = 0.7, Radius = 10 })
    card.AutomaticSize = Enum.AutomaticSize.Y
    card.LayoutOrder = order
    card.ZIndex = z
    create("UIPadding", { PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10), PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), Parent = card })
    create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = card })
    local heading = text(card, string.upper(title), UDim2.new(1, 0, 0, 14), UDim2.new(), P.Faint, FONT.Bold, 8, z + 1)
    heading.LayoutOrder = 0
    return card
end

local function buildDetail(body, entry, P, jk, options, rerender)
    local def = entry.Def
    local z = options.ZIndex or 1

    -- Hero: artwork, shade, title and a back button. The height eases open so the card reads as expanding.
    local hero = create("Frame", {
        Name = "DetailHero", BackgroundColor3 = P.Surface2, BorderSizePixel = 0, ClipsDescendants = true,
        Size = UDim2.new(1, 0, 0, 110), LayoutOrder = 1, ZIndex = z, Parent = body,
    }, { Components.Corner(12), Components.Stroke(entry.IsCurrent and P.Accent or P.Border, entry.IsCurrent and 0.35 or 0.68, 1) })
    artwork(hero, def, P, UDim2.fromScale(1, 1), nil, z + 1, nil, jk)
    shade(hero, 0.8, z + 6)
    text(hero, def.Title, UDim2.new(1, -24, 0, 22), UDim2.new(0, 14, 1, -64), Color3.new(1, 1, 1), FONT.Bold, 16, z + 7)
    text(hero, def.Name ~= def.Title and def.Name or def.Tagline, UDim2.new(1, -24, 0, 14), UDim2.new(0, 14, 1, -40), Color3.fromRGB(205, 211, 222), FONT.Medium, 9, z + 7)
    text(hero, def.Tagline, UDim2.new(1, -24, 0, 14), UDim2.new(0, 14, 1, -24), Color3.fromRGB(170, 177, 190), FONT.Regular, 8, z + 7)
    chip(hero, string.upper(statusLabel(def)), statusColor(P, def.Status), UDim2.new(1, -10, 0, 10), Vector2.new(1, 0), z + 8)
    if entry.IsCurrent then chip(hero, "CURRENT EXPERIENCE", P.Accent, UDim2.new(1, -10, 0, 32), Vector2.new(1, 0), z + 8) end
    local back = create("TextButton", {
        Name = "Back", Text = "‹  All games", Font = FONT.Bold, TextSize = 9, TextColor3 = P.Text, AutoButtonColor = false, Active = true,
        Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(86, 22), BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 0.4, BorderSizePixel = 0, ZIndex = z + 9, Parent = hero,
    }, { Components.Corner(8), Components.Stroke(P.Border, 0.5, 1) })
    back.Activated:Connect(function() session.Detail = nil; session.ShowAll = false; rerender(true) end)
    Components.Tween(hero, 0.26, { Size = UDim2.new(1, 0, 0, 150) })

    -- Facts
    local facts = create("Frame", { Name = "Facts", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 92), LayoutOrder = 2, ZIndex = z, Parent = body }, {
        create("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 44), CellPadding = UDim2.fromOffset(8, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
    })
    local featuresValue = entry.Available and string.format("%d  (%d available)", entry.Total, entry.Available) or tostring(entry.Total)
    infoCell(facts, "Integration", "v" .. def.Version, P, 1, z + 1)
    infoCell(facts, "Compatibility", statusLabel(def), P, 2, z + 1)
    infoCell(facts, "Features", featuresValue, P, 3, z + 1)
    infoCell(facts, "Universe ID", tostring(def.Id), P, 4, z + 1)

    -- About
    local about = sectionCard(body, "About", P, 3, z)
    block(about, def.About, P.Muted, FONT.Regular, 9, 1, z + 1)
    block(about, "Tags: " .. table.concat(def.Tags, "  ·  "), P.Faint, FONT.Medium, 8, 2, z + 1)

    -- Features
    local total = #def.Features
    local shown = session.ShowAll and total or math.min(total, FEATURE_PREVIEW)
    local features = sectionCard(body, string.format("Features (%d)", total), P, 5, z)
    for index = 1, shown do
        local feature = def.Features[index]
        local row = create("Frame", { Name = "Feature" .. index, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = index, ZIndex = z + 1, Parent = features }, {
            create("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }),
        })
        local nameRow = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 14), LayoutOrder = 1, ZIndex = z + 2, Parent = row })
        text(nameRow, feature.Title, UDim2.new(1, -90, 1, 0), UDim2.new(), P.Text, FONT.Bold, 10, z + 3)
        local availability = entry.Availability[feature.Name]
        if availability then
            local ready = availability == "Available"
            local state = text(nameRow, ready and "AVAILABLE" or "UNAVAILABLE", UDim2.fromOffset(86, 14), UDim2.new(1, -86, 0, 0), ready and P.Success or P.Warning, FONT.Bold, 7, z + 3)
            state.TextXAlignment = Enum.TextXAlignment.Right
        end
        block(row, feature.Description, P.Muted, FONT.Regular, 8, 2, z + 2)
    end
    if total > FEATURE_PREVIEW then
        local toggle = Components.Button({
            Name = "ToggleFeatures", Text = session.ShowAll and "SHOW FEWER" or string.format("SHOW ALL %d FEATURES", total), TextSize = 9,
            Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = P.Surface3, CornerRadius = 6, ZIndex = z + 1, Parent = features,
        })
        toggle.LayoutOrder = 98
        toggle.Activated:Connect(function() session.ShowAll = not session.ShowAll; rerender(false) end)
    end
    if total == 0 then block(features, "No features are listed for this pack.", P.Muted, FONT.Regular, 9, 1, z + 1) end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Upcoming catalog (metadata and artwork only; no game integration is implied).

local function buildUpcomingCard(parent, def, P, z, order)
    local card = create("Frame", {
        Name = "UpcomingGame_" .. tostring(def.Slug), BackgroundColor3 = P.Surface2, BorderSizePixel = 0,
        ClipsDescendants = true, Size = UDim2.new(), LayoutOrder = order, ZIndex = z, Parent = parent,
    }, { Components.Corner(10), Components.Stroke(P.Border, 0.55, 1) })
    local media = create("Frame", { Name = "Media", BackgroundColor3 = P.Surface3, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, -34), ZIndex = z + 1, ClipsDescendants = true, Parent = card }, { Components.Corner(9) })
    local image = create("ImageLabel", { Name = "UpcomingCover", BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop, ZIndex = z + 2, Parent = media })
    local uri = AssetResolver.Resolve("Games/" .. tostring(def.Slug) .. ".png")
    if uri then image.Image = uri else
        Components.Label({ Parent = media, Text = "JKROUZT", Size = UDim2.fromScale(1, 1), TextColor3 = P.Muted,
            Font = FONT.Bold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = z + 2 })
    end
    text(card, def.Title, UDim2.new(1, -78, 0, 26), UDim2.new(0, 9, 1, -30), P.Text, FONT.Bold, 9, z + 3)
    chip(card, string.upper(normalizeStatus(def.Status)), statusColor(P, def.Status), UDim2.new(1, -7, 1, -8), Vector2.new(1, 1), z + 3)
    return card
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Page

local function resolveLayout(jk)
    if session.Layout then return session.Layout end
    local ok, saved = pcall(function() return jk.State:Get(LAYOUT_KEY) end)
    session.Layout = (ok and table.find(LAYOUTS, saved)) and saved or "Grid"
    return session.Layout
end

local function mount(parent, jk, theme, options)
    local P = palette(theme)
    local z = options.ZIndex or 1
    local entries = buildEntries(jk)
    local filter = table.find(FILTERS, session.Filter) and session.Filter or "All"
    local renderBody
    local byId = {}
    for _, entry in ipairs(entries) do byId[entry.Def.Id] = entry end
    session.Detail = nil
    session.ShowAll = false
    if session.Index > #entries or session.Index < 1 then session.Index = 1 end

    local currentName = "none of them"
    for _, entry in ipairs(entries) do if entry.IsCurrent then currentName = entry.Def.Title end end
    local heading = Components.Section(parent, {
        Title = "GAME CATALOG", Size = UDim2.new(1, -4, 0, 40),
        Description = string.format("Supported integrations and planned additions  ·  current: %s", currentName),
    })
    heading.LayoutOrder = 1
    heading.ZIndex = z

    -- Status filter bar: one chip per status with its count; scrolls sideways on narrow panels.
    local counts = { All = #entries + #UpcomingData.Games }
    for _, name in ipairs(FILTERS) do if name ~= "All" then counts[name] = 0 end end
    for _, entry in ipairs(entries) do counts[entry.Status] = (counts[entry.Status] or 0) + 1 end
    for _, def in ipairs(UpcomingData.Games) do
        local status = normalizeStatus(def.Status)
        counts[status] = (counts[status] or 0) + 1
    end
    local catalogTabs = create("ScrollingFrame", {
        Name = "CatalogFilters", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, -4, 0, 30), LayoutOrder = 2, ZIndex = z, Parent = parent,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X,
    }, {
        create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }),
    })
    local tabButtons = {}
    local function paintTabs()
        for name, button in pairs(tabButtons) do
            local active = name == filter
            button.BackgroundColor3 = active and P.Wash or P.Surface3
            button.TextColor3 = active and P.Text or P.Muted
        end
    end
    for index, name in ipairs(FILTERS) do
        local button = Components.Button({ Name = "Filter_" .. name, Text = string.format("%s  %d", string.upper(name), counts[name] or 0), TextSize = 9,
            Size = UDim2.fromOffset(name == "All" and 64 or 96, 28), BackgroundColor3 = P.Surface3, CornerRadius = 7, ZIndex = z + 2, Parent = catalogTabs })
        button.LayoutOrder = index
        tabButtons[name] = button
        button.Activated:Connect(function()
            filter = name
            session.Filter = name
            session.Detail = nil
            session.Index = 1
            paintTabs()
            renderBody(true)
        end)
    end

    local toolbar = create("Frame", { Name = "SupportedToolbar", BackgroundTransparency = 1, Size = UDim2.new(1, -4, 0, 28), LayoutOrder = 3, ZIndex = z, Parent = parent })
    text(toolbar, "Tap a card for its full details", UDim2.new(1, -214, 1, 0), UDim2.new(), P.Faint, FONT.Regular, 9, z + 1)
    local switch = create("Frame", {
        Name = "LayoutSwitch", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(204, 26),
        BackgroundTransparency = 1, ZIndex = z + 1, Parent = toolbar,
    }, { create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }) })

    local body = create("Frame", {
        Name = "SupportedBody", BackgroundTransparency = 1, Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        LayoutOrder = 4, ZIndex = z, Parent = parent,
    }, { create("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }) })

    local note = Components.Label({
        Parent = parent, Size = UDim2.new(1, -8, 0, 40), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
        Text = "Filter by status: Working, Testing (tested / under work), Upcoming, Patched or Outdated. Testing stays until a pack is validated in its Roblox experience. Artwork: a 16:9 PNG named like Assets/Games/<name>.png overrides the built-in cover.",
        TextColor3 = P.Faint, Font = FONT.Regular, TextSize = 8, LayoutOrder = 5, ZIndex = z,
    })

    local scroller = parent:IsA("ScrollingFrame") and parent or nil
    local switchButtons = {}

    local function openDetail(id)
        session.Detail = id
        session.ShowAll = false
        renderBody(true)
    end

    local function paintSwitch()
        local active = resolveLayout(jk)
        for name, button in pairs(switchButtons) do
            local on = name == active
            button.BackgroundColor3 = on and P.Wash or P.Surface3
            button.TextColor3 = on and P.Text or P.Muted
        end
    end

    local function visibleEntries()
        if filter == "All" then return entries end
        local out = {}
        for _, entry in ipairs(entries) do
            if entry.Status == filter then out[#out + 1] = entry end
        end
        return out
    end

    local function renderUpcoming(order)
        local upcoming = UpcomingData.Games
        local cardHeight = options.CardHeight or 142
        local rows = math.ceil(#upcoming / 2)
        local grid = create("Frame", {
            Name = "UpcomingGrid", BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, rows * cardHeight + math.max(rows - 1, 0) * 10), LayoutOrder = order, ZIndex = z, Parent = body,
        }, { create("UIGridLayout", { CellSize = UDim2.new(0.5, -5, 0, cardHeight), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }) })
        for index, def in ipairs(upcoming) do buildUpcomingCard(grid, def, P, z, index) end
    end

    local function renderSupported(list, layout)
        if layout == "Grid" then
            local cardHeight = options.CardHeight or 140
            local rows = math.ceil(#list / 2)
            local grid = create("Frame", {
                Name = "Grid", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, rows * cardHeight + (rows - 1) * 10), LayoutOrder = 1, ZIndex = z, Parent = body,
            }, { create("UIGridLayout", { CellSize = UDim2.new(0.5, -5, 0, cardHeight), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }) })
            for index, entry in ipairs(list) do
                buildCard(grid, entry, P, jk, { Kind = "Card", Height = cardHeight, Size = UDim2.new(), Order = index, ZIndex = z, OnOpen = openDetail })
            end
        elseif layout == "Showcase" then
            if session.Index > #list or session.Index < 1 then session.Index = 1 end
            local entry = list[session.Index]
            local heroHeight = 196
            local holder = create("Frame", { Name = "Showcase", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, heroHeight), LayoutOrder = 1, ZIndex = z, Parent = body })
            buildCard(holder, entry, P, jk, { Kind = "Hero", Height = heroHeight, Size = UDim2.fromScale(1, 1), Order = 1, ZIndex = z, OnOpen = openDetail })
            local function step(delta)
                session.Index = ((session.Index - 1 + delta) % #list) + 1
                renderBody(false)
            end
            for _, spec in ipairs({ { "‹", 0, -1 }, { "›", 1, 1 } }) do
                local arrow = create("TextButton", {
                    Name = "Arrow" .. spec[1], Text = spec[1], Font = FONT.Bold, TextSize = 18, TextColor3 = P.Text, AutoButtonColor = false, Active = true,
                    AnchorPoint = Vector2.new(spec[2], 0.5), Position = UDim2.new(spec[2], spec[2] == 0 and 8 or -8, 0.42, 0), Size = UDim2.fromOffset(30, 30),
                    BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, BorderSizePixel = 0, ZIndex = z + 20, Parent = holder,
                }, { Components.Corner(99), Components.Stroke(P.Border, 0.5, 1) })
                arrow.Activated:Connect(function() step(spec[3]) end)
            end
            local dots = create("Frame", { Name = "Dots", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 12), LayoutOrder = 2, ZIndex = z, Parent = body }, {
                create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }),
            })
            for index = 1, #list do
                local dot = create("TextButton", {
                    Name = "Dot" .. index, Text = "", AutoButtonColor = false, Active = true, LayoutOrder = index,
                    Size = UDim2.fromOffset(index == session.Index and 18 or 7, 7), BackgroundColor3 = index == session.Index and P.Accent or P.Surface4,
                    BorderSizePixel = 0, ZIndex = z + 1, Parent = dots,
                }, { Components.Corner(99) })
                dot.Activated:Connect(function() session.Index = index; renderBody(false) end)
            end
            local blurb = block(body, entry.Def.Tagline, P.Muted, FONT.Regular, 9, 3, z)
            blurb.TextXAlignment = Enum.TextXAlignment.Center
        else
            for index, entry in ipairs(list) do
                buildCard(body, entry, P, jk, { Kind = "Row", Height = 58, Size = UDim2.new(1, 0, 0, 58), Order = index, ZIndex = z, OnOpen = openDetail })
            end
        end
    end

    renderBody = function(toTop)
        for _, child in ipairs(body:GetChildren()) do
            if not child:IsA("UIListLayout") then child:Destroy() end
        end
        local layout = resolveLayout(jk)
        local detail = session.Detail and byId[session.Detail]
        local list = visibleEntries()
        local showSupported = #list > 0
        local showUpcoming = filter == "All" or filter == "Upcoming"
        toolbar.Visible = detail == nil and showSupported
        toolbar.Size = UDim2.new(1, -4, 0, toolbar.Visible and 28 or 0)
        catalogTabs.Visible = detail == nil
        if detail then
            buildDetail(body, detail, P, jk, options, renderBody)
        else
            if showSupported then renderSupported(list, layout) end
            if showUpcoming then
                if showSupported then
                    local divider = block(body, string.format("UPCOMING  ·  %d planned", #UpcomingData.Games), P.Faint, FONT.Bold, 8, 19, z)
                    divider.Size = UDim2.new(1, 0, 0, 16)
                end
                renderUpcoming(20)
            end
            if not showSupported and not showUpcoming then
                local empty = block(body, string.format("No games are marked %s yet.", string.lower(filter)), P.Muted, FONT.Regular, 9, 1, z)
                empty.TextXAlignment = Enum.TextXAlignment.Center
                empty.Size = UDim2.new(1, 0, 0, 40)
            end
        end
        note.Visible = detail == nil
        if toTop and scroller then pcall(function() scroller.CanvasPosition = Vector2.zero end) end
    end

    for index, name in ipairs(LAYOUTS) do
        local button = Components.Button({
            Name = "Layout_" .. name, Text = string.upper(name), TextSize = 8, Size = UDim2.fromOffset(name == "Showcase" and 76 or 60, 26),
            BackgroundColor3 = P.Surface3, CornerRadius = 6, ZIndex = z + 2, Parent = switch,
        })
        button.LayoutOrder = index
        switchButtons[name] = button
        button.Activated:Connect(function()
            session.Layout = name
            pcall(function() jk.State:Set(LAYOUT_KEY, name) end)
            paintSwitch()
            renderBody(false)
        end)
    end
    paintSwitch()
    paintTabs()
    renderBody(false)
end

-- Renderers call Render(content, jk, theme, { ZIndex = n }). A failure becomes a visible card plus a log line instead of a blank page.
function Panel.Render(parent, jk, theme, options)
    options = options or {}
    local ok, err = pcall(mount, parent, jk, theme, options)
    if not ok then
        local P = palette(theme)
        logWarn(jk, "render failed: " .. tostring(err))
        local card = Components.Card(parent, { Name = "SupportedGamesError", Size = UDim2.new(1, -4, 0, 84), BackgroundColor3 = P.Surface2 })
        card.LayoutOrder = 50
        text(card, "SUPPORTED GAMES COULD NOT BE DRAWN", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 10), P.Warning, FONT.Bold, 10, 2)
        local detail = text(card, tostring(err), UDim2.new(1, -24, 0, 44), UDim2.fromOffset(12, 30), P.Muted, FONT.Regular, 8, 2)
        detail.TextWrapped = true
        detail.TextYAlignment = Enum.TextYAlignment.Top
    end
    return #Data.Games
end

function Panel.Catalog() return Data.Games end
function Panel.UpcomingCatalog() return UpcomingData.Games end
function Panel.StatusFilters() return FILTERS end
function Panel.NormalizeStatus(status) return normalizeStatus(status) end

return Panel
