-- UI/GrayScottRenderer: capability-probed render backends for Gray-Scott.
-- EditableImage is preferred; pooled Frames are a bounded compatibility fallback.
local Renderer = {}
Renderer.__index = Renderer

local function probeEditable(target)
    local result = {
        CreateEditableImage = "not-tested",
        WritePixelsBuffer = "not-tested",
        ImageContent = "not-tested",
        Buffer = "not-tested",
        Content = "not-tested",
    }
    local image
    local okService, service = pcall(function() return game:GetService("AssetService") end)
    if not okService or not service then
        result.CreateEditableImage = "unavailable"
        return result
    end
    local okCreate, created = pcall(function()
        return service:CreateEditableImage({ Size = Vector2.new(64, 64) })
    end)
    if not okCreate or not created then
        result.CreateEditableImage = "failed"
        return result
    end
    image = created
    result.CreateEditableImage = "available"
    result.WritePixelsBuffer = type(image.WritePixelsBuffer) == "function" and "available" or "unavailable"
    result.Buffer = type(buffer) == "table" and type(buffer.create) == "function"
        and type(buffer.writeu32) == "function" and "available" or "unavailable"
    result.Content = type(Content) == "table" and type(Content.fromObject) == "function"
        and "available" or "unavailable"
    local okProperty = target ~= nil and result.Content == "available" and pcall(function()
        local previous = target.ImageContent
        target.ImageContent = Content.fromObject(image)
        target.ImageContent = previous
    end)
    result.ImageContent = okProperty and "available" or "unavailable"
    pcall(function() image:Destroy() end)
    return result
end

function Renderer.Probe(target)
    return probeEditable(target)
end

local function colorComponents(v)
    -- Claude's validated V-field palette: preserve low concentrations while
    -- making reaction bands vivid instead of clipping them into a flat gradient.
    local t = math.max(0, math.min(1, (tonumber(v) or 0) * 2.5))
    local r = math.floor(t * t * 255)
    local g = math.floor(t * 210)
    local b = math.floor(70 + t * 185)
    return r, g, b
end

local function packColor(v)
    -- RGBA byte order, matching the verified executor guide's buffer.writeu32 convention.
    local r, g, b = colorComponents(v)
    return r + g * 256 + b * 65536 + 4278190080
end

Renderer.ColorComponents = colorComponents

function Renderer.new(imageLabel, options)
    options = options or {}
    assert(imageLabel and imageLabel:IsA("ImageLabel"), "GrayScott renderer requires an ImageLabel")
    local self = setmetatable({
        Target = imageLabel, Backend = nil, Image = nil, Pixels = nil,
        Cells = {}, Width = 0, Height = 0, Alive = true,
        OptionsFallbackWidth = options.FallbackWidth, OptionsFallbackHeight = options.FallbackHeight,
    }, Renderer)
    local caps = probeEditable(imageLabel)
    local editableAvailable = caps.CreateEditableImage == "available"
        and caps.WritePixelsBuffer == "available" and caps.Buffer == "available"
        and caps.Content == "available" and caps.ImageContent == "available"
    if editableAvailable then
        local ok, image = pcall(function()
            return game:GetService("AssetService"):CreateEditableImage({
                Size = Vector2.new(options.Width or 64, options.Height or 64),
            })
        end)
        if ok and image then
            local okAssign = pcall(function()
                imageLabel.ImageContent = Content.fromObject(image)
            end)
            if okAssign then
                self.Backend, self.Image = "EditableImage", image
                self.Width, self.Height = options.Width or 64, options.Height or 64
                local okBuffer, pixels = pcall(buffer.create, self.Width * self.Height * 4)
                if okBuffer then self.Pixels = pixels else
                    pcall(function() image:Destroy() end)
                    self.Image, self.Backend = nil, nil
                end
            else
                pcall(function() image:Destroy() end)
            end
        end
    end
    if not self.Backend then
        self.Backend = "FrameGrid"
        self.Width = math.floor(math.max(8, math.min(24, options.FallbackWidth or 24)))
        self.Height = math.floor(math.max(6, math.min(16, options.FallbackHeight or 16)))
        self:_createGrid()
    end
    return self
end

function Renderer:_createGrid()
    local parent = self.Target
    for y = 1, self.Height do
        for x = 1, self.Width do
            local cell = Instance.new("Frame")
            cell.Name = "GrayScottCell"
            cell.BorderSizePixel = 0
            cell.AnchorPoint = Vector2.new(0, 0)
            cell.Position = UDim2.fromScale((x - 1) / self.Width, (y - 1) / self.Height)
            cell.Size = UDim2.fromScale(1 / self.Width, 1 / self.Height)
            cell.BackgroundColor3 = Color3.fromRGB(7, 16, 28)
            cell.Parent = parent
            self.Cells[#self.Cells + 1] = cell
        end
    end
end

function Renderer:_activateFrameGrid()
    if self.Image then pcall(function() self.Image:Destroy() end) end
    self.Image, self.Pixels = nil, nil
    self.Backend = "FrameGrid"
    self.Width = math.floor(math.max(8, math.min(24, self.OptionsFallbackWidth or 24)))
    self.Height = math.floor(math.max(6, math.min(16, self.OptionsFallbackHeight or 16)))
    self:_createGrid()
end

function Renderer:Render(field, sourceWidth, sourceHeight)
    if not self.Alive or type(field) ~= "table" then return false end
    if self.Backend == "EditableImage" then
        local pixels = self.Pixels
        local ok = pcall(function()
            for i = 1, self.Width * self.Height do
                buffer.writeu32(pixels, (i - 1) * 4, packColor(field[i] or 0))
            end
            self.Image:WritePixelsBuffer(Vector2.zero, Vector2.new(self.Width, self.Height), pixels)
        end)
        if not ok then
            -- Runtime capability can differ from the initial probe; degrade safely instead of killing the effect.
            self:_activateFrameGrid()
            return self:Render(field, sourceWidth, sourceHeight)
        end
        return true
    end
    sourceWidth = math.max(1, math.floor(tonumber(sourceWidth) or self.Width))
    sourceHeight = math.max(1, math.floor(tonumber(sourceHeight) or self.Height))
    local cellIndex = 0
    for y = 1, self.Height do
        local sy = math.min(sourceHeight, math.floor((y - 0.5) * sourceHeight / self.Height) + 1)
        for x = 1, self.Width do
            cellIndex = cellIndex + 1
            local sx = math.min(sourceWidth, math.floor((x - 0.5) * sourceWidth / self.Width) + 1)
            local sourceIndex = (sy - 1) * sourceWidth + sx
            local cell = self.Cells[cellIndex]
            local v = math.max(0, math.min(1, field[sourceIndex] or 0))
        local r, g, b = colorComponents(v)
            cell.BackgroundColor3 = Color3.fromRGB(r, g, b)
        end
    end
    return true
end

function Renderer:Destroy()
    if not self.Alive then return end
    self.Alive = false
    for _, cell in ipairs(self.Cells) do pcall(function() cell:Destroy() end) end
    table.clear(self.Cells)
    if self.Image then pcall(function() self.Image:Destroy() end) end
    self.Image, self.Pixels, self.Target = nil, nil, nil
end

return Renderer
