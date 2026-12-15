-- Games/93740418: Hide and Seek Extreme experience pack.
local ctx = ...
local ok, modules = ctx.TryRequire("Features/HideAndSeekExtreme/Gameplay")
return { Name = "Hide and Seek Extreme", Modules = ok and modules or {}, LoadErrors = ok and {} or { "Features/HideAndSeekExtreme/Gameplay failed to load: " .. tostring(modules) } }
