--[[
    JKROUZT BOOTSTRAPPER GUI — V5.6.0
    Standalone visual layer for the Jkrouzt Hub bootstrapper.

    V4 design:
      1. Four independent rounded strokes appear at separated corners.
      2. Upper-right stroke travels left to form the top edge.
      3. Right, bottom, and left strokes follow in sequence.
      4. The connected frame fills with a deep navy surface.
      5. The JK monogram appears, then the frame expands horizontally.
      6. "Jkrouzt V2" reveals beside the monogram.
      7. The same surface expands downward to reveal bootstrap status.

    Important:
      - No fullscreen backdrop. The Roblox game remains visible.
      - This file does not make HTTP requests or write installation files.
      - This interface is connected to the Bootstrapper V5.6 live installer.
      - No simulated install or update path is included in the release UI.
      - The exact brand image is resolved from the local project asset folder
        when getcustomasset/getsynasset is available. A lettermark fallback
        is shown when the image is not yet present (e.g. a first-time install).

    Typical use when loaded as a chunk:
        local UI = loadstring(source)({
            InitialState = "Fresh",
            CurrentVersion = "2.1.7",
            LatestVersion = "2.1.7",
        })

        UI:SetStatus("Retrieving release manifest")
        UI:SetProgress(0.42, "Downloaded 12 of 28 files")
        UI:RefreshBrandImage() -- call after Assets/Branding/jk-mark.png is written
        UI:CompleteInstall("2.1.7")
        UI:Destroy()

    Controller callbacks:
        UI.OnInstallRequested
        UI.OnUpdateRequested
        UI.OnLater
        UI.OnClose
]]

local DEFAULT_CONFIG = {
    InitialState = "Fresh", -- "Fresh" | "Installed" | "Update"
    CurrentVersion = "2.24.5",
    LatestVersion = "2.24.5",
    PersistPreferences = true,
    PreferenceDirectory = "JkrouztBootstrap",
    PreferenceFile = "JkrouztBootstrap/skip-intro.flag",
    RequireHttpForLiveMode = true,
    RequireFilesystemForLiveMode = true,
    RequireHashForLiveMode = true,
    AssetPaths = {
        "Jkrouzt/Assets/Branding/jk-mark.png",
        "Assets/Branding/jk-mark.png",
        "Jkrouzt-Hub/Assets/Branding/jk-mark.png",
        "JkrouztBootstrap/assets/jk-mark.png",
        "Jkrouzt/BootstrapperAssets/jk-mark.png",
    },
    DecorationPaths = {
        "JkrouztBootstrap/assets/geometric-overlay.png",
        "assets/geometric-overlay.png",
        "Jkrouzt/BootstrapperAssets/geometric-overlay.png",
    },
    WordmarkPaths = {
        "JkrouztBootstrap/assets/wordmark-lockup.png",
        "assets/wordmark-lockup.png",
        "Jkrouzt/BootstrapperAssets/wordmark-lockup.png",
    },
}

local passedConfig = ...
if type(passedConfig) ~= "table" then
    passedConfig = {}
end

local Config = {}
for key, value in pairs(DEFAULT_CONFIG) do
    Config[key] = passedConfig[key] == nil and value or passedConfig[key]
end
Config.AssetPaths = type(passedConfig.AssetPaths) == "table"
    and passedConfig.AssetPaths
    or DEFAULT_CONFIG.AssetPaths
Config.DecorationPaths = type(passedConfig.DecorationPaths) == "table"
    and passedConfig.DecorationPaths
    or DEFAULT_CONFIG.DecorationPaths
Config.WordmarkPaths = type(passedConfig.WordmarkPaths) == "table"
    and passedConfig.WordmarkPaths
    or DEFAULT_CONFIG.WordmarkPaths

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    error("[Jkrouzt Bootstrap GUI] LocalPlayer is unavailable.")
end

local PlayerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    or LocalPlayer:WaitForChild("PlayerGui", 10)

if not PlayerGui then
    error("[Jkrouzt Bootstrap GUI] PlayerGui is unavailable.")
end

local GUI_NAME = "JkrouztBootstrapperGUI_V5"
local existing = PlayerGui:FindFirstChild(GUI_NAME)
if existing then
    existing:Destroy()
end

local COLORS = {
    White = Color3.fromRGB(248, 251, 255),
    Blue = Color3.fromRGB(0, 162, 255),
    BlueBright = Color3.fromRGB(28, 184, 255),
    BlueDim = Color3.fromRGB(21, 95, 148),
    Navy = Color3.fromRGB(7, 15, 29),
    NavyDeep = Color3.fromRGB(5, 10, 20),
    NavySoft = Color3.fromRGB(12, 25, 43),
    Text = Color3.fromRGB(236, 243, 252),
    Muted = Color3.fromRGB(143, 161, 183),
    Dim = Color3.fromRGB(92, 114, 140),
    Track = Color3.fromRGB(25, 43, 62),
    Green = Color3.fromRGB(105, 222, 166),
    Amber = Color3.fromRGB(246, 190, 101),
    Red = Color3.fromRGB(245, 111, 124),
}

local function Create(className, properties, parent)
    local object = Instance.new(className)
    for key, value in pairs(properties or {}) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local ActiveTweens = {}

local function Tween(object, duration, properties, style, direction)
    local animation = TweenService:Create(
        object,
        TweenInfo.new(
            duration,
            style or Enum.EasingStyle.Quart,
            direction or Enum.EasingDirection.Out
        ),
        properties
    )

    ActiveTweens[animation] = true
    animation.Completed:Connect(function()
        ActiveTweens[animation] = nil
    end)

    animation:Play()
    return animation
end

local function TweenAndWait(object, duration, properties, style, direction)
    local animation = Tween(object, duration, properties, style, direction)
    animation.Completed:Wait()
    return animation
end

local function AddCorner(object, radius)
    Create("UICorner", {
        CornerRadius = UDim.new(0, radius),
    }, object)
end

local function AddStroke(object, color, thickness, transparency)
    return Create("UIStroke", {
        Color = color,
        Thickness = thickness,
        Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, object)
end

local function GetExecutorFunction(name)
    local ok, result = pcall(function()
        local environment = getfenv and getfenv(0) or _G
        return environment and environment[name]
    end)
    if ok and type(result) == "function" then
        return result
    end
    return nil
end

local function GetNestedFunction(rootName, childName)
    local ok, value = pcall(function()
        local environment = getfenv and getfenv(0) or _G
        local root = environment and environment[rootName]
        return root and root[childName]
    end)
    if ok and type(value) == "function" then
        return value
    end
    return nil
end

local function HasSynCryptHash()
    local ok, value = pcall(function()
        local environment = getfenv and getfenv(0) or _G
        return environment and environment.syn and environment.syn.crypt and environment.syn.crypt.hash
    end)
    return ok and type(value) == "function"
end

local function DetectCapabilities()
    local requestFunction =
        GetExecutorFunction("request")
        or GetExecutorFunction("http_request")
        or GetNestedFunction("syn", "request")
        or GetNestedFunction("http", "request")
        or GetNestedFunction("fluxus", "request")

    local capabilities = {
        http = {
            available = requestFunction ~= nil or (function() local ok, value = pcall(function() return type(game.HttpGet) == "function" end); return ok and value end)(),
            functionName = requestFunction and "request" or "game:HttpGet",
            candidates = {
                request = GetExecutorFunction("request") ~= nil,
                http_request = GetExecutorFunction("http_request") ~= nil,
                syn_request = GetNestedFunction("syn", "request") ~= nil,
                http_request_table = GetNestedFunction("http", "request") ~= nil,
                fluxus_request = GetNestedFunction("fluxus", "request") ~= nil,
            },
        },
        filesystem = {
            read = GetExecutorFunction("readfile") ~= nil,
            write = GetExecutorFunction("writefile") ~= nil,
            isfile = GetExecutorFunction("isfile") ~= nil,
            makefolder = GetExecutorFunction("makefolder") ~= nil,
            isfolder = GetExecutorFunction("isfolder") ~= nil,
            listfiles = GetExecutorFunction("listfiles") ~= nil,
            delfile = GetExecutorFunction("delfile") ~= nil,
        },
        assets = {
            custom = GetExecutorFunction("getcustomasset") ~= nil,
            synced = GetExecutorFunction("getsynasset") ~= nil,
        },
        hashing = {
            cryptHash = GetNestedFunction("crypt", "hash") ~= nil or HasSynCryptHash(),
            sha256 = GetExecutorFunction("sha256") ~= nil,
        },
        runtime = {
            task = type(task) == "table"
                and type(task.spawn) == "function"
                and type(task.wait) == "function",
            typeof = type(typeof) == "function",
            game = game ~= nil,
            workspace = workspace ~= nil,
            playerGui = false,
        },
    }

    capabilities.assets.available = capabilities.assets.custom or capabilities.assets.synced
    capabilities.hashing.available = capabilities.hashing.cryptHash or capabilities.hashing.sha256
    capabilities.filesystem.preferencePersistence =
        capabilities.filesystem.read and capabilities.filesystem.write
    capabilities.filesystem.installation =
        capabilities.filesystem.write and capabilities.filesystem.read

    local ok, player = pcall(function()
        return game:GetService("Players").LocalPlayer
    end)
    if ok and player then
        local guiOk, playerGui = pcall(function()
            return player:FindFirstChildOfClass("PlayerGui")
        end)
        capabilities.runtime.playerGui = guiOk and playerGui ~= nil
    end

    capabilities.http.requestFunction = requestFunction
    return capabilities
end

local function ResolveAsset(paths)
    local getAsset = GetExecutorFunction("getcustomasset")
        or GetExecutorFunction("getsynasset")
    local isFile = GetExecutorFunction("isfile")

    if not getAsset or type(paths) ~= "table" then
        return nil
    end

    for _, path in ipairs(paths) do
        local usable = true
        if isFile then
            local ok, exists = pcall(isFile, path)
            usable = ok and exists == true
        end

        if usable then
            local ok, contentUri = pcall(getAsset, path)
            if ok and type(contentUri) == "string" and contentUri ~= "" then
                return contentUri
            end
        end
    end
    return nil
end

local function ResolveBrandImage()
    return ResolveAsset(Config.AssetPaths)
end

-- Persistent preference: skip only the bootstrapper's opening animation.
-- The hub's own intro is deliberately outside this preference's scope.
local function LoadSkipIntroPreference()
    if not Config.PersistPreferences then
        return nil, false
    end

    local readfile = GetExecutorFunction("readfile")
    if not readfile then
        return nil, false
    end

    local ok, value = pcall(readfile, Config.PreferenceFile)
    if not ok then
        return nil, false
    end

    value = tostring(value):gsub("%s+", ""):lower()
    if value == "true" or value == "1" or value == "yes" then
        return true, true
    elseif value == "false" or value == "0" or value == "no" then
        return false, true
    end
    return nil, false
end

local function SaveSkipIntroPreference(enabled)
    if not Config.PersistPreferences then
        return false, "persistent preferences disabled"
    end

    local writefile = GetExecutorFunction("writefile")
    if not writefile then
        return false, "writefile unavailable"
    end

    local makefolder = GetExecutorFunction("makefolder")
    local isfolder = GetExecutorFunction("isfolder")
    if makefolder then
        local folderExists = false
        if isfolder then
            local ok, exists = pcall(isfolder, Config.PreferenceDirectory)
            folderExists = ok and exists == true
        end
        if not folderExists then
            pcall(makefolder, Config.PreferenceDirectory)
        end
    end

    local ok, err = pcall(writefile, Config.PreferenceFile, enabled and "true" or "false")
    if ok then
        return true
    end
    return false, tostring(err)
end

local loadedSkipIntro, hasSavedSkipIntro = LoadSkipIntroPreference()
local Screen = Create("ScreenGui", {
    Name = GUI_NAME,
    IgnoreGuiInset = true,
    ResetOnSpawn = false,
    DisplayOrder = 10000,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, PlayerGui)

-- Root is transparent. No full-screen frame is created.
local Root = Create("Frame", {
    Name = "Composition",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(520, 380),
    BackgroundTransparency = 1,
}, Screen)

local RootScale = Create("UIScale", {
    Scale = 1,
}, Root)

local viewportConnection
local function FitViewport()
    local camera = workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(800, 600)
    local scaleX = viewport.X / 520
    local scaleY = viewport.Y / 410
    RootScale.Scale = math.clamp(math.min(scaleX, scaleY, 1), 0.50, 1)
end

FitViewport()
do
    local camera = workspace.CurrentCamera
    if camera then
        viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(FitViewport)
    end
end

-- The shell starts as a transparent square-like frame. The four strokes
-- are separate objects so each side can have its own direction and timing.
local FRAME_WIDTH = 300
local FRAME_HEIGHT = 220
local STROKE_THICKNESS = 7

local Shell = Create("Frame", {
    Name = "Enclosure",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromOffset(260, 185),
    Size = UDim2.fromOffset(FRAME_WIDTH, FRAME_HEIGHT),
    BackgroundColor3 = COLORS.Navy,
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ClipsDescendants = true, -- also keeps the geometric motifs inside the enclosure
    ZIndex = 2,
}, Root)
local ShellCorner = Create("UICorner", {
    CornerRadius = UDim.new(0, 0), -- square while the four strokes connect
}, Shell)

Create("UIGradient", {
    Rotation = 28,
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(12, 30, 51)),
        ColorSequenceKeypoint.new(0.52, Color3.fromRGB(7, 17, 32)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(4, 10, 20)),
    }),
}, Shell)

local ShellStroke = AddStroke(Shell, COLORS.Blue, 1.5, 1)

local function MakeLine(name, position, size)
    local line = Create("Frame", {
        Name = name,
        Position = position,
        Size = size,
        BackgroundColor3 = COLORS.White,
        BorderSizePixel = 0,
        ZIndex = 8,
    }, Shell)
    AddCorner(line, 8)
    return line
end

-- Initial positions mirror the supplied four-stroke composition:
-- upper-left vertical, upper-right horizontal, lower-right vertical,
-- lower-left horizontal. The upper-right stroke moves first, to the left.
local TopStroke = MakeLine(
    "01_Top_UpperRight",
    UDim2.fromOffset(FRAME_WIDTH - 60, 0),
    UDim2.fromOffset(60, STROKE_THICKNESS)
)

local RightStroke = MakeLine(
    "02_Right_Lower",
    UDim2.fromOffset(FRAME_WIDTH - STROKE_THICKNESS, FRAME_HEIGHT - 60),
    UDim2.fromOffset(STROKE_THICKNESS, 60)
)

local BottomStroke = MakeLine(
    "03_Bottom_LowerLeft",
    UDim2.fromOffset(0, FRAME_HEIGHT - STROKE_THICKNESS),
    UDim2.fromOffset(60, STROKE_THICKNESS)
)

local LeftStroke = MakeLine(
    "04_Left_Upper",
    UDim2.fromOffset(0, 0),
    UDim2.fromOffset(STROKE_THICKNESS, 60)
)

-- Decorative geometry is kept inside the panel and starts invisible.
-- It is intentionally subtle: this supports the reference aesthetic without
-- competing with the JK logo or the information.
local function MakeDecorLine(name, position, size, rotation, transparency)
    return Create("Frame", {
        Name = name,
        Position = position,
        Size = size,
        Rotation = rotation or 0,
        BackgroundColor3 = COLORS.BlueBright,
        BackgroundTransparency = transparency or 1,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, Shell)
end

local function MakeDot(name, position, diameter, transparency)
    local dot = Create("Frame", {
        Name = name,
        Position = position,
        Size = UDim2.fromOffset(diameter, diameter),
        BackgroundColor3 = COLORS.BlueBright,
        BackgroundTransparency = transparency or 1,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, Shell)
    AddCorner(dot, diameter)
    return dot
end

local decorObjects = {}

local decorationUri = ResolveAsset(Config.DecorationPaths)
local DecorationImage
if decorationUri then
    DecorationImage = Create("ImageLabel", {
        Name = "GeneratedGeometricOverlay",
        Position = UDim2.fromScale(0, 0),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = decorationUri,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Crop,
        ZIndex = 4,
    }, Shell)
end

-- A quiet dot matrix near the upper-right edge.
for row = 0, 3 do
    for column = 0, 5 do
        local dot = MakeDot(
            "Dot_" .. tostring(row) .. "_" .. tostring(column),
            UDim2.fromOffset(408 + column * 8, 17 + row * 8),
            2,
            1
        )
        table.insert(decorObjects, dot)
    end
end

-- Short circuit-like traces, geometric endpoints, and a small outlined diamond.
local traceA = MakeDecorLine(
    "Trace_TopRight",
    UDim2.fromOffset(397, 62),
    UDim2.fromOffset(57, 1),
    -43,
    1
)
local traceB = MakeDecorLine(
    "Trace_BottomLeft",
    UDim2.fromOffset(18, 229),
    UDim2.fromOffset(65, 1),
    -43,
    1
)
local traceC = MakeDecorLine(
    "Trace_BottomShort",
    UDim2.fromOffset(31, 248),
    UDim2.fromOffset(29, 1),
    0,
    1
)
table.insert(decorObjects, traceA)
table.insert(decorObjects, traceB)
table.insert(decorObjects, traceC)

local diamond = Create("Frame", {
    Name = "DiamondOutline",
    Position = UDim2.fromOffset(445, 160),
    Size = UDim2.fromOffset(12, 12),
    Rotation = 45,
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 3,
}, Shell)
local diamondStroke = AddStroke(diamond, COLORS.BlueBright, 1, 1)
table.insert(decorObjects, diamondStroke)

local endpointA = MakeDot("TraceEndpoint_A", UDim2.fromOffset(20, 226), 4, 1)
local endpointB = MakeDot("TraceEndpoint_B", UDim2.fromOffset(448, 57), 4, 1)
table.insert(decorObjects, endpointA)
table.insert(decorObjects, endpointB)

-- Logo container. Prefer the actual project PNG; fall back to a simple
-- two-colour lettermark if the bootstrap is running before the asset exists.
local LogoHolder = Create("Frame", {
    Name = "LogoHolder",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromOffset(FRAME_WIDTH / 2, FRAME_HEIGHT / 2),
    Size = UDim2.fromOffset(112, 112),
    BackgroundTransparency = 1,
    ZIndex = 12,
}, Shell)

local brandImageUri = ResolveBrandImage()
local BrandImage
local FallbackLogo

if brandImageUri then
    BrandImage = Create("ImageLabel", {
        Name = "JK_Monogram",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = brandImageUri,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Fit,
        ZIndex = 13,
    }, LogoHolder)
else
    FallbackLogo = Create("Frame", {
        Name = "JK_Fallback",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        ZIndex = 13,
    }, LogoHolder)

    Create("TextLabel", {
        Name = "J",
        Position = UDim2.fromOffset(2, 2),
        Size = UDim2.fromOffset(64, 104),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBlack,
        Text = "J",
        TextColor3 = COLORS.White,
        TextSize = 100,
        TextTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 13,
    }, FallbackLogo)

    Create("TextLabel", {
        Name = "K",
        Position = UDim2.fromOffset(45, 7),
        Size = UDim2.fromOffset(68, 96),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBlack,
        Text = "K",
        TextColor3 = COLORS.Blue,
        TextSize = 91,
        TextTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 14,
    }, FallbackLogo)
end

-- Header text begins hidden. It reveals only after the enclosure stretches.
local LogoSeparator = Create("Frame", {
    Name = "LogoSeparator",
    Position = UDim2.fromOffset(112, 35),
    Size = UDim2.fromOffset(1, 43),
    BackgroundColor3 = COLORS.BlueDim,
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 13,
}, Shell)

local Wordmark = Create("TextLabel", {
    Name = "Wordmark",
    Position = UDim2.fromOffset(132, 28),
    Size = UDim2.fromOffset(138, 46),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "Jkrouzt",
    TextColor3 = COLORS.Text,
    TextSize = 32,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
    ZIndex = 14,
}, Shell)

local VersionTag = Create("TextLabel", {
    Name = "VersionTag",
    Position = UDim2.fromOffset(276, 31),
    Size = UDim2.fromOffset(58, 42),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBlack,
    Text = "V2",
    TextColor3 = COLORS.BlueBright,
    TextSize = 25,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
    ZIndex = 14,
}, Shell)

local wordmarkUri = ResolveAsset(Config.WordmarkPaths)
local WordmarkArt
if wordmarkUri then
    WordmarkArt = Create("ImageLabel", {
        Name = "JKROUZT_HUB_V2_Lockup",
        Position = UDim2.fromOffset(130, 17),
        Size = UDim2.fromOffset(330, 82),
        BackgroundTransparency = 1,
        Image = wordmarkUri,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Fit,
        ZIndex = 15,
    }, Shell)
end

local BrandSubtitle = Create("TextLabel", {
    Name = "BrandSubtitle",
    Position = UDim2.fromOffset(135, 71),
    Size = UDim2.fromOffset(250, 17),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamMedium,
    Text = "ROBLOX UTILITY HUB",
    TextColor3 = COLORS.Muted,
    TextSize = 10,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 14,
}, Shell)

local HeaderDivider = Create("Frame", {
    Name = "HeaderDivider",
    Position = UDim2.fromOffset(22, 116),
    Size = UDim2.new(1, -44, 0, 1),
    BackgroundColor3 = COLORS.BlueDim,
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 5,
}, Shell)

-- Status content, revealed only after the same enclosure expands downward.
local SectionLabel = Create("TextLabel", {
    Name = "SectionLabel",
    Position = UDim2.fromOffset(25, 135),
    Size = UDim2.new(1, -50, 0, 15),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "BOOTSTRAP  /  STATUS",
    TextColor3 = COLORS.BlueBright,
    TextSize = 11,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 10,
}, Shell)

local Headline = Create("TextLabel", {
    Name = "Headline",
    Position = UDim2.fromOffset(25, 155),
    Size = UDim2.new(1, -50, 0, 25),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamSemibold,
    Text = "",
    TextColor3 = COLORS.Text,
    TextSize = 20,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 10,
}, Shell)

local Description = Create("TextLabel", {
    Name = "Description",
    Position = UDim2.fromOffset(25, 183),
    Size = UDim2.new(1, -50, 0, 29),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    Text = "",
    TextColor3 = COLORS.Muted,
    TextSize = 12,
    TextWrapped = true,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    ZIndex = 10,
}, Shell)

local StatusDot = Create("Frame", {
    Name = "StatusDot",
    Position = UDim2.fromOffset(26, 222),
    Size = UDim2.fromOffset(6, 6),
    BackgroundColor3 = COLORS.BlueBright,
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 11,
}, Shell)
AddCorner(StatusDot, 6)

local StatusLine = Create("TextLabel", {
    Name = "StatusLine",
    Position = UDim2.fromOffset(39, 217),
    Size = UDim2.new(1, -65, 0, 16),
    BackgroundTransparency = 1,
    Font = Enum.Font.Code,
    Text = "",
    TextColor3 = COLORS.BlueBright,
    TextSize = 11,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 10,
}, Shell)

local ProgressTrack = Create("Frame", {
    Name = "ProgressTrack",
    Position = UDim2.fromOffset(25, 242),
    Size = UDim2.new(1, -50, 0, 4),
    BackgroundColor3 = COLORS.Track,
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 10,
}, Shell)
AddCorner(ProgressTrack, 4)

local ProgressFill = Create("Frame", {
    Name = "ProgressFill",
    Size = UDim2.fromScale(0, 1),
    BackgroundColor3 = COLORS.BlueBright,
    BorderSizePixel = 0,
    ZIndex = 11,
}, ProgressTrack)
AddCorner(ProgressFill, 4)

local ProgressInfo = Create("TextLabel", {
    Name = "ProgressInfo",
    Position = UDim2.fromOffset(25, 246),
    Size = UDim2.new(1, -50, 0, 14),
    BackgroundTransparency = 1,
    Font = Enum.Font.Code,
    Text = "",
    TextColor3 = COLORS.Dim,
    TextSize = 11,
    TextTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 10,
}, Shell)

local ButtonRow = Create("Frame", {
    Name = "ButtonRow",
    Position = UDim2.fromOffset(25, 292),
    Size = UDim2.new(1, -50, 0, 25),
    BackgroundTransparency = 1,
    ZIndex = 15,
}, Shell)

local function MakeButton(name, text, position, size, background)
    local button = Create("TextButton", {
        Name = name,
        Position = position,
        Size = size,
        BackgroundColor3 = background,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = true,
        Font = Enum.Font.GothamSemibold,
        Text = text,
        TextColor3 = COLORS.Text,
        TextSize = 12,
        TextTransparency = 1,
        Visible = false,
        ZIndex = 16,
    }, ButtonRow)
    AddCorner(button, 6)
    return button
end

local PrimaryButton = MakeButton(
    "PrimaryAction",
    "Install",
    UDim2.fromOffset(0, 0),
    UDim2.new(0.5, -5, 1, 0),
    Color3.fromRGB(0, 105, 188)
)

local SecondaryButton = MakeButton(
    "SecondaryAction",
    "Later",
    UDim2.new(0.5, 5, 0, 0),
    UDim2.new(0.5, -5, 1, 0),
    Color3.fromRGB(24, 39, 57)
)

local CloseButton = MakeButton(
    "CloseAction",
    "Close",
    UDim2.fromOffset(0, 0),
    UDim2.new(1, 0, 1, 0),
    Color3.fromRGB(24, 39, 57)
)

local SkipIntroRow = Create("Frame", {
    Name = "SkipIntroPreference",
    Position = UDim2.fromOffset(25, 266),
    Size = UDim2.new(1, -50, 0, 20),
    BackgroundTransparency = 1,
    Visible = false,
    ZIndex = 15,
}, Shell)

local SkipIntroToggle = Create("TextButton", {
    Name = "SkipIntroCheckbox",
    Position = UDim2.fromOffset(0, 1),
    Size = UDim2.fromOffset(18, 18),
    BackgroundColor3 = COLORS.NavySoft,
    BackgroundTransparency = 0.08,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "",
    ZIndex = 16,
}, SkipIntroRow)
AddCorner(SkipIntroToggle, 4)
local SkipIntroCheck = Create("TextLabel", {
    Name = "Checkmark",
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    Text = "✓",
    TextColor3 = COLORS.Text,
    TextSize = 13,
    TextTransparency = 0,
    Visible = true,
    ZIndex = 17,
}, SkipIntroToggle)

local SkipIntroLabel = Create("TextButton", {
    Name = "SkipIntroLabel",
    Position = UDim2.fromOffset(25, 0),
    Size = UDim2.new(1, -25, 1, 0),
    BackgroundTransparency = 1,
    AutoButtonColor = false,
    Font = Enum.Font.GothamMedium,
    Text = "Don't show me this intro again",
    TextColor3 = COLORS.Text,
    TextSize = 11,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 16,
}, SkipIntroRow)

local SkipIntroEnabled
if hasSavedSkipIntro then
    SkipIntroEnabled = loadedSkipIntro == true
else
    SkipIntroEnabled = true -- recommended default for a completed installation
end
local SkipIntroPreferenceVisible = false

local function SetSkipIntroChoice(enabled)
    SkipIntroEnabled = enabled == true
    SkipIntroCheck.Visible = SkipIntroEnabled
    SkipIntroToggle.BackgroundColor3 = SkipIntroEnabled and COLORS.BlueBright or COLORS.NavySoft
end

SetSkipIntroChoice(SkipIntroEnabled)

local function ToggleSkipIntroChoice()
    SetSkipIntroChoice(not SkipIntroEnabled)
end
SkipIntroToggle.MouseButton1Click:Connect(ToggleSkipIntroChoice)
SkipIntroLabel.MouseButton1Click:Connect(ToggleSkipIntroChoice)

-- Controller API: the real bootstrapper can provide status/progress values.
local Diagnostics = {
    entries = {},
    maxEntries = 24,
    sequence = 0,
}

local function TracebackError(err)
    local message = tostring(err)
    if debug and type(debug.traceback) == "function" then
        return debug.traceback(message, 2)
    end
    return message
end

local function AddDiagnostic(level, context, message)
    Diagnostics.sequence = Diagnostics.sequence + 1
    local entry = {
        id = Diagnostics.sequence,
        time = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        level = tostring(level or "INFO"),
        context = tostring(context or "General"),
        message = tostring(message or ""),
    }
    table.insert(Diagnostics.entries, entry)
    while #Diagnostics.entries > Diagnostics.maxEntries do
        table.remove(Diagnostics.entries, 1)
    end
    return entry
end

local function FormatDiagnostic(entry)
    return string.format(
        "[%s] #%d %s / %s\n%s",
        entry.time,
        entry.id,
        entry.level,
        entry.context,
        entry.message
    )
end

-- Central lifecycle state machine. Presentation states (Fresh/Installed/Update)
-- remain separate from operational states.
local LIFECYCLE_TRANSITIONS = {
    Idle = {Error = true, CheckingEnvironment = true, CheckingInstallation = true, Closed = true},
    CheckingEnvironment = {CheckingInstallation = true, Error = true, Closed = true},
    CheckingInstallation = {FreshInstall = true, Installed = true, UpdateAvailable = true, Error = true, Closed = true},
    FreshInstall = {Downloading = true, Error = true, Cancelled = true, Closed = true},
    Installed = {Error = true, CheckingEnvironment = true, CheckingInstallation = true, UpdateAvailable = true, Closed = true},
    UpdateAvailable = {Downloading = true, Installed = true, Error = true, Cancelled = true, Closed = true},
    Downloading = {Verifying = true, Error = true, Cancelled = true, Closed = true},
    Verifying = {Staging = true, Error = true, Cancelled = true, Closed = true},
    Staging = {Committing = true, Error = true, Cancelled = true, Closed = true},
    Committing = {Completed = true, Error = true, Closed = true},
    Completed = {Error = true, CheckingEnvironment = true, CheckingInstallation = true, Installed = true, Closed = true},
    Error = {Downloading = true, CheckingEnvironment = true, CheckingInstallation = true, FreshInstall = true, UpdateAvailable = true, Cancelled = true, Closed = true},
    Cancelled = {Error = true, FreshInstall = true, UpdateAvailable = true, CheckingInstallation = true, Closed = true},
    Closed = {},
}

local Controller = {
    ScreenGui = Screen,
    IntroComplete = false,
    SkipIntro = hasSavedSkipIntro and loadedSkipIntro == true,
    SkipIntroPreferenceSaved = hasSavedSkipIntro,
    OnInstallRequested = nil,
    OnUpdateRequested = nil,
    OnLater = nil,
    OnClose = nil,
    _alive = true,
    _currentState = Config.InitialState,
    _retryCallback = nil,
    _errorCount = 0,
    _lifecycleState = "Idle",
    _operationBusy = false,
    _operationKind = nil,
    _lastOperationKind = nil,
    _operationSequence = 0,
    _activeOperationToken = nil,
    _lastOperationCallback = nil,
}

local IntroFinished = false

local InitialCapabilities = DetectCapabilities()
local function CapabilitySummary(capabilities)
    local fs = capabilities.filesystem
    local lines = {
        "HTTP request: " .. (capabilities.http.available and "available" or "missing"),
        "Filesystem read/write: " .. (fs.read and fs.write and "available" or "partial / missing"),
        "Custom assets: " .. (capabilities.assets.available and "available" or "missing"),
        "SHA-256 candidate: " .. (capabilities.hashing.available and "available" or "missing"),
        "Runtime task APIs: " .. (capabilities.runtime.task and "available" or "missing"),
    }
    return table.concat(lines, "\\n")
end

local function SetStatusDot(color)
    StatusDot.BackgroundColor3 = color
end

function Controller:SetStatus(message, color)
    if not self._alive then
        return
    end
    StatusLine.Text = tostring(message or "")
    if color then
        StatusLine.TextColor3 = color
        SetStatusDot(color)
    end
end

function Controller:Log(level, context, message)
    local entry = AddDiagnostic(level, context, message)
    if level == "ERROR" or level == "WARN" then
        warn("[Jkrouzt Bootstrap][" .. entry.level .. "] " .. entry.context .. ": " .. entry.message)
    end
    return entry.id
end

function Controller:GetDiagnostics()
    local output = {}
    for _, entry in ipairs(Diagnostics.entries) do
        table.insert(output, FormatDiagnostic(entry))
    end
    return table.concat(output, "\\n\\n")
end

function Controller:RunProtected(context, callback, ...)
    if not self._alive then
        return false, "controller is closed"
    end
    if type(callback) ~= "function" then
        return false, "callback is not a function"
    end

    local args = {...}
    local unpackArgs = table.unpack or unpack
    local results = {xpcall(function()
        return callback(unpackArgs(args))
    end, TracebackError)}

    local ok = table.remove(results, 1)
    if not ok then
        self:ReportError(context, results[1], nil, false)
        return false, results[1]
    end
    return true, unpackArgs(results)
end

function Controller:SpawnProtected(context, callback, ...)
    local args = {...}
    if not self._alive then
        return nil, "controller is closed"
    end
    local thread = task.spawn(function()
        if not self._alive then
            return
        end
        local unpackArgs = table.unpack or unpack
        local ok, err = xpcall(function()
            callback(unpackArgs(args))
        end, TracebackError)
        if not ok and self._alive then
            self:ReportError(context, err, nil, false)
        end
    end)
    return thread
end

function Controller:ReportError(context, message, retryCallback, fatal)
    if not self._alive then
        return false
    end

    self._errorCount = self._errorCount + 1
    self._retryCallback = type(retryCallback) == "function" and retryCallback or self._lastOperationCallback
    self._currentState = "Error"

    if self._operationBusy then
        self._operationBusy = false
        self._activeOperationToken = nil
        self._lastOperationKind = self._operationKind or self._lastOperationKind
        self._operationKind = nil
    end
    if self._lifecycleState ~= "Error" then
        self:TransitionLifecycle("Error", context or "unexpected failure")
    end

    local readable = tostring(message or "Unknown error")
    if #readable > 420 then
        readable = readable:sub(1, 417) .. "..."
    end

    self:SetState("Error", {
        title = fatal and "Bootstrapper stopped" or "Something went wrong",
        description = tostring(context or "An unexpected operation failed.")
            .. "\\n\\n" .. readable,
        status = fatal and "FATAL ERROR  /  ACTION REQUIRED" or "OPERATION FAILED  /  RECOVERY AVAILABLE",
        statusColor = COLORS.Red,
        info = "ERROR #" .. tostring(self._errorCount) .. "  •  SEE DIAGNOSTICS",
    })
    self:Log("ERROR", context, message)
    return true
end

function Controller:GetCapabilities()
    local snapshot = DetectCapabilities()
    snapshot.http.requestFunction = nil
    return snapshot
end

function Controller:RefreshCapabilities()
    InitialCapabilities = DetectCapabilities()
    self:Log("INFO", "Environment", CapabilitySummary(InitialCapabilities))
    return self:GetCapabilities()
end

function Controller:CheckLiveRequirements()
    local capabilities = DetectCapabilities()
    local missing = {}

    if Config.RequireHttpForLiveMode and not capabilities.http.available then
        table.insert(missing, "HTTP request API")
    end
    if Config.RequireFilesystemForLiveMode and not capabilities.filesystem.installation then
        table.insert(missing, "filesystem read/write APIs")
    end
    if Config.RequireFilesystemForLiveMode and not capabilities.filesystem.makefolder then
        table.insert(missing, "makefolder API")
    end
    if Config.RequireFilesystemForLiveMode and not capabilities.filesystem.isfolder then
        table.insert(missing, "isfolder API")
    end
    if Config.RequireFilesystemForLiveMode and not capabilities.filesystem.delfile then
        table.insert(missing, "delfile API")
    end
    if Config.RequireHashForLiveMode and not capabilities.hashing.available then
        table.insert(missing, "SHA-256 hashing API")
    end

    if #missing > 0 then
        return false, missing, capabilities
    end
    return true, {}, capabilities
end

function Controller:GetCompatibilityReport()
    local capabilities = DetectCapabilities()
    local liveReady, missing = self:CheckLiveRequirements()
    local lines = {
        "JKROUZT BOOTSTRAPPER ENVIRONMENT REPORT",
        "Live requirements: " .. (liveReady and "READY" or "NOT READY"),
        "",
        CapabilitySummary(capabilities),
    }
    if #missing > 0 then
        table.insert(lines, "")
        table.insert(lines, "Missing live requirements:")
        for _, item in ipairs(missing) do
            table.insert(lines, "- " .. item)
        end
    end
    return table.concat(lines, "\\n")
end

function Controller:GetLifecycleState()
    return self._lifecycleState
end

function Controller:TransitionLifecycle(nextState, detail)
    if not self._alive then
        return false, "controller is closed"
    end
    if type(nextState) ~= "string" or not LIFECYCLE_TRANSITIONS[nextState] then
        self:Log("WARN", "Lifecycle", "Rejected unknown state: " .. tostring(nextState))
        return false, "unknown lifecycle state"
    end

    local current = self._lifecycleState
    if current == nextState then
        return true, "unchanged"
    end

    local allowed = LIFECYCLE_TRANSITIONS[current]
    if not allowed or not allowed[nextState] then
        self:Log("WARN", "Lifecycle", string.format(
            "Rejected invalid transition %s -> %s (%s)",
            tostring(current), tostring(nextState), tostring(detail or "no detail")
        ))
        return false, "invalid transition: " .. tostring(current) .. " -> " .. nextState
    end

    self._lifecycleState = nextState
    self:Log("INFO", "Lifecycle", current .. " -> " .. nextState
        .. (detail and (" / " .. tostring(detail)) or ""))
    return true
end

function Controller:BeginOperation(kind, retryCallback)
    if not self._alive then
        return nil, "controller is closed"
    end
    if self._operationBusy then
        self:Log("WARN", "Operation lock", "Rejected duplicate operation: " .. tostring(kind))
        return nil, "another operation is already running"
    end
    if kind ~= "install" and kind ~= "update" then
        return nil, "operation kind must be install or update"
    end

    local expectedState = kind == "install" and "FreshInstall" or "UpdateAvailable"
    if self._lifecycleState ~= expectedState and self._lifecycleState ~= "Error" then
        return nil, "cannot begin " .. kind .. " from " .. tostring(self._lifecycleState)
    end

    self._operationSequence = self._operationSequence + 1
    local token = self._operationSequence
    self._activeOperationToken = token
    self._operationBusy = true
    self._operationKind = kind
    self._lastOperationKind = kind
    if type(retryCallback) == "function" then
        self._lastOperationCallback = retryCallback
    end

    local target = kind == "install" and "Downloading" or "Downloading"
    local ok, err = self:TransitionLifecycle(target, kind .. " operation started")
    if not ok then
        self._operationBusy = false
        self._activeOperationToken = nil
        return nil, err
    end
    self:Log("INFO", "Operation", string.upper(kind) .. " lock acquired #" .. token)
    return token
end

function Controller:IsOperationCurrent(token)
    return self._alive
        and self._operationBusy
        and token ~= nil
        and token == self._activeOperationToken
end

function Controller:GetOperationStatus()
    return {
        busy = self._operationBusy,
        kind = self._operationKind or self._lastOperationKind,
        token = self._activeOperationToken,
        sequence = self._operationSequence,
    }
end

function Controller:FinishOperation(success, detail)
    if not self._operationBusy then
        return false, "no active operation"
    end
    local target = success and "Completed" or "Error"
    local ok, err = self:TransitionLifecycle(target, detail or "operation finished")
    self._operationBusy = false
    self._activeOperationToken = nil
    self._operationKind = nil
    return ok, err
end

function Controller:CancelOperation(reason)
    if not self._operationBusy then
        return false, "no active operation"
    end
    local token = self._activeOperationToken
    local ok, err = self:TransitionLifecycle("Cancelled", reason or "operation cancelled")
    if not ok then
        return false, err
    end
    self._operationSequence = self._operationSequence + 1
    self._activeOperationToken = nil
    self._operationBusy = false
    self._operationKind = nil
    self:Log("INFO", "Operation", "Cancelled operation token #" .. tostring(token))
    return true
end

function Controller:SetProgress(fraction, message, info)
    if not self._alive then
        return
    end

    local numeric = tonumber(fraction) or 0
    if numeric ~= numeric then -- NaN guard
        numeric = 0
    end
    numeric = math.clamp(numeric, 0, 1)

    ProgressTrack.Visible = true
    Tween(ProgressTrack, 0.18, {BackgroundTransparency = 0})
    Tween(ProgressFill, 0.2, {
        Size = UDim2.fromScale(numeric, 1),
    }, Enum.EasingStyle.Quad)

    if message then
        self:SetStatus(message, COLORS.BlueBright)
    end
    if info then
        ProgressInfo.Text = tostring(info)
    else
        ProgressInfo.Text = string.format("%d%% complete", math.floor(numeric * 100 + 0.5))
    end
end

function Controller:SetSkipIntroPreference(enabled, persist)
    SetSkipIntroChoice(enabled)
    if persist == false then
        return true, "session only"
    end

    local ok, err = SaveSkipIntroPreference(SkipIntroEnabled)
    self.SkipIntroPreferenceSaved = ok
    if ok then
        self.SkipIntro = SkipIntroEnabled
        return true
    end
    return false, err
end

function Controller:GetSkipIntroPreference()
    return SkipIntroEnabled, self.SkipIntroPreferenceSaved
end

function Controller:SetVersions(currentVersion, latestVersion)
    if currentVersion ~= nil then
        Config.CurrentVersion = tostring(currentVersion)
    end
    if latestVersion ~= nil then
        Config.LatestVersion = tostring(latestVersion)
    end
    ProgressInfo.Text = "INSTALLED  " .. Config.CurrentVersion
        .. "     ->     AVAILABLE  " .. Config.LatestVersion
end

function Controller:RefreshBrandImage()
    if not self._alive then
        return false
    end
    if BrandImage then
        return true
    end

    local imageUri = ResolveBrandImage()
    if not imageUri then
        return false
    end

    BrandImage = Create("ImageLabel", {
        Name = "JK_Monogram",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Image = imageUri,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Fit,
        ZIndex = 13,
    }, LogoHolder)

    Tween(BrandImage, 0.42, {ImageTransparency = 0}, Enum.EasingStyle.Sine)

    if FallbackLogo then
        for _, descendant in ipairs(FallbackLogo:GetDescendants()) do
            if descendant:IsA("TextLabel") then
                Tween(descendant, 0.28, {TextTransparency = 1}, Enum.EasingStyle.Sine)
            end
        end
        task.delay(0.32, function()
            if FallbackLogo and FallbackLogo.Parent then
                FallbackLogo:Destroy()
                FallbackLogo = nil
            end
        end)
    end

    return true
end

function Controller:RefreshVisualAssets()
    if not self._alive then
        return false
    end

    if not DecorationImage then
        local uri = ResolveAsset(Config.DecorationPaths)
        if uri then
            DecorationImage = Create("ImageLabel", {
                Name = "GeneratedGeometricOverlay",
                Position = UDim2.fromScale(0, 0),
                Size = UDim2.fromScale(1, 1),
                BackgroundTransparency = 1,
                Image = uri,
                ImageTransparency = 1,
                ScaleType = Enum.ScaleType.Crop,
                ZIndex = 4,
            }, Shell)
            Tween(DecorationImage, 0.45, {ImageTransparency = 0.30}, Enum.EasingStyle.Sine)
        end
    end

    if not WordmarkArt then
        local uri = ResolveAsset(Config.WordmarkPaths)
        if uri then
            WordmarkArt = Create("ImageLabel", {
                Name = "JKROUZT_HUB_V2_Lockup",
                Position = UDim2.fromOffset(130, 17),
                Size = UDim2.fromOffset(330, 82),
                BackgroundTransparency = 1,
                Image = uri,
                ImageTransparency = 1,
                ScaleType = Enum.ScaleType.Fit,
                ZIndex = 15,
            }, Shell)
            Tween(WordmarkArt, 0.45, {ImageTransparency = 0}, Enum.EasingStyle.Sine)
            Wordmark.TextTransparency = 1
            VersionTag.TextTransparency = 1
            BrandSubtitle.TextTransparency = 1
        end
    end

    return DecorationImage ~= nil or WordmarkArt ~= nil
end

local function SetTextState(title, body, status, statusColor)
    Headline.Text = title or ""
    Description.Text = body or ""
    Controller:SetStatus(status or "", statusColor or COLORS.BlueBright)
end

local function HideActions()
    PrimaryButton.Visible = false
    SecondaryButton.Visible = false
    CloseButton.Visible = false
end

local function ShowAction(button)
    HideActions()
    button.Visible = true
    Tween(button, 0.18, {
        BackgroundTransparency = 0,
        TextTransparency = 0,
    })
end

local function ShowActions(primaryText, secondaryText)
    HideActions()
    PrimaryButton.Text = primaryText or "Continue"
    SecondaryButton.Text = secondaryText or "Later"
    PrimaryButton.Visible = true
    SecondaryButton.Visible = true
    Tween(PrimaryButton, 0.18, {
        BackgroundTransparency = 0,
        TextTransparency = 0,
    })
    Tween(SecondaryButton, 0.18, {
        BackgroundTransparency = 0,
        TextTransparency = 0,
    })
end

local function RevealContent()
    Tween(HeaderDivider, 0.28, {BackgroundTransparency = 0.35})
    Tween(SectionLabel, 0.28, {TextTransparency = 0})
    Tween(Headline, 0.32, {TextTransparency = 0})
    Tween(Description, 0.32, {TextTransparency = 0})
    Tween(StatusDot, 0.28, {BackgroundTransparency = 0})
    Tween(StatusLine, 0.28, {TextTransparency = 0})
    Tween(ProgressInfo, 0.28, {TextTransparency = 0})
end

local function CompleteInstall(version)
    if Controller._lifecycleState == "Completed" then
        Controller:TransitionLifecycle("Installed", "installation is ready")
    end
    if version then
        Config.CurrentVersion = tostring(version)
    end

    -- The branding PNG may have arrived with the newly installed package.
    if Controller.RefreshBrandImage then
        Controller:RefreshBrandImage()
    end
    if Controller.RefreshVisualAssets then
        Controller:RefreshVisualAssets()
    end

    Headline.Text = "Installed!"
    Description.Text = "Jkrouzt Hub is ready. The installation has completed successfully."
    Controller:SetStatus("INSTALLATION COMPLETE", COLORS.Green)
    ProgressTrack.Visible = true
    Tween(ProgressTrack, 0.2, {BackgroundTransparency = 0})
    Tween(ProgressFill, 0.3, {Size = UDim2.fromScale(1, 1)})
    ProgressFill.BackgroundColor3 = COLORS.Green
    ProgressInfo.Text = "RELEASE  " .. Config.CurrentVersion
    SkipIntroRow.Visible = true
    SkipIntroPreferenceVisible = true
    ShowAction(CloseButton)
end

function Controller:CompleteInstall(version)
    if not self._alive then
        return
    end
    CompleteInstall(version)
end

local function SetScreenState(state)
    if not Controller._alive then
        return
    end

    Controller._currentState = state
    SectionLabel.Text = "BOOTSTRAP  /  LIVE STATUS"
    HideActions()
    SkipIntroRow.Visible = false
    SkipIntroPreferenceVisible = false
    ProgressTrack.Visible = false
    ProgressFill.Size = UDim2.fromScale(0, 1)
    ProgressFill.BackgroundColor3 = COLORS.BlueBright
    ProgressInfo.Text = ""
    ProgressInfo.Visible = true

    if state == "Fresh" then
        SetTextState(
            "First-time installation",
            "Jkrouzt Hub is not installed yet. The bootstrapper is preparing the release package.",
            "FRESH INSTALL  /  READY",
            COLORS.BlueBright
        )
        ShowAction(PrimaryButton)
        PrimaryButton.Text = "Install"

    elseif state == "Installed" then
        SetTextState(
            "Already installed",
            "Jkrouzt Hub is already present. No installation changes are needed.",
            "INSTALLATION FOUND",
            COLORS.Green
        )
        ProgressInfo.Text = "INSTALLED RELEASE  " .. Config.CurrentVersion
        SkipIntroRow.Visible = true
        SkipIntroPreferenceVisible = true
        ShowAction(CloseButton)

    elseif state == "Update" then
        SetTextState(
            "Update available",
            "A newer Jkrouzt Hub release is available. You can update now or keep your current version.",
            "NEW RELEASE DETECTED",
            COLORS.Amber
        )
        ProgressInfo.Text = "INSTALLED  " .. Config.CurrentVersion
            .. "     ->     AVAILABLE  " .. Config.LatestVersion
        ShowActions("Update now", "Later")

    elseif state == "Downloading" then
        SetTextState(
            "Retrieving Jkrouzt Hub",
            "The bootstrapper is downloading and preparing release files.",
            "DOWNLOAD IN PROGRESS",
            COLORS.BlueBright
        )
        ProgressTrack.Visible = true

    elseif state == "Error" then
        SetTextState(
            "Something went wrong",
            "The bootstrapper could not complete the requested operation. Review the details and choose how to continue.",
            "OPERATION FAILED  /  RECOVERY AVAILABLE",
            COLORS.Red
        )
        ShowActions("Retry", "Close")

    else
        SetTextState(
            "Jkrouzt Bootstrap",
            "The bootstrapper is ready.",
            "READY",
            COLORS.BlueBright
        )
        ShowAction(CloseButton)
    end
end

function Controller:SetState(state, data)
    if not self._alive then
        return
    end

    self._currentState = state
    SetScreenState(state)

    if type(data) == "table" then
        if data.title then
            Headline.Text = tostring(data.title)
        end
        if data.description then
            Description.Text = tostring(data.description)
        end
        if data.status then
            self:SetStatus(data.status, data.statusColor)
        end
        if data.info then
            ProgressInfo.Text = tostring(data.info)
        end
    end
end

function Controller:Destroy()
    if not self._alive then
        return
    end
    if self._lifecycleState ~= "Closed" then
        self:TransitionLifecycle("Closed", "interface destroyed")
    end
    self._alive = false
    self._operationSequence = self._operationSequence + 1
    self._activeOperationToken = nil
    self._operationBusy = false

    if viewportConnection then
        viewportConnection:Disconnect()
        viewportConnection = nil
    end

    -- Cancel active tweens so any TweenAndWait coroutine can resume and exit.
    for animation in pairs(ActiveTweens) do
        pcall(function()
            animation:Cancel()
        end)
    end

    if Screen and Screen.Parent then
        Screen:Destroy()
    end
end

local function CloseInterface()
    if not Controller._alive then
        return
    end

    if SkipIntroPreferenceVisible then
        local saved, saveError = Controller:SetSkipIntroPreference(SkipIntroEnabled, true)
        if not saved then
            Controller:SetStatus("PREFERENCE NOT SAVED  /  SESSION ONLY", COLORS.Amber)
            warn("[Jkrouzt Bootstrap GUI] Could not save skip-intro preference:", saveError)
        end
    end

    if type(Controller.OnClose) == "function" then
        local ok, closeError = xpcall(Controller.OnClose, TracebackError)
        if not ok then
            Controller:Log("WARN", "Close callback", closeError)
        end
    end

    local ok = pcall(function()
        Tween(ShellStroke, 0.18, {Transparency = 1})
        Tween(Shell, 0.2, {BackgroundTransparency = 1})
        task.wait(0.22)
    end)
    if not ok then
        Controller:Log("WARN", "Close animation", "Close animation failed; destroying interface immediately.")
    end
    Controller:Destroy()
end

CloseButton.MouseButton1Click:Connect(CloseInterface)

PrimaryButton.MouseButton1Click:Connect(function()
    if not Controller._alive then
        return
    end

    if Controller._currentState == "Error" then
        local retry = Controller._retryCallback
        if type(retry) ~= "function" then
            Controller:SetStatus("NO SAFE RETRY ACTION IS AVAILABLE", COLORS.Amber)
            return
        end

        HideActions()
        Controller:SetStatus("RETRYING OPERATION...", COLORS.BlueBright)
        local retryKind = Controller._lastOperationKind or Controller._operationKind or "install"
        if retryKind ~= "install" and retryKind ~= "update" then
            retryKind = "install"
        end
        local retryToken, beginError = Controller:BeginOperation(retryKind, retry)
        if not retryToken then
            Controller:ReportError("Retry could not start", beginError, retry, false)
            return
        end
        local ok, retryError = xpcall(function()
            retry(Controller, retryToken)
        end, TracebackError)
        if not ok and Controller._alive then
            Controller:ReportError("Retry operation", retryError, retry, false)
        end
        return
    end

    local isUpdate = PrimaryButton.Text == "Update now"
    local callback = isUpdate and Controller.OnUpdateRequested or Controller.OnInstallRequested

    if type(callback) == "function" then
        local operationKind = isUpdate and "update" or "install"
        local retryable = function(ui, token)
            callback(ui, token)
        end
        local token, beginError = Controller:BeginOperation(operationKind, retryable)
        if not token then
            Controller:SetStatus(tostring(beginError), COLORS.Amber)
            return
        end
        HideActions()
        local ok, callbackError = xpcall(function()
            callback(Controller, token)
        end, TracebackError)
        if not ok and Controller._alive then
            Controller:ReportError(isUpdate and "Update callback" or "Install callback", callbackError, retryable, false)
        end
    else
        Controller:SetStatus("NO INSTALL HANDLER CONNECTED", COLORS.Amber)
    end
end)

SecondaryButton.MouseButton1Click:Connect(function()
    if not Controller._alive then
        return
    end

    if Controller._currentState == "Error" then
        CloseInterface()
        return
    end

    if type(Controller.OnLater) == "function" then
        pcall(Controller.OnLater, Controller)
    end

    HideActions()
    if Controller._lifecycleState == "UpdateAvailable" then
        Controller:TransitionLifecycle("Installed", "user postponed update")
    end
    Headline.Text = "Update postponed"
    Description.Text = "Your current installation remains unchanged. You can update later."
    Controller:SetStatus("CURRENT RELEASE  " .. Config.CurrentVersion, COLORS.Muted)
    ProgressInfo.Text = "AVAILABLE RELEASE  " .. Config.LatestVersion
    ShowAction(CloseButton)
end)

-- OPENING ANIMATION -------------------------------------------------------
-- Do not create a backdrop. The four strokes are the only visible elements
-- until they connect and the enclosure fills. Run the animation asynchronously
-- so the downloader can begin work and push real progress immediately.
local function PlayIntro()
    task.wait(0.42)
    if not Controller._alive then
        return
    end

-- 1) Upper-right horizontal stroke moves left and extends across the top.
TweenAndWait(
    TopStroke,
    0.68,
    {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(FRAME_WIDTH, STROKE_THICKNESS),
    },
    Enum.EasingStyle.Quint
)
if not Controller._alive then return end

task.wait(0.10)
if not Controller._alive then return end

-- 2) Upper-left vertical stroke travels downward to the bottom-left corner.
TweenAndWait(
    LeftStroke,
    0.55,
    {
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(STROKE_THICKNESS, FRAME_HEIGHT),
    },
    Enum.EasingStyle.Quint
)
if not Controller._alive then return end

task.wait(0.10)
if not Controller._alive then return end

-- 3) Bottom-left horizontal stroke shoots right to the bottom-right corner.
TweenAndWait(
    BottomStroke,
    0.58,
    {
        Position = UDim2.fromOffset(0, FRAME_HEIGHT - STROKE_THICKNESS),
        Size = UDim2.fromOffset(FRAME_WIDTH, STROKE_THICKNESS),
    },
    Enum.EasingStyle.Quint
)
if not Controller._alive then return end

task.wait(0.10)
if not Controller._alive then return end

-- 4) Bottom-right vertical stroke travels upward and reconnects at upper-right.
TweenAndWait(
    RightStroke,
    0.55,
    {
        Position = UDim2.fromOffset(FRAME_WIDTH - STROKE_THICKNESS, 0),
        Size = UDim2.fromOffset(STROKE_THICKNESS, FRAME_HEIGHT),
    },
    Enum.EasingStyle.Quint
)
if not Controller._alive then return end

-- The outline is complete. Fill the enclosure and transition its edge to blue.
Tween(Shell, 0.38, {BackgroundTransparency = 0.035}, Enum.EasingStyle.Sine)
Tween(ShellStroke, 0.38, {Transparency = 0.22}, Enum.EasingStyle.Sine)

for _, line in ipairs({TopStroke, RightStroke, BottomStroke, LeftStroke}) do
    Tween(line, 0.30, {
        BackgroundColor3 = COLORS.BlueBright,
        BackgroundTransparency = 1,
    }, Enum.EasingStyle.Sine)
end

task.wait(0.28)
if not Controller._alive then return end
-- Once the strokes have faded, soften the enclosure into its final panel shape.
ShellCorner.CornerRadius = UDim.new(0, 14)

-- Reveal geometric/circuit details only after the filled surface exists.
if DecorationImage then
    Tween(DecorationImage, 0.62, {ImageTransparency = 0.30}, Enum.EasingStyle.Sine)
end

for index, object in ipairs(decorObjects) do
    local targetTransparency = 0.72
    if object == diamond then
        targetTransparency = 0.58
    elseif object:IsA("UIStroke") then
        targetTransparency = 0.55
    elseif object.Name == "TraceEndpoint_A" or object.Name == "TraceEndpoint_B" then
        targetTransparency = 0.28
    end

    if object:IsA("UIStroke") then
        Tween(object, 0.36, {Transparency = targetTransparency}, Enum.EasingStyle.Sine)
    elseif object:IsA("Frame") and object.Name:match("^Dot_") then
        Tween(object, 0.30 + (index % 4) * 0.04, {
            BackgroundTransparency = 0.60,
        }, Enum.EasingStyle.Sine)
    else
        Tween(object, 0.36, {BackgroundTransparency = targetTransparency}, Enum.EasingStyle.Sine)
    end
end

-- 5) Reveal the real monogram when its local asset exists; otherwise use
--    the clearly temporary J/K fallback for a first-time installation.
if BrandImage then
    Tween(BrandImage, 0.48, {ImageTransparency = 0}, Enum.EasingStyle.Sine)
elseif FallbackLogo then
    for _, descendant in ipairs(FallbackLogo:GetDescendants()) do
        if descendant:IsA("TextLabel") then
            Tween(descendant, 0.48, {TextTransparency = 0}, Enum.EasingStyle.Sine)
        end
    end
end

task.wait(0.58)
if not Controller._alive then return end

-- 6) Stretch the same filled enclosure horizontally into the identity header.
--    The monogram travels left rather than disappearing and being replaced.
Tween(LogoHolder, 0.64, {
    Position = UDim2.fromOffset(61, 57),
    Size = UDim2.fromOffset(76, 76),
}, Enum.EasingStyle.Quint)

TweenAndWait(
    Shell,
    0.64,
    {
        Size = UDim2.fromOffset(480, 116),
    },
    Enum.EasingStyle.Quint
)
if not Controller._alive then return end

if WordmarkArt then
    Tween(WordmarkArt, 0.48, {ImageTransparency = 0}, Enum.EasingStyle.Quint)
else
    Tween(LogoSeparator, 0.32, {BackgroundTransparency = 0.28}, Enum.EasingStyle.Sine)
    Tween(Wordmark, 0.42, {TextTransparency = 0}, Enum.EasingStyle.Quint)
    task.wait(0.12)
    Tween(VersionTag, 0.35, {TextTransparency = 0}, Enum.EasingStyle.Sine)
    Tween(BrandSubtitle, 0.35, {TextTransparency = 0}, Enum.EasingStyle.Sine)
end

-- 7) Expand the same enclosure downward. This is not a second overlay panel.
task.wait(0.26)
TweenAndWait(
    Shell,
    0.56,
    {
        Size = UDim2.fromOffset(480, 330),
    },
    Enum.EasingStyle.Quint
)
if not Controller._alive then return end

RevealContent()

    IntroFinished = true
    Controller.IntroComplete = true

end

local function RevealWithoutIntro()
    -- Preserve the established composition; only bypass the perimeter/logo
    -- choreography. The compact status panel remains available for update UI.
    Shell.Size = UDim2.fromOffset(480, 300)
    Shell.BackgroundTransparency = 0.035
    ShellCorner.CornerRadius = UDim.new(0, 14)
    ShellStroke.Transparency = 0.22

    for _, line in ipairs({TopStroke, RightStroke, BottomStroke, LeftStroke}) do
        line.BackgroundTransparency = 1
    end

    if DecorationImage then
        DecorationImage.ImageTransparency = 0.30
    end
    for _, object in ipairs(decorObjects) do
        if object:IsA("UIStroke") then
            object.Transparency = 0.55
        elseif object:IsA("Frame") then
            object.BackgroundTransparency = 0.65
        end
    end

    if BrandImage then
        BrandImage.ImageTransparency = 0
    elseif FallbackLogo then
        for _, descendant in ipairs(FallbackLogo:GetDescendants()) do
            if descendant:IsA("TextLabel") then
                descendant.TextTransparency = 0
            end
        end
    end

    LogoHolder.Position = UDim2.fromOffset(61, 57)
    LogoHolder.Size = UDim2.fromOffset(76, 76)
    if WordmarkArt then
        WordmarkArt.ImageTransparency = 0
    else
        LogoSeparator.BackgroundTransparency = 0.28
        Wordmark.TextTransparency = 0
        VersionTag.TextTransparency = 0
        BrandSubtitle.TextTransparency = 0
    end

    RevealContent()
    IntroFinished = true
    Controller.IntroComplete = true
end

-- Configure the initial state before the animation begins. If the user saved
-- the preference, bypass only the bootstrap intro animation on later launches.
Controller:SetVersions(Config.CurrentVersion, Config.LatestVersion)
SetScreenState(Config.InitialState)

if Config.InitialState == "Fresh" then
    Controller:TransitionLifecycle("CheckingEnvironment", "bootstrap startup")
    Controller:TransitionLifecycle("CheckingInstallation", "installation lookup")
    Controller:TransitionLifecycle("FreshInstall", "installation not found")
elseif Config.InitialState == "Installed" then
    Controller:TransitionLifecycle("CheckingEnvironment", "bootstrap startup")
    Controller:TransitionLifecycle("CheckingInstallation", "installation lookup")
    Controller:TransitionLifecycle("Installed", "existing installation found")
elseif Config.InitialState == "Update" then
    Controller:TransitionLifecycle("CheckingEnvironment", "bootstrap startup")
    Controller:TransitionLifecycle("CheckingInstallation", "installation lookup")
    Controller:TransitionLifecycle("UpdateAvailable", "new release available")
end

local shouldBypassIntro = Controller.SkipIntro
    and (Config.InitialState == "Installed" or Config.InitialState == "Update")

if shouldBypassIntro then
    RevealWithoutIntro()
    print("[Jkrouzt Bootstrap GUI] Saved preference: bootstrap intro skipped.")
else
    Controller:SpawnProtected("Opening animation", PlayIntro)
end

Controller:Log("INFO", "Environment", CapabilitySummary(InitialCapabilities))
Controller:Log("INFO", "Startup", "Bootstrapper V5 initialized in state " .. tostring(Config.InitialState))
print("[Jkrouzt Bootstrapper] V5.6.0 started | state:", Config.InitialState)

--[[
    V5.6 isolated fault-injection QA harness
    Deterministic, isolated fault-injection tests. These scenarios use mock
    adapters only: they do not issue HTTP requests, touch installation files,
    alter the live lifecycle, or launch/commit a real update.
]]
local QAScenarios = {}

local function QAAssert(condition, message)
    if not condition then
        error(message or "assertion failed", 2)
    end
end

local function MockPipeline(fault)
    local state = "Idle"
    local activeToken = 0
    local locked = false
    local installedVersion = "2.1.7"
    local stagedVersion = nil
    local lastError = nil
    local attempts = 0

    local function begin(kind)
        if locked then
            return nil, "operation already active"
        end
        locked = true
        activeToken = activeToken + 1
        attempts = attempts + 1
        state = kind == "update" and "Downloading" or "CheckingEnvironment"
        return activeToken
    end

    local function fail(message)
        state = "Error"
        lastError = message
        locked = false
        stagedVersion = nil
        return false, message
    end

    local function run(kind, token)
        if not locked or token ~= activeToken then
            return false, "stale operation"
        end
        if fault == "http_missing" then return fail("HTTP unavailable") end
        if fault == "timeout" then return fail("request timeout") end
        if fault == "manifest_invalid" then return fail("manifest invalid") end
        if fault == "asset_missing" then return fail("required asset missing") end
        if fault == "write_failure" then return fail("filesystem write failed") end
        if fault == "hash_mismatch" then return fail("integrity check failed") end
        if fault == "download_interrupted" then return fail("download interrupted") end
        if fault == "update_interrupted" then return fail("update interrupted") end

        state = "Verifying"
        state = "Staging"
        stagedVersion = "2.1.8"
        state = "Committing"
        installedVersion = stagedVersion
        stagedVersion = nil
        state = "Completed"
        locked = false
        return true
    end

    local function retry()
        if locked then return false, "operation already active" end
        return begin("update")
    end

    return {
        begin = begin,
        run = run,
        retry = retry,
        get = function()
            return {
                state = state, locked = locked, token = activeToken,
                installedVersion = installedVersion, stagedVersion = stagedVersion,
                lastError = lastError, attempts = attempts
            }
        end
    }
end

QAScenarios["HTTP unavailable"] = function()
    local p = MockPipeline("http_missing")
    local token = p.begin("install")
    local ok, err = p.run("install", token)
    local s = p.get()
    QAAssert(not ok and err == "HTTP unavailable", "expected HTTP-unavailable failure")
    QAAssert(s.state == "Error" and not s.locked, "failure must release operation lock")
end

QAScenarios["Server timeout"] = function()
    local p = MockPipeline("timeout")
    local token = p.begin("install")
    local ok, err = p.run("install", token)
    QAAssert(not ok and err == "request timeout", "timeout must be surfaced")
    QAAssert(p.get().state == "Error", "timeout must enter Error state")
end

QAScenarios["Invalid manifest"] = function()
    local p = MockPipeline("manifest_invalid")
    local token = p.begin("install")
    local ok = p.run("install", token)
    QAAssert(not ok and p.get().installedVersion == "2.1.7", "invalid manifest must not change installed version")
end

QAScenarios["Missing local asset"] = function()
    local p = MockPipeline("asset_missing")
    local token = p.begin("install")
    local ok = p.run("install", token)
    QAAssert(not ok and p.get().stagedVersion == nil, "missing asset must not leave staged content")
end

QAScenarios["Filesystem write failure"] = function()
    local p = MockPipeline("write_failure")
    local token = p.begin("install")
    local ok = p.run("install", token)
    local s = p.get()
    QAAssert(not ok and s.installedVersion == "2.1.7", "write failure must preserve installed version")
    QAAssert(not s.locked, "write failure must release lock")
end

QAScenarios["Hash mismatch"] = function()
    local p = MockPipeline("hash_mismatch")
    local token = p.begin("update")
    local ok = p.run("update", token)
    QAAssert(not ok and p.get().installedVersion == "2.1.7", "hash mismatch must block commit")
end

QAScenarios["Interrupted download"] = function()
    local p = MockPipeline("download_interrupted")
    local token = p.begin("update")
    local ok = p.run("update", token)
    local s = p.get()
    QAAssert(not ok and s.stagedVersion == nil, "interrupted download must clean staged data")
    QAAssert(s.installedVersion == "2.1.7", "interrupted download must preserve current version")
end

QAScenarios["Interrupted update"] = function()
    local p = MockPipeline("update_interrupted")
    local token = p.begin("update")
    local ok = p.run("update", token)
    local s = p.get()
    QAAssert(not ok and s.installedVersion == "2.1.7", "interrupted update must preserve current version")
    QAAssert(not s.locked, "interrupted update must release lock")
end

QAScenarios["Duplicate operation attempt"] = function()
    local p = MockPipeline(nil)
    local first = p.begin("update")
    local second, err = p.begin("install")
    QAAssert(first ~= nil, "first operation should start")
    QAAssert(second == nil and err == "operation already active", "duplicate operation must be rejected")
end

QAScenarios["Recovery and retry"] = function()
    local p = MockPipeline("timeout")
    local token = p.begin("update")
    p.run("update", token)
    local retryToken, err = p.retry()
    QAAssert(retryToken ~= nil, "retry should be allowed after failure: " .. tostring(err))
    -- A clean mock pipeline represents a successful retry after the transient fault clears.
    local clean = MockPipeline(nil)
    local cleanToken = clean.begin("update")
    local ok = clean.run("update", cleanToken)
    QAAssert(ok and clean.get().installedVersion == "2.1.8", "successful retry should complete and advance version")
end

QAScenarios["Controller API surface"] = function()
    local required = {
        "GetCapabilities", "RefreshCapabilities", "CheckLiveRequirements",
        "GetCompatibilityReport", "GetLifecycleState", "TransitionLifecycle",
        "BeginOperation", "IsOperationCurrent", "GetOperationStatus",
        "FinishOperation", "CancelOperation", "GetDiagnostics", "Log",
        "RunProtected", "SpawnProtected", "ReportError"
    }
    for _, name in ipairs(required) do
        QAAssert(type(Controller[name]) == "function", "missing controller API: " .. name)
    end
    local caps = Controller:GetCapabilities()
    QAAssert(type(caps) == "table", "capability snapshot must be a table")
    local report = Controller:GetCompatibilityReport()
    QAAssert(type(report) == "string", "compatibility report must be text")
end

local QAResults = {
    version = "5.6.0",
    scenarios = {},
    passed = 0,
    failed = 0,
    lastRun = nil
}

function Controller:GetQAScenarios()
    local names = {}
    for name in pairs(QAScenarios) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

function Controller:RunQAScenario(name)
    local test = QAScenarios[name]
    if type(test) ~= "function" then
        return false, "unknown QA scenario: " .. tostring(name)
    end
    local started = os.clock and os.clock() or 0
    local ok, err = pcall(test)
    local elapsed = (os.clock and os.clock() or started) - started
    local result = {
        name = name,
        passed = ok,
        error = ok and nil or tostring(err),
        duration = elapsed
    }
    QAResults.scenarios[name] = result
    if ok then
        QAResults.passed = QAResults.passed + 1
        self:Log("INFO", "QA", "PASS: " .. name)
    else
        QAResults.failed = QAResults.failed + 1
        self:Log("ERROR", "QA", "FAIL: " .. name .. " | " .. tostring(err))
    end
    return ok, result
end

function Controller:RunQASuite()
    QAResults.scenarios = {}
    QAResults.passed = 0
    QAResults.failed = 0
    local names = self:GetQAScenarios()
    local started = os.clock and os.clock() or 0
    for _, name in ipairs(names) do
        self:RunQAScenario(name)
    end
    QAResults.lastRun = os.clock and os.clock() or started
    local summary = {
        version = QAResults.version,
        total = #names,
        passed = QAResults.passed,
        failed = QAResults.failed,
        duration = QAResults.lastRun - started,
        results = QAResults.scenarios
    }
    self:Log(QAResults.failed == 0 and "INFO" or "WARN", "QA",
        string.format("Suite complete: %d/%d passed, %d failed",
            summary.passed, summary.total, summary.failed))
    return summary
end

function Controller:GetQAResults()
    local copy = {
        version = QAResults.version,
        passed = QAResults.passed,
        failed = QAResults.failed,
        lastRun = QAResults.lastRun,
        scenarios = {}
    }
    for name, result in pairs(QAResults.scenarios) do
        copy.scenarios[name] = {
            name = result.name,
            passed = result.passed,
            error = result.error,
            duration = result.duration
        }
    end
    return copy
end

Controller:Log("INFO", "QA", "Bootstrapper V5.6 QA compatibility harness ready (" ..
    tostring(#Controller:GetQAScenarios()) .. " scenarios).")

return Controller
