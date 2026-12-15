# Jkrouzt local plugins

Plugins are local `.luau` files under `Jkrouzt/Plugins/`. Their source is reviewed and compiled through the existing Jkrouzt Security gateway. Plugins execute with the privileges of the executor environment; the UI API does not sandbox arbitrary Luau.

## API v2 manifest

The file name and `Name` must match. Names may contain up to 24 letters, digits, underscores, and hyphens.

```lua
return {
    ApiVersion = 2,
    Name = "example",
    Version = "2.0.0",
    Description = "Example extension",
    Init = function(api)
        local settings = assert(api.UI.DeclareSettings({
            Version = 1,
            Schema = { enabled = { Type = "boolean", Default = false } },
        }))
        local page = assert(api.UI.RegisterSection({
            id = "example.tools", name = "Example", description = "Plugin tools",
            styles = { "Modern", "Classic", "Mobile" },
        }))
        assert(page:AddToggle({ id = "enabled", label = "Enabled", setting = "enabled" }))
        api.OnCleanup(function() end)
    end,
}
```

`api.UI` provides `RegisterSection`, `UnregisterSection`, `DeclareSettings`, read-only theme tokens, packaged PNG asset resolution, and `Teardown`. Shared sections can add Toggle, Button, Slider, Dropdown, TextInput, ColorPicker, Label, and Heading items. Custom rendering and optional page-local presets are also supported by the implementation. Keybind, Checklist, status indicators, and subpages are not part of API v2.

Settings schemas support boolean, number, string, and enum values. A higher `Version` can supply `Migrate(oldVersion, oldData)`; failed migrations preserve the old saved values. Disabling or removing a plugin does not clear settings. The explicit saved-data clear operation is intended for the settings manager.

Commands remain available through `api.RegisterCommand`. Other supported methods are `api.OnCleanup`, `api.Notify`, `api.Log`, `api.GetPlugin`, and `api.RunSource`. `RunSource` always goes through the same security gateway.

## Plugin commands

- `;plugin list`
- `;plugin install example` to load and enable on future launches
- `;plugin load example` to load for this runtime
- `;plugin unload example`
- `;plugin remove example` to unload and disable startup loading

Replace `;` with the configured Admin prefix if it differs. API v1 manifests are rejected by the v2 loader. Source size is limited to 512 KiB. Init failures roll back registered commands and UI sections; unload runs cleanup callbacks in reverse registration order.

See [PLUGIN_API.md](../PLUGIN_API.md) for the complete API reference and lifecycle details.
