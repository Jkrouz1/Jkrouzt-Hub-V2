# Jkrouzt Plugin UI API v2

This document describes the API implemented by `Core/PluginManager.luau`, `Core/PluginUI.luau`, `Core/Sections.luau`, and `Core/PluginSettings.luau`. Plugin source remains local executor code; the Security gateway reviews source but is not a sandbox.

## Lifecycle

```mermaid
sequenceDiagram
    participant M as PluginManager
    participant G as Security gateway
    participant P as Plugin Init(api)
    participant S as Section registry
    M->>G: Review and compile source
    G-->>M: Approved chunk
    M->>P: Init(api)
    P->>S: RegisterSection / declare settings / controls
    P-->>M: Init succeeds
    M->>S: Enable each owned section
    S-->>M: Sections become visible and active
    M->>P: UI.Teardown on unload
    P->>S: Unregister owned sections and clear runtime values
```

Init failure rolls back commands, sections, runtime values, and registered cleanup callbacks. Unload unregisters commands, tears down UI sections, then runs cleanup callbacks in reverse order. Section callbacks are isolated and only live while their section is enabled. Settings data is retained on unload and removal.

## Manifest and plugin methods

```lua
return {
    ApiVersion = 2,
    Name = "example", -- must match the filename
    Version = "1.0.0",
    Description = "Example plugin",
    Init = function(api)
        -- api.RegisterCommand, api.OnCleanup, api.Notify, api.Log,
        -- api.GetPlugin, api.RunSource, api.Jkrouzt, and api.UI
    end,
}
```

`api.RunSource(source, chunkName)` routes through the same Security gateway. Do not compile plugin source independently. Plugin API v1 manifests are rejected by the v2 loader. The source limit is 512 KiB.

Plugin filenames and manifest names may contain up to 24 letters, digits, underscores, and hyphens. The hyphen form is normalized to underscores for plugin section and settings namespaces.

`api.UI` provides `RegisterSection(def)`, `UnregisterSection(id)`, `DeclareSettings(spec)`, `Theme`, and `Teardown()`. `Teardown()` is manager-owned and removes every section and callback registered by the plugin. Do not call internal members whose names begin with `_`.

## Sections and controls

`api.UI.RegisterSection(def)` returns a section handle or `nil, reason`. A section id uses the plugin namespace, such as `example.tools`.

```lua
local page = assert(api.UI.RegisterSection({
    id = "example.tools",
    name = "Example",
    description = "Plugin controls",
    styles = { "Modern", "Classic", "Mobile" },
    preset = { name = "Ocean", colors = { Accent = "#69B7D6" } },
}))
page:AddToggle({ id = "enabled", label = "Enabled", default = false, callback = function(value) end })
page:AddButton({ id = "run", label = "Run", callback = function(handle) end })
page:AddSlider({ id = "amount", label = "Amount", min = 0, max = 10, step = 1, default = 2 })
page:AddDropdown({ id = "mode", label = "Mode", options = { "A", "B" }, default = "A" })
page:AddTextInput({ id = "text", label = "Text", maxLength = 100 })
page:AddColorPicker({ id = "tint", label = "Tint", default = "#AABBCC" })
page:AddLabel({ id = "info", text = "Informational text" })
page:AddHeading({ id = "group", text = "Group heading" })
```

The handle also has `GetValue`, `SetValue`, `Items`, `Errors`, `Enable`, `Disable`, `Remove`, `IsActive`, and `Describe`. Stateful callbacks run after value validation and persistence. A setting binding uses `setting = "key"` and requires a previously declared matching setting. Custom mode uses `mode = "custom"`, a `render(host, context)` function, and an explicit non-empty `styles` list; `context.Scope` owns its connections and `context.Theme` supplies page-local tokens. Shared pages use the built-in control factory. Keybind, Checklist, status-indicator controls, and subpages are not in v2.

## Theme and page presets

`api.UI.Theme` provides `Version`, read-only `Tokens`, `GetHex()`, `Get()`, and `OnChanged(callback)`. A section preset can set only allow-listed surface, accent, border, and text tokens. It applies only on that plugin page, only after the user opts in under Settings, and only if contrast checks pass. It never changes the global theme.

`api.UI.Assets` provides `Version`, `Available()`, and `Resolve(relativePngPath)`. Resolve accepts relative `.png` paths inside the package asset tree, such as `Icons/Features/flight.png`, and returns a Roblox-loadable URI or `nil, reason`. It cannot traverse directories and does not expose arbitrary executor file paths. Missing files or executor asset APIs return nil; provide a text or drawn fallback where an image is optional. SVG sources are not displayable through Roblox image controls.

## Namespaced settings

```lua
local settings = assert(api.UI.DeclareSettings({
    Version = 2,
    Schema = {
        enabled = { Type = "boolean", Default = false },
        amount = { Type = "number", Default = 5, Min = 0, Max = 20 },
        label = { Type = "string", Default = "Example", MaxLength = 80 },
        mode = { Type = "enum", Default = "A", Values = { "A", "B" } },
    },
    Migrate = function(oldVersion, oldData)
        return { enabled = oldData.enabled == true }
    end,
}))
```

Settings live under `settings.pluginconfig.<namespace>`. The handle provides `Get`, `Set`, `Reset`, `ResetAll`, `All`, `Problems`, `ReadOnly`, `Schema`, `GetPreset`, and `SetPreset`. A failed migration preserves old values read-only. A newer saved schema is also read-only. Only an explicit user clear removes a plugin's saved data.

## Trust, compatibility, and known limits

The gateway is heuristic and cannot confine arbitrary Luau or reverse every side effect. Review source and install only plugins you trust. UI validation and callback isolation protect hub behavior, not the executor or game. UI API v2 is a versioned contract; mismatches are refused. Roblox/Delta rendering, asset behavior, and executor-specific runtime behavior still require device verification and are tracked separately from pure logic tests.
